import Darwin
import Foundation
import HDXLVoiceProcessing
import HDXLVoiceProcessingAudio

struct SustainedLane: Encodable, Sendable {
    var emitted = 0
    var available = 0
    var firstValidNS: UInt64?
}

struct SustainedSeries: Encodable, Sendable {
    // Stop retaining individual observations at the cap, preserving the actual
    // population and flagging the distribution as incomplete for evaluation.
    static let capacity = 262144
    var readings: [SustainedReading] = []
    var liveProfileJSON: String?
    var lanes: [String: SustainedLane] = [:]
    var blocks = 0
    var frames: Int64 = 0
    var processingNS: [UInt64] = []
    var sizes: [Int64] = []
    var cppsAgeNS: [UInt64] = []
    var missingAges = 0
    var omittedAges = 0
    var knownGapFrames: Int64 = 0
    var unknownGaps = 0
    var resets = 0
    var readyNS: UInt64 = 0
    var finishedNS: UInt64 = 0
    var peakRSS: Int64?

    mutating func reserve(plan: SustainedPlan) {
        // Reserving capacity alone leaves pages to be faulted in during
        // the trial. Fill the numeric buffers before measuring the drain.
        // A native block may be as small as one frame.
        let frames = plan.seconds * plan.rate
        let expected = plan.source == .replay ? plan.seconds * 100 : min(Self.capacity, frames)
        if plan.source != .idle {
            processingNS = Self.emptyHistory(expected, placeholder: UInt64.max)
            sizes = Self.emptyHistory(expected, placeholder: Int64.max)
        }
        if plan.source.analyzes {
            cppsAgeNS = Self.emptyHistory(
                min(Self.capacity, plan.seconds * 100 + 256), placeholder: UInt64.max)
        }
        readings.reserveCapacity(plan.seconds + 3)
    }

    private static func emptyHistory<T>(_ count: Int, placeholder: T) -> [T] {
        var history = Array(repeating: placeholder, count: count)
        history.removeAll(keepingCapacity: true)
        return history
    }

    mutating func read(start: UInt64, transfer: PCMTransfer?, final: Bool = false) {
        let elapsed = uptimeNS() - start
        if !final, let last = readings.last, elapsed - last.elapsedNS < 1_000_000_000 { return }
        guard readings.count < 4095 || final else { return }
        let snapshot = transfer?.snapshot()
        let reading = SustainedReading(
            elapsedNS: elapsed, cpuSeconds: CaptureResourceHistory.cpuSeconds(),
            residentBytes: CaptureResourceHistory.residentBytes(),
            thermal: CaptureResourceHistory.thermalState(),
            lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled,
            chunks: snapshot?.acceptedChunks ?? 0, depth: snapshot?.depth,
            drops: snapshot?.droppedFrames ?? 0, processingCount: processingNS.count,
            ageCount: cppsAgeNS.count)
        if readings.last?.elapsedNS == elapsed { readings.removeLast() }
        readings.append(reading)
        if final {
            finishedNS = elapsed
            var usage = rusage()
            if getrusage(RUSAGE_SELF, &usage) == 0 { peakRSS = Int64(usage.ru_maxrss) }
        }
    }

    mutating func gap(_ gap: PCMTransferGap) {
        if let missing = gap.missingSource {
            knownGapFrames += missing.frameCount
        } else {
            unknownGaps += 1
        }
    }

    mutating func measurement(_ frame: ScheduledFrame, start: UInt64) throws {
        let metric: ScheduledMetric =
            switch frame.algorithm {
            case .levels: .rms
            case .yin, .swipePrime: .fundamentalFrequency
            case .cpps: .cpps
            case .hnr: .harmonicToNoiseRatio
            }
        let export = try frame.export(metric)
        let key = frame.algorithm.rawValue
        lanes[key, default: SustainedLane()].emitted += 1
        guard export.result.outcome.estimate != nil else { return }
        let observed = uptimeNS()
        lanes[key, default: SustainedLane()].available += 1
        if lanes[key]?.firstValidNS == nil { lanes[key]?.firstValidNS = observed - start }
        guard frame.algorithm == .cpps else { return }
        // Project the acoustic window's exclusive end from the first observed
        // hardware anchor in this region. Do not substitute a callback clock.
        let offset = export.observationWindow.endSample - frame.origin.source.startSample
        guard offset >= 0, let end = try frame.origin.hostNanoseconds(atAnalysisSample: offset),
            observed >= end
        else {
            missingAges += 1
            return
        }
        if cppsAgeNS.count < Self.capacity {
            cppsAgeNS.append(observed - end)
        } else {
            omittedAges += 1
        }
    }
}

func uptimeNS() -> UInt64 { DispatchTime.now().uptimeNanoseconds }

/// The instance and its prepared schedule are confined to one worker task.
/// One processing observation corresponds to exactly one dequeued PCM block.
final class SustainedWorker {
    let transfer: PCMTransfer
    let schedule: PreparedPCMTransferSchedule<Float>?
    let profileID: String?
    private let start: UInt64
    private(set) var series: SustainedSeries

    init(plan: SustainedPlan, transfer: PCMTransfer, start: UInt64, series: SustainedSeries) throws
    {
        self.transfer = transfer
        self.start = start
        self.series = series
        self.series.reserve(plan: plan)
        if plan.source.analyzes {
            let config = transfer.configuration
            let profile = try plan.profile(config.format)
            profileID = try profile.identity().sha256
            if plan.source == .live {
                // Rebind the known mono recipe to the actual layout and channel
                // count during independent inspection, without any input samples.
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
                self.series.liveProfileJSON = String(
                    decoding: try encoder.encode(profile), as: UTF8.self)
            }
            schedule = try PreparedPCMTransferSchedule(
                transfer: transfer, profile: profile,
                origin: AnalysisScheduleOrigin(
                    source: SourceInterval(
                        epoch: config.epoch, startSample: 0, sampleCount: 0,
                        sampleRate: config.format.sampleRate),
                    continuityEpoch: StreamEpoch(streamID: UUID())),
                diagnosticMode: plan.mode)
        } else {
            profileID = nil
            schedule = nil
        }
        self.series.readyNS = uptimeNS() - start
    }

    func next() throws -> PCMTransferReadResult {
        let before = uptimeNS()
        let count: Int64
        if let schedule {
            var failure: (any Error)?
            let turn = try schedule.drain(maximumEvents: 1) { event in
                switch event {
                case .frame(let output):
                    do { try series.measurement(output.frame, start: start) } catch {
                        failure = error
                    }
                case .gap(let gap): series.gap(gap)
                case .reset: series.resets += 1
                case .regionCompleted: break
                }
            }
            if let failure { throw failure }
            if turn.reachedEnd { return .finished }
            if turn.deliveredEvents == 0 { return .empty }
            if turn.dequeuedBlocks == 0 { return .delivered }
            guard turn.dequeuedBlocks == 1 else { throw SustainedError.transfer }
            count = turn.consumedSourceSamples
        } else {
            var length: UInt32 = 0
            let result = transfer.withNext { event in
                switch event {
                case .block(let block): length = block.frameCount
                case .gap(let gap): series.gap(gap)
                }
            }
            if result == .concurrentConsumer { throw SustainedError.transfer }
            if length == 0 { return result }
            count = Int64(length)
        }
        let duration = uptimeNS() - before
        series.blocks += 1
        series.frames += count
        if series.processingNS.count < SustainedSeries.capacity {
            series.processingNS.append(duration)
            series.sizes.append(count)
        }
        return .delivered
    }

    @concurrent static func consume(
        plan: SustainedPlan, transfer: PCMTransfer, start: UInt64, initial: SustainedSeries,
        firstBlock: (@Sendable () -> Void)?
    ) async throws -> SustainedConsumption {
        let worker = try SustainedWorker(
            plan: plan, transfer: transfer, start: start, series: initial)
        defer { worker.schedule?.cancel() }
        var notify = firstBlock
        while true {
            try Task.checkCancellation()
            worker.series.read(start: start, transfer: transfer)
            switch try worker.next() {
            case .finished:
                worker.series.read(start: start, transfer: transfer, final: true)
                return SustainedConsumption(
                    series: worker.series, profileID: worker.profileID,
                    preparedBytes: worker.schedule?.preparedBufferBytes ?? 0)
            case .empty: try await Task.sleep(for: .milliseconds(1))
            case .concurrentConsumer: throw SustainedError.transfer
            case .delivered:
                if let ready = notify, worker.series.blocks == 1 {
                    notify = nil
                    ready()
                }
            }
        }
    }
}

struct SustainedConsumption: Sendable {
    let series: SustainedSeries
    let profileID: String?
    let preparedBytes: Int
}
