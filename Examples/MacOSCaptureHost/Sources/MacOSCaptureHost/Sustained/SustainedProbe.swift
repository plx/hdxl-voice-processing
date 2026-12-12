import Foundation
import HDXLVoiceProcessing
import HDXLVoiceProcessingAudio
import os

struct SustainedQueue: Sendable, Encodable {
    let channels: Int
    let layout: String
    let slots: Int
    let maximumFrames: UInt32
    let storageBytes: Int
    let admitted: UInt64
    let accepted: UInt64
    let overflow: UInt64
    let oversized: UInt64
    let invalid: UInt64
    let droppedFrames: UInt64
    let highWater: Int

    init(_ transfer: PCMTransfer) throws {
        let c = transfer.configuration
        let s = transfer.snapshot()
        guard s.isClosed, s.depth == 0, !s.producerContractViolated else {
            throw SustainedError.transfer
        }
        channels = c.format.channelCount
        layout = c.format.layout.rawValue
        slots = c.slotCount
        maximumFrames = c.maximumFramesPerChunk
        storageBytes = c.pcmStorageBytes
        admitted = s.admittedCallbacks
        accepted = s.acceptedChunks
        overflow = s.overflowChunks
        oversized = s.oversizedChunks
        invalid = s.invalidChunks
        droppedFrames = s.droppedFrames
        highWater = s.highWaterSlots
    }
}

/// Numeric evidence only. No audio, result amplitudes, route names, user labels
/// or signpost payloads derived from the input leave the worker.
struct SustainedReport: Encodable, Sendable {
    let schemaVersion = 1
    let trialID: UUID
    let plan: SustainedPlan
    let host: SustainedHost
    let startedUTC: String
    let startUptimeNS: UInt64
    let activeStartNS: UInt64
    let activeEndNS: UInt64
    let interrupted: Bool
    let profileID: String?
    let preparedBytes: Int
    let queue: SustainedQueue?
    let series: SustainedSeries

    func write(to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(self).write(to: url, options: .withoutOverwriting)
    }
}

@MainActor private final class SustainedInput {
    private(set) var changed = false
    private var failed = false
    private var closed = false
    #if os(macOS)
        private lazy var capture = MacOSMicrophoneCapture { [weak self] event in
            switch event {
            case .configurationChanged: self?.changed = true
            case .failed: self?.failed = true
            default: break
            }
        }
    #else
        private let lease = IOSCaptureHostLease(activity: .inactive)
        private lazy var capture = IOSMicrophoneCapture { [weak self] event in
            switch event {
            case .configurationChanged: self?.changed = true
            case .failed: self?.failed = true
            case .sessionDisposition(let disposition):
                if disposition != .deactivated && disposition != .notActivatedByAdapter {
                    self?.failed = true
                }
            default: break
            }
        }
    #endif

    func begin() async throws -> PCMTransfer {
        guard SystemMicrophoneAuthorization().microphoneAuthorization() == .authorized else {
            throw SustainedError.permission
        }
        try Task.checkCancellation()
        let buffering = try CaptureBuffering()
        #if os(macOS)
            return try capture.start(
                request: CaptureRequest(
                    channelSelection: .arithmeticMean, processing: .measurement),
                buffering: buffering
            ).transfer
        #else
            let intent = capture.prepareStart()
            let request = try CaptureRequest(
                channelSelection: .arithmeticMean, processing: .measurement,
                sessionOwnership: .delegated(
                    CaptureSessionDelegation(permitsActivation: true, permitsDeactivation: true)))
            return try await capture.start(
                intent: intent, request: request, buffering: buffering, lease: lease
            ).transfer
        #endif
    }

    func stop(background: Bool) {
        guard !closed else { return }
        #if os(iOS)
            if background {
                capture.enteredBackground()
                return
            }
        #endif
        capture.stop()
    }

    func close() async throws {
        if closed { return }
        closed = true
        capture.stop()
        try await capture.finish()
        if failed { throw SustainedError.session }
    }

    func until(_ end: UInt64, transfer: PCMTransfer) async throws -> UInt64 {
        while !transfer.snapshot().isClosed && !changed && !failed {
            let now = uptimeNS()
            if now >= end { break }
            try await Task.sleep(nanoseconds: min(100_000_000, end - now))
        }
        let boundary = uptimeNS()
        try await close()
        return boundary
    }
}

@MainActor final class SustainedControl {
    fileprivate var input: SustainedInput?
    func stop(background: Bool) { input?.stop(background: background) }
}

enum SustainedProbe {
    static let subsystem = "org.hdxl.voice-processing.performance"
    static let category = "Sustained"

    #if os(macOS)
        @MainActor static func command(_ args: [String]) async throws {
            guard args.count == 7, args[6].hasPrefix("/"), args[6].hasSuffix(".json") else {
                throw SustainedError.arguments
            }
            let url = URL(fileURLWithPath: args[6])
            let plan = try SustainedPlan(Array(args[1...5]))
            guard !FileManager.default.fileExists(atPath: url.path) else {
                throw SustainedError.arguments
            }
            let report = try await run(plan)
            try report.write(to: url)
            if report.interrupted { throw SustainedError.stopped }
        }
    #endif

    /// Offer each block at its synthetic *end*. The source start is on the
    /// same monotonic timebase as the worker's observation. A late wake-up
    /// never moves the origin or discards a missed deadline.
    @concurrent private static func offer(
        _ plan: SustainedPlan, transfer: PCMTransfer, start: UInt64, signal: [Float]
    ) async throws -> UInt64 {
        defer { transfer.close() }
        let length = plan.rate / 100
        for index in 0..<(plan.seconds * 100) {
            try Task.checkCancellation()
            let anchor = start + UInt64(index) * 10_000_000
            let end = anchor + 10_000_000
            let now = uptimeNS()
            if now < end { try await Task.sleep(nanoseconds: end - now) }
            let offset = length * (index % 100)
            let result = signal.withUnsafeBytes { bytes in
                let lower = offset * MemoryLayout<Float>.size
                let upper = lower + length * MemoryLayout<Float>.size
                return transfer.offerInterleaved(
                    UnsafeRawBufferPointer(rebasing: bytes[lower..<upper]),
                    frameCount: UInt32(length), sourceStartSample: Int64(index * length),
                    configurationToken: transfer.configuration.captureToken,
                    hostStartNanoseconds: anchor)
            }
            switch result {
            case .accepted, .droppedCapacity: break
            default: throw SustainedError.transfer
            }
        }
        return uptimeNS()
    }

    private enum Component: Sendable {
        case producer(UInt64)
        case consumer(SustainedConsumption)
    }

    @MainActor static func run(_ plan: SustainedPlan, control: SustainedControl? = nil) async throws
        -> SustainedReport
    {
        try Task.checkCancellation()
        let id = UUID()
        let host = SustainedHost()
        let utc = Date.now.formatted(.iso8601)
        let trace =
            plan.mode == .disabled ? nil : OSSignposter(subsystem: subsystem, category: category)
        let interval = trace.map { $0.beginInterval("SustainedTrial", id: $0.makeSignpostID()) }
        defer { if let trace, let interval { trace.endInterval("SustainedTrial", interval) } }
        let start = uptimeNS()
        var initial = SustainedSeries()
        initial.read(start: start, transfer: nil)
        let duration = UInt64(plan.seconds) * 1_000_000_000
        if plan.source == .idle {
            initial.reserve(plan: plan)
            let active = uptimeNS()
            initial.readyNS = active - start
            while true {
                let now = uptimeNS()
                if now >= active + duration { break }
                try await Task.sleep(nanoseconds: min(1_000_000_000, active + duration - now))
                initial.read(start: start, transfer: nil)
            }
            initial.read(start: start, transfer: nil, final: true)
            return SustainedReport(
                trialID: id, plan: plan, host: host, startedUTC: utc, startUptimeNS: start,
                activeStartNS: active - start, activeEndNS: initial.finishedNS, interrupted: false,
                profileID: nil, preparedBytes: 0, queue: nil, series: initial)
        }
        let native = plan.source.usesInput ? SustainedInput() : nil
        control?.input = native
        defer { control?.input = nil }
        do {
            let transfer: PCMTransfer
            if let native {
                transfer = try await native.begin()
            } else {
                transfer = try plan.replayTransfer()
            }
            guard transfer.configuration.format.sampleRate == Double(plan.rate),
                transfer.configuration.format.encoding == .float32
            else {
                throw SustainedError.configuration
            }
            let signal = native == nil ? plan.signal() : []
            let active = uptimeNS()
            let baseline = initial
            let (end, consumed) = try await withThrowingTaskGroup(of: Component.self) { group in
                group.addTask {
                    if let native {
                        return try await .producer(
                            native.until(active + duration, transfer: transfer))
                    }
                    return try await .producer(
                        offer(plan, transfer: transfer, start: active, signal: signal))
                }
                group.addTask {
                    try await .consumer(
                        SustainedWorker.consume(
                            plan: plan, transfer: transfer, start: start, initial: baseline))
                }
                var stop: UInt64?
                var output: SustainedConsumption?
                for try await part in group {
                    switch part {
                    case .producer(let boundary): stop = boundary
                    case .consumer(let result): output = result
                    }
                }
                guard let stop, let output else { throw SustainedError.incomplete }
                return (stop, output)
            }
            try Task.checkCancellation()
            let queue = try SustainedQueue(transfer)
            guard queue.accepted == UInt64(consumed.series.blocks) else {
                throw SustainedError.incomplete
            }
            return SustainedReport(
                trialID: id, plan: plan, host: host, startedUTC: utc, startUptimeNS: start,
                activeStartNS: active - start, activeEndNS: end - start,
                interrupted: native?.changed == true || end < active + duration,
                profileID: consumed.profileID, preparedBytes: consumed.preparedBytes,
                queue: queue, series: consumed.series)
        } catch {
            try await native?.close()
            throw error
        }
    }
}
