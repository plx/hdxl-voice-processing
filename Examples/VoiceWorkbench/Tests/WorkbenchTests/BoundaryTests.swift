import AVFAudio
import Foundation
import HDXLVoiceProcessing
import HDXLVoiceProcessingAudio
import HDXLVoiceProcessingVisualization
import Testing

@testable import VoiceWorkbench

struct BoundaryTests {
    private func silence(at url: URL, frames: UInt32, channels: UInt32 = 1) throws {
        let format = try #require(
            AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: channels))
        var settings = format.settings
        settings[AVLinearPCMIsNonInterleaved] = false
        let output = try AVAudioFile(forWriting: url, settings: settings)
        defer { output.close() }
        let zeroes = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
        zeroes.frameLength = frames
        let pointers = try #require(zeroes.floatChannelData)
        for channel in 0..<Int(channels) {
            pointers[channel].update(repeating: 0, count: Int(frames))
        }
        try output.write(from: zeroes)
    }

    @Test func selectionLimitsAndMissingPitch() async throws {
        let originals = try TemporaryFolder()
        defer { withExtendedLifetime(originals) {} }
        let url = originals.url.appendingPathComponent("sample.wav")
        let worker = FileWorker()
        try silence(at: url, frames: 8000)
        let take = try await worker.open(url)
        #expect(take.original != url)
        try silence(at: url, frames: 32)
        let short = try await worker.open(url)
        #expect(take.clip.source.sampleCount == 8000)
        await #expect(throws: VisualizationError.invalidSelection) {
            try await worker.inspect(short, at: short.clip.start, stage: .pulses)
        }
        let recipe = try Measure.pitch.recipe(for: take.asset.recording, preview: false)
        let analysis = try take.analyze(take.asset.recording.request(recipe)).analysis
        #expect(!analysis.frames.isEmpty)
        #expect(analysis.frames.allSatisfy { $0.result.outcome.estimate == nil })
        let bytes = try await worker.export(.recording(take, analysis, includeOriginal: false))
        let archive = originals.url.appendingPathComponent("no-pitch.hvps")
        try bytes.write(to: archive)
        let item = try await worker.inspectSession(at: archive)
        #expect(item.unavailable == analysis.frames.count && item.audioBytes == 0)
        await #expect(throws: SessionArchiveError.incompatibleMedia) {
            try await worker.export(.recording(short, analysis, includeOriginal: true))
        }

        try silence(at: url, frames: 160_001)
        await #expect(throws: ReplayError.capacityExceeded) { try await worker.open(url) }
        try silence(at: url, frames: 800, channels: 2)
        await #expect(throws: ReplayError.incompatibleProfile) { try await worker.open(url) }
        try Data(repeating: 0, count: Recording.byteLimit + 1).write(to: url)
        await #expect(throws: ReplayError.capacityExceeded) { try await worker.open(url) }
    }

    @MainActor @Test func shutdownRetiresPendingWorkAndReleasesOriginals() async throws {
        let reader = TestPermission()
        let model = Workbench(reader: reader)
        model.changePhase(.active)
        #expect(reader.reads == 0)
        model.appear()
        await model.takes.task?.value
        let staged = try #require(model.takes.pair?.a.original)
        #expect(FileManager.default.fileExists(atPath: staged.path))
        model.takes.change(to: .swipe, preview: false)
        let jobs = model.endSession()
        for job in jobs { await job.value }
        #expect(!model.audio.active && model.takes.pair == nil && model.takes.task == nil)
        #expect(!FileManager.default.fileExists(atPath: staged.path))
    }

    @MainActor @Test func shutdownDrainsEvenRetiredFileOperations() async throws {
        let model = Workbench(reader: TestPermission())
        let worker = model.worker
        model.appear()
        await model.takes.task?.value
        // Hold a take beyond shutdown, just as a disappearing view can.
        let take = try #require(model.takes.pair?.a)
        let root = try await worker.stagingArea()
        let (ready, signal) = AsyncStream<CheckedContinuation<Void, Never>>.makeStream()
        var didFinish = false
        let pending = worker.operations.submit {
            await withCheckedContinuation { gate in
                signal.yield(gate)
                signal.finish()
            }
            #expect(Task.isCancelled)
            #expect(FileManager.default.fileExists(atPath: take.original.path))
            didFinish = true
        }
        let operation = try #require(pending)
        var gates = ready.makeAsyncIterator()
        let gate = try #require(await gates.next())
        operation.cancel()
        let closing = model.endSession()
        #expect(!didFinish)
        let rejected = worker.operations.submit { Issue.record("Work accepted after closing") }
        #expect(rejected == nil)
        model.changePhase(.active)
        model.takes.demos()
        #expect(!model.audio.active && model.takes.activity == nil && model.takes.task == nil)
        gate.resume()
        for job in closing { await job.value }
        #expect(didFinish && operation.isCancelled)
        #expect(!FileManager.default.fileExists(atPath: root.url.path))
        #expect(!FileManager.default.fileExists(atPath: take.original.path))
        await #expect(throws: CancellationError.self) { try await worker.stagingArea() }
    }

    @Test @MainActor func cancelledWorkOccupiesCapacityUntilItReturns() async throws {
        let worker = FileWorker()
        let operations = worker.operations
        let desk = Recordings(audio: AudioPolicy(), worker: worker)
        desk.demos()
        await desk.task?.value
        let pair = try #require(desk.pair)
        let initial = try #require(pair.workspace.primary.track?.analysis.request.id)

        // No suspension between submissions. Even tasks cancelled before they
        // start must retain their slots until the main actor drains them.
        var jobs: [Task<Void, Never>] = []
        for _ in 0..<FileOperations.limit {
            let job = try #require(operations.submit { Issue.record("Cancelled work started") })
            job.cancel()
            jobs.append(job)
        }
        #expect(!operations.acceptsWork)
        #expect(operations.submit { Issue.record("Exceeded capacity") } == nil)
        desk.change(to: .pitch, preview: false)
        #expect(desk.activity == nil && desk.task == nil && desk.message == FileOperations.busy)
        #expect(pair.workspace.primary.track?.analysis.request.id == initial)
        #expect(pair.workspace.primary.pending == nil)
        let reader = SessionReader()
        reader.open(.success(pair.a.original), using: worker)
        #expect(reader.message == FileOperations.busy && reader.reading == nil)

        for job in jobs { await job.value }
        #expect(operations.acceptsWork)
        desk.change(to: .pitch, preview: false)
        await desk.task?.value
        #expect(desk.message == nil && pair.workspace.primary.track != nil)
        #expect(pair.workspace.primary.track?.analysis.request.id != initial)
    }

    @Test func nonzeroReadingsRetainMagnitude() {
        let locale = Locale(identifier: "en_US")
        #expect(Readout.number(0, locale: locale) == "0")
        #expect(Readout.number(1e-8, locale: locale) == "1E-8")
        #expect(Readout.number(-1e-8, locale: locale) == "-1E-8")
        #expect(Readout.number(0.00032, locale: locale) == "0.00032")
        #expect(Readout.number(17.839, locale: locale) == "17.839")
    }

    @Test func livePreparationUsesCurrentFormat() throws {
        for rate in [16_000, 44_100, 48_000, 96_000] {
            let format = try PCMFormat(sampleRate: Double(rate), channelCount: 2, layout: .planar)
            let profile = try Settings.live(format: format, channels: .arithmeticMean)
            try profile.validate(mode: .continuous)
            #expect(profile.inputFormat == format)
            #expect(profile.inputPrecision == .float32)
            #expect(profile.cpps?.cepstrogram.previewHopLength != nil)
            #expect(profile.levels?.windowLength == rate / 40)
            #expect(profile.pitch?.estimator.sampleRate == rate)
        }
        #expect(throws: ReplayError.incompatibleProfile) {
            try Settings.live(
                format: .init(sampleRate: 8000, channelCount: 1), channels: .arithmeticMean)
        }
    }
}
