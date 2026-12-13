import Foundation
import HDXLVoiceProcessing

/// Frame means use the original metric and unit. A warning remains countable,
/// an unavailable frame contributes no number, and a valid zero contributes one.
/// Source coverage counts each selected sample once, even for overlapping frames.
public struct ReplaySelectionSummary: Sendable {
    public let source: SourceInterval
    public let coverage: AnalysisCoverageCounts
    public let recipe: ReplayRecipe
    public let measurement: MeasurementDescriptor?
    public let mask: AnalysisMaskProvenance?
    public let frameCount: Int
    public let availableCount: Int
    public let unavailable: [UnavailabilityReason: Int]
    public let warnings: [MeasurementWarning: Int]
    public let mean: Double?
}

/// One completed analysis, prepared off the UI path. Lookup is logarithmic.
/// A selection aggregate is computed only when the selection or series changes.
public struct ReplayTrack: Sendable {
    public let analysis: ReplayAnalysis
    public let profile: VisualizationProfileSnapshot
    public let limits: VisualizationLimits
    private let centers: [Double]
    let plot: ReplayPlot

    public init(_ analysis: ReplayAnalysis, overview: ReplayOverview) throws {
        let limits = overview.limits
        let recording = overview.recording
        let clip = recording.clip
        let request = analysis.request
        guard request.recordingID == recording.id, analysis.recording.id == recording.id else {
            throw VisualizationError.incompatibleSource
        }
        guard analysis.frames.count <= limits.maximumMeasurements else {
            throw VisualizationError.capacityExceeded
        }
        let profile = try VisualizationProfileSnapshot(request.recipe.profile, limits: limits)
        var metadata = overview.budget
        try metadata.charge(profile.canonicalRecipe ?? "")
        try metadata.charge(profile.identity)
        try metadata.charge(String(decoding: JSONEncoder().encode(analysis.decoder), as: UTF8.self))
        let count = min(4096, limits.maximumFrameScalars / 2, max(1, analysis.frames.count * 2))
        var bins = (0..<count).map { index in
            ReplayBin(start: Double(index) / Double(count), end: Double(index + 1) / Double(count))
        }
        var centers: [Double] = []
        centers.reserveCapacity(analysis.frames.count)
        let length = clip.source.durationSeconds
        let descriptor = analysis.frames.first?.result.measurement
        for frame in analysis.frames {
            guard frame.origin == clip.recording.origin, frame.result.profile == profile.identity,
                frame.result.measurement == descriptor, clip.contains(frame.observationWindow),
                clip.contains(frame.dependencyTiming.source), frame.result.intermediates.isEmpty
            else { throw VisualizationError.incompatibleSeries }
            try metadata.charge(frame.result)
            if let mask = frame.mask { try metadata.charge(mask) }
            let window = frame.observationWindow
            // Compare in the scheduler's relative seconds. Multiplying a
            // fractional timestamp by the source rate can move a center just
            // below an exact half-open boundary (e.g. 0.145 s at 48 kHz).
            let center =
                frame.centerIsWindowMidpoint
                ? (Double(window.startSample - clip.source.startSample) + Double(window.sampleCount)
                    / 2)
                    / clip.source.sampleRate
                : frame.frameCenterSecondsFromOrigin
            guard center.isFinite, (0...length).contains(center) else {
                throw VisualizationError.incompatibleSource
            }
            if let last = centers.last, center < last {
                throw VisualizationError.unorderedMeasurements
            }
            centers.append(center)
            let index = min(count - 1, Int(center / length * Double(count)))
            let point = center / length
            bins[index].place(point...point)
            switch frame.result.outcome {
            case .available(let value):
                bins[index].include(value.value...value.value, minimum: point, maximum: point)
                if !value.warnings.isEmpty, bins[index].warningPosition == nil {
                    bins[index].warningPosition = point
                }
            case .unavailable:
                if !bins[index].hasUnavailable { bins[index].unavailablePosition = point }
            }
        }
        self.analysis = analysis
        self.profile = profile
        self.limits = limits
        self.centers = centers
        plot = ReplayPlot(bins)
    }

    /// Inspect the nearest frame only within its actual observation window.
    /// Never present the last successful estimate in place of missing output.
    public func frame(at cursor: SourceInterval) -> ScheduledMeasurementExport? {
        let clip = analysis.recording.clip
        guard let offset = try? clip.offset(of: cursor), cursor != clip.end else { return nil }
        let time = Double(offset) / clip.source.sampleRate
        let next = lowerBound(time)
        let candidates = [next - 1, next].filter { index in
            analysis.frames.indices.contains(index)
                && VisualizationSelection(source: cursor).intersects(
                    analysis.frames[index].observationWindow)
        }
        guard
            let index = candidates.min(by: {
                abs(centers[$0] - time) < abs(centers[$1] - time)
            })
        else { return nil }
        return analysis.frames[index]
    }

    /// Frame centers in the half-open range, without clipping the dependency
    /// window or silently re-running an estimator on a shortened input.
    public func summary(in range: SourceInterval) throws -> ReplaySelectionSummary {
        let recording = analysis.recording
        let clip = recording.clip
        guard clip.contains(range), range.sampleCount > 0 else {
            throw VisualizationError.invalidSelection
        }
        let lower = lowerBound(
            Double(range.startSample - clip.source.startSample) / clip.source.sampleRate)
        let upper = lowerBound(
            Double(range.endSample - clip.source.startSample) / clip.source.sampleRate)
        let coverage = try recording.mask?.coverage(of: range) ?? .acquired(range.sampleCount)
        var unavailable: [UnavailabilityReason: Int] = [:]
        var warnings: [MeasurementWarning: Int] = [:]
        var count = 0
        var mean = 0.0
        for frame in analysis.frames[lower..<upper] {
            switch frame.result.outcome {
            case .available(let estimate):
                count += 1
                mean += (estimate.value - mean) / Double(count)
                for warning in estimate.warnings { warnings[warning, default: 0] += 1 }
            case .unavailable(let reason):
                unavailable[reason, default: 0] += 1
            }
        }
        guard mean.isFinite else { throw VisualizationError.nonfiniteDisplayValue }
        return ReplaySelectionSummary(
            source: range, coverage: coverage, recipe: analysis.request.recipe,
            measurement: analysis.frames.first?.result.measurement,
            mask: recording.mask?.provenance,
            frameCount: upper - lower, availableCount: count, unavailable: unavailable,
            warnings: warnings, mean: count == 0 ? nil : mean)
    }

    private func lowerBound(_ value: Double) -> Int {
        var low = 0
        var high = centers.count
        while low < high {
            let mid = (low + high) / 2
            if centers[mid] < value { low = mid + 1 } else { high = mid }
        }
        return low
    }
}
