import Foundation

public enum ReplayError: Error, Sendable, Equatable {
    case invalidClip, invalidAlignment, invalidPosition, incompatibleProfile
    case cancelled, capacityExceeded, unavailableMedia, outputUnavailable, analysisFailure
}

/// One continuous section of a file. Reopen another mapping explicitly at a gap.
/// Acquisition clocks are retained for chronology and never used as playback clocks.
public struct ReplayClip: Sendable, Hashable {
    public let media: CalibrationMediaReference
    public let recording: SessionArchiveSource
    public let mapping: SessionArchiveMediaMapping

    public var source: SourceInterval { mapping.source }
    public var start: SourceInterval { recording.origin.source }
    public let end: SourceInterval

    public init(
        media: CalibrationMediaReference, recording: SessionArchiveSource,
        mapping: SessionArchiveMediaMapping
    ) throws {
        let origin = recording.origin.source
        let range = mapping.source
        guard media.byteCount > 0,
            origin.epoch == range.epoch, origin.startSample == range.startSample,
            origin.sampleRate == range.sampleRate, (1...1_000_000).contains(range.sampleRate),
            range.sampleCount <= 1_000_000_000
        else { throw ReplayError.invalidClip }
        end = try SourceInterval(
            epoch: range.epoch, startSample: range.endSample, sampleCount: 0,
            sampleRate: range.sampleRate)
        self.media = media
        self.recording = recording
        self.mapping = mapping
    }

    public func contains(_ range: SourceInterval) -> Bool {
        range.epoch == source.epoch && range.sampleRate == source.sampleRate
            && range.startSample >= source.startSample && range.endSample <= source.endSample
    }

    /// Offsets and elapsed seconds are relative to the first presented, trimmed sample.
    /// The terminal cursor may close a selection, but has no audio sample.
    public func cursor(atOffset offset: Int64) throws -> SourceInterval {
        try interval(offset: offset, count: 0)
    }

    public func interval(offset: Int64, count: Int64) throws -> SourceInterval {
        guard (0...source.sampleCount).contains(offset),
            (0...(source.sampleCount - offset)).contains(count)
        else { throw ReplayError.invalidPosition }
        return try SourceInterval(
            epoch: source.epoch, startSample: source.startSample + offset,
            sampleCount: count, sampleRate: source.sampleRate)
    }

    public func cursor(atFileSample sample: Int64) throws -> SourceInterval {
        guard sample >= mapping.fileStartSample else { throw ReplayError.invalidPosition }
        return try cursor(atOffset: sample - mapping.fileStartSample)
    }

    public func cursor(atSeconds seconds: Double) throws -> SourceInterval {
        guard (0...source.durationSeconds).contains(seconds) else {
            throw ReplayError.invalidPosition
        }
        return try cursor(atOffset: Int64((seconds * source.sampleRate).rounded()))
    }

    public func offset(of cursor: SourceInterval) throws -> Int64 {
        guard contains(cursor), cursor.sampleCount == 0 else { throw ReplayError.invalidPosition }
        return cursor.startSample - source.startSample
    }

    public func fileSample(of cursor: SourceInterval) throws -> Int64 {
        try mapping.fileStartSample + offset(of: cursor)
    }
}

public enum ReplayAlignment: Sendable, Hashable {
    /// Exact acquisition coordinates. Only valid for the same original recording.
    case sharedSource
    /// Zero means the first presented sample on each take.
    case elapsed
    /// Two host/user selected cursors coincide. No inference about the content.
    case anchors(primary: SourceInterval, secondary: SourceInterval)
}

/// A reversible choice of alignment. Discrete projections round each boundary to
/// the nearest sample. Keep the original interval when changing alignment or rate.
public struct ReplayLink: Sendable, Hashable {
    public let primary: ReplayClip
    public let secondary: ReplayClip
    public let alignment: ReplayAlignment
    private let first: Int64
    private let second: Int64

    public init(primary: ReplayClip, secondary: ReplayClip, alignment: ReplayAlignment) throws {
        let same = primary.media.originalRecordingID == secondary.media.originalRecordingID
        switch alignment {
        case .sharedSource:
            guard same, primary.media.content == secondary.media.content,
                primary.media.byteCount == secondary.media.byteCount,
                primary.source.epoch == secondary.source.epoch,
                primary.source.sampleRate == secondary.source.sampleRate,
                primary.source.startSample - secondary.source.startSample
                    == primary.mapping.fileStartSample - secondary.mapping.fileStartSample,
                max(primary.source.startSample, secondary.source.startSample)
                    < min(primary.source.endSample, secondary.source.endSample)
            else { throw ReplayError.invalidAlignment }
            first = max(primary.source.startSample, secondary.source.startSample)
            second = first
        case .elapsed:
            guard !same else { throw ReplayError.invalidAlignment }
            first = primary.source.startSample
            second = secondary.source.startSample
        case .anchors(let a, let b):
            guard !same, primary.contains(a), secondary.contains(b),
                a.sampleCount == 0, b.sampleCount == 0
            else { throw ReplayError.invalidAlignment }
            first = a.startSample
            second = b.startSample
        }
        self.primary = primary
        self.secondary = secondary
        self.alignment = alignment
    }

    /// For plotting only. Subtract absolute sample positions before conversion.
    public var secondaryStartSecondsFromPrimary: Double {
        Double(first - primary.source.startSample) / primary.source.sampleRate
            - Double(second - secondary.source.startSample) / secondary.source.sampleRate
    }

    /// Nil means outside shared support or too narrow to represent. Never clip a
    /// comparison to a different population unbeknownst to the caller.
    public func toSecondary(_ range: SourceInterval) -> SourceInterval? {
        project(range, from: primary, anchor: first, to: secondary, target: second)
    }

    public func toPrimary(_ range: SourceInterval) -> SourceInterval? {
        project(range, from: secondary, anchor: second, to: primary, target: first)
    }

    private func project(
        _ range: SourceInterval, from: ReplayClip, anchor: Int64,
        to: ReplayClip, target: Int64
    ) -> SourceInterval? {
        guard from.contains(range) else { return nil }
        func offset(_ sample: Int64) -> Int64? {
            if from.source.sampleRate == to.source.sampleRate {
                let offset = (target - to.source.startSample) + (sample - anchor)
                return (0...to.source.sampleCount).contains(offset) ? offset : nil
            }
            // Only the displacement changes timebase. Compare products before
            // division so rounding a quotient cannot exclude a shared endpoint.
            let base = target - to.source.startSample
            let delta = sample - anchor
            let distance = Double(abs(delta))
            let available = Double(delta < 0 ? base : to.source.sampleCount - base)
            let scaled = distance * to.source.sampleRate
            let bound = available * from.source.sampleRate
            guard scaled <= bound else { return nil }
            if scaled == bound {
                // Distinct products can round to the same Double. A fused
                // multiply-add recovers each residual for an exact tie-break.
                guard
                    (-scaled).addingProduct(distance, to.source.sampleRate)
                        <= (-bound).addingProduct(available, from.source.sampleRate)
                else { return nil }
            }
            let displacement = scaled / from.source.sampleRate
            return Int64((Double(base) + (delta < 0 ? -displacement : displacement)).rounded())
        }
        guard let start = offset(range.startSample), let end = offset(range.endSample),
            end > start || range.sampleCount == 0
        else { return nil }
        return try? to.interval(offset: start, count: end - start)
    }
}
