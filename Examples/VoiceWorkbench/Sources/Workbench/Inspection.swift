import AVFAudio
import Foundation
import HDXLVoiceProcessing
import HDXLVoiceProcessingVisualization

enum Stage: String, CaseIterable, Sendable {
    case pitch = "Pitch · YIN"
    case cpp = "Cepstral peak"
    case cpps = "Smoothed prominence"
    case spectrum = "Spectrum"
    case shape = "Spectral shape"
    case spectrogram = "Spectrogram"
    case cepstrogram = "Power cepstrogram"
    case formants = "Burg formants"
    case harmonics = "H1 − H2"
    case corrected = "Corrected H1 − H2"
    case pulses = "Pulses"
    case jitter = "Jitter"
    case shimmer = "Shimmer"

    var guidance: String {
        switch self {
        case .pitch: "Compare dip thresholds on the same complete YIN window."
        case .cpp, .cpps:
            "Replay one column inside an independent 300 ms interval. Trimming changes conditioning and support."
        case .spectrogram:
            "Explore frequency over 300 ms. Inspect the original frequency bins or move between 25 ms windows."
        case .cepstrogram:
            "Inspect quefrency and power over a complete 300 ms interval with independent conditioning."
        case .spectrum, .shape:
            "Explore bin power in a Hann window of about 50 ms. Shape uses the full digital band."
        case .formants, .harmonics, .corrected:
            "A 50 ms window with matched pitch evidence. Weak pitch or unreliable poles may prevent an estimate."
        case .pulses, .jitter, .shimmer:
            "An exploratory half second. Only voiced YIN frames seed pulses. Too few eligible cycles can leave estimates unavailable."
        }
    }
}

enum StageResult: Sendable {
    case experiment(FrozenInspectionExperiment, InspectionAlternative)
    case detail(AlgorithmInspection, AcousticPlotData?)

    case image(AcousticPlotData, SourceInterval)

    var dependency: SourceInterval {
        switch self {
        case .experiment(let trial, _): trial.original.dependency
        case .detail(let report, _): report.dependency
        case .image(_, let support): support
        }
    }

    var report: AlgorithmInspection? {
        switch self {
        case .experiment(let trial, _): trial.original
        case .detail(let report, _): report
        case .image: nil
        }
    }
}

extension FileWorker {
    func inspect(_ take: Recording, at cursor: SourceInterval, stage: Stage) throws -> StageResult {
        try Task.checkCancellation()
        defer { withExtendedLifetime(take) {} }
        guard take.clip.contains(cursor) else { throw VisualizationError.invalidSelection }
        let rate = Int(take.clip.source.sampleRate)
        let settings = try Settings(
            PCMFormat(sampleRate: Double(rate), channelCount: 1, encoding: .float64))
        let count: Int
        switch stage {
        case .pitch: count = try settings.yin().requiredSampleCount
        case .cpp, .cpps, .spectrogram, .cepstrogram: count = rate * 3 / 10
        case .pulses, .jitter, .shimmer: count = rate / 2
        default: count = rate / 20
        }
        let offset = try take.clip.offset(of: cursor)
        guard count <= take.clip.source.sampleCount else {
            throw VisualizationError.invalidSelection
        }
        let start = min(
            max(0, offset - Int64(count / 2)), take.clip.source.sampleCount - Int64(count))
        let source = try SourceInterval(
            epoch: cursor.epoch, startSample: take.clip.source.startSample + start,
            sampleCount: Int64(count), sampleRate: cursor.sampleRate)
        let file = try AVAudioFile(
            forReading: take.original, commonFormat: .pcmFormatFloat32, interleaved: false)
        defer { file.close() }
        file.framePosition = start
        guard file.framePosition == start,
            let buffer = AVAudioPCMBuffer(
                pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(count))
        else { throw ReplayError.unavailableMedia }
        try file.read(into: buffer)
        guard buffer.frameLength == count, let samples = buffer.floatChannelData?[0] else {
            throw ReplayError.unavailableMedia
        }
        let input = try FrozenInspectionInput(
            samples: UnsafeBufferPointer(start: samples, count: count).map(Double.init),
            source: source,
            context: InspectionContext(origin: .recording, configurationEpoch: 0))
        try Task.checkCancellation()
        return try Section(input: input, settings: settings).run(stage)
    }
}

/// A new independent analysis on a bounded, native-rate interval. The
/// package computes all curves, eligibility, pulse tracking and corrections.
private struct Section {
    let input: FrozenInspectionInput
    let settings: Settings
    var rate: Int { settings.rate }
    var count: Int { input.samples.count }
    var source: SourceInterval { input.source }
    var context: InspectionContext { input.context }
    var timing: AnalysisTiming {
        get throws { try AnalysisTiming(source: source, includedSampleCount: source.sampleCount) }
    }
    var axis: VisualizationTimeAxis {
        get throws {
            try VisualizationTimeAxis(
                origin: SourceInterval(
                    epoch: source.epoch, startSample: source.startSample,
                    sampleCount: 0, sampleRate: source.sampleRate))
        }
    }

    func run(_ stage: Stage) throws -> StageResult {
        switch stage {
        case .pitch:
            return try .experiment(
                FrozenInspectionExperiment(input: input, recipe: .pitch(settings.yin())),
                InspectionAlternative(
                    "YIN threshold 0.2", recipe: .pitch(settings.yin(threshold: 0.2))))
        case .cpp:
            let recipe = try settings.prominence(preview: false)
            return try .experiment(
                FrozenInspectionExperiment(
                    input: input,
                    recipe: .cpp(
                        cepstrogram: recipe.cepstrogram, prominence: recipe.settings.prominence,
                        frame: 8)),
                InspectionAlternative(
                    "Robust line fit",
                    recipe: .cpp(
                        cepstrogram: recipe.cepstrogram,
                        prominence: CPPConfiguration(fitMethod: .praat7002Robust),
                        frame: 8)))
        case .cpps:
            return try .experiment(
                FrozenInspectionExperiment(
                    input: input, recipe: .cpps(settings.prominence(preview: false), frame: 8)),
                InspectionAlternative(
                    "40 ms smoothing",
                    recipe: .cpps(
                        settings.prominence(preview: false, smoothing: 0.04), frame: 8)))
        case .spectrum, .shape: return try spectrum(stage)
        case .spectrogram, .cepstrogram: return try image(stage)
        case .formants, .harmonics, .corrected: return try harmonics(stage)
        case .pulses, .jitter, .shimmer: return try perturbation(stage)
        }
    }

    private func image(_ stage: Stage) throws -> StageResult {
        if stage == .spectrogram {
            let layout = try SpectrogramLayout(
                framing: .init(
                    window: .init(
                        definition: .hannPeriodic, sampleCount: rate / 40,
                        sampleRate: Double(rate), precision: .float64),
                    hopLength: settings.hop, partialWindowPolicy: .emitUnavailable),
                transformLength: 2048, channels: .init(channelIndex: 0))
            let fft = try PreparedSpectrogram<Double>(
                layout: layout, epoch: source.epoch, startSample: source.startSample)
            var frames: [SpectrogramFrame] = []
            _ = try input.samples.withUnsafeBufferPointer {
                try fft.process($0, interval: source) { frames.append($0.owned()) }
            }
            _ = try fft.finish { frames.append($0.owned()) }
            return try .image(
                AcousticPlotData(
                    spectrogram: frames, layout: layout, axis: axis,
                    presentation: .decibels(referencePower: 1)), source)
        }
        let recipe = try settings.prominence(preview: false).cepstrogram
        let worker = try PreparedIntervalCepstrogram<Double>(configuration: recipe, source: source)
        try input.samples.withUnsafeBufferPointer { try worker.append($0, interval: source) }
        let exporter = try PowerCepstrogramExporter(configuration: recipe)
        var columns: [Result<PowerCepstrumFrame, any Error>] = []
        _ = try worker.finish { frame in columns.append(Result { try exporter.owned(frame) }) }
        return try .image(
            AcousticPlotData(
                cepstrogram: columns.map { try $0.get() }, configuration: recipe, axis: axis),
            source)
    }

    private func spectrum(_ stage: Stage) throws -> StageResult {
        let layout = try SpectrogramLayout(
            framing: FramingConfiguration(
                window: WindowSpecification(
                    definition: .hannPeriodic, sampleCount: count,
                    sampleRate: Double(rate), precision: .float64),
                hopLength: count, partialWindowPolicy: .emitUnavailable),
            transformLength: 4096, channels: PCMChannelSelection(channelIndex: 0))
        let transform = try PreparedSpectrogram<Double>(
            layout: layout, epoch: source.epoch, startSample: source.startSample)
        var row: SpectrogramFrame?
        _ = try input.samples.withUnsafeBufferPointer {
            try transform.process($0, interval: source) { row = $0.owned() }
        }
        guard let row else { throw VisualizationError.invalidSelection }
        if stage == .spectrum {
            return try .detail(
                .spectrum(row, context: context), AcousticPlotData(spectrum: row, axis: axis))
        }
        let band = Double(rate) / 2
        let recipe = try SpectralShapeProfile(
            source: .frame, analysisBand: .init(lowerHz: 0, upperHz: band),
            relativeLogFloorDB: -120,
            bandRatio: .init(
                name: .init(name: "low-over-high", version: 1),
                numerator: .init(lowerHz: 0, upperHz: 1000),
                denominator: .init(lowerHz: 1000, upperHz: band)),
            fitBand: .init(lowerHz: 100, upperHz: 5000))
        let shape = try PreparedSpectralShape(layout: layout, configuration: recipe).evaluate(row)
        return try .detail(
            .spectralShape(shape, context: context),
            AcousticPlotData(spectrum: row, axis: axis, shape: shape))
    }

    private func harmonics(_ stage: Stage) throws -> StageResult {
        let recipe = try YINConfiguration(
            sampleRate: rate, pitchFloorHz: 60, pitchCeilingHz: 550,
            integrationLength: count - settings.yin().maximumEvaluatedLag, hopLength: settings.hop)
        let estimator = try PreparedYIN<Double>(recipe)
        var result: YINFrameResult?
        try input.samples.withUnsafeBufferPointer { samples in
            try estimator.analyze(samples, timing: timing) { result = $0.result }
        }
        guard let pitch = try result?.measurementResult() else {
            throw VisualizationError.invalidSelection
        }
        let evidence = try FormantPitchEvidence(measurement: pitch)
        let burg = try BurgFormantProfile(sourceSampleRate: rate, ceilingHz: 5000)
        let processor = try PreparedBurgFormants<Double>(configuration: burg, source: source)
        var poles: BurgFormantFrame?
        try input.samples.withUnsafeBufferPointer { samples in
            try processor.analyze(samples, source: source, pitch: { _ in evidence }) { poles = $0 }
        }
        guard let poles else { throw VisualizationError.invalidSelection }
        if stage == .formants { return try .detail(.formants(poles, context: context), nil) }
        let worker = try PreparedHarmonicDifference<Double>(
            .init(fit: .init(sourceSampleRate: rate, pitch: .yin(recipe)), formants: burg))
        let frame = try input.samples.withUnsafeBufferPointer {
            try worker.analyze($0, source: source, pitch: pitch, formants: poles)
        }
        return try .detail(
            stage == .harmonics
                ? .harmonics(frame.raw, context: context)
                : .correctedHarmonics(frame, context: context), nil)
    }

    private func contour(_ samples: UnsafeBufferPointer<Double>) throws -> PulseF0Contour {
        let recipe = try settings.yin()
        let profile = YINProfile(estimator: recipe)
        let processor = try PreparedYINAnalyzer<Double>(
            profile: profile, epoch: source.epoch, startSample: source.startSample)
        var frequencies: [Double] = []
        func accept(_ output: BorrowedYINAnalysisOutput) {
            let raw = output.raw.result
            guard raw.timing.source.sampleCount == raw.requiredSampleCount else { return }
            frequencies.append(raw.status == .voiced ? raw.observation?.frequencyHz ?? 0 : 0)
        }
        try processor.process(samples, interval: source, emit: accept)
        try processor.finish(emit: accept)
        return try PulseF0Contour(
            sampleRate: rate, sampleCount: count,
            firstCenterSeconds: recipe.supportDurationSeconds / 2,
            stepSeconds: Double(recipe.hopLength) / Double(rate), ceilingHz: recipe.pitchCeilingHz,
            frequenciesHz: frequencies, sourceProfile: profile.identity())
    }

    private func perturbation(_ stage: Stage) throws -> StageResult {
        try input.samples.withUnsafeBufferPointer { samples in
            let grid = try contour(samples)
            let tracking = try PulseConfiguration(
                sampleRate: rate, pitchFloorHz: 60, pitchCeilingHz: 550)
            var result: StageResult?
            if stage == .jitter {
                let recipe = try JitterConfiguration(
                    sampleRate: rate, applicability: .exploratoryRolling,
                    rollingWindowSampleCount: count)
                let worker = try PreparedPCMJitter<Double>(
                    configuration: recipe, pulseConfiguration: tracking, maximumSampleCount: count,
                    maximumF0FrameCount: 64, maximumTrackingAttempts: 4096)
                try worker.analyze(samples, contour: grid, timing: timing) {
                    result = try .detail(.jitter($0.result, recipe: recipe, context: context), nil)
                }
            } else if stage == .shimmer {
                let recipe = try ShimmerConfiguration(
                    sampleRate: rate, applicability: .exploratoryRolling,
                    rollingWindowSampleCount: count)
                let worker = try PreparedPCMShimmer<Double>(
                    configuration: recipe, pulseConfiguration: tracking, maximumSampleCount: count,
                    maximumF0FrameCount: 64, maximumTrackingAttempts: 4096)
                try worker.analyze(samples, contour: grid, timing: timing) {
                    result = try .detail(.shimmer($0.result, recipe: recipe, context: context), nil)
                }
            } else {
                let worker = try PreparedPulseTracker<Double>(
                    configuration: tracking, maximumSampleCount: count, maximumF0FrameCount: 64,
                    maximumTrackingAttempts: 4096)
                try worker.analyze(samples, contour: grid, timing: timing) { output in
                    let pulses = try output.snapshot(maximumRecordCount: 4096)
                    let plot = try AcousticPlotData(
                        waveform: .init(
                            waveform: input.samples, source: source, profile: tracking.identity(),
                            stage: .init(name: "recorded-mono-pcm", version: 1)), axis: axis,
                        pulses: pulses)
                    result = try .detail(.pulses(pulses, recipe: tracking, context: context), plot)
                }
            }
            guard let result else { throw VisualizationError.invalidSelection }
            return result
        }
    }
}
