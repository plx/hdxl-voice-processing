import Foundation
import HDXLVoiceProcessing
import HDXLVoiceProcessingAudio
import HDXLVoiceProcessingVisualization
import Observation

@MainActor
final class Pair {
    let a: Recording
    let b: Recording?
    let workspace: ReplayWorkspace
    private let primary: ReplayPlayer
    private let secondary: ReplayPlayer?

    init(a: Recording, b: Recording?, audio: AudioPolicy) throws {
        self.a = a
        self.b = b
        if let b {
            workspace = try ReplayWorkspace(
                primary: a.overview, secondary: b.overview,
                alignment: a.asset === b.asset ? .sharedSource : .elapsed)
        } else {
            workspace = ReplayWorkspace(primary: a.overview)
        }
        primary = ReplayPlayer(asset: a.asset, owner: audio)
        secondary = b.map { ReplayPlayer(asset: $0.asset, owner: audio) }
    }

    func send(_ side: ReplaySide, _ command: ReplayCommand) throws -> ReplayPlayback {
        guard let player = side == .primary ? primary : secondary else {
            throw ReplayError.invalidClip
        }
        do {
            return try player.send(command)
        } catch {
            workspace.observe(player.playback, on: side)
            throw error
        }
    }

    func pause() {
        let side = workspace.active
        if let updated = try? send(side, .pause) { workspace.observe(updated, on: side) }
    }

    func refresh() {
        workspace.refreshPlayback(visible: true) { side in
            if side == .secondary, let secondary { return secondary.observe() }
            return primary.observe()
        }
    }
}

/// Stage imports before replacing a working pair. On every recipe change the
/// lanes discard old values first. The request ID and task cancellation both
/// have to agree before a completed analysis can become visible.
@MainActor @Observable
final class Recordings {
    let audio: AudioPolicy
    let worker: FileWorker
    private(set) var pair: Pair?
    private(set) var measure: Measure = .cpps
    private(set) var preview = false
    private(set) var alternate = false
    private(set) var activity: String?
    private(set) var message: String?
    @ObservationIgnored private(set) var task: Task<Void, Never>?

    init(audio: AudioPolicy, worker: FileWorker) {
        self.audio = audio
        self.worker = worker
    }

    func demos() {
        load { [worker] in try await worker.demoPair() }
    }

    func open(_ url: URL, on side: ReplaySide) {
        let previous = pair
        load { [worker] in
            let take = try await worker.open(url)
            if side == .primary { return (take, previous?.b) }
            guard let a = previous?.a else { throw ReplayError.invalidClip }
            return (a, take)
        }
    }

    func forget() {
        cancel()
        pair?.pause()
        pair = nil
        alternate = false
        message = nil
    }

    func duplicate() {
        guard let a = pair?.a else { return }
        load { (a, a) }
    }

    func solo() {
        guard let a = pair?.a else { return }
        load { (a, nil) }
    }

    private func load(_ operation: @escaping @MainActor () async throws -> (Recording, Recording?))
    {
        cancel()
        pair?.pause()
        activity = "Preparing waveforms…"
        message = nil
        task = Task { [weak self] in
            do {
                let (a, b) = try await operation()
                guard let self, !Task.isCancelled else { return }
                let next = try Pair(a: a, b: b, audio: audio)
                pair?.pause()
                pair = next
                if let requests = prepare(next, measure, preview, a.asset === b?.asset) {
                    await analyze(next, requests: requests)
                }
            } catch {
                guard let self, !Task.isCancelled else { return }
                message =
                    "Couldn’t open this file. Choose a mono PCM WAV, 16–48 kHz, up to 10 seconds and 4 MiB. Any previous takes are unchanged."
                activity = nil
            }
        }
    }

    func change(to newMeasure: Measure, preview usePreview: Bool, alternate: Bool = false) {
        guard let pair else { return }
        cancel()
        guard let requests = prepare(pair, newMeasure, usePreview, alternate) else { return }
        task = Task { [weak self] in
            guard !Task.isCancelled else { return }
            await self?.analyze(pair, requests: requests)
        }
    }

    private typealias Requests = (ReplayRequest, ReplayRequest?)

    private func prepare(_ pair: Pair, _ metric: Measure, _ usePreview: Bool, _ compare: Bool)
        -> Requests?
    {
        let lanes = pair.workspace
        let different = metric.isCepstral && compare && pair.b != nil
        do {
            let a = try metric.recipe(for: pair.a.asset.recording, preview: usePreview)
            let b = try pair.b.map {
                try metric.recipe(
                    for: $0.asset.recording, preview: different ? !usePreview : usePreview)
            }
            let first = try lanes.primary.begin(a)
            let second = try b.flatMap { try lanes.secondary?.begin($0) }
            measure = metric
            preview = usePreview
            alternate = different
            message = nil
            activity = "Analyzing \(metric.rawValue)…"
            return (first, second)
        } catch {
            clearPending()
            activity = nil
            message = "This profile doesn’t support the source format. Choose a different measure."
            return nil
        }
    }

    private func analyze(_ pair: Pair, requests: Requests) async {
        let lanes = pair.workspace
        let (first, second) = requests
        defer { if !Task.isCancelled { activity = nil } }
        do {
            let a = try await worker.analyze(pair.a, first)
            let b: ReplayTrack?
            if let take = pair.b, let second {
                b = try await worker.analyze(take, second)
            } else {
                b = nil
            }
            try Task.checkCancellation()
            try lanes.primary.publish(a)
            if let b { try lanes.secondary?.publish(b) }
            if a.analysis.frames.isEmpty || b?.analysis.frames.isEmpty == true {
                message =
                    "Too little support for a frame on at least one take. Try a longer file or a different measure."
            }
        } catch {
            guard !Task.isCancelled else { return }
            clearPending()
            message =
                "Analysis unavailable for this interval or profile. Try a longer recording or a different measure."
        }
    }

    private func clearPending() {
        if let lane = pair?.workspace.primary, let id = lane.pending { lane.cancel(id) }
        if let lane = pair?.workspace.secondary, let id = lane.pending { lane.cancel(id) }
    }

    func cancel() {
        task?.cancel()
        task = nil
        clearPending()
        if activity != nil { message = "Processing cancelled. Run analysis again when ready." }
        activity = nil
    }
}
