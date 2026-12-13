import HDXLVoiceProcessing
import SwiftUI

/// Both lanes use the union of their aligned time ranges. Empty leading and
/// trailing space has no audio. The original source domain is never stretched.
struct ReplayPlotPlacement: Sendable {
    let start: Double
    let width: Double

    init(side: ReplaySide, link: ReplayLink?) {
        guard let link else {
            start = 0
            width = 1
            return
        }
        let delta = link.secondaryStartSecondsFromPrimary
        let first = link.primary.source.durationSeconds
        let second = link.secondary.source.durationSeconds
        let lower = min(0, delta)
        let span = max(first, delta + second) - lower
        start = ((side == .primary ? 0 : delta) - lower) / span
        width = (side == .primary ? first : second) / span
    }
}

struct ReplayPlotView: View {
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.acousticPlotDiagnostics) private var diagnostics
    let title: String
    let unit: String
    let selectedValue: String?
    let placement: ReplayPlotPlacement
    let plot: ReplayPlot
    let clip: ReplayClip
    let cursor: SourceInterval?
    let selection: SourceInterval?
    let waveform: Bool
    let waveformScale: Double

    private var readout: String {
        var text = cursor.map { "Source frame \($0.startSample)" } ?? "Cursor outside clip"
        if let selectedValue { text += ", " + selectedValue }
        if let selection {
            text += ". Selection from frame \(selection.startSample) up to \(selection.endSample)"
        }
        return text
    }

    private var chart: PlotChart {
        let total = clip.source.durationSeconds
        var summary =
            waveform
            ? "Sample extrema at time bin midpoints."
            : "Frame extrema at original times."
        if let bin = plot.levels.last?.first {
            if bin.hasUnavailable { summary += " Contains unavailable frames." }
            if bin.warningPosition != nil { summary += " Contains warnings." }
            if bin.hasSelected { summary += " Includes mask-selected samples." }
            if bin.hasExcluded { summary += " Includes excluded samples." }
        }
        return PlotChart(
            title: title, summary: "\(summary) \(readout)",
            horizontal: "Seconds from trim start", vertical: unit, xRange: 0...total,
            yRange: waveform ? -waveformScale...waveformScale : (plot.range ?? 0...1)
        ) {
            var points: [(Double, Double)] = []
            for bin in plot.columns(width: 64) {
                guard let span = bin.values else { continue }
                points.append(((bin.minimumPosition ?? bin.middle) * total, span.lowerBound))
                if span.upperBound > span.lowerBound {
                    points.append(((bin.maximumPosition ?? bin.middle) * total, span.upperBound))
                }
            }
            return points.sorted { $0.0 < $1.0 }
        }
    }

    var body: some View {
        let descriptor = chart
        Canvas { context, size in
            measurePlot(diagnostics, .rendering) {
                let width = size.width * placement.width
                let start = size.width * placement.start
                let bounds = CGRect(x: start, y: 0, width: width, height: size.height)
                context.fill(Path(bounds), with: .color(.secondary.opacity(0.09)))
                let columns = plot.columns(width: width)
                let range = plot.range ?? 0...0
                let scale = max(abs(range.lowerBound), abs(range.upperBound))
                let divisor = waveform ? waveformScale : (scale > 0 ? scale : 1)
                func y(_ value: Double) -> CGFloat {
                    let low = waveform ? -1 : range.lowerBound / divisor
                    let high = waveform ? 1 : range.upperBound / divisor
                    guard low < high else { return size.height / 2 }
                    let fraction = (high - value / divisor) / (high - low)
                    return 5 + fraction * (size.height - 10)
                }
                var values = Path()
                var missing = Path()
                var warning = Path()
                var selected = Path()
                var excluded = Path()
                for column in columns {
                    let left = start + width * column.start
                    let right = start + width * column.end
                    let x = start + width * column.middle
                    if let span = column.values {
                        let top = y(span.upperBound)
                        let bottom = y(span.lowerBound)
                        if let lower = column.minimumPosition, let upper = column.maximumPosition {
                            for (time, value) in [(lower, bottom), (upper, top)] {
                                values.addEllipse(
                                    in: CGRect(
                                        x: start + width * time - 1.5, y: value - 1.5, width: 3,
                                        height: 3))
                            }
                        } else {
                            values.move(to: CGPoint(x: x, y: top - 0.75))
                            values.addLine(to: CGPoint(x: x, y: bottom + 0.75))
                        }
                    }
                    if let position = column.unavailablePosition {
                        let x = start + width * position
                        missing.move(to: CGPoint(x: x - 2, y: size.height - 6))
                        missing.addLine(to: CGPoint(x: x + 2, y: size.height - 2))
                        missing.move(to: CGPoint(x: x + 2, y: size.height - 6))
                        missing.addLine(to: CGPoint(x: x - 2, y: size.height - 2))
                    }
                    if let position = column.warningPosition {
                        let x = start + width * position
                        warning.move(to: CGPoint(x: x, y: 0))
                        warning.addLine(to: CGPoint(x: x + 4, y: 7))
                        warning.addLine(to: CGPoint(x: x - 4, y: 7))
                        warning.closeSubpath()
                    }
                    if column.hasSelected {
                        selected.addRect(CGRect(x: left, y: 0, width: right - left, height: 3))
                    }
                    if column.hasExcluded {
                        excluded.addRect(
                            CGRect(x: left, y: size.height - 3, width: right - left, height: 3))
                    }
                }
                context.stroke(
                    values,
                    with: .color(waveform || contrast == .increased ? .primary : .accentColor),
                    lineWidth: contrast == .increased ? 2.5 : 1.5)
                context.stroke(missing, with: .color(.primary), lineWidth: 2)
                context.fill(warning, with: .color(.primary))
                context.fill(selected, with: .color(.accentColor))
                context.fill(excluded, with: .color(contrast == .increased ? .primary : .secondary))
            }
        }
        .overlay {
            Canvas { context, size in
                func x(_ sample: Int64) -> CGFloat {
                    let fraction =
                        Double(sample - clip.source.startSample) / Double(clip.source.sampleCount)
                    return size.width * (placement.start + placement.width * fraction)
                }
                if let selection {
                    let rect = CGRect(
                        x: x(selection.startSample), y: 0,
                        width: max(1, x(selection.endSample) - x(selection.startSample)),
                        height: size.height)
                    context.fill(Path(rect), with: .color(.accentColor.opacity(0.18)))
                    context.stroke(Path(rect), with: .color(.accentColor), lineWidth: 1)
                }
                if let cursor {
                    let rect = CGRect(
                        x: x(cursor.startSample) - 1, y: 0, width: 2, height: size.height)
                    context.fill(Path(rect), with: .color(.primary))
                }
            }
        }
        .frame(height: waveform ? 56 : 86)
        .modifier(PlotMotion())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(readout))
        .accessibilityChartDescriptor(descriptor)
    }
}
