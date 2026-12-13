import Foundation
import HDXLVoiceProcessing
import SwiftUI

/// The audio graph uses original positions and disconnected points. Missing
/// observations have no numeric substitute. Status is in the summary and readout.
struct PlotChart: AXChartDescriptorRepresentable {
    let title: String
    let summary: String
    let horizontal: String
    let vertical: String
    let xRange: ClosedRange<Double>
    let yRange: ClosedRange<Double>
    let coordinates: () -> [(Double, Double)]

    func makeChartDescriptor() -> AXChartDescriptor {
        func axis(_ name: String, _ extent: ClosedRange<Double>) -> AXNumericDataAxisDescriptor {
            let limits = AcousticPlotScale.displayBounds(for: extent)
            return AXNumericDataAxisDescriptor(title: name, range: limits, gridlinePositions: []) {
                String($0)
            }
        }
        let points = coordinates().map { AXDataPoint(x: $0.0, y: $0.1) }
        let series = AXDataSeriesDescriptor(name: title, isContinuous: false, dataPoints: points)
        return AXChartDescriptor(
            title: title, summary: summary, xAxis: axis(horizontal, xRange),
            yAxis: axis(vertical, yRange), series: points.isEmpty ? [] : [series])
    }

    func updateChartDescriptor(_ descriptor: AXChartDescriptor) {
        let updated = makeChartDescriptor()
        descriptor.title = updated.title
        descriptor.summary = updated.summary
        descriptor.xAxis = updated.xAxis
        descriptor.yAxis = updated.yAxis
        descriptor.series = updated.series
    }
}

extension AcousticPlotData {
    var displayPolicy: String {
        if kind.isImage {
            return
                "Display only · mean linear power across adjacent bins and time cells. Mixed gaps stay blank. Crosses mark missing support. Brightness is clipped to the raw display range."
        }
        if kind == .waveform {
            return "Display only · dense columns retain sample minima and maxima."
        }
        return
            "Display only · dense columns keep extrema. Crosses mark missing values and triangles mark warnings."
    }

    var statusSummary: String {
        let noun: String
        let count: Int
        switch kind {
        case .waveform:
            noun = "samples"
            count = binCount
        case .spectrum:
            noun = "bins"
            count = binCount
        default:
            noun = "observations"
            count = columns.count
        }
        return
            "\(count) \(noun), \(display.unavailable) unavailable, \(display.warnings) with warnings, \(boundaries.count) discontinuities."
    }

    func selectedDescription(_ active: AcousticPlotIndex?) -> String {
        guard let active, columns.indices.contains(active.column),
            (0..<binCount).contains(active.bin)
        else { return "No observation at this selection" }
        let column = columns[active.column]
        let position: String
        switch kind {
        case .waveform: position = "Sample \(column.support.startSample + Int64(active.bin))"
        case .spectrum: position = "\(Double(active.bin) * binStep) Hz"
        case .metric:
            position = "Observation \(active.column + 1), \(centers[active.column]) seconds"
        case .spectrogram, .cepstrogram:
            let ordinate = kind == .spectrogram ? "Hz" : "seconds quefrency"
            position =
                "\(centers[active.column]) seconds, \(Double(active.bin) * binStep) \(ordinate)"
        }
        let label = VisualizationUnitLabel.native(unit).spoken
        guard let value = column.value(at: active.bin) else {
            let reason =
                column.reason(at: active.bin).map(VisualizationText.unavailability) ?? "No data"
            return "\(position), \(label) unavailable, \(reason)"
        }
        var result = "\(position), \(value) \(label)"
        if case .metric(let point) = column,
            let estimate = point.measurement.result.outcome.estimate
        {
            for warning in estimate.warnings {
                result += ", " + visualizationWarningText(warning)
            }
        }
        return result
    }

    func chart(
        xTitle: String, yTitle: String, x: AcousticPlotScale, y: AcousticPlotScale,
        active: AcousticPlotIndex?
    ) -> PlotChart {
        let summary =
            "\(xTitle). \(yTitle). \(statusSummary) \(selectedDescription(active)). \(displayPolicy)"
        if kind.isImage {
            // A 2D heatmap has a third quantity encoded by brightness. Expose a
            // labelled, navigable slice rather than sonifying frequency as power.
            let row = active?.column
            let position = row.map { "at \(centers[$0]) seconds" } ?? "unselected"
            let unit = VisualizationUnitLabel.native(unit).spoken
            // A log of mean power can fall below the smallest finite log
            // bin when a group includes zero power. Bound this slice itself.
            let values = row.map { intensities[$0].slice.compactMap { $0 } } ?? []
            let extent = values.min().flatMap { low in values.max().map { low...$0 } }
            return PlotChart(
                title: "\(kind.title) · \(valueLabel) slice \(position)", summary: summary,
                horizontal: yTitle, vertical: "\(valueLabel), \(unit)",
                xRange: y.bounds, yRange: extent ?? range ?? 0...1
            ) {
                guard let row, intensities.indices.contains(row) else { return [] }
                let slice = intensities[row].slice
                return slice.enumerated().compactMap { i, value in
                    guard let value else { return nil }
                    let fraction = Double(i) / Double(max(1, slice.count - 1))
                    return (y.value(fraction), value)
                }
            }
        }
        return PlotChart(
            title: kind.title, summary: summary, horizontal: xTitle, vertical: yTitle,
            xRange: x.bounds, yRange: y.bounds
        ) {
            guard let trace = display.trace else { return [] }
            var points: [(Double, Double)] = []
            tracePartition(x.bounds, limit: 64).blocks { block in
                for index in trace.summary(block, sample: traceSample).indices {
                    if let x = coordinate(of: traceIndex(index)), let y = traceSample(index).value {
                        points.append((x, y))
                    }
                }
            }
            return points
        }
    }
}

struct PlotMotion: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static func apply(_ reduce: Bool, to transaction: inout Transaction) {
        if reduce {
            transaction.animation = nil
            transaction.disablesAnimations = true
        }
    }

    func body(content: Content) -> some View {
        content.transaction { Self.apply(reduceMotion, to: &$0) }
    }
}

private struct PlotFocusRing: View {
    @Environment(\.isFocused) private var focused

    var body: some View {
        if focused {
            RoundedRectangle(cornerRadius: 4).stroke(Color.primary, lineWidth: 2)
                .allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}

struct PlotNavigation: ViewModifier {
    let descriptor: PlotChart
    let value: String
    let previous: (() -> Void)?
    let next: (() -> Void)?
    var down: (() -> Void)?
    var up: (() -> Void)?

    func body(content: Content) -> some View {
        content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(descriptor.title))
            .accessibilityValue(Text(value))
            .accessibilityHint(
                up == nil && down == nil
                    ? "Adjust or use the left and right arrows to inspect original values."
                    : "Adjust to change time. Use the bin controls or up and down arrows to change the selected bin."
            )
            .accessibilityChartDescriptor(descriptor)
            .accessibilityAdjustableAction { adjust($0) }
            .overlay { PlotFocusRing() }
            .focusable()
            .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
                handle(press.key)
            }
    }

    func adjust(_ adjustment: AccessibilityAdjustmentDirection) {
        switch adjustment {
        case .increment: next?()
        case .decrement: previous?()
        @unknown default: break
        }
    }

    func handle(_ key: KeyEquivalent) -> KeyPress.Result {
        let action: (() -> Void)?
        switch key {
        case .leftArrow: action = previous
        case .rightArrow: action = next
        case .upArrow: action = up
        case .downArrow: action = down
        default: action = nil
        }
        guard let action else { return .ignored }
        action()
        return .handled
    }
}

func compactPlotNumber(_ number: Double) -> String {
    let exact = String(number)
    let short = String(format: "%.7g", locale: Locale(identifier: "en_US_POSIX"), number)
    if exact.count <= short.count { return exact }
    return Double(short) == number ? short : "≈" + short
}

/// The narrow version announces the unrounded measurement and offers selectable
/// exact text. Sample indices and source intervals never use this format.
struct PlotNumber: View {
    let value: Double
    let unit: String
    var label = "Selected value"

    private var exact: String { "\(String(value))\u{a0}\(unit)" }
    var accessibilityText: String { "\(label), \(exact)" }

    var body: some View {
        let spoken = Text(verbatim: accessibilityText)
        ViewThatFits(in: .horizontal) {
            Text(exact).fixedSize(horizontal: true, vertical: true)
                .accessibilityLabel(spoken)
            VStack(alignment: .leading, spacing: 4) {
                Text("\(compactPlotNumber(value))\u{a0}\(unit)")
                    .accessibilityLabel(spoken)
                DisclosureGroup("Exact value") {
                    PlotExactText(text: exact)
                }.font(.caption)
            }
        }
        .monospacedDigit()
    }
}

/// Keep a single exact number intact when the surrounding label wraps.
/// Prefer the chosen type size, then caption size. A very narrow container
/// can pan across the complete selectable string without eliding any digits.
struct PlotExactText: View {
    let text: String
    var body: some View {
        ViewThatFits(in: .horizontal) {
            Text(verbatim: text).fixedSize()
            Text(verbatim: text).font(.caption).fixedSize()
            ScrollView(.horizontal) {
                Text(verbatim: text).fixedSize()
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .monospacedDigit()
        .textSelection(.enabled)
        .accessibilityLabel(Text(verbatim: text))
    }
}

struct PlotSampleRange: View {
    let label: String
    let source: SourceInterval

    var body: some View {
        let start = String(source.startSample)
        let end = String(source.endSample)
        let full = start + "..<" + end
        ViewThatFits(in: .horizontal) {
            Text(verbatim: label + " " + full).fixedSize()
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.caption).foregroundStyle(.secondary)
                ViewThatFits(in: .horizontal) {
                    Text(verbatim: full).fixedSize()
                    VStack(alignment: .leading, spacing: 2) {
                        Text("From").font(.caption)
                        PlotExactText(text: start)
                        Text("Up to, excluding").font(.caption)
                        PlotExactText(text: end)
                    }
                }
            }
        }
        .monospacedDigit()
        .textSelection(.enabled)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(label))
        .accessibilityValue(Text("From \(start) up to, excluding \(end)"))
    }
}
