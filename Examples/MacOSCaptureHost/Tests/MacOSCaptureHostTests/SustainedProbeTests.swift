import Foundation
import HDXLVoiceProcessing
import HDXLVoiceProcessingAudio
import XCTest
import os

#if os(macOS)
    @testable import MacOSCaptureHost
#else
    @testable import IOSCaptureHost
#endif

final class SustainedProbeTests: XCTestCase {
    private func replay(_ name: String, mode: String = "disabled", overflow: Bool = false) throws
        -> SustainedSeries
    {
        let plan = try SustainedPlan(["replay", name, "1", "48000", mode])
        let transfer = try plan.replayTransfer()
        let worker = try SustainedWorker(
            plan: plan, transfer: transfer, start: uptimeNS(),
            series: SustainedSeries())
        let signal = plan.signal()
        let count = overflow ? 20 : 100
        for i in 0..<count {
            let result = signal.withUnsafeBytes { samples in
                transfer.offerInterleaved(
                    UnsafeRawBufferPointer(rebasing: samples[(i * 1920)..<((i + 1) * 1920)]),
                    frameCount: 480, sourceStartSample: Int64(i * 480),
                    configurationToken: transfer.configuration.captureToken)
            }
            if overflow && i >= 16 {
                guard result == .droppedCapacity else { throw SustainedError.transfer }
            } else {
                guard case .accepted = result else { throw SustainedError.transfer }
            }
            if !overflow {
                guard try worker.next() == .delivered else { throw SustainedError.incomplete }
            }
        }
        transfer.close()
        while try worker.next() == .delivered {}
        let queue = try SustainedQueue(transfer)
        guard queue.accepted == worker.series.blocks, queue.admitted == count,
            queue.droppedFrames == (overflow ? 1920 : 0)
        else { throw SustainedError.incomplete }
        XCTAssertEqual(
            SustainedReport.failed(
                queue, series: worker.series, plan: plan, activeNS: 1_000_000_000), overflow)
        return worker.series
    }

    func testSustainedProfilesAndOverflow() throws {
        for args in [
            ["idle", "cpps", "2", "48000", "disabled"],
            ["capture", "core", "2", "48000", "disabled"],
            ["live", "none", "1", "44100", "sampled"],
            ["replay", "cpps", "1801", "48000", "detailed"],
            ["replay", "full", "1", "16000", "disabled"],
            ["live", "full", "0", "48000", "disabled"],
            ["idle", "none", "2", "44100", "sampled"], ["replay", "core", "2", "44100", "unknown"],
        ] {
            XCTAssertThrowsError(try SustainedPlan(args))
        }
        for (name, lanes) in [
            ("cpps", ["cpps"]), ("core", ["cpps", "levels", "yin"]),
            ("full", ["cpps", "hnr", "levels", "swipePrime", "yin"]),
        ] {
            let report = try replay(name)
            XCTAssertEqual(report.lanes.keys.sorted(), lanes)
            XCTAssertTrue(
                report.lanes.values.allSatisfy { $0.available > 0 && $0.firstValidNS != nil })
            XCTAssertEqual(report.frames, 48000)
            XCTAssertEqual(report.processingNS.count, 100)
            XCTAssertEqual(report.sizes, [Int64](repeating: 480, count: 100))
            // No host anchors in this unpaced fixture. A zero age would be false.
            XCTAssertTrue(report.cppsAgeNS.isEmpty)
            XCTAssertEqual(report.missingAges, report.lanes["cpps"]?.available)
        }
        // A synthetic native-sized stereo block ends one frame before a hop
        // boundary. Check the emitted unavailable tails at both rates.
        for rate in [44100, 48000] {
            let live = try SustainedPlan(["live", "full", "1", String(rate), "disabled"])
            let format = try PCMFormat(sampleRate: Double(rate), channelCount: 2)
            let transfer = try PCMTransfer(
                configuration: PCMTransferConfiguration(
                    format: format, epoch: StreamEpoch(streamID: UUID()),
                    maximumFramesPerChunk: 32768, slotCount: 16))
            let worker = try SustainedWorker(
                plan: live, transfer: transfer, start: uptimeNS(), series: SustainedSeries())
            let encoded = try XCTUnwrap(worker.series.liveProfileJSON)
            let profile = try JSONDecoder().decode(
                AnalysisScheduleProfile.self, from: Data(encoded.utf8))
            XCTAssertEqual(try profile.identity().sha256, worker.profileID)
            XCTAssertEqual(profile.inputFormat, format)
            let frames = rate / 5 - 1
            let stereo = live.signal().prefix(frames).flatMap { [$0, $0] }
            let offer = stereo.withUnsafeBytes {
                transfer.offerInterleaved(
                    $0, frameCount: UInt32(frames), sourceStartSample: 0,
                    configurationToken: transfer.configuration.captureToken)
            }
            guard case .accepted = offer else { throw SustainedError.transfer }
            transfer.close()
            while try worker.next() == .delivered {}
            XCTAssertEqual(
                worker.series.lanes.mapValues { $0.emitted },
                [
                    "levels": 19, "yin": 17, "cpps": 11, "hnr": 9,
                    "swipePrime": rate == 44100 ? 3 : 4,
                ])
        }
        let gap = try replay("cpps", overflow: true)
        XCTAssertEqual(gap.knownGapFrames, 1920)
        XCTAssertEqual(gap.blocks, 16)
        XCTAssertEqual(gap.frames, 7680)
    }

    @MainActor func testPacedReplayAndCancellationWithoutMicrophone() async throws {
        func unexpectedInput() throws -> SustainedInput {
            XCTFail("Synthetic trial asked for a native input adapter")
            throw SustainedError.permission
        }
        for rate in [44100, 48000] {
            let plan = try SustainedPlan(["replay", "cpps", "1", String(rate), "sampled"])
            let receipt = try await SustainedProbe.run(plan, makeInput: unexpectedInput)
            let queue = try XCTUnwrap(receipt.queue)
            XCTAssertFalse(receipt.interrupted)
            XCTAssertEqual(queue.admitted, 100)
            XCTAssertEqual(queue.accepted + queue.overflow, 100)
            XCTAssertEqual(UInt64(receipt.series.frames) + queue.droppedFrames, UInt64(rate))
            XCTAssertEqual(receipt.series.processingNS.count, receipt.series.blocks)
            XCTAssertEqual(receipt.series.missingAges, 0)
            XCTAssertFalse(receipt.series.cppsAgeNS.isEmpty)
            XCTAssertTrue(receipt.series.readings.count >= 2)
            XCTAssertLessThanOrEqual(queue.highWater, queue.slots)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(
                UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: url) }
            try receipt.write(to: url)
            XCTAssertThrowsError(try receipt.write(to: url))
        }
        let idle = try await SustainedProbe.run(
            SustainedPlan(["idle", "none", "1", "48000", "disabled"]), makeInput: unexpectedInput)
        XCTAssertNil(idle.queue)
        XCTAssertTrue(idle.series.processingNS.isEmpty)
        let long = try SustainedPlan(["replay", "cpps", "10", "44100", "detailed"])
        let transfer = try long.replayTransfer()
        let input = SustainedInput()
        input.observeBoundary(transfer)
        XCTAssertFalse(input.changed)
        transfer.close()
        input.observeBoundary(transfer)
        XCTAssertTrue(input.changed)

        for background in [false, true] {
            let control = SustainedControl()
            let (stream, signal) = AsyncStream<Void>.makeStream()
            let task = Task {
                defer { signal.finish() }
                return try await SustainedProbe.run(
                    long, control: control, makeInput: unexpectedInput,
                    firstBlock: { signal.yield(()) })
            }
            var iterator = stream.makeAsyncIterator()
            guard await iterator.next() != nil else {
                _ = try await task.value
                return XCTFail("Trial never drained a block")
            }
            if background {
                control.stop(background: true)
                let partial = try await task.value
                XCTAssertTrue(partial.interrupted)
                XCTAssertTrue(partial.failed)
                XCTAssertGreaterThan(partial.series.blocks, 0)
                XCTAssertLessThan(partial.series.blocks, long.seconds * 100)
            } else {
                task.cancel()
                do {
                    _ = try await task.value
                    XCTFail("Cancellation published a complete trial")
                } catch is CancellationError {}
            }
        }
    }

    /// Request one supported instrument at a time from an Xcode test action.
    /// CI covers the same synthetic operation without relying on metric services.
    func testSustainedMetricRegion() throws {
        let key = ProcessInfo.processInfo.environment["HDXL_XCT_METRIC"] ?? "operation"
        let metrics: [any XCTMetric]
        switch key {
        case "operation":
            XCTAssertEqual(try replay("cpps", mode: "detailed").blocks, 100)
            return
        case "clock": metrics = [XCTClockMetric()]
        case "cpu": metrics = [XCTCPUMetric()]
        case "memory": metrics = [XCTMemoryMetric()]
        case "signpost":
            metrics = [
                XCTOSSignpostMetric(
                    subsystem: SustainedProbe.subsystem,
                    category: SustainedProbe.category, name: "ReplaySecond")
            ]
        default: throw SustainedError.arguments
        }
        let poster = OSSignposter(
            subsystem: SustainedProbe.subsystem, category: SustainedProbe.category)
        let options = XCTMeasureOptions()
        options.iterationCount = 5
        measure(metrics: metrics, options: options) {
            let interval = poster.beginInterval("ReplaySecond", id: poster.makeSignpostID())
            defer { poster.endInterval("ReplaySecond", interval) }
            do {
                let data = try replay("cpps")
                XCTAssertEqual(data.blocks, 100)
                XCTAssertEqual(data.frames, 48000)
                XCTAssertGreaterThan(data.lanes["cpps"]?.available ?? 0, 0)
            } catch { XCTFail("The CPPS reference operation failed") }
        }
    }
}
