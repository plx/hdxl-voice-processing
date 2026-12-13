import CoreGraphics
import SwiftUI

struct AcousticPlotDrawing: View {
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiate
    @Environment(\.acousticPlotDiagnostics) private var diagnostics
    let data: AcousticPlotData
    let horizontal: AcousticPlotScale
    let vertical: AcousticPlotScale
    let selection: VisualizationSelection?
    let focused: AcousticPlotIndex?
    let envelope: Bool

    var body: some View {
        Canvas { ctx, size in
            guard size.width > 0 && size.height > 0 else { return }
            measurePlot(diagnostics, .rendering) {
                draw(&ctx, size: size)
            }
        }
    }

    private func draw(_ ctx: inout GraphicsContext, size: CGSize) {
        var paintedData = false
        let geometry = AcousticPlotVerticalGeometry(scale: vertical, viewHeight: size.height)
        let top = geometry.top
        let height = geometry.height
        func x(_ v: Double) -> Double { 4 + horizontal.fraction(v) * max(1, size.width - 8) }
        func y(_ v: Double) -> Double { geometry.y(v) }
        func line(
            _ a: CGPoint, _ b: CGPoint, _ color: Color, _ width: CGFloat = 1,
            dash: [CGFloat] = []
        ) {
            var p = Path()
            p.move(to: a)
            p.addLine(to: b)
            ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: width, dash: dash))
        }
        func region(_ low: Double, _ high: Double, _ color: Color) {
            guard high >= horizontal.bounds.lowerBound, low <= horizontal.bounds.upperBound
            else { return }
            ctx.fill(
                Path(
                    CGRect(x: x(low), y: top, width: max(1, x(high) - x(low)), height: height)),
                with: .color(color))
        }
        func missing(_ at: Double) {
            guard horizontal.bounds.contains(at) else { return }
            let xx = x(at)
            let yy = geometry.missingY
            line(CGPoint(x: xx - 3, y: yy - 3), CGPoint(x: xx + 3, y: yy + 3), .primary, 1.5)
            line(CGPoint(x: xx + 3, y: yy - 3), CGPoint(x: xx - 3, y: yy + 3), .primary, 1.5)
        }

        for tick in [0.0, 0.5, 1.0] {
            let yy = top + tick * height
            line(
                CGPoint(x: x(horizontal.bounds.lowerBound), y: yy),
                CGPoint(x: x(horizontal.bounds.upperBound), y: yy), .secondary.opacity(0.35),
                0.6)
        }
        let limit = PlotPartition.density(size.width - 8)
        if data.kind != .spectrum {
            data.display.visibleGaps(horizontal, limit: limit) { span in
                region(span.lowerBound, span.upperBound, .secondary.opacity(0.16))
                let start = max(span.lowerBound, horizontal.bounds.lowerBound)
                let end = min(span.upperBound, horizontal.bounds.upperBound)
                missing(start / 2 + end / 2)
            }
        }
        let ink: Color = contrast == .increased || differentiate ? .primary : .teal
        if let heat = data.display.heatmap {
            heat.visit(horizontal.bounds, centers: data.centers, limit: limit) { tile in
                guard let span = tile.span, let image = tile.image else {
                    if let center = tile.missing { missing(center) }
                    return
                }
                let left = x(span.lowerBound)
                let right = x(span.upperBound)
                guard right > left else { return }
                let rows = image.height
                let halfBin = rows > 1 ? height / Double(2 * (rows - 1)) : 0
                let cell = CGRect(x: left, y: top, width: right - left, height: height)
                var raster = ctx
                raster.clip(to: Path(cell), style: FillStyle(antialiased: false))
                raster.draw(
                    Image(decorative: image, scale: 1).interpolation(.none),
                    in: cell.insetBy(dx: -1, dy: -halfBin))
                paintedData = true
            }
        } else if let trace = data.display.trace {
            let partition = data.tracePartition(horizontal.bounds, limit: limit)
            let metric: Bool
            if case .metric = data.kind { metric = true } else { metric = false }
            let continuous =
                !metric && partition.shift == 0 && (data.kind == .spectrum || !envelope)
            var path = Path()
            var points = Path()
            var previous = false
            func position(_ i: Int) -> CGPoint? {
                guard let t = data.coordinate(of: data.traceIndex(i)),
                    let value = data.traceSample(i).value
                else { return nil }
                return CGPoint(x: x(t), y: y(value))
            }
            partition.blocks { bins in
                let marks = trace.summary(bins, sample: data.traceSample)
                if marks.missing >= 0,
                    let time = data.coordinate(of: data.traceIndex(marks.missing))
                {
                    missing(time)
                    previous = false
                }
                if marks.warned >= 0, let point = position(marks.warned) {
                    var triangle = Path()
                    triangle.move(to: CGPoint(x: point.x, y: point.y - 5))
                    triangle.addLine(to: CGPoint(x: point.x + 5, y: point.y + 4))
                    triangle.addLine(to: CGPoint(x: point.x - 5, y: point.y + 4))
                    triangle.closeSubpath()
                    ctx.stroke(triangle, with: .color(.primary), lineWidth: 1.5)
                }
                guard marks.low >= 0, let low = position(marks.low) else { return }
                if continuous {
                    if previous {
                        path.addLine(to: low)
                    } else {
                        path.move(to: low)
                        points.addEllipse(
                            in: CGRect(x: low.x - 1, y: low.y - 1, width: 2, height: 2))
                    }
                    previous = true
                } else if envelope && marks.missing < 0 && data.kind == .waveform,
                    let high = position(marks.high)
                {
                    let mid = bins.lowerBound + bins.count / 2
                    if let time = data.coordinate(of: data.traceIndex(mid)) {
                        path.move(to: CGPoint(x: x(time), y: high.y - 0.5))
                        path.addLine(to: CGPoint(x: x(time), y: low.y + 0.5))
                    }
                } else {
                    // Disconnected points keep narrow peaks at their true frequency or time.
                    let r = metric ? 2.8 : 1.25
                    for i in marks.indices {
                        if let p = position(i) {
                            points.addEllipse(
                                in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
                        }
                    }
                }
            }
            paintedData = !points.isEmpty || !path.isEmpty
            ctx.fill(points, with: .color(ink))
            ctx.stroke(path, with: .color(ink), lineWidth: contrast == .increased ? 2 : 1.5)
        }

        if paintedData { diagnostics?.paintedData() }
        data.display.visibleMarkers(horizontal.bounds, limit: limit) { marker in
            let xx = x(marker.coordinate)
            let pulse = marker.kind == .eligiblePulse || marker.kind == .rejectedPulse
            let length = pulse ? height * 0.14 : height * 0.8
            let dash: [CGFloat]
            switch marker.kind {
            case .harmonic, .eligiblePulse: dash = []
            case .formant, .rejectedPulse: dash = [4, 3]
            case .spectralMeasure: dash = [1, 3]
            }
            line(
                CGPoint(x: xx, y: top), CGPoint(x: xx, y: top + length), .indigo, 1.5,
                dash: dash)
        }
        if data.kind != .spectrum, let selection,
            let span = try? data.timeAxis.placement(of: selection.source)
        {
            if selection.source.sampleCount > 0 {
                region(span.lowerSeconds, span.upperSeconds, .indigo.opacity(0.12))
            }
            if horizontal.bounds.contains(span.centerSeconds) {
                let xx = x(span.centerSeconds)
                line(
                    CGPoint(x: xx, y: top), CGPoint(x: xx, y: top + height), .primary, 1,
                    dash: [3, 3])
            }
        }
        if let focused, let t = data.coordinate(of: focused), horizontal.bounds.contains(t) {
            let v =
                data.kind.isImage
                ? Double(focused.bin) * data.binStep
                : data.columns[focused.column].value(at: focused.bin)
            if let v {
                let rect = CGRect(x: x(t) - 4, y: y(v) - 4, width: 8, height: 8)
                ctx.stroke(Path(ellipseIn: rect), with: .color(.primary), lineWidth: 1.5)
            }
        }
    }
}
