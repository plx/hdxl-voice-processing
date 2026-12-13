import Foundation
import HDXLVoiceProcessing

// guide: signal
func examplePCM() -> [Double] {
    (0..<3_840).map { index in
        let phase = 2 * Double.pi * 180 * Double(index) / 16_000
        return 0.2 * sin(phase) + 0.05 * sin(2 * phase)
    }
}

func interval(for pcm: [Double]) throws -> SourceInterval {
    try SourceInterval(
        epoch: StreamEpoch(streamID: UUID()), startSample: 0,
        sampleCount: Int64(pcm.count), sampleRate: 16_000)
}
// end-guide

// guide: offline
func measure(_ pcm: [Double], source: SourceInterval, profile: CPPSProfile) throws
    -> (CPPSCompletion, [CPPSFrameResult])
{
    let processor = try PreparedIntervalCPPS<Double>(profile: profile, source: source)
    try pcm.withUnsafeBufferPointer { samples in
        try processor.append(samples, interval: source)
    }
    var frames: [CPPSFrameResult] = []
    let completion = try processor.finish { output in
        frames.append(output.result)
    }
    return (completion, frames)
}
// end-guide

// guide: outcome
func readout(_ frame: CPPSFrameResult) throws -> String {
    let result = try frame.measurementResult()
    switch result.outcome {
    case .available(let estimate):
        let warnings = estimate.warnings.map(\.rawValue).joined(separator: ", ")
        let value = "\(estimate.value) dB"
        return warnings.isEmpty ? value : "\(value) (\(warnings))"
    case .unavailable(let reason):
        return "Unavailable (\(reason.rawValue))"
    }
}
// end-guide

// guide: profile
func profiles() throws -> (CPPSProfile, CPPSProfile) {
    let reference = try CPPSProfile.murtonRecipePraat7(
        sourceSampleRate: 16_000, declaredInputBandwidthHz: 8_000, inputPrecision: .float64)
    let settings = reference.settings
    let alternative = try CPPSConfiguration(
        timeWindowSeconds: 0.020, quefrencyWindowSeconds: settings.quefrencyWindowSeconds,
        subtractTrendBeforeSmoothing: settings.subtractTrendBeforeSmoothing,
        pitchTolerance: settings.pitchTolerance, prominence: settings.prominence)
    return (reference, CPPSProfile(cepstrogram: reference.cepstrogram, settings: alternative))
}
// end-guide

@concurrent func checkOffline() async throws {
    // guide: run-offline
    let pcm = examplePCM()
    let source = try interval(for: pcm)
    let (reference, alternative) = try profiles()
    let (summary, frames) = try measure(pcm, source: source, profile: reference)
    if let first = frames.first {
        print("First CPPS", try readout(first))
    }
    print("Available frames", summary.availableFrameCount, "of", summary.frameCount)
    // end-guide
    guard frames.count == 71, summary.frameCount == frames.count,
        summary.availableFrameCount == frames.count,
        let first = frames.first, let mean = summary.meanDB, mean.isFinite,
        frames.allSatisfy({ $0.profile == summary.profile && $0.context.timing.source == source }),
        try first.measurementResult().measurement.unit == .decibelsRatio,
        try first.measurementResult().outcome.estimate?.warnings == [.partialCoverage]
    else { throw GuideError.check("Whole-interval CPPS") }

    // guide: short-input
    let short = Array(pcm.prefix(320))
    let (partial, tail) = try measure(short, source: interval(for: short), profile: reference)
    if let frame = tail.last {
        print("Short input", try readout(frame))
    }
    // end-guide
    guard partial.meanDB == nil, partial.unavailability == .insufficientData,
        tail.count == 1, let last = tail.last, try readout(last) == "Unavailable (insufficientData)"
    else { throw GuideError.check("Unavailable results") }

    // guide: compare-profiles
    let (changed, _) = try measure(pcm, source: source, profile: alternative)
    print("Reference", summary.profile.sha256)
    print("Wider smoothing", changed.profile.sha256)
    // end-guide
    guard summary.profile != changed.profile, changed.meanDB?.isFinite == true else {
        throw GuideError.check("Smoothing changed without a new usable profile")
    }
    try checkInspection(pcm: pcm, source: source, reference: reference, alternative: alternative)
}
