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
    let placement: ReplayPlotPlacement
    let plot: ReplayPlot
    let clip: ReplayClip
    let cursor: SourceInterval?
    let selection: SourceInterval?
    let waveform: Bool
    let waveformScale: Double

    var body: some View {
        Canvas { context, size in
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
            var selected = Path()
            var excluded = Path()
            for column in columns {
                let left = start + width * column.start
                let right = start + width * column.end
                let x = start + width * column.middle
                if let span = column.values {
                    let top = y(span.upperBound)
                    let bottom = y(span.lowerBound)
                    values.move(to: CGPoint(x: x, y: top - 0.75))
                    values.addLine(to: CGPoint(x: x, y: bottom + 0.75))
                }
                if column.hasUnavailable {
                    missing.move(to: CGPoint(x: x - 1, y: size.height - 4))
                    missing.addLine(to: CGPoint(x: x + 1, y: size.height - 1))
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
                values, with: .color(waveform ? .primary : .accentColor),
                lineWidth: waveform ? 1.5 : 2.5)
            context.stroke(missing, with: .color(.secondary), lineWidth: waveform ? 1.5 : 2.5)
            context.fill(selected, with: .color(.accentColor))
            context.fill(excluded, with: .color(.secondary))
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
        .accessibilityHidden(true)
    }
}
