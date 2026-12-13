import Foundation
import HDXLVoiceProcessing
import SwiftUI
import Testing

@testable import HDXLVoiceProcessingVisualization

@MainActor private final class PlotSource {
    let publisher: BoundedResultPublisher<Int>
    init() throws { publisher = try BoundedResultPublisher(maximumSubscribers: 1) }
    var feed: ResultSubscription<Int>?
    var pending: CheckedContinuation<Void, Never>?
    var requests = 0
    var projected: [Int] = []

    func project(_ value: Int) async -> [AcousticPlotData] {
        projected.append(value)
        if value == 1 { await withCheckedContinuation { pending = $0 } }
        return []
    }

    func subscribe(_ policy: ResultDeliveryPolicy) throws -> ResultSubscription<Int> {
        requests += 1
        let next = try publisher.subscribe(policy)
        feed = next
        return next
    }

    func waitFor(_ predicate: () -> Bool) async throws {
        let limit = ContinuousClock.now.advanced(by: .seconds(10))
        while !predicate() && ContinuousClock.now < limit {
            try await Task.sleep(for: .milliseconds(5))
        }
        try #require(predicate())
    }
}

@Suite struct LivePlotTests {
    @Test @MainActor func oneFeedCoalescesBeforePreparingSimultaneousLanesAndReleasesOnStop()
        async throws
    {
        let fixture = try AcousticPlotPrimaryTests.fixture.get()
        let lanes = try [fixture.waveform(), fixture.metric(.rms, algorithm: .levels)]
        let source = try PlotSource()
        let start = ContinuousClock.now
        var now = start
        var waits: [Duration] = []
        let display = LivePlotDisplay(
            now: { now },
            wait: { duration in
                waits.append(duration)
                now = now.advanced(by: duration)
            })
        display.announcementsEnabled = true
        var updates: [ContinuousClock.Instant] = []
        let trials = 10_000
        let task = Task {
            await display.present(
                subscribe: { policy in
                    let feed = try source.subscribe(policy)
                    for index in 1...trials { source.publisher.publish(index) }
                    return feed
                },
                project: { index in index == trials ? [] : lanes },
                announce: { _ in updates.append(now) })
        }
        defer { task.cancel() }
        try await source.waitFor { source.feed != nil }
        let feed = try #require(source.feed)
        try await source.waitFor {
            if case .showing(let batch) = display.state { return batch.plots.isEmpty }
            return false
        }
        #expect(waits == [.milliseconds(100)])
        #expect(now == start.advanced(by: .milliseconds(100)))
        source.publisher.publish(trials + 1)
        try await source.waitFor {
            if case .showing(let batch) = display.state {
                return batch.statistics.accepted == UInt64(trials + 1)
            }
            return false
        }
        guard case .showing(let current) = display.state else {
            Issue.record("The coalesced update must be visible")
            return
        }
        #expect(current.plots.count == 2)
        #expect(current.statistics.highWater == 1)
        #expect(current.statistics.delivered == 2)
        #expect(current.statistics.coalesced == UInt64(trials - 1))
        #expect(current.statistics.rejected == 0)
        #expect(source.publisher.activeSubscriberCount == 1)
        #expect(waits == [.milliseconds(100), .milliseconds(100)])
        #expect(now == start.advanced(by: .milliseconds(200)))
        #expect(updates == [start])
        display.stop()
        await task.value
        #expect(source.publisher.activeSubscriberCount == 0 && feed.statistics.buffered == 0)
        guard case .inactive = display.state else {
            Issue.record("The hidden display retained a batch")
            return
        }
        // Re-entering a tab creates a new subscription with no replay.
        source.feed = nil
        let resumed = Task {
            await display.present(subscribe: { try source.subscribe($0) }, project: { _ in lanes })
        }
        defer { resumed.cancel() }
        try await source.waitFor { source.feed != nil }
        #expect(source.feed?.statistics.accepted == 0)
        resumed.cancel()
        await resumed.value
        #expect(source.publisher.activeSubscriberCount == 0)
        guard case .inactive = display.state else {
            Issue.record("Leaked a resumed feed")
            return
        }
    }

    @Test @MainActor func aPendingAcquisitionReleasesItsSlotBeforeReplacement() async throws {
        let source = try PlotSource()
        let display = LivePlotDisplay()
        let old = Task {
            await display.present(
                subscribe: { policy in
                    let reserved = try source.subscribe(policy)
                    await withCheckedContinuation { source.pending = $0 }
                    return reserved
                }, project: { _ in [] })
        }
        defer {
            source.pending?.resume()
            old.cancel()
        }
        try await source.waitFor { source.pending != nil }
        let reserved = try #require(source.feed)
        display.stop()
        old.cancel()
        let fresh = Task {
            await display.present(subscribe: { try source.subscribe($0) }, project: { _ in [] })
        }
        defer { fresh.cancel() }
        try await source.waitFor {
            switch display.state {
            case .inactive: false
            default: true
            }
        }
        #expect(source.requests == 1 && source.publisher.activeSubscriberCount == 1)
        source.pending?.resume()
        source.pending = nil
        await old.value
        try await source.waitFor { source.requests == 2 }
        #expect(reserved.termination != nil)
        #expect(source.publisher.activeSubscriberCount == 1)
        source.publisher.publish(42)
        try await source.waitFor {
            if case .showing = display.state { return true }
            return false
        }
        display.stop()
        await fresh.value
        #expect(source.publisher.activeSubscriberCount == 0)
    }

    @Test @MainActor func replacementsCoalesceUntilTheFirstProjectionReturns() async throws {
        let source = try PlotSource()
        let display = LivePlotDisplay(wait: { _ in })
        @MainActor func start() -> Task<Void, Never> {
            Task {
                await display.present(
                    subscribe: { try source.subscribe($0) },
                    project: { await source.project($0) })
            }
        }
        let first = start()
        defer {
            source.pending?.resume()
            first.cancel()
        }
        try await source.waitFor { source.requests == 1 }
        source.publisher.publish(1)
        try await source.waitFor { source.pending != nil }
        var previous: Task<Void, Never>?
        defer { previous?.cancel() }
        for request in 2...5 {
            let old = previous
            display.stop()
            previous = start()
            try await source.waitFor { source.requests == request }
            await old?.value
            let feed = try #require(source.feed)
            for item in 1...100 { source.publisher.publish(request * 100 + item) }
            #expect(source.publisher.activeSubscriberCount == 1)
            #expect(feed.statistics.buffered == 1 && feed.statistics.coalesced == 99)
            #expect(feed.statistics.delivered == 0)
            #expect(source.projected == [1])
        }
        source.pending?.resume()
        source.pending = nil
        await first.value
        try await source.waitFor {
            if case .showing = display.state { return true }
            return false
        }
        #expect(source.projected == [1, 600])
        #expect(source.feed?.statistics.delivered == 1)
        display.stop()
        await previous?.value
        #expect(source.publisher.activeSubscriberCount == 0)
    }

    @Test @MainActor func changingSpokenStatusPreservesAnIdleFeedAndItsBatch() async throws {
        let fixture = try AcousticPlotPrimaryTests.fixture.get()
        let wave = try fixture.waveform()
        let display = LivePlotDisplay(wait: { _ in })
        let source = try PlotSource()
        var spoken: [String] = []
        let task = Task {
            await display.present(
                subscribe: { try source.subscribe($0) },
                project: { $0 == 1 ? [wave] : [] }, announce: { spoken.append($0) })
        }
        defer { task.cancel() }
        try await source.waitFor { source.feed != nil }
        source.publisher.publish(1)
        try await source.waitFor {
            if case .showing = display.state { return true }
            return false
        }
        #expect(spoken.isEmpty)
        display.announcementsEnabled = true
        guard case .showing(let batch) = display.state else {
            Issue.record("Lost idle history")
            return
        }
        #expect(batch.plots.count == 1 && batch.plots.first?.columns == wave.columns)
        source.publisher.publish(2)
        try await source.waitFor { !spoken.isEmpty }
        #expect(spoken == ["No live measurements"])
        display.announcementsEnabled = false
        #expect(source.requests == 1 && source.publisher.activeSubscriberCount == 1)
        display.stop()
        await task.value
    }

    @Test @MainActor func aSupersededConsumerCannotClearItsReplacement() async throws {
        let source = try PlotSource()
        let display = LivePlotDisplay()
        let old = Task {
            await display.present(subscribe: { try source.subscribe($0) }, project: { _ in [] })
        }
        defer { old.cancel() }
        try await source.waitFor { source.feed != nil }
        let feed = try #require(source.feed)
        let fresh = Task {
            await display.present(subscribe: { try source.subscribe($0) }, project: { _ in [] })
        }
        defer { fresh.cancel() }
        try await source.waitFor { feed.termination != nil }
        await old.value
        source.publisher.publish(12)
        try await source.waitFor {
            if case .showing = display.state { return true }
            return false
        }
        source.publisher.finish()
        await fresh.value
        guard case .finished = display.state else {
            Issue.record("Lost the new feed")
            return
        }
    }

    @Test @MainActor func wrongMailboxOrProjectionFailureEndsTheFeed() async throws {
        for policy in [
            ResultDeliveryPolicy.newest(capacity: 2), .failOnOverflow(capacity: 1),
            .newest(capacity: 1),
        ] {
            let display = LivePlotDisplay()
            let source = try PlotSource()
            await display.present(
                subscribe: { requested in
                    #expect(requested == .newest(capacity: 1))
                    let subscription = try source.subscribe(policy)
                    source.publisher.publish(1)
                    source.publisher.finish()
                    return subscription
                },
                project: { _ in
                    #expect(policy == .newest(capacity: 1))
                    throw VisualizationError.invalidConfiguration
                })
            guard case .failed = display.state else {
                Issue.record("Expected visible failure")
                return
            }
            #expect(source.feed?.statistics.buffered == 0)
        }
    }

    @Test func announcementsAreOptInStatusChangesWithACooldown() {
        var gate = PlotAnnouncements()
        let now = ContinuousClock.now
        let changes = [
            gate.shouldSpeak("Available", at: now),
            gate.shouldSpeak("Missing", at: now.advanced(by: .seconds(2))),
            gate.shouldSpeak("Missing", at: now.advanced(by: .seconds(3))),
            gate.shouldSpeak("Missing", at: now.advanced(by: .seconds(12))),
            gate.shouldSpeak("Available", at: now.advanced(by: .seconds(13))),
        ]
        #expect(changes == [true, false, true, false, true])
    }

    @Test @MainActor func simultaneousPlotsShareOneHistoryBudgetAndOneSource() async throws {
        let publisher = try BoundedResultPublisher<Int>()
        let feed = try publisher.subscribe()
        let fixture = try AcousticPlotPrimaryTests.fixture.get()
        let wave = try fixture.waveform()
        let data = try AcousticPlotData(
            metric: visualizationSnapshot(), axis: .init(origin: visualizationSource(100, 0)))
        #expect(throws: VisualizationError.incompatibleSource) {
            try LivePlotBatch([wave, data], statistics: feed.statistics)
        }
        #expect(throws: VisualizationError.capacityExceeded) {
            try LivePlotBatch(Array(repeating: wave, count: 5), statistics: feed.statistics)
        }
        let dense = try plotTestWaveform(count: 131_073)
        #expect(throws: VisualizationError.capacityExceeded) {
            try LivePlotBatch([dense, dense], statistics: feed.statistics)
        }
        let batch = try LivePlotBatch(
            [wave, fixture.metric(.rms, algorithm: .levels)], statistics: feed.statistics)
        for width in [350, 800] {
            let view = LivePlotGroup(batch: batch)
                .environment(\.colorScheme, .dark)
                .environment(\.dynamicTypeSize, width == 350 ? .accessibility2 : .large)
                .frame(width: CGFloat(width)).fixedSize(horizontal: false, vertical: true)
            let image = try #require(ImageRenderer(content: view).cgImage)
            #expect(image.width == width && image.height > 600)
        }
    }
}

func plotTestWaveform(count: Int) throws -> AcousticPlotData {
    let source = try visualizationSource((1 << 54) + 123, Int64(count))
    var samples = [Double](repeating: 0, count: count)
    samples[count / 2 - 1] = 0.9
    samples[count / 2] = -0.85
    samples[count - 1] = 0.75
    let wave = try VisualizationFrameSnapshot(
        waveform: samples, source: source, profile: visualizationProfile().identity(),
        stage: .init(name: "synthetic-mono-pcm", version: 1))
    return try AcousticPlotData(
        waveform: wave, axis: .init(origin: visualizationSource(source.startSample, 0)))
}
