import HDXLVoiceProcessing
import HDXLVoiceProcessingVisualization
import SwiftUI

// guide: spectrum
func spectrum(_ input: FrozenInspectionInput) throws -> AlgorithmInspection {
    let window = try WindowSpecification(
        definition: .hannPeriodic, sampleCount: input.samples.count,
        sampleRate: input.source.sampleRate, precision: .float64)
    let layout = try SpectrogramLayout(
        framing: FramingConfiguration(
            window: window, hopLength: input.samples.count, partialWindowPolicy: .emitUnavailable),
        transformLength: 4096, channels: PCMChannelSelection(channelIndex: 0))
    let transform = try PreparedSpectrogram<Double>(
        layout: layout, epoch: input.source.epoch, startSample: input.source.startSample)
    var row: SpectrogramFrame?
    _ = try input.samples.withUnsafeBufferPointer { samples in
        try transform.process(samples, interval: input.source) { row = $0.owned() }
    }
    guard let row else { throw VisualizationError.invalidSelection }
    return try AlgorithmInspection.spectrum(row, context: input.context)
}
// end-guide

func checkInspection(
    pcm: [Double], source: SourceInterval, reference: CPPSProfile, alternative: CPPSProfile
) throws {
    // guide: freeze
    let input = try FrozenInspectionInput(
        samples: pcm, source: source,
        context: InspectionContext(origin: .synthesizedDemonstration, configurationEpoch: 0))
    let bins = try spectrum(input)
    let experiment = try FrozenInspectionExperiment(
        input: input, recipe: .cpps(reference, frame: 20))
    let comparison = try experiment.compare(.cpps(alternative, frame: 20))
    for curve in comparison.original.curves {
        let data = curve.samples
        print(data.stage.name, data.xUnit.rawValue, data.yUnit.rawValue)
    }
    // end-guide
    guard let power = bins.curves.first?.samples, power.xUnit == .hertz,
        power.values.count == 2049, power.xStep == 16_000.0 / 4096,
        comparison.original.curves.map({ $0.samples.stage.name })
            == CPPSIntermediate.allCases.map({ "cpps-" + $0.rawValue }),
        comparison.original.curves.allSatisfy({ $0.samples.xUnit == .seconds }),
        comparison.original.profile != comparison.changed.profile,
        comparison.original.measurements.map(\.measurement.kind) == [.cpp, .cpps],
        let measured = comparison.original.measurements.last,
        measured.measurement.unit == .decibelsRatio, let value = measured.outcome.estimate?.value,
        comparison.original.curves.allSatisfy({ !$0.samples.values.isEmpty }),
        comparison.original.dependency == source
    else { throw GuideError.check("Frozen spectrum or prominence") }
    print(
        "CPPS frame 20", measured.profile.sha256, value, "dB", comparison.original.curves.count,
        "curves")
    print(
        "Inspection", power.values.count, "spectrum bins and", comparison.original.curves.count,
        "CPPS stages")
}

// guide: view
struct StageDetail: View {
    let snapshot: AlgorithmInspection

    var body: some View {
        VStack(alignment: .leading) {
            Text(snapshot.status)
            if let reason = snapshot.unavailability {
                Text("Unavailable (\(reason.rawValue))")
            }
            AlgorithmInspectorView(snapshot)
        }
    }
}
// end-guide
