import Foundation
import HDXLVoiceProcessing
import HDXLVoiceProcessingAudio

struct HostSelfTestResult: Encodable {
    let schemaVersion = 1
    let status: String
    let checks: [String]
    let evidence =
        "synthetic iOS host execution; no permission request, session activation or microphone capture"
}

/// Runs before any host permission/session logic. The invalidated intent must fail
/// before the adapter queries authorization or constructs its native backend.
enum HostSelfTest {
    @MainActor static func run() async throws -> HostSelfTestResult {
        var checks: [String] = []
        let owner = IOSMicrophoneCapture()
        let intent = owner.prepareStart()
        owner.stop()
        do {
            _ = try await owner.start(
                intent: intent,
                request: CaptureRequest(
                    channelSelection: .arithmeticMean, processing: .measurement),
                buffering: CaptureBuffering(), lease: IOSCaptureHostLease(activity: .unknown))
            throw HostProbeError.failed
        } catch let failure as IOSCaptureFailure {
            guard failure.reason == .invalidStartIntent,
                HostErrorReport.message(for: failure) == "Stopped before capture started."
            else { throw HostProbeError.failed }
        }
        try await owner.finish()
        checks.append("late-start-intent-rejected")
        let lifecycle = CaptureLifecycle()
        let lifecycleIntent = try lifecycle.prepareStart()
        let display = try lifecycle.subscribeResults(.newest(capacity: 1))
        let strict = try lifecycle.subscribeResults(.failOnOverflow(capacity: 8))
        lifecycle.stop()
        do {
            _ = try await lifecycle.start(
                intent: lifecycleIntent,
                request: CaptureRequest(
                    channelSelection: .arithmeticMean, processing: .measurement),
                buffering: CaptureBuffering(), workerLimits: CaptureLifecycleWorkerLimits(),
                lease: IOSCaptureHostLease(activity: .unknown),
                analysis: { _, _ in throw AnalysisScheduleError.invalidState })
            throw HostProbeError.failed
        } catch let failure as CaptureLifecycleFailure {
            guard failure.reason == .invalidStartIntent else { throw HostProbeError.failed }
        }
        checks.append("late-lifecycle-intent-rejected")
        let firstFinish = await lifecycle.finish()
        let secondFinish = await lifecycle.finish()
        guard firstFinish == secondFinish, firstFinish.failures.isEmpty, lifecycle.state == .stopped
        else {
            throw HostProbeError.failed
        }
        checks.append("idempotent-lifecycle-finish")
        var displayIterator = display.makeAsyncIterator()
        guard let snapshot = try await displayIterator.next(),
            snapshot.value.state == .stopped, snapshot.value.completion == firstFinish,
            snapshot.value.configuration == nil, snapshot.statistics.coalesced == 2,
            try await displayIterator.next() == nil
        else { throw HostProbeError.failed }
        checks.append("bounded-lifecycle-display-completion")
        var strictCount = 0
        var completionCount = 0
        for try await receipt in strict {
            strictCount += 1
            if case .completed = receipt.value.event { completionCount += 1 }
        }
        guard strictCount == 3, completionCount == 1, strict.statistics.coalesced == 0,
            strict.statistics.rejected == 0, lifecycle.activeResultSubscriberCount == 0
        else { throw HostProbeError.failed }
        checks.append("independent-lifecycle-strict-delivery")
        let privateError = NSError(
            domain: "SYNTHETIC-PRIVATE-ROUTE", code: 29,
            userInfo: [NSLocalizedDescriptionKey: "SYNTHETIC-PRIVATE-DESCRIPTION"])
        guard HostErrorReport.message(for: privateError) == "Operation failed." else {
            throw HostProbeError.failed
        }
        checks.append("private-error-redacted")
        guard
            HostErrorReport.message(for: CaptureIntegrationError.permissionDenied)
                == "Microphone permission was denied. Review access in Settings.",
            HostErrorReport.message(for: CaptureIntegrationError.permissionRestricted)
                == "Microphone access is restricted."
        else { throw HostProbeError.failed }
        checks.append("permission-states-distinct")
        let configuration = try PCMTransferConfiguration(
            format: PCMFormat(sampleRate: 48000, channelCount: 1, layout: .interleaved),
            epoch: StreamEpoch(streamID: UUID()), maximumFramesPerChunk: 4, slotCount: 2)
        let transfer = PCMTransfer(configuration: configuration)
        let samples: [Float] = [0.125, -0.25, 0.5, -1]
        let offered = samples.withUnsafeBytes {
            transfer.offerInterleaved(
                $0, frameCount: 4, sourceStartSample: 0,
                configurationToken: configuration.captureToken)
        }
        guard offered == .accepted(sequence: 0) else { throw HostProbeError.failed }
        var matches = false
        let read = transfer.withNext { event in
            if case .block(let block) = event {
                matches =
                    block.frameCount == 4 && block.sourceStartSample == 0
                    && Array(block.bytes.bindMemory(to: Float.self)) == samples
            }
        }
        guard read == .delivered, matches else { throw HostProbeError.failed }
        checks.append("bounded-pcm-samples-preserved")
        guard
            samples.withUnsafeBytes({
                transfer.offerInterleaved(
                    $0, frameCount: 4, sourceStartSample: 4,
                    configurationToken: configuration.captureToken)
            }) == .accepted(sequence: 1)
        else { throw HostProbeError.failed }
        transfer.close()
        let drained = try await HostPCMConsumer.drain(transfer) { transfer.close() }
        guard drained.frames == 4, drained.chunks == 1 else { throw HostProbeError.failed }
        checks.append("closed-transfer-drained")
        let gapTransfer = PCMTransfer(configuration: configuration)
        let oversized = samples.withUnsafeBytes {
            gapTransfer.offerInterleaved(
                $0, frameCount: 5, sourceStartSample: 0,
                configurationToken: configuration.captureToken)
        }
        guard oversized == .droppedOversized else { throw HostProbeError.failed }
        gapTransfer.close()
        do {
            _ = try await HostPCMConsumer.drain(gapTransfer) { gapTransfer.close() }
            throw HostProbeError.failed
        } catch let failure as HostPCMConsumer.GapFailure {
            guard failure.counts.knownGapFrames == 5, failure.counts.unknownGaps == 0 else {
                throw HostProbeError.failed
            }
        }
        checks.append("worker-rejects-gap")
        #if targetEnvironment(simulator)
            if CommandLine.arguments.contains("--denied-replay") {
                let provider = SystemMicrophoneAuthorization()
                guard provider.microphoneAuthorization() == .denied else {
                    throw HostProbeError.failed
                }
                try await Task.detached(priority: .utility) { try verifyStoredReplay() }.value
                guard provider.microphoneAuthorization() == .denied else {
                    throw HostProbeError.failed
                }
                checks.append("stored-replay-with-microphone-denied")
            }
        #endif
        return HostSelfTestResult(status: "passed", checks: checks)
    }

    #if targetEnvironment(simulator)
        nonisolated private static func verifyStoredReplay() throws {
            let files = FileManager.default
            let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try files.createDirectory(at: root, withIntermediateDirectories: false)
            defer { try? files.removeItem(at: root) }
            let url = root.appendingPathComponent("synthetic.hvps")
            let stored = try StoredSessionWorkflow.createSynthetic(
                at: url, scratch: root, includeAudio: true)
            let asset = try ReplayAudioAsset.openSession(
                at: url, planIndex: 0, scratchDirectory: root,
                archiveLimits: StoredSessionWorkflow.limits(),
                replayLimits: SessionArchiveReplayLimits())
            let recording = asset.recording
            guard let receipt = recording.archive, !recording.waveform.isEmpty else {
                throw HostProbeError.failed
            }
            let results = try asset.analyze(recording.request(receipt.recipe))
            let cursor = try recording.clip.cursor(atSeconds: 0.5)
            guard try recording.clip.fileSample(of: cursor) == 8000, stored.measurements > 0,
                UInt64(results.frames.count) == stored.measurements
            else { throw HostProbeError.failed }
        }
    #endif
}
