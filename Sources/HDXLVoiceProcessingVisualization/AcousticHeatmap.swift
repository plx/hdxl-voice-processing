import CoreGraphics
import Foundation
import HDXLVoiceProcessing

/// The source bins, including valid zero power, are combined *before* converting
/// to RMS, density or dB. A missing time cell interrupts the whole aggregate.
struct HeatPower {
    let span: Range<Double>?
    let missing: Double?
    let mean: [Double]

    static let maximumRows = 128

    init(column: AcousticPlotPayload, bins: Int, span: Range<Double>?, center: Double) {
        self.span = span
        guard column.unavailability == nil, span != nil else {
            missing = center
            mean = []
            return
        }
        let height = min(bins, Self.maximumRows)
        var totals = [Double](repeating: 0, count: height)
        var counts = [Int](repeating: 0, count: height)
        for bin in 0..<bins {
            guard let value = column.rawValue(at: bin) else {
                missing = center
                mean = []
                return
            }
            let row = Self.row(bin: bin, bins: bins)
            counts[row] += 1
            // A sum could overflow even when the finite power mean is representable.
            totals[row] += (value - totals[row]) / Double(counts[row])
        }
        missing = nil
        mean = totals
    }

    static func row(bin: Int, bins: Int) -> Int {
        guard bins > maximumRows else { return bin }
        return (bin * (maximumRows - 1) + (bins - 1) / 2) / (bins - 1)
    }

    /// Only combine equal-length neighbours. The odd tail remains at its finer level.
    init(_ left: Self, _ right: Self) {
        guard let a = left.span, let b = right.span, a.upperBound == b.lowerBound,
            left.missing == nil, right.missing == nil, left.mean.count == right.mean.count
        else {
            span = nil
            missing = left.missing ?? right.missing ?? left.span?.upperBound
            mean = []
            return
        }
        span = a.lowerBound..<b.upperBound
        missing = nil
        mean = zip(left.mean, right.mean).map { a, b in
            let low = min(a, b)
            return low + (max(a, b) - low) / 2
        }
    }

    func values(presentation: SpectrumPresentation?, spacing: Double) -> [Double?] {
        mean.map { power in
            guard let presentation else { return power }
            return presentation.convert(power: power, spacing: spacing).estimate?.value
        }
    }
}

struct AcousticIntensityColumn: Sendable {
    let image: CGImage?
    let span: Range<Double>?
    let missing: Double?
    // Only the finest grid retains unquantized values for accessible slices.
    let slice: [Double?]

    init(
        _ power: HeatPower, range: ClosedRange<Double>?, presentation: SpectrumPresentation?,
        spacing: Double, keepSlice: Bool
    ) {
        span = power.span
        missing = power.missing
        let values = power.values(presentation: presentation, spacing: spacing)
        slice = keepSlice ? values : []
        guard let range, !values.isEmpty else {
            image = nil
            return
        }
        let scale = AcousticPlotScale(bounds: range)
        var bytes = [UInt8](repeating: 0, count: values.count * 4)
        for (i, value) in values.enumerated() {
            guard let value else { continue }
            let f = scale.fraction(value)
            let j = (values.count - 1 - i) * 4
            // Monotonic luminance, from deep blue through teal to pale gold.
            bytes[j] = UInt8(18 + 222 * f * f)
            bytes[j + 1] = UInt8(42 + 188 * f)
            bytes[j + 2] = UInt8(71 + 59 * f)
            bytes[j + 3] = 255
        }
        let provider = CGDataProvider(data: Data(bytes) as CFData)
        image = provider.flatMap {
            CGImage(
                width: 1, height: values.count, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                provider: $0, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        }
    }
}

struct AcousticHeatmap: Sendable {
    static let maximumColumns = 16_384
    let levels: [[AcousticIntensityColumn]]
    private let cells: [(index: Int, span: Range<Double>)]

    func closest(to selection: VisualizationTimeSpan, centers: [Double]) -> Int? {
        let start = cells.plotLowerBound { $0.span.upperBound > selection.lowerSeconds }
        let end = cells.plotLowerBound {
            selection.source.sampleCount == 0
                ? $0.span.lowerBound > selection.upperSeconds
                : $0.span.lowerBound >= selection.upperSeconds
        }
        guard start < end else { return nil }
        let x = selection.centerSeconds
        let upper = min(end - 1, max(start, cells.plotLowerBound { centers[$0.index] >= x }))
        let lower = max(start, upper - 1)
        return abs(centers[cells[lower].index] - x) <= abs(centers[cells[upper].index] - x)
            ? cells[lower].index : cells[upper].index
    }

    init(_ data: AcousticPlotData) {
        guard data.kind.isImage else {
            levels = []
            cells = []
            return
        }
        let presentation: SpectrumPresentation?
        if case .spectral(_, let value) = data.columns.first {
            presentation = value
        } else {
            presentation = nil
        }
        var row = data.columns.indices.map {
            HeatPower(
                column: data.columns[$0], bins: data.binCount, span: data.imageCell(at: $0),
                center: data.centers[$0])
        }
        var result: [[AcousticIntensityColumn]] = []
        while !row.isEmpty {
            let first = result.isEmpty
            result.append(
                row.map {
                    AcousticIntensityColumn(
                        $0, range: data.range, presentation: presentation,
                        spacing: data.binStep, keepSlice: first)
                })
            row = (0..<(row.count / 2)).map { i in HeatPower(row[2 * i], row[2 * i + 1]) }
        }
        levels = result
        cells =
            result.first?.enumerated().compactMap { index, column in
                column.span.map { (index, $0) }
            } ?? []
    }

    // Each of the two partial edge blocks decomposes into at most one
    // full tile per level. No out-of-view column contributes to a mean.
    func visit(
        _ bounds: ClosedRange<Double>, centers: [Double], limit: Int,
        _ body: (AcousticIntensityColumn) -> Void
    ) {
        guard let first = levels.first else { return }
        var low = centers.plotLowerBound { $0 >= bounds.lowerBound }
        var end = centers.plotLowerBound { $0 > bounds.upperBound }
        if low > 0, let span = first[low - 1].span, span.upperBound > bounds.lowerBound { low -= 1 }
        if end < first.count, let span = first[end].span, span.lowerBound < bounds.upperBound {
            end += 1
        }
        PlotPartition(low..<end, limit: limit).blocks { range in
            var start = range.lowerBound
            while start < range.upperBound {
                let remaining = range.upperBound - start
                let shift = min(
                    start.trailingZeroBitCount, Int.bitWidth - remaining.leadingZeroBitCount - 1)
                body(levels[shift][start >> shift])
                start += 1 << shift
            }
        }
    }
}
