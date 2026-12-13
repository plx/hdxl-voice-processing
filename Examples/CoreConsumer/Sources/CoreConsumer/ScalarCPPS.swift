import Foundation
import HDXLVoiceProcessing

/// The same generated signal and profile as VoiceGuide. Only the selected
/// scalar leaves the synchronous callback. The interval processor still
/// needs its own PCM and smoothing workspaces.
func scalarCPPS() throws {
    let pcm = (0..<3_840).map { index in
        let phase = 2 * Double.pi * 180 * Double(index) / 16_000
        return 0.2 * sin(phase) + 0.05 * sin(2 * phase)
    }
    let source = try SourceInterval(
        epoch: StreamEpoch(streamID: UUID()), startSample: 0,
        sampleCount: Int64(pcm.count), sampleRate: 16_000)
    let recipe = try CPPSProfile.murtonRecipePraat7(
        sourceSampleRate: 16_000, declaredInputBandwidthHz: 8_000, inputPrecision: .float64)
    let worker = try PreparedIntervalCPPS<Double>(profile: recipe, source: source)
    let bytes = worker.scalarWorkspaceBytes
    var selected: CPPSFrameResult?
    try pcm.withUnsafeBufferPointer { try worker.append($0, interval: source) }
    let report = try worker.finish { frame in
        if frame.result.context.frameIndex == 20 { selected = frame.result }
    }
    guard report.frameCount == 71, report.availableFrameCount == report.frameCount,
        bytes > 0, worker.scalarWorkspaceBytes == bytes,
        let selected, let observation = selected.observation
    else { throw ScalarError.invalidResult }
    let scalar = try selected.measurementResult()
    guard scalar.profile == report.profile, scalar.measurement.unit == .decibelsRatio,
        scalar.outcome.estimate?.value == observation.prominenceDB,
        scalar.intermediatePolicy == .disabled, scalar.intermediates.isEmpty
    else { throw ScalarError.invalidResult }
    print(
        "CPPS frame 20", scalar.profile.sha256, observation.prominenceDB, "dB",
        scalar.intermediates.count, "curves")
}

private enum ScalarError: Error {
    case invalidResult
}
