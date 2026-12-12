#if os(macOS) || (os(iOS) && !targetEnvironment(macCatalyst))
    import AVFAudio
    import Foundation
    import HDXLVoiceProcessing
    import Testing

    @testable import HDXLVoiceProcessingAudio

    private func impulseAsset(directory: URL) throws -> ReplayAudioAsset {
        var samples = [Int16](repeating: 0, count: 48_037)
        samples[17 + 1600] = 24_576
        samples[17 + 3200] = -16_384
        let url = try schedulingWAV(samples, rate: 16000, channels: 1)
        defer { try? FileManager.default.removeItem(at: url) }
        let epoch = StreamEpoch(streamID: UUID())
        let origin = try AnalysisScheduleOrigin(
            source: SourceInterval(
                epoch: epoch, startSample: (1 << 54) + 79, sampleCount: 0, sampleRate: 16000),
            continuityEpoch: epoch, wallClockStartUnixSeconds: -2_000_000_000)
        return try ReplayAudioAsset.importFile(
            at: url, scratchDirectory: directory,
            limits: SessionArchiveReplayLimits(decodedChunkCapacity: 127),
            fileStartSample: 17, sampleCount: 48000, origin: origin, waveformBuckets: 300)
    }

    @MainActor private final class Owner: ReplaySessionOwner {
        var capturing = false
        var lease: UUID?
        var acquired = 0
        var released = 0

        func acquireReplay(_ id: UUID) throws {
            guard !capturing, lease == nil else { throw ReplayError.outputUnavailable }
            lease = id
            acquired += 1
        }

        func releaseReplay(_ id: UUID) {
            #expect(lease == id)
            lease = nil
            released += 1
        }
    }

    @MainActor private final class Output: ReplayOutput {
        var isRunning = false
        var fails = false
        var observation: AVAudioTime?
        var rate: ReplayRate?
        var frames: [Int64] = []
        var completions: [@MainActor @Sendable () -> Void] = []

        func start(
            asset: ReplayAudioAsset, frame: Int64, count: AVAudioFrameCount, rate: ReplayRate,
            completion: @escaping @MainActor @Sendable () -> Void
        ) throws {
            #expect(frame + Int64(count) == 48_017)
            frames.append(frame)
            completions.append(completion)
            guard !fails else { throw ReplayError.outputUnavailable }
            observation = nil
            self.rate = rate
            isRunning = true
        }

        func setRate(_ rate: ReplayRate) { self.rate = rate }
        func time() -> AVAudioTime? { observation }
        func stop() { isRunning = false }
    }

    @Test @MainActor func replayPlayerUsesObservationsAndDiscardsStaleCallbacks() throws {
        let directory = try sessionFileTestDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let asset = try impulseAsset(directory: directory)
        let clip = asset.recording.clip
        let owner = Owner()
        let output = Output()
        let player = ReplayPlayer(asset: asset, owner: owner, output: output)
        owner.capturing = true
        #expect(throws: ReplayError.outputUnavailable) { try player.send(.play) }
        #expect(output.frames.isEmpty && owner.lease == nil)
        owner.capturing = false
        try player.send(.play)
        #expect(output.frames == [17])
        for _ in 0..<100 { #expect(player.observe().position == clip.start) }
        output.observation = AVAudioTime(hostTime: 50, sampleTime: 4800, atRate: 48000)
        let first = try clip.cursor(atOffset: 1600)
        #expect(player.observe().position == first)
        output.observation = AVAudioTime(hostTime: 49, sampleTime: 9600, atRate: 48000)
        #expect(player.observe().position == first)
        try player.send(.pause)
        #expect(player.playback.phase == .paused && owner.lease == nil)
        output.completions[0]()
        #expect(player.playback.position == first)
        try player.send(.play)
        #expect(output.frames.last == 1617)
        for index in 1...100 {
            let cursor = try clip.cursor(atOffset: Int64(index * 101))
            try player.send(.seek(cursor))
            output.completions[index]()
            #expect(player.observe().position == cursor)
            #expect(output.frames.last == Int64(index * 101 + 17))
        }
        try player.send(.restart)
        #expect(player.playback.position == clip.start)
        #expect(output.frames.last == 17)
        for rate in ReplayRate.allCases {
            try player.send(.rate(rate))
            #expect(output.rate == rate && player.playback.rate == rate)
            output.observation = AVAudioTime(sampleTime: 1600, atRate: 16000)
            #expect(player.observe().position == first)
        }
        let active = player.playback
        #expect(throws: ReplayError.invalidPosition) { try player.send(.seek(clip.source)) }
        #expect(player.playback == active)
        output.completions.last?()
        #expect(player.playback.phase == .finished && player.playback.position == clip.end)
        #expect(owner.lease == nil && owner.acquired == 2)
        try player.send(.play)
        #expect(output.frames.last == 17)
        try player.send(.seek(clip.end))
        #expect(owner.lease == nil)
        try player.send(.stop)
        #expect(player.playback.phase == .stopped && player.playback.position == clip.start)
        #expect(owner.released == owner.acquired)
    }

    @Test @MainActor func replayPlayerRelinquishesOwnershipOnFailureInterruptionAndTeardown() throws
    {
        let directory = try sessionFileTestDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let asset = try impulseAsset(directory: directory)
        let owner = Owner()
        let output = Output()
        do {
            let player = ReplayPlayer(asset: asset, owner: owner, output: output)
            output.fails = true
            #expect(throws: ReplayError.outputUnavailable) { try player.send(.play) }
            #expect(owner.lease == nil && !output.isRunning)
            output.fails = false
            try player.send(.play)
            output.isRunning = false
            #expect(player.observe().phase == .paused)
            #expect(owner.lease == nil)
            try player.send(.play)
            #expect(owner.lease != nil)
            withExtendedLifetime(player) {}
        }
        #expect(owner.acquired == 3 && owner.released == 3)
        #expect(owner.lease == nil && !output.isRunning)
        output.completions.last?()
        #expect(owner.released == 3)
    }

    @Test @MainActor func replayPlayerRendersTrimmedImpulsesOfflineWithoutAnInputDevice() throws {
        let directory = try sessionFileTestDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let asset = try impulseAsset(directory: directory)
        let clip = asset.recording.clip
        #expect(asset.recording.waveform[10].maximum == 0.75)
        #expect(asset.recording.waveform[20].minimum == -0.5)
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1))
        let output = NativeReplayOutput(offlineFormat: format)
        let player = ReplayPlayer(asset: asset, owner: Owner(), output: output)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 480))
        for rate in ReplayRate.allCases {
            try player.send(.rate(rate))
            try player.send(.restart)
            let engine = try #require(output.engine)
            func render(_ blockCount: Int) throws -> [Float] {
                let engine = try #require(output.engine)
                var pcm: [Float] = []
                for _ in 0..<blockCount {
                    let status = try engine.renderOffline(480, to: buffer)
                    try #require(status == .success)
                    let samples = try #require(buffer.floatChannelData)[0]
                    for index in 0..<Int(buffer.frameLength) { pcm.append(samples[index]) }
                    _ = player.observe()
                }
                return pcm
            }
            let pcm = try render(46)
            let first = try #require(pcm.indices.max { pcm[$0] < pcm[$1] })
            let second = try #require(pcm.indices.min { pcm[$0] < pcm[$1] })
            let step = Int(4800 / rate.rawValue)
            // The effect has its own processing latency. Allow an additional
            // 64 output frames for the mixer sample-rate converter. The
            // independent impulse spacing oracle cancels both fixed delays.
            let effect = try #require(engine.attachedNodes.first { $0 is AVAudioUnitVarispeed })
            let delay = Int((effect.latency * format.sampleRate).rounded())
            #expect(abs(first - delay - step) <= 64)
            #expect(abs(second - first - step) <= 1)
            let played = try clip.offset(of: player.playback.position)
            #expect(abs(played - Int64(7360 * rate.rawValue)) <= 2)
            let seek = try clip.cursor(atOffset: 1600)
            try player.send(.seek(seek))
            #expect(player.observe().position == seek)
            let afterSeek = try render(23)
            let next = try #require(afterSeek.indices.min { afterSeek[$0] < afterSeek[$1] })
            #expect(abs(next - delay - step) <= 64)
            let resumed = try clip.offset(of: player.playback.position)
            #expect(abs(resumed - 1600 - Int64(3680 * rate.rawValue)) <= 2)
            let changed: ReplayRate = rate == .double ? .half : .double
            try player.send(.rate(changed))
            _ = try render(10)
            let transitioned = try clip.offset(of: player.playback.position)
            #expect(abs(transitioned - resumed - Int64(1600 * changed.rawValue)) <= 2)
            try player.send(.pause)
            let paused = player.playback.position
            try player.send(.play)
            #expect(player.observe().position == paused)
            _ = try render(2)
            let afterPause = try clip.offset(of: player.playback.position)
            #expect(abs(afterPause - transitioned - Int64(320 * changed.rawValue)) <= 2)
            try player.send(.stop)
        }
    }
#endif
