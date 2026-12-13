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
        guard beginOperation() else { return }
        pair?.pause()
        activity = "Preparing waveforms…"
        message = nil
        task = worker.operations.submit { [weak self] in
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

    /// Check admission before mutating either lane. Preparation and submission
    /// share this MainActor turn, so no other job can take the available slot.
    private func beginOperation() -> Bool {
        guard !worker.operations.closed else { return false }
        cancel()
        guard worker.operations.acceptsWork else {
            message = FileOperations.busy
            return false
        }
        return true
    }

    func change(to newMeasure: Measure, preview usePreview: Bool, alternate: Bool = false) {
        guard let pair, beginOperation() else { return }
        guard let requests = prepare(pair, newMeasure, usePreview, alternate) else { return }
        task = worker.operations.submit { [weak self] in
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
        var notices: [String] = []
        if let notice = await analyze(pair.a, first, in: lanes.primary, label: "A") {
            notices.append(notice)
        }
        if !Task.isCancelled, let take = pair.b, let second, let lane = lanes.secondary,
            let notice = await analyze(take, second, in: lane, label: "B")
        {
            notices.append(notice)
        }
        guard !Task.isCancelled else { return }
        message = notices.isEmpty ? nil : notices.joined(separator: " ")
        activity = nil
    }

    /// Publish each take as soon as it is ready. An unavailable lane has no
    /// summary, so the workspace withholds comparison but keeps the other track.
    private func analyze(
        _ take: Recording, _ request: ReplayRequest, in lane: ReplayLane, label: String
    ) async -> String? {
        guard !Task.isCancelled, lane.pending == request else { return nil }
        do {
            let track = try await worker.analyze(take, request)
            guard !Task.isCancelled, try lane.publish(track) else { return nil }
            return track.analysis.frames.isEmpty
                ? "Take \(label) has too little support for a frame. Try a longer file or another measure."
                : nil
        } catch {
            guard !Task.isCancelled, lane.pending == request else { return nil }
            lane.cancel(request)
            return
                "Take \(label) analysis unavailable. Check the interval or try a different measure."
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
