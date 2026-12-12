import Darwin
import Foundation
import HDXLVoiceProcessing
import HDXLVoiceProcessingAudio

enum SustainedError: Error {
    case arguments, permission, stopped, session, configuration, transfer, incomplete, measurement
}

/// The source is a separate input to prevent accidentally falling back from a
/// replay measurement to microphone capture.
struct SustainedPlan: Sendable, Encodable {
    enum Source: String, Sendable, Encodable {
        case idle, replay, capture, live
        var usesInput: Bool { self == .capture || self == .live }
        var analyzes: Bool { self == .replay || self == .live }
    }
    enum Tier: String, Sendable, Encodable {
        case none, cpps, core, full
    }

    let source: Source
    let tier: Tier
    let seconds: Int
    let rate: Int
    let diagnostics: String
    let mode: RuntimeDiagnosticMode
    private enum CodingKeys: String, CodingKey { case source, tier, seconds, rate, diagnostics }

    init(_ fields: [String]) throws {
        guard fields.count == 5, let source = Source(rawValue: fields[0]),
            let tier = Tier(rawValue: fields[1]), (tier != .none) == source.analyzes,
            let seconds = Int(fields[2]), (1...1800).contains(seconds),
            let rate = Int(fields[3]), [44100, 48000].contains(rate),
            let mode = RuntimeDiagnosticMode(rawValue: fields[4]),
            source.analyzes || mode == .disabled
        else { throw SustainedError.arguments }
        self.source = source
        self.tier = tier
        self.seconds = seconds
        self.rate = rate
        self.mode = mode
        diagnostics = mode.rawValue
    }

    // The three #56 workload recipes. Only ingress format may differ on
    // hardware. Always record the actual profile identity, including layout.
    func profile(_ format: PCMFormat) throws -> AnalysisScheduleProfile {
        guard source.analyzes, format.sampleRate == Double(rate),
            format.encoding == .float32
        else { throw SustainedError.configuration }
        let hop = rate / 100
        return try AnalysisScheduleProfile(
            inputFormat: format, channels: .arithmeticMean,
            levels: tier == .cpps
                ? nil
                : LevelConfiguration(
                    sampleRate: rate, inputPrecision: .float32, windowLength: 2 * hop,
                    hopLength: hop,
                    accumulation: .compensatedSliding,
                    weighting: .bs1770Revision5(warmupSampleCount: rate / 10)),
            pitch: tier == .cpps
                ? nil
                : YINProfile(
                    estimator: YINConfiguration(
                        sampleRate: rate, inputPrecision: .float32, pitchFloorHz: 50,
                        pitchCeilingHz: 700, hopLength: hop), tracker: YINTrackerConfiguration()),
            cpps: CPPSProfile(
                cepstrogram: CepstrogramConfiguration(
                    sourceSampleRate: rate, inputPrecision: .float32, hopSeconds: 0.01,
                    declaredInputBandwidthHz: Double(rate) / 2,
                    conditioningMethod: .streamingPreview(lobes: 8, cutoffFraction: 0.9)),
                settings: CPPSConfiguration(
                    timeWindowSeconds: 0.02, prominence: CPPConfiguration(fitMethod: .leastSquares))
            ),
            hnr: tier == .full
                ? HNRConfiguration(
                    method: .autocorrelation, sampleRate: rate, inputPrecision: .float32,
                    normalization: .causalWindow) : nil,
            swipePrime: tier == .full
                ? SWIPEPrimeConfiguration(
                    sampleRate: rate, inputPrecision: .float32, hopLength: hop) : nil)
    }

    func replayTransfer() throws -> PCMTransfer {
        guard source == .replay else { throw SustainedError.arguments }
        return try PCMTransfer(
            configuration: PCMTransferConfiguration(
                format: PCMFormat(
                    sampleRate: Double(rate), channelCount: 1, encoding: .float32,
                    layout: .interleaved),
                epoch: StreamEpoch(streamID: UUID()), maximumFramesPerChunk: UInt32(rate / 100),
                slotCount: 16))
    }

    /// One-second repeatable source with a quiet quarter and two harmonics.
    /// Unlike the throughput fixture, exactly 100 blocks per second are offered.
    func signal() -> [Float] {
        (0..<rate).map { i in
            if (rate / 2..<3 * rate / 4).contains(i) { return 0 }
            let phase = Double(i) * 250 * Double.pi / Double(rate)
            return Float(0.34 * sin(phase) + 0.12 * sin(2 * phase) + 0.055 * sin(3 * phase))
        }
    }
}

struct SustainedReading: Encodable, Sendable {
    let elapsedNS: UInt64
    let cpuSeconds: Double?
    let residentBytes: UInt64?
    let thermal: String
    let lowPower: Bool
    let chunks: UInt64
    let depth: Int?
    let drops: UInt64
    let processingCount: Int
    let ageCount: Int
}

struct SustainedHost: Encodable, Sendable {
    let revision: String
    let sourceState: String
    let runnerEnvironmentSHA256 = ProcessInfo.processInfo.environment[
        "HDXL_SUSTAINED_ENVIRONMENT_SHA256"]
    let system = ProcessInfo.processInfo.operatingSystemVersionString
    let osBuild = systemString("kern.osversion")
    #if arch(arm64)
        let architecture = "arm64"
    #elseif arch(x86_64)
        let architecture = "x86_64"
    #else
        let architecture = "unknown"
    #endif
    #if os(iOS)
        #if targetEnvironment(simulator)
            let platform = "iOS Simulator"
        #else
            let platform = "iOS"
        #endif
        let deviceModel = systemString("hw.machine")
    #else
        let platform = "macOS"
        let deviceModel = systemString("hw.model")
    #endif
    #if DEBUG
        let configuration = "debug"
    #else
        let configuration = "release"
    #endif

    init() {
        func field(_ key: String) -> String {
            guard let text = Bundle.main.object(forInfoDictionaryKey: key) as? String,
                !text.isEmpty
            else { return "unavailable" }
            return text
        }
        revision = field("HDXLCaptureRevision")
        sourceState = field("HDXLCaptureSourceState")
    }

    private static func systemString(_ name: String) -> String {
        var bytes = [UInt8](repeating: 0, count: 128)
        var size = bytes.count
        let result = bytes.withUnsafeMutableBytes {
            sysctlbyname(name, $0.baseAddress, &size, nil, 0)
        }
        guard result == 0, size > 1, size <= bytes.count else { return "unavailable" }
        return String(decoding: bytes.prefix(size - 1), as: UTF8.self)
    }
}
