import HDXLVoiceProcessing
import SwiftUI

/// The same view renders raw production curves and custom stages on either platform.
/// The host owns source selection. Inspecting a bin never reconfigures audio.
public struct AlgorithmInspectorView: View {
    @Environment(\.openURL) private var openURL
    public let inspection: AlgorithmInspection

    public init(_ inspection: AlgorithmInspection) { self.inspection = inspection }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(inspection.title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Text(
                inspection.context.origin == .recording
                    ? "Recorded samples" : "Synthesized demonstration"
            )
            .font(.subheadline.weight(.medium))
            Text(inspection.explanation)
            Text(inspection.status).font(.headline)
            InspectionMeasurements(inspection: inspection)
            PlotSampleRange(label: "Window · samples", source: inspection.window)
            if let query = inspection.querySeconds {
                InspectorReadout(
                    "Query from dependency start", query.lowerBound, query.upperBound, unit: "s")
            }
            if inspection.window != inspection.dependency {
                PlotSampleRange(label: "Dependency · samples", source: inspection.dependency)
            }
            Text(
                "\(String(inspection.window.sampleRate)) Hz · source epoch \(String(inspection.window.epoch.sequence)) · configuration epoch \(String(inspection.context.configurationEpoch))"
            )
            .font(.caption)
            if !inspection.curves.isEmpty { InspectionCurveView(curves: inspection.curves) }
            if !inspection.fields.isEmpty { InspectionFieldsView(fields: inspection.fields) }
            DisclosureGroup("Analysis profile and parameters") {
                VStack(alignment: .leading, spacing: 6) {
                    Text(
                        "\(inspection.profile.identifier.name) v\(inspection.profile.identifier.version)"
                    )
                    Text(inspection.profile.sha256)
                    Text("Source stream \(inspection.window.epoch.streamID.uuidString)")
                    Text(inspection.parameters)
                }.font(.caption.monospaced()).textSelection(.enabled)
            }
            Button {
                openURL(inspection.reference)
            } label: {
                Label("Read the method reference", systemImage: "arrow.up.right.square")
                    .foregroundStyle(.tint)
                    .frame(minHeight: 44)
            }.buttonStyle(.plain).accessibilityAddTraits(.isLink)
        }.frame(maxWidth: .infinity, alignment: .leading)
            .modifier(PlotMotion())
    }
}

private struct InspectionMeasurements: View {
    let inspection: AlgorithmInspection

    var body: some View {
        ForEach(inspection.measurements.indices, id: \.self) { i in
            let result = inspection.measurements[i]
            let name =
                inspection.measurementLabels?[i]
                ?? VisualizationText.measurement(result.measurement.kind)
            VStack(alignment: .leading) {
                Text(name).font(.subheadline.bold())
                switch result.outcome {
                case .available(let estimate):
                    PlotNumber(
                        value: estimate.value,
                        unit: VisualizationUnitLabel.native(result.measurement.unit).symbol,
                        label: name)
                    if !estimate.warnings.isEmpty {
                        Text(estimate.warnings.map(\.rawValue).joined(separator: ", ")).font(
                            .caption)
                    }
                case .unavailable(let reason): Text(VisualizationText.unavailability(reason))
                }
            }
        }
    }
}

private struct InspectorReadout: View {
    let label: String
    let first: Double
    let second: Double
    let unit: String
    let secondUnit: String?

    init(
        _ label: String, _ first: Double, _ second: Double, unit: String, secondUnit: String? = nil
    ) {
        self.label = label
        self.first = first
        self.second = second
        self.unit = unit
        self.secondUnit = secondUnit
    }

    var body: some View {
        let prefix = secondUnit == nil ? "to " : ""
        let endUnit = secondUnit ?? unit
        let shortFirst = compactPlotNumber(first)
        let shortSecond = compactPlotNumber(second)
        let a = "\(first) \(unit)"
        let b = "\(prefix)\(second) \(endUnit)"
        ViewThatFits(in: .horizontal) {
            Text("\(label) · \(a) · \(b)").fixedSize().textSelection(.enabled)
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.caption.weight(.semibold))
                Text("\(shortFirst) \(unit)").accessibilityLabel(Text(a))
                Text("\(prefix)\(shortSecond) \(endUnit)").accessibilityLabel(Text(b))
                if shortFirst.hasPrefix("≈") || shortSecond.hasPrefix("≈") {
                    DisclosureGroup("Exact values") {
                        PlotExactText(text: a)
                        PlotExactText(text: b)
                    }.font(.caption)
                }
            }
        }
        .monospacedDigit()
        .accessibilityElement(children: .contain)
    }
}

private struct InspectionFieldsView: View {
    let fields: [InspectionField]
    @State private var page = 0
    private let pageSize = 10

    var body: some View {
        let lastPage = (fields.count - 1) / pageSize
        let first = min(page, lastPage) * pageSize
        VStack(alignment: .leading, spacing: 6) {
            ForEach(first..<min(fields.count, first + pageSize), id: \.self) { i in
                VStack(alignment: .leading) {
                    Text(fields[i].name).font(.caption.weight(.semibold))
                    if let compact = fields[i].compact {
                        let field = fields[i]
                        ViewThatFits(in: .horizontal) {
                            Text(field.value).monospacedDigit().fixedSize().textSelection(.enabled)
                            VStack(alignment: .leading) {
                                Text(compact).monospacedDigit().accessibilityLabel(
                                    Text(field.value))
                                DisclosureGroup("Exact values") {
                                    if field.exactLines.isEmpty {
                                        PlotExactText(text: field.value)
                                    } else {
                                        ForEach(field.exactLines.indices, id: \.self) { index in
                                            PlotExactText(text: field.exactLines[index])
                                        }
                                    }
                                }.font(.caption)
                            }
                        }
                    } else {
                        Text(fields[i].value).monospacedDigit()
                    }
                }.accessibilityElement(children: .contain)
            }
            if lastPage > 0 {
                InspectionNavigation(
                    label: "Details page", position: min(page, lastPage), count: lastPage + 1
                ) {
                    page = $0
                }
            }
        }
    }
}

extension InspectionCurve {
    fileprivate var displayTitle: String {
        switch samples.stage.name {
        case "yin-scaledSquaredDifference": "Squared difference"
        case "yin-cumulativeMeanNormalizedDifference": "Normalized pitch difference"
        case "cepstrum-windowed": "Windowed samples"
        case "cepstrum-powerSpectrum": "Power spectrum"
        case "cepstrum-logPowerSpectrum": "Log power spectrum"
        case "cepstrum-powerCepstrum", "cpps-rawPower": "Raw power cepstrum"
        case "cpp-cepstralDB": "Cepstrum in decibels"
        case "cpp-backgroundDB", "cpps-backgroundDB": "Fitted background"
        case "cpp-residualDB", "cpps-residualDB": "Fit residuals"
        case "cpps-preparedPower": "Input to smoothing"
        case "cpps-timeSmoothedPower": "Time-smoothed power"
        case "cpps-smoothedPower": "Smoothed power"
        case "cpps-smoothedDB": "Smoothed cepstrum in decibels"
        case "hnr-interpolation-padding": "Interpolation padding"
        case "hnr-valid-correlation": "Correlation from lag \(String(samples.xOrigin))"
        case "burg-lpc-coefficients": "Prediction coefficients"
        case "spectrum-bin-power": "Power per frequency bin"
        default: samples.stage.name
        }
    }
}

private struct InspectionNavigation: View {
    let label: String
    let position: Int
    let count: Int
    let select: (Int) -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button {
                select(position - 1)
            } label: {
                Image(systemName: "chevron.left").frame(minWidth: 44, minHeight: 44).contentShape(
                    Rectangle())
            }.disabled(position == 0).accessibilityLabel(Text("Previous " + label.lowercased()))
            Text("\(label) \(position + 1) of \(count)").monospacedDigit()
            Button {
                select(position + 1)
            } label: {
                Image(systemName: "chevron.right").frame(minWidth: 44, minHeight: 44).contentShape(
                    Rectangle())
            }.disabled(position + 1 >= count).accessibilityLabel(Text("Next " + label.lowercased()))
        }.buttonStyle(.plain)
    }
}

extension InspectionCurve {
    func path(in size: CGSize) -> Path {
        let count = samples.values.count
        let scale = AcousticPlotScale(bounds: extent)
        let partition = PlotPartition(0..<count, limit: PlotPartition.density(size.width))
        var path = Path()
        partition.blocks { bins in
            let span = trace.summary(bins) { TraceSample(value: samples.values[$0]) }
            let x =
                (CGFloat(bins.lowerBound) + CGFloat(bins.count) / 2) * size.width / CGFloat(count)
            let top = (1 - scale.fraction(samples.values[span.high])) * size.height
            let point = CGPoint(x: x, y: top)
            if count == 1 {
                path.addEllipse(in: CGRect(x: x - 1, y: top - 1, width: 2, height: 2))
            } else if partition.shift > 0 {
                let bottom = (1 - scale.fraction(samples.values[span.low])) * size.height
                path.move(to: point)
                path.addLine(to: CGPoint(x: x, y: max(top + 1, bottom)))
            } else if bins.lowerBound == 0 {
                path.move(to: point)
            } else {
                path.addLine(to: point)
            }
        }
        return path
    }
}

private struct InspectionCurveView: View {
    @Environment(\.acousticPlotDiagnostics) private var diagnostics
    @Environment(\.colorSchemeContrast) private var contrast
    let curves: [InspectionCurve]
    @State private var curve = 0
    @State private var bin = 0

    var body: some View {
        let selected = min(curve, curves.count - 1)
        let item = curves[selected]
        let data = item.samples
        let i = min(bin, data.values.count - 1)
        let x = VisualizationUnitLabel.native(data.xUnit).symbol
        let y = VisualizationUnitLabel.native(data.yUnit).symbol
        VStack(alignment: .leading, spacing: 8) {
            Text(item.displayTitle).font(.headline)
            if curves.count > 1 {
                InspectionNavigation(label: "Stage", position: selected, count: curves.count) {
                    curve = $0
                }
            }
            Text(item.explanation)
            let scale = AcousticPlotScale(bounds: item.extent)
            Canvas { context, size in
                measurePlot(diagnostics, .rendering) {
                    let count = data.values.count
                    let path = item.path(in: size)
                    context.stroke(
                        path, with: .color(contrast == .increased ? .primary : .accentColor),
                        lineWidth: 1.5)
                    let cursor = (CGFloat(i) + 0.5) / CGFloat(count) * size.width
                    var marker = Path()
                    marker.move(to: .init(x: cursor, y: 0))
                    marker.addLine(to: .init(x: cursor, y: size.height))
                    context.stroke(
                        marker, with: .color(.primary), style: .init(lineWidth: 1, dash: [3, 3]))
                }
            }.frame(height: 100)
                .overlay {
                    GeometryReader { geometry in
                        Color.clear.contentShape(Rectangle())
                            .onTapGesture(coordinateSpace: .local) { point in
                                let fraction = min(1, max(0, point.x / max(1, geometry.size.width)))
                                move(
                                    min(
                                        data.values.count - 1,
                                        Int(fraction * Double(data.values.count))))
                            }
                    }
                }
                .modifier(
                    PlotNavigation(
                        descriptor: item.chart,
                        value:
                            "Bin \(i), \(data.xOrigin + Double(i) * data.xStep) \(x), \(data.values[i]) \(y)",
                        previous: i > 0 ? { move(i - 1) } : nil,
                        next: i + 1 < data.values.count ? { move(i + 1) } : nil))
            PlotSampleRange(label: "Stage support · samples", source: data.source)
            InspectorReadout(
                "Horizontal", data.xOrigin,
                data.xOrigin + Double(data.values.count - 1) * data.xStep, unit: x)
            InspectorReadout("Vertical", scale.bounds.lowerBound, scale.bounds.upperBound, unit: y)
            InspectorReadout(
                "Bin \(i)", data.xOrigin + Double(i) * data.xStep, data.values[i], unit: x,
                secondUnit: y)
            if data.values.count > 1 {
                InspectionNavigation(label: "Value", position: i, count: data.values.count) {
                    move($0)
                }
            }
        }.onChange(of: selected) { bin = 0 }
    }

    private func move(_ index: Int) {
        measurePlot(diagnostics, .inputResponse) { bin = index }
    }
}

extension InspectionCurve {
    var chart: PlotChart {
        let x = VisualizationUnitLabel.native(samples.xUnit).spoken
        let y = VisualizationUnitLabel.native(samples.yUnit).spoken
        let end = samples.xOrigin + Double(samples.values.count - 1) * samples.xStep
        return PlotChart(
            title: displayTitle,
            summary:
                "\(explanation) \(samples.values.count) values. Local extrema in \(x) and \(y).",
            horizontal: x, vertical: y, xRange: samples.xOrigin...end, yRange: extent
        ) {
            var result: [(Double, Double)] = []
            PlotPartition(0..<samples.values.count, limit: 64).blocks { bins in
                let marks = trace.summary(bins) { TraceSample(value: samples.values[$0]) }
                for i in marks.indices {
                    result.append((samples.xOrigin + Double(i) * samples.xStep, samples.values[i]))
                }
            }
            return result
        }
    }
}

/// Inspect the same temporal selection as a waveform, cepstrogram or metric plot.
/// A cursor in a gap explicitly has no matching calculation.
public struct AcousticPlotInspectorView: View {
    public let plot: AcousticPlotData
    public let snapshots: [AlgorithmInspection]
    @Binding private var selection: VisualizationSelection?
    @State private var chosen: UUID?
    @State private var focusedCursor: VisualizationSelection?

    public init(
        plot: AcousticPlotData, snapshots: [AlgorithmInspection],
        selection: Binding<VisualizationSelection?>,
        limits: VisualizationLimits = .standard
    ) throws {
        guard snapshots.count <= limits.maximumMeasurements else {
            throw VisualizationError.capacityExceeded
        }
        guard snapshots.allSatisfy({ plot.timeAxis.source.contains($0.window) }) else {
            throw VisualizationError.incompatibleSource
        }
        var scalars = limits.maximumFrameScalars
        var measurements = limits.maximumMeasurements
        var records = limits.maximumSegments
        var metadata = limits.maximumMetadataBytes
        for snapshot in snapshots {
            guard snapshot.measurements.count <= measurements, snapshot.scalarCount <= scalars,
                snapshot.recordCount <= records,
                snapshot.metadataBytes <= metadata
            else { throw VisualizationError.capacityExceeded }
            measurements -= snapshot.measurements.count
            scalars -= snapshot.scalarCount
            records -= snapshot.recordCount
            metadata -= snapshot.metadataBytes
        }
        self.plot = plot
        self.snapshots = snapshots
        _selection = selection
    }

    func matching(_ selection: VisualizationSelection?) -> [AlgorithmInspection] {
        guard let selection else { return [] }
        let acquired = plot.acquiredPortions(of: selection)
        return snapshots.filter { snapshot in
            let explainsMissing: Bool
            if case .metric(let descriptor) = plot.kind, !snapshot.measurements.isEmpty {
                explainsMissing = snapshot.measurements.contains {
                    $0.measurement == descriptor && $0.profile == plot.profile
                        && $0.outcome.estimate == nil
                }
            } else {
                explainsMissing = snapshot.unavailability != nil
            }
            let portions = explainsMissing ? [selection] : acquired
            return portions.contains(where: snapshot.intersects)
        }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            AcousticPlotView(plot, selection: $selection).reportingCursor { focusedCursor = $0 }
            let visible = matching(selection ?? focusedCursor)
            if let first = visible.first {
                let current = visible.first { $0.id == chosen } ?? first
                if visible.count > 1 {
                    Picker(
                        "Matching calculation",
                        selection: Binding(get: { current.id }, set: { chosen = $0 })
                    ) {
                        ForEach(visible) { snapshot in
                            Text(
                                "\(snapshot.title) · sample \(String(snapshot.window.startSample))"
                            ).tag(snapshot.id)
                        }
                    }
                }
                AlgorithmInspectorView(current).id(current.id)
            } else {
                Text("No captured calculation for this selection.")
            }
        }
    }
}

public struct FrozenInspectionComparisonView: View {
    public let comparison: FrozenInspectionComparison

    public init(_ comparison: FrozenInspectionComparison) { self.comparison = comparison }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Frozen-window comparison").font(.headline)
            Text(
                "Both calculations replay the frozen samples. Preview delivery delays reflect the replay’s input chunks."
            )
            Text(
                comparison.original.context.origin == .recording
                    ? "Recorded samples" : "Synthesized demonstration")
            PlotSampleRange(label: "Samples", source: comparison.original.window)
                .font(.caption)
            if comparison.settings.isEmpty { Text("Identical settings") }
            ForEach(comparison.settings.indices, id: \.self) { i in
                let change = comparison.settings[i]
                Text(
                    "\(change.path) · \(change.original ?? "absent") → \(change.changed ?? "absent")"
                )
            }
            Text("Baseline").font(.headline)
            InspectionMeasurements(inspection: comparison.original)
            DisclosureGroup("Inspect baseline calculation") {
                AlgorithmInspectorView(comparison.original)
            }
            Text("Changed settings").font(.headline)
            InspectionMeasurements(inspection: comparison.changed)
            DisclosureGroup("Inspect changed calculation") {
                AlgorithmInspectorView(comparison.changed)
            }
        }
    }
}
