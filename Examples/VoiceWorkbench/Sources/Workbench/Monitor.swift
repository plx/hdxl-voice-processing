import AVFoundation
import Foundation
import HDXLVoiceProcessing
import HDXLVoiceProcessingAudio
import HDXLVoiceProcessingVisualization
import Observation

/// One continuity region. No PCM, file names or route observations.
struct LiveWindow: Sendable {
    let profile: AnalysisScheduleProfile
    private(set) var frames: [ScheduledFrame] = []

    mutating func append(_ frame: ScheduledFrame) {
        if let last = frames.last, last.origin != frame.origin { frames.removeAll() }
        if frames.count == 360 { frames.removeFirst(30) }
        frames.append(frame)
    }

    func plots() throws -> [AcousticPlotData] {
        guard let first = frames.first else { return [] }
        let axis = try VisualizationTimeAxis(origin: first.origin.source)
        let settings = try VisualizationProfileSnapshot(profile)
        let paths: [(ScheduledAlgorithm, ScheduledMetric)] = [
            (.cpps, .cpps), (.yin, .fundamentalFrequency), (.levels, .levelDBFS),
        ]
        return try paths.compactMap { algorithm, metric in
            let points = try frames.filter { $0.algorithm == algorithm }
                .map { try VisualizationMeasurement($0, metric: metric) }
            guard let series = points.first?.id.series else { return nil }
            return try AcousticPlotData(
                metric: VisualizationMetricSnapshot(series: series, measurements: points),
                axis: axis, recipe: settings)
        }
    }
}

/// Lifecycle events arrive on the control actor after the package worker.
/// Publish a bounded history at most every 100 ms, plus immediate clears.
@MainActor
final class LiveFeed {
    let publisher: BoundedResultPublisher<LiveWindow>
    private var window: LiveWindow
    private var next: ContinuousClock.Instant?

    init(profile: AnalysisScheduleProfile) throws {
        window = LiveWindow(profile: profile)
        publisher = try BoundedResultPublisher(maximumSubscribers: 2, replayLatest: true)
    }

    func clear() {
        window = LiveWindow(profile: window.profile)
        next = nil
        publisher.publish(window)
    }

    func receive(_ frame: ScheduledFrame, now: ContinuousClock.Instant = .now) -> Bool {
        window.append(frame)
        if let next, next > now { return false }
        publisher.publish(window)
        next = now.advanced(by: .milliseconds(100))
        return true
    }
}

enum InputStatus {
    case message(String)
    case permissionIssue(MicrophoneAuthorization)

    var title: String {
        switch self {
        case .message(let text): text
        case .permissionIssue(.denied): "Microphone start denied"
        case .permissionIssue(.restricted): "Microphone restricted"
        case .permissionIssue: "Microphone off"
        }
    }

    static func permission(_ permission: MicrophoneAuthorization) -> String {
        switch permission {
        case .authorized: "Microphone access granted"
        case .denied:
            "Microphone access denied. Allow Voice Workbench in Privacy & Security, or explore Recordings."
        case .restricted: "Microphone access is restricted on this device. Use Recordings."
        case .undetermined: "Enable the microphone, then choose Start to request access."
        case .unavailable: "Microphone access is unavailable. Use Recordings."
        }
    }

    static func issue(_ error: any Error) -> Self {
        if let failure = error as? CaptureLifecycleFailure {
            switch failure.reason {
            case .capture(let problem), .ios(.integration(let problem)): return issue(problem)
            case .ios(.configurationChanged):
                return .message("The input changed during setup. Check the route and start again.")
            case .unexpectedCaptureEnd:
                return .message("Input ended unexpectedly. Check the route and start again.")
            default:
                return .message(
                    "Capture failed during \(failure.stage.rawValue). Check the input and try again."
                )
            }
        }
        switch error as? CaptureIntegrationError {
        case .inputUnavailable, .inputUnknown:
            return .message("No usable input. Connect or select a microphone and start again.")
        case .permissionDenied: return .permissionIssue(.denied)
        case .permissionRestricted: return .permissionIssue(.restricted)
        default:
            return .message(
                "Couldn’t start this input. Check its availability and format, then try again.")
        }
    }

    static func stopped(change: CaptureLifecycleChange, loss: Bool, requested: Bool) -> String {
        let reason: String
        switch change {
        case .explicitStop:
            reason = requested ? "Microphone stopped." : "Input stopped unexpectedly."
        case .interruption:
            reason = "Audio was interrupted. Start again after the interruption ends."
        case .enteredBackground: reason = "Stopped in the background. Start again when ready."
        case .mediaServicesLost, .mediaServicesReset:
            reason = "Audio services changed. Check the input and start again."
        default: reason = "The audio configuration changed. Check your route and start again."
        }
        return loss ? reason + " Some input was lost." : reason
    }
}

@MainActor @Observable
final class Monitor {
    let audio: AudioPolicy
    var diagnostics: RuntimeDiagnosticMode = .disabled
    private var state = InputStatus.message("Microphone off")
    var status: String { state.title }
    private(set) var permission = MicrophoneAuthorization.undetermined
    private(set) var feed: LiveFeed?
    private(set) var profile: AnalysisScheduleProfile?
    private(set) var report: CaptureResultSnapshot?
    private(set) var stopping = false
    private(set) var awaitingPermission = false
    @ObservationIgnored private var owner: CaptureLifecycle?
    @ObservationIgnored private(set) var task: Task<Void, Never>?
    typealias Authorization = @MainActor () async throws -> MicrophoneAuthorization
    private let authorize: Authorization

    private let reader: any MicrophoneAuthorizationProviding

    init(
        audio: AudioPolicy, reader: any MicrophoneAuthorizationProviding,
        authorize: @escaping Authorization = Monitor.requestAccess
    ) {
        self.audio = audio
        self.reader = reader
        self.authorize = authorize
    }

    func refreshPermission() {
        permission = reader.microphoneAuthorization()
        if case .permissionIssue(let previous) = state, previous != permission {
            state = .message("Microphone off")
        }
    }

    // guide: permission
    private static func requestAccess() async -> MicrophoneAuthorization {
        if SystemMicrophoneAuthorization().microphoneAuthorization() == .undetermined {
            #if os(iOS)
                _ = await AVAudioApplication.requestRecordPermission()
            #else
                _ = await AVCaptureDevice.requestAccess(for: .audio)
            #endif
        }
        return SystemMicrophoneAuthorization().microphoneAuthorization()
    }
    // end-guide

    /// Only the explicit Start microphone action can reserve input.
    func start() {
        guard task == nil else { return }
        do { try audio.reserveInput() } catch {
            state = .message("Audio is busy. Pause playback or wait for cleanup.")
            return
        }
        report = nil
        profile = nil
        state = .message("Checking microphone access…")
        awaitingPermission = true
        task = Task { await run() }
    }

    func stop(background: Bool = false) {
        guard let task else { return }
        stopping = true
        state = .message("Stopping microphone…")
        if background { owner?.enteredBackground() } else { owner?.stop() }
        task.cancel()
    }

    private func run() async {
        // guide: owner
        let (events, terminal) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let capture = CaptureLifecycle(diagnostics: diagnostics) { [weak self] event in
            self?.receive(event)
            if case .completed = event { terminal.finish() }
        }
        owner = capture
        // end-guide
        var problem: InputStatus?
        do {
            // guide: intent
            try Task.checkCancellation()
            let intent = try capture.prepareStart()
            let access = try await authorize()
            awaitingPermission = false
            permission = access
            try Task.checkCancellation()
            guard access == .authorized else {
                problem = .permissionIssue(access)
                throw CancellationError()
            }
            guard audio.active else {
                problem = .message("Start again with this window active.")
                throw CancellationError()
            }
            // end-guide
            state = .message("Preparing the input and analysis worker…")
            // guide: start
            let lease = try await audio.activateInput()
            try Task.checkCancellation()
            try await capture.start(
                intent: intent,
                request: CaptureRequest(
                    channelSelection: .arithmeticMean, processing: .measurement),
                buffering: CaptureBuffering(), workerLimits: CaptureLifecycleWorkerLimits(),
                lease: lease, analysis: Settings.live)
            // No polling task or unbounded event queue. Finish also covers
            // a stop while awaiting permission, activation or driver startup.
            for await _ in events {}
            // end-guide
        } catch {
            if problem == nil && !Task.isCancelled { problem = InputStatus.issue(error) }
        }
        // guide: finish
        awaitingPermission = false
        let completion = await capture.finish()
        let final = capture.latestResultSnapshot
        report = final
        feed?.publisher.finish()
        feed = nil
        owner = nil
        await audio.releaseInput()
        // end-guide
        if let failure = completion.failures.first {
            problem = InputStatus.issue(failure)
        }
        if case .permissionIssue(let value) = problem { permission = value }
        state =
            problem
            ?? .message(
                InputStatus.stopped(
                    change: completion.change, loss: final.hasReportedAcquisitionLoss,
                    requested: stopping))
        stopping = false
        task = nil
    }

    private func receive(_ event: CaptureLifecycleEvent) {
        // guide: events
        switch event {
        case .configured(let config):
            profile = config.analysis
            feed = try? LiveFeed(profile: config.analysis)
            state = .message("Listening · waiting for supported frames")
        case .analysis(.frame(let value)):
            if feed?.receive(value.frame) == true {
                report = owner?.latestResultSnapshot
                state = .message("Listening · streaming preview")
            }
        case .analysis(.gap), .analysis(.reset), .discontinuity:
            feed?.clear()
            report = owner?.latestResultSnapshot
        default: break
        }
        // end-guide
    }
}
