import Foundation
import HDXLVoiceProcessing

/// Immutable display-only indexes. Built before the snapshot crosses to SwiftUI.
struct AcousticDisplayIndex: Sendable {
    let trace: AcousticTraceIndex?
    let heatmap: AcousticHeatmap?
    let gaps: [ClosedRange<Double>]
    let sampleGaps: [Range<Int64>]
    let windows: PlotObservationWindows?
    let markers: [[AcousticPlotMarker]]
    let unavailable: Int
    let warnings: Int
    let unknownGap: Bool
    let horizontal: ClosedRange<Double>?

    init() {
        trace = nil
        heatmap = nil
        gaps = []
        sampleGaps = []
        windows = nil
        markers = []
        unavailable = 0
        warnings = 0
        unknownGap = false
        horizontal = nil
    }

    init(_ data: AcousticPlotData) {
        horizontal = data.computeHorizontalRange()
        unknownGap = data.boundaries.contains { $0.missingSource == nil }
        var spans: [ClosedRange<Double>] = []
        for boundary in data.boundaries {
            if let missing = boundary.missingSource,
                let span = try? data.timeAxis.placement(of: missing)
            {
                spans.append(span.lowerSeconds...span.upperSeconds)
            }
        }
        var merged: [ClosedRange<Double>] = []
        for span in spans.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            if let last = merged.last, last.upperBound >= span.lowerBound {
                merged[merged.count - 1] = last.lowerBound...max(last.upperBound, span.upperBound)
            } else {
                merged.append(span)
            }
        }
        gaps = merged
        var samples: [Range<Int64>] = []
        let intervals = data.boundaries.compactMap(\.missingSource)
            .filter { data.timeAxis.source.contains($0) && $0.sampleCount > 0 }
            .sorted { $0.startSample < $1.startSample }
        for interval in intervals {
            if let last = samples.last, last.upperBound >= interval.startSample {
                samples[samples.count - 1] =
                    last.lowerBound..<max(last.upperBound, interval.endSample)
            } else {
                samples.append(interval.startSample..<interval.endSample)
            }
        }
        sampleGaps = samples
        if case .metric = data.kind {
            windows = PlotObservationWindows(data)
        } else {
            windows = nil
        }
        markers = [
            AcousticPlotMarker.Kind.eligiblePulse, .rejectedPulse, .harmonic, .formant,
            .spectralMeasure,
        ].compactMap { kind in
            let rows = data.markers.filter { $0.kind == kind }
            return rows.isEmpty ? nil : rows.sorted { $0.coordinate < $1.coordinate }
        }
        if data.kind.isImage {
            trace = nil
            heatmap = AcousticHeatmap(data)
            unavailable = data.columns.count { $0.unavailability != nil }
            warnings = 0
        } else {
            let count: Int
            if case .metric = data.kind {
                count = data.columns.count
            } else {
                count = data.binCount
            }
            trace = AcousticTraceIndex(count: count, sample: data.traceSample)
            heatmap = nil
            if data.kind == .waveform {
                unavailable = 0
                warnings = 0
            } else {
                var missing = 0
                var warned = 0
                for i in 0..<count {
                    let item = data.traceSample(i)
                    if item.value == nil { missing += 1 }
                    if item.warning { warned += 1 }
                }
                unavailable = missing
                warnings = warned
            }
        }
    }

    func visibleGaps(_ axis: AcousticPlotScale, limit: Int, visit: (ClosedRange<Double>) -> Void) {
        var first = gaps.plotLowerBound { $0.upperBound >= axis.bounds.lowerBound }
        let end = gaps.plotLowerBound { $0.lowerBound > axis.bounds.upperBound }
        guard first < end else { return }
        if end - first <= limit {
            for span in gaps[first..<end] { visit(span) }
        } else {
            // A narrow break still leaves a cross. Skip duplicates in the same
            // display column without implying a gap between separate breaks.
            for column in 1...limit {
                let edge = axis.value(Double(column) / Double(limit))
                let next = min(end, gaps.plotLowerBound { $0.lowerBound > edge })
                if first < next {
                    visit(gaps[first])
                    if next > first + 1 { visit(gaps[next - 1]) }
                    first = next
                }
            }
        }
    }

    func visibleMarkers(
        _ bounds: ClosedRange<Double>, limit: Int, visit: (AcousticPlotMarker) -> Void
    ) {
        for group in markers {
            let first = group.plotLowerBound { $0.coordinate >= bounds.lowerBound }
            let end = group.plotLowerBound { $0.coordinate > bounds.upperBound }
            PlotPartition(first..<end, limit: limit).blocks { visit(group[$0.lowerBound]) }
        }
    }
}

/// Conservative integer bounds for the potentially overlapping supports on
/// either side of a cursor. Only exact intersections may become selections.
struct PlotObservationWindows: Sendable {
    let latestEnd: [Int64]
    let earliestStart: [Int64]

    init(_ data: AcousticPlotData) {
        var starts: [Int64] = []
        var ends: [Int64] = []
        for (index, column) in data.columns.enumerated() {
            guard case .metric(let point) = column else { continue }
            let window = point.sampleAlignedQuery ?? point.observationWindow
            var first = window.startSample
            var last = window.endSample
            if point.perturbation != nil && point.sampleAlignedQuery == nil {
                // Closed, fractional offsets can extend outside the dependency.
                first = .min
                last = .max
            } else if column.unavailability != nil,
                let nominal = data.cursor(for: .init(column: index, bin: 0))
            {
                first = min(first, nominal.source.startSample)
                last = max(last, nominal.source.startSample)
            }
            starts.append(first)
            ends.append(max(last, ends.last ?? last))
        }
        for i in starts.indices.reversed().dropFirst() {
            starts[i] = min(starts[i], starts[i + 1])
        }
        latestEnd = ends
        earliestStart = starts
    }

    func candidates(for source: SourceInterval) -> Range<Int> {
        let first = latestEnd.plotLowerBound { $0 >= source.startSample }
        let end = earliestStart.plotLowerBound { $0 > source.endSample }
        return first..<max(first, end)
    }
}
