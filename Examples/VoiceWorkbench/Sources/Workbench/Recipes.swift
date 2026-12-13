import Foundation
import HDXLVoiceProcessing

/// A small set of explicit application presets. Every estimate, including
/// pitch and level, comes from a public package schedule.
enum Measure: String, CaseIterable, Sendable {
    case cpps = "CPPS"
    case pitch = "F0 · YIN"
    case level = "Level"
    case cpp = "CPP"
    case swipe = "F0 · SWIPE′"
    case hnr = "HNR"
    case clipping = "Clipping"
    case rms = "RMS"
    case crest = "Crest factor"

    var metric: ScheduledMetric {
        switch self {
        case .cpps: .cpps
        case .pitch, .swipe: .fundamentalFrequency
        case .level: .levelDBFS
        case .cpp: .cpp
        case .hnr: .harmonicToNoiseRatio
        case .clipping: .clippingFraction
        case .rms: .rms
        case .crest: .crestFactor
        }
    }

    var guidance: String {
        switch self {
        case .cpps:
            "Smoothed cepstral prominence in dB. Frame values depend on smoothing and available support."
        case .cpp: "Cepstral peak above a least-squares trend, before time smoothing."
        case .pitch:
            "YIN searches for periodicity from 60 to 550 Hz. Unvoiced frames may have no estimate."
        case .swipe:
            "SWIPE′ uses spectral harmonics from multiple windows. Weak candidates may be rejected."
        case .hnr:
            "Forward cross-correlation with whole-interval normalization. Silence and weak periodicity matter."
        case .level:
            "Unweighted digital level in dBFS. Acoustic sound pressure would require calibration."
        case .clipping: "Fraction of samples at or beyond digital full scale within each window."
        case .rms: "Root mean square of the digital amplitudes in each window."
        case .crest: "Peak relative to RMS. A silent window has no defined ratio."
        }
    }

    var isCepstral: Bool { self == .cpps || self == .cpp }

    func recipe(for recording: ReplayRecording, preview: Bool) throws -> ReplayRecipe {
        let format = recording.decoder.decodedPCM
        let setup = try Settings(format)
        let profile = try AnalysisScheduleProfile(
            inputFormat: format, channels: .arithmeticMean,
            levels: [.level, .clipping, .rms, .crest].contains(self) ? setup.levels() : nil,
            pitch: self == .pitch ? YINProfile(estimator: setup.yin()) : nil,
            cpps: isCepstral ? setup.prominence(preview: preview) : nil,
            hnr: self == .hnr
                ? HNRConfiguration(
                    method: .forwardCrossCorrelation, sampleRate: setup.rate,
                    inputPrecision: setup.precision) : nil,
            swipePrime: self == .swipe
                ? SWIPEPrimeConfiguration(
                    sampleRate: setup.rate, inputPrecision: setup.precision,
                    pitchFloorHz: 60, pitchCeilingHz: 550, hopLength: setup.hop) : nil)
        return try ReplayRecipe(profile: profile, metric: metric)
    }
}

struct Settings: Sendable {
    let rate: Int
    let precision: AnalysisPrecision
    var hop: Int { rate / 100 }

    init(_ format: PCMFormat) throws {
        guard let rate = Int(exactly: format.sampleRate), (16_000...96_000).contains(rate)
        else { throw ReplayError.incompatibleProfile }
        self.rate = rate
        precision = format.encoding == .float32 ? .float32 : .float64
    }

    func yin(threshold: Double = 0.1) throws -> YINConfiguration {
        try YINConfiguration(
            sampleRate: rate, inputPrecision: precision, pitchFloorHz: 60, pitchCeilingHz: 550,
            hopLength: hop, threshold: threshold)
    }

    func levels() throws -> LevelConfiguration {
        try LevelConfiguration(
            sampleRate: rate, inputPrecision: precision, windowLength: rate / 40,
            hopLength: hop, accumulation: .direct, weighting: .none)
    }

    func prominence(preview: Bool, smoothing: Double = 0.02) throws -> CPPSProfile {
        try CPPSProfile(
            cepstrogram: CepstrogramConfiguration(
                sourceSampleRate: rate, inputPrecision: precision, hopSeconds: 0.01,
                declaredInputBandwidthHz: Double(rate) / 2,
                conditioningMethod: preview
                    ? .streamingPreview(lobes: 16, cutoffFraction: 0.9)
                    : .praat7WholeInterval(interpolationDepth: 50)),
            settings: CPPSConfiguration(
                timeWindowSeconds: smoothing,
                prominence: CPPConfiguration(fitMethod: .leastSquares)))
    }

    // guide: live-profile
    static func live(format: PCMFormat, channels: PCMChannelSelection) throws
        -> AnalysisScheduleProfile
    {
        let setup = try Self(format)
        return try AnalysisScheduleProfile(
            inputFormat: format, channels: channels, levels: setup.levels(),
            pitch: YINProfile(estimator: setup.yin()), cpps: setup.prominence(preview: true))
    }
    // end-guide
}
