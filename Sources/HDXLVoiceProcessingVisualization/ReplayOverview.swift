import Foundation
import HDXLVoiceProcessing

/// One min/max bin. Empty and unavailable are distinct from a genuine zero.
/// Fractions are local to the clip, not the full file or a display clock.
struct ReplayBin: Sendable {
    let start: Double
    var end: Double
    var values: ClosedRange<Double>?
    /// Keep isolated observations at their true (possibly fractional) center.
    var centers: ClosedRange<Double>?
    var minimumPosition: Double?
    var maximumPosition: Double?
    var unavailablePosition: Double?
    var warningPosition: Double?
    var hasUnavailable: Bool { unavailablePosition != nil }
    var hasSelected = false
    var hasExcluded = false

    var middle: Double {
        if let centers { return (centers.lowerBound + centers.upperBound) / 2 }
        return (start + end) / 2
    }

    mutating func place(_ range: ClosedRange<Double>) {
        if let old = centers {
            centers = min(old.lowerBound, range.lowerBound)...max(old.upperBound, range.upperBound)
        } else {
            centers = range
        }
    }

    /// A metric may vary on either side of an empty or unavailable interval.
    /// Keep the original time of each extreme to draw disconnected points.
    mutating func include(_ range: ClosedRange<Double>, minimum: Double?, maximum: Double?) {
        if let old = values {
            if range.lowerBound < old.lowerBound { minimumPosition = minimum }
            if range.upperBound > old.upperBound { maximumPosition = maximum }
            values = min(old.lowerBound, range.lowerBound)...max(old.upperBound, range.upperBound)
        } else {
            minimumPosition = minimum
            maximumPosition = maximum
            values = range
        }
    }
}

/// Successively coarser summaries. Rendering picks a level with no more
/// columns than display points. It never scans the frames or raw audio.
struct ReplayPlot: Sendable {
    let levels: [[ReplayBin]]
    let range: ClosedRange<Double>?

    init(_ bins: [ReplayBin]) {
        var rows = [bins]
        var row = bins
        while row.count > 1 {
            var smaller: [ReplayBin] = []
            smaller.reserveCapacity((row.count + 1) / 2)
            for index in stride(from: 0, to: row.count, by: 2) {
                var merged = row[index]
                if index + 1 < row.count {
                    let next = row[index + 1]
                    merged.end = next.end
                    if let centers = next.centers { merged.place(centers) }
                    if let values = next.values {
                        merged.include(
                            values, minimum: next.minimumPosition, maximum: next.maximumPosition)
                    }
                    merged.unavailablePosition =
                        merged.unavailablePosition ?? next.unavailablePosition
                    merged.warningPosition = merged.warningPosition ?? next.warningPosition
                    merged.hasSelected = merged.hasSelected || next.hasSelected
                    merged.hasExcluded = merged.hasExcluded || next.hasExcluded
                }
                smaller.append(merged)
            }
            rows.append(smaller)
            row = smaller
        }
        levels = rows
        range = row.first?.values
    }

    func columns(width: Double) -> [ReplayBin] {
        guard width.isFinite, width >= 1 else { return [] }
        return levels.first { Double($0.count) <= width } ?? []
    }
}

/// Prepared on a worker even when no metric has been requested. Mask evidence
/// remains inspectable while an analysis is pending or cancelled.
public struct ReplayOverview: Sendable {
    public let recording: ReplayRecording
    public let limits: VisualizationLimits
    let waveform: ReplayPlot
    let budget: VisualizationMetadataBudget

    public init(_ recording: ReplayRecording, limits: VisualizationLimits = .standard) throws {
        guard !recording.waveform.isEmpty,
            recording.waveform.count <= min(4096, limits.maximumFrameScalars / 2)
        else { throw VisualizationError.capacityExceeded }
        let clip = recording.clip
        var metadata = VisualizationMetadataBudget(limits)
        let encoder = JSONEncoder()
        // These inputs have bounded portable encodings. Charge their complete
        // representations, including user annotations and decoder settings.
        func charge(_ value: some Encodable) throws {
            try metadata.charge(String(decoding: encoder.encode(value), as: UTF8.self))
        }
        try charge(clip.media)
        try charge(clip.recording)
        try charge(recording.decoder)
        if let archive = recording.archive {
            try charge(archive.originalDecoder)
            try charge(archive.recipe.profile)
            try metadata.charge(archive.recipe.identity)
            try metadata.charge(archive.measurement.algorithm)
        }
        if let mask = recording.mask {
            guard mask.timeline.segments.count <= limits.maximumSegments,
                mask.timeline.plan.observations.count <= limits.maximumSegments
            else { throw VisualizationError.capacityExceeded }
            try metadata.charge(mask.provenance)
        }
        let total = Double(clip.source.sampleCount)
        let bins = try recording.waveform.map { envelope in
            let source = envelope.source
            let coverage = try recording.mask?.coverage(of: source)
            return ReplayBin(
                start: Double(source.startSample - clip.source.startSample) / total,
                end: Double(source.endSample - clip.source.startSample) / total,
                values: Double(envelope.minimum)...Double(envelope.maximum),
                hasSelected: (coverage?.selected ?? 0) > 0,
                hasExcluded: (coverage?.excludedEligible ?? 0) > 0)
        }
        waveform = ReplayPlot(bins)
        self.recording = recording
        self.limits = limits
        budget = metadata
    }

    /// The original, unclipped mask segment at a cursor. The terminal boundary
    /// is not an acquired sample, even if the mask extends past this clip.
    public func segment(at cursor: SourceInterval) -> MaskSegment? {
        let clip = recording.clip
        guard clip.contains(cursor), cursor.sampleCount == 0, cursor != clip.end,
            let segments = recording.mask?.timeline.segments
        else { return nil }
        var low = 0
        var high = segments.count
        while low < high {
            let mid = (low + high) / 2
            if segments[mid].source.endSample <= cursor.startSample {
                low = mid + 1
            } else {
                high = mid
            }
        }
        guard low < segments.count, segments[low].source.startSample <= cursor.startSample else {
            return nil
        }
        return segments[low]
    }
}
