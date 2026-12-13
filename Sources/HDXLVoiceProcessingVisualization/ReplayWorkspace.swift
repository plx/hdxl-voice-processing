import Foundation
import HDXLVoiceProcessing
import Observation

public enum ReplaySide: String, Sendable, Hashable {
    case primary, secondary
}

/// Optional, user-supplied context. This never changes analysis or ranking.
public enum ReplayAnnotation: String, Sendable, Hashable {
    case preferred, ordinary
}

@MainActor @Observable public final class ReplayLane {
    public let overview: ReplayOverview
    public var annotation: ReplayAnnotation?
    public private(set) var pending: ReplayRequest?
    public private(set) var track: ReplayTrack?
    public fileprivate(set) var selection: SourceInterval?
    public fileprivate(set) var summary: ReplaySelectionSummary?
    public var clip: ReplayClip { overview.recording.clip }

    fileprivate init(_ overview: ReplayOverview) {
        self.overview = overview
    }

    /// Invalidate the old series before launching work, even on same-profile
    /// retries. The host owns the task and its cooperative cancellation signal.
    public func begin(_ recipe: ReplayRecipe) throws -> ReplayRequest {
        let request = try overview.recording.request(recipe)
        track = nil
        summary = nil
        pending = request
        return request
    }

    @discardableResult
    public func publish(_ result: ReplayTrack) throws -> Bool {
        guard pending == result.analysis.request else { return false }
        guard result.limits == overview.limits else {
            throw VisualizationError.invalidConfiguration
        }
        let aggregate = try selection.map { try result.summary(in: $0) }
        track = result
        summary = aggregate
        pending = nil
        return true
    }

    public func cancel(_ request: ReplayRequest) {
        if request == pending { pending = nil }
    }
}

public enum ReplayDifference: String, Sendable, Hashable {
    case profile, metric, segmentation, device, platform, route, room
    case microphoneDistance, gain, recordingSettings, notes, unreportedConditions
    case selectionProjection, incompleteSession, incompleteCoverage, missingEstimates, warnings
}

/// The original side and interval survive repeated alignment changes. Projected
/// intervals never become the input to a second projection.
@MainActor @Observable public final class ReplayWorkspace {
    public let primary: ReplayLane
    public let secondary: ReplayLane?
    public private(set) var link: ReplayLink?
    public private(set) var active: ReplaySide = .primary
    public private(set) var playback: ReplayPlayback
    @ObservationIgnored private var nextRefresh: ContinuousClock.Instant?
    private var selection: (side: ReplaySide, source: SourceInterval)?

    public init(primary: ReplayOverview) {
        self.primary = ReplayLane(primary)
        secondary = nil
        playback = ReplayPlayback(stoppedAtStartOf: primary.recording.clip)
    }

    public init(
        primary: ReplayOverview, secondary: ReplayOverview, alignment: ReplayAlignment
    ) throws {
        let a = primary.recording.clip
        let b = secondary.recording.clip
        link = try ReplayLink(primary: a, secondary: b, alignment: alignment)
        self.primary = ReplayLane(primary)
        self.secondary = ReplayLane(secondary)
        playback = ReplayPlayback(stoppedAtStartOf: a)
    }

    /// Common symmetric full-scale amplitude domain. Preserve over-range
    /// input by expanding both lanes together when either peak exceeds one.
    public var waveformScale: Double {
        let a = primary.overview.waveform.range
        let b = secondary?.overview.waveform.range
        return max(
            1, abs(a?.lowerBound ?? 0), abs(a?.upperBound ?? 0),
            abs(b?.lowerBound ?? 0), abs(b?.upperBound ?? 0))
    }

    public func lane(_ side: ReplaySide) -> ReplayLane? {
        side == .primary ? primary : secondary
    }

    public func cursor(on side: ReplaySide) -> SourceInterval? {
        if side == active { return playback.position }
        if side == .primary { return link?.toPrimary(playback.position) }
        return link?.toSecondary(playback.position)
    }

    /// Switch only after pausing the previous output. A host refresh for an
    /// inactive side is ignored by observe(_:on:).
    public func activate(_ side: ReplaySide, playback next: ReplayPlayback) throws {
        guard playback.phase != .playing, lane(side)?.clip == next.clip,
            next.phase != .playing
        else { throw VisualizationError.incompatibleSource }
        active = side
        playback = next
    }

    @discardableResult
    public func observe(_ next: ReplayPlayback, on side: ReplaySide) -> Bool {
        guard side == active, playback.clip == next.clip else { return false }
        playback = next
        return true
    }

    /// Sample the playing take at most 20 times per second while visible.
    /// Supply a synchronous reader of the current player position. Commands
    /// and route changes still use observe(_:on:) for immediate feedback.
    @discardableResult
    public func refreshPlayback(visible: Bool, read: (ReplaySide) -> ReplayPlayback) -> Bool {
        refreshPlayback(visible: visible, at: .now, read: read)
    }

    func refreshPlayback(
        visible: Bool, at now: ContinuousClock.Instant, read: (ReplaySide) -> ReplayPlayback
    ) -> Bool {
        guard visible, playback.phase == .playing, nextRefresh.map({ now >= $0 }) ?? true
        else { return false }
        nextRefresh = now.advanced(by: .milliseconds(50))
        let side = active
        return observe(read(side), on: side)
    }

    public func align(_ alignment: ReplayAlignment) throws {
        guard let secondary else { throw ReplayError.invalidAlignment }
        let next = try ReplayLink(
            primary: primary.clip, secondary: secondary.clip, alignment: alignment)
        try apply(selection, using: next)
        link = next
    }

    public func select(_ source: SourceInterval?, on side: ReplaySide) throws {
        guard let lane = lane(side) else { throw VisualizationError.invalidSelection }
        if let source {
            guard source.sampleCount > 0, lane.clip.contains(source) else {
                throw VisualizationError.invalidSelection
            }
        }
        let next = source.map { (side: side, source: $0) }
        try apply(next, using: link)
        selection = next
    }

    private func apply(
        _ choice: (side: ReplaySide, source: SourceInterval)?, using link: ReplayLink?
    ) throws {
        let a = choice.flatMap { $0.side == .primary ? $0.source : link?.toPrimary($0.source) }
        let b = choice.flatMap { $0.side == .secondary ? $0.source : link?.toSecondary($0.source) }
        let left = try a.flatMap { try primary.track?.summary(in: $0) }
        let right = try b.flatMap { try secondary?.track?.summary(in: $0) }
        primary.selection = a
        primary.summary = left
        secondary?.selection = b
        secondary?.summary = right
    }

    /// Capture metadata is host-reported. Unreported conditions on different
    /// takes do not establish compatibility. Compare actual settings as well
    /// as the measurement descriptor and applied mask.
    public var differences: [ReplayDifference] {
        guard let secondary, let link else { return [] }
        var result: [ReplayDifference] = []
        if (primary.selection == nil) != (secondary.selection == nil) {
            result.append(.selectionProjection)
        }
        let a = primary.clip.recording.acquisition
        let b = secondary.clip.recording.acquisition
        let left = a.conditions
        let right = b.conditions
        if a.deviceIdentifier != b.deviceIdentifier { result.append(.device) }
        if a.platformDescription != b.platformDescription { result.append(.platform) }
        if left.routeIdentifier != right.routeIdentifier { result.append(.route) }
        if left.roomIdentifier != right.roomIdentifier { result.append(.room) }
        if left.microphoneDistanceMeters != right.microphoneDistanceMeters {
            result.append(.microphoneDistance)
        }
        if left.inputGainDB != right.inputGainDB { result.append(.gain) }
        if left.recordingSettings != right.recordingSettings { result.append(.recordingSettings) }
        if left.notes != right.notes { result.append(.notes) }
        if link.alignment != .sharedSource,
            [a, b].contains(where: { value in
                let conditions = value.conditions
                return value.deviceIdentifier == nil || value.platformDescription == nil
                    || conditions.routeIdentifier == nil || conditions.roomIdentifier == nil
                    || conditions.microphoneDistanceMeters == nil || conditions.inputGainDB == nil
                    || conditions.recordingSettings == nil
            })
        {
            result.append(.unreportedConditions)
        }
        if primary.overview.recording.mask?.provenance
            != secondary.overview.recording.mask?.provenance
        {
            result.append(.segmentation)
        }
        if [primary, secondary].contains(where: {
            if let archive = $0.overview.recording.archive {
                return archive.completion != .completed
            }
            return false
        }) {
            result.append(.incompleteSession)
        }
        if let x = primary.track?.analysis, let y = secondary.track?.analysis {
            if x.request.recipe.identity != y.request.recipe.identity { result.append(.profile) }
            if x.request.recipe.metric != y.request.recipe.metric
                || x.request.recipe.algorithm != y.request.recipe.algorithm
                || x.frames.first?.result.measurement != y.frames.first?.result.measurement
            {
                result.append(.metric)
            }
        }
        if let x = primary.summary, let y = secondary.summary {
            if [x, y].contains(where: { $0.coverage.selected != $0.coverage.source }) {
                result.append(.incompleteCoverage)
            }
            if [x, y].contains(where: { $0.availableCount == 0 || !$0.unavailable.isEmpty }) {
                result.append(.missingEstimates)
            }
            if !x.warnings.isEmpty || !y.warnings.isEmpty { result.append(.warnings) }
        }
        return result
    }

    /// Descriptive secondary minus primary frame mean in the shared metric unit.
    public var meanDifference: Double? {
        guard let x = primary.summary?.mean, let y = secondary?.summary?.mean, differences.isEmpty,
            (y - x).isFinite
        else { return nil }
        return y - x
    }
}
