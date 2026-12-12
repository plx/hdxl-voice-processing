#if os(macOS) || (os(iOS) && !targetEnvironment(macCatalyst))
    import AVFAudio
    import Foundation
    import HDXLVoiceProcessing

    /// The host arbitrates playback and capture in both directions. Refuse an
    /// acquisition during capture. Do not start a capture until release. On iOS
    /// the host owns all category, route and activation decisions.
    @MainActor public protocol ReplaySessionOwner: AnyObject {
        func acquireReplay(_ id: UUID) throws
        func releaseReplay(_ id: UUID)
    }

    @MainActor protocol ReplayOutput: AnyObject {
        var isRunning: Bool { get }
        func start(
            asset: ReplayAudioAsset, frame: Int64, count: AVAudioFrameCount, rate: ReplayRate,
            completion: @escaping @MainActor @Sendable () -> Void
        ) throws
        func setRate(_ rate: ReplayRate)
        func time() -> AVAudioTime?
        func stop()
    }

    /// Output only. A host refresh samples the player clock via observe(). Call
    /// pause or stop on interruption, configuration change, or host teardown.
    @MainActor public final class ReplayPlayer {
        public let asset: ReplayAudioAsset
        public private(set) var playback: ReplayPlayback
        private let owner: any ReplaySessionOwner
        private let output: any ReplayOutput
        private var lease: UUID?
        private var generation: UUID?
        private var clock: ReplayRenderClock?
        private var busy = false

        public convenience init(asset: ReplayAudioAsset, owner: any ReplaySessionOwner) {
            self.init(asset: asset, owner: owner, output: NativeReplayOutput())
        }

        init(asset: ReplayAudioAsset, owner: any ReplaySessionOwner, output: any ReplayOutput) {
            self.asset = asset
            self.owner = owner
            self.output = output
            playback = ReplayPlayback(stoppedAtStartOf: asset.recording.clip)
        }

        isolated deinit { release() }

        @discardableResult
        public func send(_ command: ReplayCommand) throws -> ReplayPlayback {
            guard !busy else { throw ReplayError.outputUnavailable }
            busy = true
            defer { busy = false }
            let clip = playback.clip
            switch command {
            case .play:
                if playback.phase != .playing {
                    try start(at: playback.position == clip.end ? clip.start : playback.position)
                }
            case .pause:
                if playback.phase == .playing {
                    sampleClock()
                    release()
                    update(playback.position, phase: .paused)
                }
            case .stop:
                release()
                update(clip.start, phase: .stopped)
            case .restart:
                try start(at: clip.start)
            case .seek(let cursor):
                _ = try clip.offset(of: cursor)
                if cursor == clip.end {
                    release()
                    update(cursor, phase: .finished)
                } else if playback.phase == .playing {
                    try start(at: cursor)
                } else {
                    update(cursor, phase: .paused)
                }
            case .rate(let rate):
                if playback.phase == .playing { output.setRate(rate) }
                update(playback.position, phase: playback.phase, rate: rate)
            }
            return playback
        }

        /// Repeated calls without new rendered frames never advance the cursor.
        @discardableResult
        public func observe() -> ReplayPlayback {
            guard !busy, playback.phase == .playing else { return playback }
            busy = true
            defer { busy = false }
            if output.isRunning {
                sampleClock()
            } else {
                release()
                update(playback.position, phase: .paused)
            }
            return playback
        }

        private func sampleClock() {
            guard let time = output.time(), time.isSampleTimeValid,
                clock?.observe(
                    sample: time.sampleTime, sampleRate: time.sampleRate,
                    hostTicks: time.isHostTimeValid ? time.hostTime : nil) == true,
                let cursor = clock?.position
            else { return }
            update(cursor, phase: .playing)
        }

        private func start(at cursor: SourceInterval) throws {
            let clip = playback.clip
            let next = try ReplayRenderClock(clip: clip, start: cursor)
            let frame = try clip.fileSample(of: cursor)
            let remaining = clip.source.endSample - cursor.startSample
            guard remaining > 0, let count = AVAudioFrameCount(exactly: remaining) else {
                throw ReplayError.invalidPosition
            }
            if lease == nil {
                let id = UUID()
                do { try owner.acquireReplay(id) } catch { throw ReplayError.outputUnavailable }
                lease = id
            }
            let token = UUID()
            generation = token
            clock = next
            do {
                try output.start(
                    asset: asset, frame: frame, count: count, rate: playback.rate
                ) { [weak self] in
                    self?.completed(token)
                }
                update(cursor, phase: .playing)
            } catch {
                release()
                update(playback.position, phase: .paused)
                throw ReplayError.outputUnavailable
            }
        }

        private func completed(_ token: UUID) {
            guard generation == token, !busy else { return }
            busy = true
            defer { busy = false }
            let finished = output.isRunning
            release()
            update(
                finished ? playback.clip.end : playback.position,
                phase: finished ? .finished : .paused)
        }

        private func release() {
            generation = nil
            clock = nil
            guard let id = lease else { return }
            lease = nil
            output.stop()
            owner.releaseReplay(id)
        }

        private func update(_ position: SourceInterval, phase: ReplayPhase, rate: ReplayRate? = nil)
        {
            // Every input is a validated cursor from this clip or its render clock.
            playback = try! ReplayPlayback(
                clip: playback.clip, position: position, phase: phase, rate: rate ?? playback.rate)
        }
    }

    /// The player is connected at the native file rate. The downstream speed
    /// effect changes elapsed listening time, not the units of the player clock.
    @MainActor final class NativeReplayOutput: ReplayOutput {
        private(set) var engine: AVAudioEngine?
        private var player: AVAudioPlayerNode?
        private var speed: AVAudioUnitVarispeed?
        private var file: AVAudioFile?
        private let offlineFormat: AVAudioFormat?

        init(offlineFormat: AVAudioFormat? = nil) { self.offlineFormat = offlineFormat }

        var isRunning: Bool { engine?.isRunning == true }

        func start(
            asset: ReplayAudioAsset, frame: Int64, count: AVAudioFrameCount, rate: ReplayRate,
            completion: @escaping @MainActor @Sendable () -> Void
        ) throws {
            // A stopped player can still expose the previous render time,
            // and the downstream effect may retain its prior interpolation
            // history. A committed seek starts a fresh render graph.
            stop()
            try prepare(asset, rate: rate)
            guard let player, let file else { throw ReplayError.outputUnavailable }
            // Device playback includes downstream presentation latency.
            // Manual rendering has no playback device and must use the
            // rendered-data callback to observe natural completion.
            player.scheduleSegment(
                file, startingFrame: frame, frameCount: count, at: nil,
                completionCallbackType: offlineFormat == nil ? .dataPlayedBack : .dataRendered
            ) { _ in
                // Never stop the node inside its completion callback.
                Task { @MainActor in completion() }
            }
            try player.playAudio()
        }

        private func prepare(_ asset: ReplayAudioAsset, rate: ReplayRate) throws {
            let file = try AVAudioFile(
                forReading: asset.snapshot.url, commonFormat: .pcmFormatFloat32, interleaved: false)
            let format = file.processingFormat
            guard (1...2).contains(format.channelCount),
                format.sampleRate == asset.recording.clip.source.sampleRate,
                file.length == asset.recording.decoder.fileSampleCount
            else { throw ReplayError.outputUnavailable }
            let engine = AVAudioEngine()
            let player = AVAudioPlayerNode()
            let speed = AVAudioUnitVarispeed()
            engine.attach(player)
            engine.attach(speed)
            try engine.connectNode(player, to: speed, format: format)
            try engine.connectNode(speed, to: engine.mainMixerNode, format: format)
            if let offlineFormat {
                try engine.enableManualRenderingMode(
                    .offline, format: offlineFormat, maximumFrameCount: 4096)
            } else {
                let output = engine.outputNode.outputFormat(forBus: 0)
                guard output.channelCount > 0, output.sampleRate > 0 else {
                    throw ReplayError.outputUnavailable
                }
            }
            speed.rate = Float(rate.rawValue)
            try engine.start()
            self.file = file
            self.player = player
            self.speed = speed
            self.engine = engine
        }

        func setRate(_ rate: ReplayRate) { speed?.rate = Float(rate.rawValue) }

        func time() -> AVAudioTime? {
            guard let player, player.isPlaying, let render = player.lastRenderTime,
                render.isSampleTimeValid
            else { return nil }
            let local = player.playerTime(forNodeTime: render)
            if let local, local.isSampleTimeValid, !local.isHostTimeValid, render.isHostTimeValid {
                return AVAudioTime(
                    hostTime: render.hostTime, sampleTime: local.sampleTime,
                    atRate: local.sampleRate)
            }
            return local
        }

        func stop() {
            player?.stop()
            engine?.stop()
            file?.close()
            player = nil
            speed = nil
            file = nil
            engine = nil
        }
    }
#endif
