import Foundation
import HDXLVoiceProcessing
import HDXLVoiceProcessingAudio
import HDXLVoiceProcessingVisualization
import Testing

@testable import VoiceWorkbench

@MainActor
final class TestPermission: MicrophoneAuthorizationProviding {
    var value: MicrophoneAuthorization = .undetermined
    private(set) var reads = 0
    func microphoneAuthorization() -> MicrophoneAuthorization {
        reads += 1
        return value
    }
}

@Suite(.serialized)
struct MonitorAndTargetTests {
    @MainActor @Test func permissionAndRestart() async throws {
        let audio = AudioPolicy()
        audio.active = true
        var attempts = 0
        let reader = TestPermission()
        let monitor = Monitor(audio: audio, reader: reader) {
            attempts += 1
            if attempts == 1 { return .denied }
            throw CaptureIntegrationError.inputUnavailable
        }
        #expect(reader.reads == 0)
        monitor.refreshPermission()
        #expect(reader.reads == 1 && attempts == 0)
        monitor.start()
        #expect(audio.inputReserved)
        #expect(throws: ReplayError.outputUnavailable) { try audio.acquireReplay(UUID()) }
        await monitor.task?.value
        #expect(monitor.status.contains("denied"))
        reader.value = .denied
        monitor.refreshPermission()
        #expect(monitor.status.contains("denied"))
        reader.value = .authorized
        monitor.refreshPermission()
        #expect(monitor.permission == .authorized && monitor.status == "Microphone off")
        #expect(attempts == 1)
        #expect(audio.available)
        monitor.start()
        await monitor.task?.value
        #expect(monitor.status.contains("No usable input"))
        reader.value = .restricted
        monitor.refreshPermission()
        #expect(monitor.permission == .restricted)
        #expect(monitor.status.contains("No usable input"))
        #expect(audio.available && monitor.feed == nil)
        #expect(attempts == 2)
        #expect(
            InputStatus.stopped(change: .interruption, loss: true, requested: false).contains(
                "lost"))
        #expect(
            InputStatus.stopped(change: .interruption, loss: false, requested: false).contains(
                "interrupted"))
    }

    @MainActor @Test func stopInvalidatesPendingPermission() async throws {
        let audio = AudioPolicy()
        audio.active = true
        let (entered, signal) = AsyncStream<Void>.makeStream()
        let (waitForStop, resume) = AsyncStream<Void>.makeStream()
        let monitor = Monitor(audio: audio, reader: TestPermission()) {
            signal.finish()
            for await _ in waitForStop {}
            return .authorized
        }
        monitor.start()
        for await _ in entered {}
        monitor.stop(background: true)
        resume.finish()
        await monitor.task?.value
        #expect(monitor.status.contains("background"))
        #expect(audio.available)
        #expect(monitor.feed == nil && monitor.profile == nil)
    }

    @MainActor @Test func syntheticLivePreviewAndClear() async throws {
        let format = try PCMFormat(sampleRate: 16_000, channelCount: 1)
        let profile = try Settings.live(format: format, channels: .arithmeticMean)
        let feed = try LiveFeed(profile: profile)
        let listener = try feed.publisher.subscribe()
        var iterator = listener.makeAsyncIterator()
        let epoch = StreamEpoch(streamID: UUID())
        let source = try SourceInterval(
            epoch: epoch, startSample: 0, sampleCount: 24_000, sampleRate: 16_000)
        let anchor = try SourceInterval(
            epoch: epoch, startSample: 0, sampleCount: 0, sampleRate: 16_000)
        let schedule = try PreparedAnalysisSchedule<Float>(
            profile: profile, origin: .init(source: anchor, continuityEpoch: epoch),
            mode: .continuous)
        let samples = (0..<24_000).map {
            Float(0.25 * sin(2 * Double.pi * 170 * Double($0) / 16_000))
        }
        var time = ContinuousClock.now
        var sent = 0
        var emitted = 0
        _ = try samples.withUnsafeBufferPointer {
            try schedule.processInterleaved($0, interval: source) { frame in
                if feed.receive(frame, now: time) { sent += 1 }
                emitted += 1
                time = time.advanced(by: .milliseconds(4))
            }
        }
        #expect(sent < 24 && emitted > 360)
        let envelope = try await iterator.next()
        let live = try #require(envelope?.value)
        #expect(live.frames.count <= 360)
        let plots = try live.plots()
        #expect(plots.count == 3)
        #expect(plots.allSatisfy { !$0.columns.isEmpty })
        feed.clear()
        let clear = try await iterator.next()
        #expect(clear?.value.frames.isEmpty == true)
        listener.cancel()
    }

    @Test func targetLessonAndArchive() async throws {
        let worker = FileWorker()
        let folder = try TemporaryFolder()
        defer { withExtendedLifetime(folder) {} }
        for example in PreferenceExample.allCases {
            let lesson = try await worker.lesson(example)
            let results = lesson.steps.map(\.result)
            #expect(results[0].state == .unavailable)
            #expect(results[1].state == .approachingTarget)
            #expect(results[2].state == .onTarget)
            #expect(results[4].state == .departedTarget)
            #expect(results[5].state == .unavailable && results[5].reasons.contains(.silence))
            #expect(
                results[6].state == .unavailable
                    && results[6].reasons.contains(.incompatibleProfile))
            #expect(results[7].state == .unavailable && results[7].reasons.contains(.droppedAudio))
            #expect(
                results.last?.state == .unavailable
                    && results.last?.reasons.contains(.stale) == true)
            #expect(
                lesson.evaluation.sessionEvaluation.classification.preferredConditionalInterval
                    != nil)
            let data = try await worker.export(.lesson(lesson))
            let url = folder.url.appendingPathComponent("lesson.hvps")
            try data.write(to: url)
            let summary = try await worker.inspectSession(at: url)
            #expect(summary.targetCount == 1 && summary.audioBytes == 0)
            #expect(summary.header.notes.contains(results[0].configurationIdentity.sha256))
            #expect(summary.header.notes.contains(results[0].targetIdentity.sha256))
            #expect(summary.profiles == [results[0].profile])
        }
    }
}
