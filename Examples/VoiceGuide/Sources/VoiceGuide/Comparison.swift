import AVFAudio
import Foundation
import HDXLVoiceProcessing
import HDXLVoiceProcessingAudio
import HDXLVoiceProcessingVisualization

// The exercise uses only two short, mono, synthetic files.
private func writeExample(_ url: URL, gain: Double) throws {
    let values = examplePCM().map { Float(gain * $0) }
    let count = AVAudioFrameCount(values.count)
    guard let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1),
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count),
        let mono = buffer.floatChannelData?[0]
    else { throw GuideError.check("Mono buffer") }
    buffer.frameLength = count
    for (index, value) in values.enumerated() { mono[index] = value }
    var settings = format.settings
    settings[AVLinearPCMIsNonInterleaved] = false
    let file = try AVAudioFile(forWriting: url, settings: settings)
    defer { file.close() }
    try file.write(from: buffer)
}

// guide: take
actor Take {
    let overview: ReplayOverview
    let recipe: ReplayRecipe
    private let asset: ReplayAudioAsset

    init(file: URL, scratch: URL) throws {
        let asset = try ReplayAudioAsset.importFile(
            at: file, scratchDirectory: scratch,
            limits: SessionArchiveReplayLimits(
                maximumSourceSamples: 16_000, maximumSourceSeconds: 1),
            maximumMediaBytes: 128_000, shouldContinue: { !Task.isCancelled })
        let format = asset.recording.decoder.decodedPCM
        guard format.sampleRate == 16_000, format.channelCount == 1 else {
            throw ReplayError.incompatibleProfile
        }
        let level = try LevelConfiguration(
            sampleRate: 16_000, inputPrecision: format.encoding == .float32 ? .float32 : .float64,
            windowLength: 160, hopLength: 160, accumulation: .direct, weighting: .none)
        let schedule = try AnalysisScheduleProfile(
            inputFormat: format, channels: .arithmeticMean, levels: level)
        self.asset = asset
        overview = try ReplayOverview(asset.recording)
        recipe = try ReplayRecipe(profile: schedule, metric: .rms)
    }

    func analyze(_ request: ReplayRequest) throws -> ReplayTrack {
        let series = try asset.analyze(request, shouldContinue: { !Task.isCancelled })
        return try ReplayTrack(series, overview: overview)
    }
}
// end-guide

// guide: publish
@MainActor
func publish(_ take: Take, in lane: ReplayLane) async throws {
    let request = try lane.begin(take.recipe)
    do {
        let track = try await take.analyze(request)
        try Task.checkCancellation()
        guard try lane.publish(track) else { throw CancellationError() }
    } catch {
        lane.cancel(request)
        throw error
    }
}
// end-guide

@MainActor
private func compare(_ first: Take, _ second: Take) async throws {
    // guide: compare
    let workspace = try ReplayWorkspace(
        primary: first.overview, secondary: second.overview, alignment: .elapsed)
    guard let other = workspace.secondary else { throw ReplayError.invalidAlignment }
    try await publish(first, in: workspace.primary)
    try await publish(second, in: other)
    let selection = try workspace.primary.clip.interval(offset: 0, count: 3_840)
    try workspace.select(selection, on: .primary)
    if let difference = workspace.meanDifference {
        print("B minus A", difference)
    } else {
        print("Comparison withheld", workspace.differences.map(\.rawValue))
    }
    // end-guide
    guard let a = workspace.primary.summary, let b = other.summary,
        a.frameCount == 24, b.frameCount == 24,
        let x = a.mean, let y = b.mean, x > 0, abs(y / x - 0.5) < 0.000_001,
        workspace.meanDifference == nil, workspace.differences.contains(.unreportedConditions)
    else { throw GuideError.check("Replay and acquisition context") }
}

@concurrent
func checkComparison() async throws {
    let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: scratch) }
    let a = scratch.appendingPathComponent("a.wav")
    let b = scratch.appendingPathComponent("b.wav")
    try writeExample(a, gain: 1)
    try writeExample(b, gain: 0.5)
    try await compare(Take(file: a, scratch: scratch), Take(file: b, scratch: scratch))
}
