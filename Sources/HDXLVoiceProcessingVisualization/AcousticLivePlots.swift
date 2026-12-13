import Foundation
import HDXLVoiceProcessing
import Observation
import SwiftUI

/// Stable for rolling windows. A new series or clock resets local inspection.
struct LiveSeries: Hashable {
    let source: VisualizationSource
    let origin: AnalysisScheduleOrigin?
    let kind: AcousticPlotKind
    let unit: MeasurementUnit
    let profile: ProfileIdentity
    let calibration: ProfileIdentity?

    init(_ data: AcousticPlotData) {
        source = data.timeAxis.source
        kind = data.kind
        unit = data.unit
        profile = data.profile
        calibration = data.calibration
        if case .metric(let first) = data.columns.first {
            origin = first.measurement.id.series.scheduledOrigin
        } else {
            origin = nil
        }
    }
}

struct LivePlotBatch: Sendable {
    let plots: [AcousticPlotData]
    let identity: [LiveSeries]
    let statistics: ResultDeliveryStatistics

    init(_ plots: [AcousticPlotData], statistics: ResultDeliveryStatistics) throws {
        let limits = VisualizationLimits.standard
        guard plots.count <= 4,
            plots.reduce(0, { $0 + $1.columns.count }) <= limits.maximumMeasurements,
            plots.reduce(0, { $0 + $1.retainedScalars }) <= limits.maximumFrameScalars,
            plots.reduce(0, { $0 + $1.boundaries.count + $1.markers.count })
                <= limits.maximumSegments,
            plots.reduce(0, { $0 + $1.metadataBytes }) <= limits.maximumMetadataBytes
        else { throw VisualizationError.capacityExceeded }
        guard plots.allSatisfy({ $0.timeAxis.source == plots.first?.timeAxis.source })
        else { throw VisualizationError.incompatibleSource }
        self.plots = plots
        identity = plots.map(LiveSeries.init)
        self.statistics = statistics
    }

    var status: String {
        guard !plots.isEmpty else { return "No live measurements" }
        if plots.contains(where: {
            $0.columns.isEmpty || $0.display.unavailable > 0 || !$0.boundaries.isEmpty
        }) {
            return "Live history contains missing or unavailable data"
        }
        if plots.contains(where: { $0.display.warnings > 0 }) {
            return "Live history contains warnings"
        }
        return "Live measurements available"
    }

    @concurrent static func prepare<Input: Sendable>(
        _ delivery: ResultDelivery<Input>,
        project: @Sendable (Input) async throws -> [AcousticPlotData]
    ) async throws -> Self {
        try Task.checkCancellation()
        return try await Self(project(delivery.value), statistics: delivery.statistics)
    }
}

struct PlotAnnouncements {
    private var spoken: String?
    private var next: ContinuousClock.Instant?

    mutating func shouldSpeak(_ status: String, at time: ContinuousClock.Instant) -> Bool {
        guard spoken != status, next.map({ time >= $0 }) ?? true else { return false }
        spoken = status
        next = time.advanced(by: .seconds(3))
        return true
    }
}

/// A superseded task can be inside a host call that cannot yet be cancelled.
/// Only the newest replacement waits. The display checks its generation after
/// waking, before starting work or removing an input from its mailbox.
@MainActor private final class LivePlotGate {
    private var busy = false
    private var replacement: AsyncStream<Void>.Continuation?

    func waitIfBusy() async {
        guard busy else { return }
        let (release, signal) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        replacement = signal
        var iterator = release.makeAsyncIterator()
        _ = await iterator.next()
    }

    func begin() { busy = true }

    func finish() {
        busy = false
        cancelWait()
    }

    func cancelWait() {
        replacement?.finish()
        replacement = nil
    }
}

/// Owns no task. A SwiftUI task controls the lifetime of one latest-only
/// subscription, including while waiting for the off-main projection.
@MainActor @Observable final class LivePlotDisplay {
    enum State {
        case inactive, waiting
        case showing(LivePlotBatch)
        case finished, failed
    }

    private(set) var state: State = .inactive
    @ObservationIgnored private var current: UUID?
    @ObservationIgnored private var cancel: (() -> Void)?
    private let acquisition = LivePlotGate()
    private let projection = LivePlotGate()
    @ObservationIgnored var announcementsEnabled = false
    @ObservationIgnored private var announcements = PlotAnnouncements()
    private let now: () -> ContinuousClock.Instant
    private let wait: @MainActor (Duration) async throws -> Void

    init(
        now: @escaping () -> ContinuousClock.Instant = { .now },
        wait: @escaping @MainActor (Duration) async throws -> Void = {
            try await Task.sleep(for: $0)
        }
    ) {
        self.now = now
        self.wait = wait
    }

    func stop() {
        current = nil
        acquisition.cancelWait()
        projection.cancelWait()
        cancel?()
        cancel = nil
        state = .inactive
    }

    func present<Input: Sendable>(
        subscribe:
            @MainActor @Sendable (ResultDeliveryPolicy) async throws -> ResultSubscription<Input>,
        project: @Sendable (Input) async throws -> [AcousticPlotData],
        announce: ((String) -> Void)? = nil
    ) async {
        guard !Task.isCancelled else { return }
        stop()
        let id = UUID()
        current = id
        state = .waiting
        defer {
            if current == id {
                current = nil
                cancel = nil
                if Task.isCancelled { state = .inactive }
            }
        }
        do {
            await acquisition.waitIfBusy()
            guard id == current, !Task.isCancelled else { return }
            let feed: ResultSubscription<Input>
            do {
                acquisition.begin()
                defer { acquisition.finish() }
                feed = try await subscribe(.newest(capacity: 1))
                guard id == current, !Task.isCancelled else {
                    feed.cancel()
                    return
                }
                cancel = { feed.cancel() }
            }
            defer { feed.cancel() }
            guard feed.isLatestOnly else { throw VisualizationError.invalidConfiguration }
            try await withTaskCancellationHandler {
                // Let this slot coalesce while a previous projection finishes.
                // Taking an input any earlier would keep a second stale snapshot.
                await projection.waitIfBusy()
                guard current == id, !Task.isCancelled else { return }
                var iterator = feed.makeAsyncIterator()
                while let delivery = try await iterator.next() {
                    guard current == id, !Task.isCancelled else { return }
                    let batch: LivePlotBatch
                    do {
                        projection.begin()
                        defer { projection.finish() }
                        batch = try await LivePlotBatch.prepare(delivery, project: project)
                    }
                    guard current == id, !Task.isCancelled else { return }
                    state = .showing(batch)
                    if announcementsEnabled, let announce,
                        announcements.shouldSpeak(batch.status, at: now())
                    {
                        announce(batch.status)
                    }
                    // Wait before taking the newest input. After a slow projection
                    // or a stalled UI, never drain a queue of stale frames.
                    try await wait(.milliseconds(100))
                }
                if current == id { state = .finished }
            } onCancel: {
                feed.cancel()
            }
        } catch {
            if current == id { state = Task.isCancelled ? .inactive : .failed }
        }
    }
}

/// A single coalesced feed for up to four simultaneous plots sharing a source.
/// Supply a fresh subscription to a bounded snapshot stream for each appearance.
/// Pass false when a retained tab or panel is hidden. Keep the view's identity
/// stable and change `feedRevision` to replace its feed or projection. Only the
/// host owns capture and upstream publishing.
public struct AcousticLivePlots<Snapshot: Sendable>: View {
    private let visible: Bool
    private let feedRevision: UInt64
    private let announceStatus: Bool
    private let subscribe:
        @MainActor @Sendable (ResultDeliveryPolicy) async throws -> ResultSubscription<Snapshot>
    private let prepare: @Sendable (Snapshot) throws -> [AcousticPlotData]
    @Environment(\.scenePhase) private var phase
    @State private var display = LivePlotDisplay()

    /// The projection runs off the main actor, at most ten times a second.
    /// Use bounded snapshots. Do not capture an unbounded history in either closure.
    public init(
        visible: Bool, feedRevision: UInt64 = 0, announceStatus: Bool = false,
        subscribe:
            @escaping @MainActor @Sendable (ResultDeliveryPolicy) async throws ->
            ResultSubscription<Snapshot>,
        prepare: @escaping @Sendable (Snapshot) throws -> [AcousticPlotData]
    ) {
        self.visible = visible
        self.feedRevision = feedRevision
        self.announceStatus = announceStatus
        self.subscribe = subscribe
        self.prepare = prepare
    }

    public var body: some View {
        let active = visible && phase == .active
        VStack(alignment: .leading) {
            switch display.state {
            case .inactive: Text("Live plots paused")
            case .waiting: Text("Waiting for live measurements")
            case .finished: Text("Live measurements ended")
            case .failed:
                Label("Live measurements unavailable", systemImage: "exclamationmark.triangle")
            case .showing(let batch):
                LivePlotGroup(batch: batch).id(batch.identity)
            }
        }
        .onChange(of: announceStatus, initial: true) { _, enabled in
            display.announcementsEnabled = enabled
        }
        .task(id: active ? feedRevision : nil) {
            guard !Task.isCancelled else { return }
            guard active else {
                display.stop()
                return
            }
            await display.present(subscribe: subscribe, project: prepare) { status in
                AccessibilityNotification.Announcement(status).post()
            }
        }
        .onDisappear { display.stop() }
    }
}

struct LivePlotGroup: View {
    let batch: LivePlotBatch
    @State private var selection: VisualizationSelection?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(batch.status).font(.headline)
            Text("Display up to 10 Hz · \(batch.statistics.coalesced) display updates coalesced")
                .font(.caption)
            ForEach(batch.plots.indices, id: \.self) { index in
                AcousticPlotView(batch.plots[index], selection: $selection)
            }
        }
    }
}
