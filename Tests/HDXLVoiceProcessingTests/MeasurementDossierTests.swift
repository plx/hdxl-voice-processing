import Foundation
import Testing

@testable import HDXLVoiceProcessing

// The public constructors, rather than a second transcription of defaults,
// supply the exact numerical settings for the documentation witnesses.
private struct Recipe<Value: Encodable>: Encodable {
    let type: String
    let identity: ProfileIdentity
    let settings: Value
    let outputs: [String: [String]]
    let upstream: String?
}

private typealias Output = (MeasurementKind, MeasurementUnit)

private func units(_ pairs: [Output]) throws -> [String: [String]] {
    var result: [String: [String]] = [:]
    for (kind, unit) in pairs {
        try #require(kind.accepts(unit))
        result[kind.rawValue, default: []].append(unit.rawValue)
    }
    return result.mapValues { Set($0).sorted() }
}

private func json<T: Encodable>(_ value: T) throws -> String {
    String(decoding: try canonicalContractJSON(value), as: UTF8.self)
}

private struct PrimitiveExamples: Decodable {
    struct Vector: Decodable {
        let id: String
        let sampleRate: Double
        let samples: [Double]
        let meanSquare: Double
        let rms: Double
    }
    let vectors: [Vector]
}

private func levelExample() throws -> LevelConfiguration {
    try LevelConfiguration(
        sampleRate: 8000, inputPrecision: .float64, windowLength: 8,
        hopLength: 8, accumulation: .direct, weighting: .none)
}

private func results() throws -> [String: MeasurementResult] {
    let source = try #require(
        Bundle.module.url(
            forResource: "primitives", withExtension: "json", subdirectory: "Fixtures/Reference"))
    let fixture = try JSONDecoder().decode(PrimitiveExamples.self, from: Data(contentsOf: source))
    func analyze(_ name: String, stream: String) throws -> LevelWindowResult {
        let vector = try #require(fixture.vectors.first { $0.id == name })
        let epoch = StreamEpoch(streamID: try #require(UUID(uuidString: stream)))
        let worker = try PreparedLevelAnalyzer<Double>(
            configuration: levelExample(), epoch: epoch)
        let interval = try SourceInterval(
            epoch: epoch, startSample: 0,
            sampleCount: Int64(vector.samples.count), sampleRate: vector.sampleRate)
        var emitted: [LevelWindowResult] = []
        _ = try vector.samples.withUnsafeBufferPointer {
            try worker.process($0, interval: interval) { emitted.append($0) }
        }
        try #require(emitted.count == 1)
        let value = emitted[0]
        #expect(value.unweighted.meanSquare.estimate?.value == vector.meanSquare)
        #expect(value.unweighted.rms.estimate?.value == vector.rms)
        return value
    }
    let signal = try analyze("impulse", stream: "00000000-0000-0000-0000-000000000066")
    let silence = try analyze("silence", stream: "00000000-0000-0000-0000-000000010066")
    return try [
        "impulse": signal.measurementResult(kind: .meanSquare, unit: .normalizedSquaredAmplitude),
        "zero": silence.measurementResult(kind: .rms, unit: .normalizedAmplitude),
        "missing": silence.measurementResult(kind: .levelDBFS, unit: .decibelsFullScale),
    ]
}

private struct ProfileExamples {
    private(set) var entries: [String: String] = [:]

    mutating func add<T: Encodable>(
        _ key: String, _ value: T, _ id: ProfileIdentity, upstream: String? = nil,
        outputs: [Output] = []
    ) throws {
        try #require(entries[key] == nil)
        entries[key] = try json(
            Recipe(
                type: String(describing: T.self), identity: id,
                settings: value, outputs: units(outputs), upstream: upstream))
    }

    mutating func archived<T: Encodable>(
        _ key: String, _ value: T, _ profile: SessionArchiveProfile
    ) throws {
        try add(
            key, value, profile.identity(),
            outputs: profile.descriptors().map { ($0.kind, $0.unit) })
    }

    mutating func transforms() throws {
        for definition in WindowDefinition.allCases {
            let window = try WindowSpecification(
                definition: definition, sampleCount: 512, sampleRate: 16000)
            try add("framing." + definition.rawValue, window, window.identity())
        }
        let window = try WindowSpecification(
            definition: .rectangular, sampleCount: 512, sampleRate: 16000)
        let framing = try FramingConfiguration(window: window, hopLength: 160)
        try add("framing.grid", framing, framing.identity())
        let layout = try SpectrogramLayout(
            framing: framing, transformLength: 512, channels: .arithmeticMean)
        let spectrum = layout.spectrum
        try add("fourier.fft", spectrum.transform, spectrum.transform.identity())
        try add("fourier.power", spectrum, spectrum.identity())
        try add("spectra.frames", layout, layout.profile)
        try add("spectra.columns", SpectralProductConfiguration.spectrogram(layout), layout.profile)
        let weighted = try SpectrogramLayout(
            framing: framing, transformLength: 512, channels: .arithmeticMean,
            weighting: .newlyCoveredSamples)
        try add("spectra.duration", weighted, weighted.profile)
        for source in [SpectralShapeSource.frame, .longTermSpectrum] {
            let perFrame = source == .frame
            let grid = perFrame ? layout : weighted
            let profile = try SpectralShapeProfile(
                source: source, weighting: perFrame ? .power : .binRMSMagnitude,
                analysisBand: .init(lowerHz: 0, upperHz: 8000), relativeLogFloorDB: -100,
                bandRatio: .init(
                    name: .init(name: "low-over-high", version: 1),
                    numerator: .init(lowerHz: 100, upperHz: 1000),
                    denominator: .init(lowerHz: 1000, upperHz: 4000)),
                fitBand: .init(lowerHz: 100, upperHz: 4000),
                fitCoordinate: perFrame ? .octavesFromOneHertz : .hertz,
                regressionWeighting: perFrame ? .uniform : .shapeWeight)
            try add(
                "shape." + source.rawValue, profile, profile.identity(for: grid),
                upstream: perFrame ? "spectra.frames" : "spectra.duration",
                outputs: SpectralShapeDescriptor.allCases.map {
                    ($0.kind, $0.unit(for: profile.fitCoordinate))
                })
        }
    }

    mutating func cepstra() throws -> CPPSProfile {
        let whole = try CPPSProfile.murtonRecipePraat7(
            sourceSampleRate: 16000, declaredInputBandwidthHz: 8000)
        let preview = try CPPSProfile(
            cepstrogram: CepstrogramConfiguration(
                sourceSampleRate: 16000, declaredInputBandwidthHz: 8000,
                conditioningMethod: .streamingPreview(lobes: 16, cutoffFraction: 0.9)),
            settings: .murtonRecipePraat7())
        try add(
            "cepstrum.columns", SpectralProductConfiguration.powerCepstrogram(preview.cepstrogram),
            preview.cepstrogram.identity())
        let pretrend = try CPPSProfile(
            cepstrogram: whole.cepstrogram,
            settings: .init(subtractTrendBeforeSmoothing: true, prominence: .murtonRecipePraat7()))
        try archived("cpps.pretrend", pretrend, .cpps(pretrend))
        let frame = whole.cepstrogram.frame
        try add("cepstrum.frame", frame, frame.identity())
        for (name, profile) in [("interval", whole), ("preview", preview)] {
            _ = try CPPSLayout(profile: profile)
            let cepstrogram = profile.cepstrogram
            let conditioning = cepstrogram.conditioning
            try add("conditioning." + name, conditioning, conditioning.identity())
            try add("cepstrum." + name, cepstrogram, cepstrogram.identity())
            let cpp = try CPPProfile(cepstrogram: cepstrogram, settings: .murtonRecipePraat7())
            try archived("cpp." + name, cpp, .cpp(cpp))
            try archived("cpps." + name, profile, .cpps(profile))
        }
        for method in CPPFitMethod.allCases {
            for interpolation in CPPPeakInterpolation.allCases {
                let profile = try CPPProfile(
                    frame: frame,
                    settings: .init(interpolation: interpolation, fitMethod: method))
                _ = try CPPLayout(profile: profile)
                try archived(
                    "cpp." + method.rawValue + "-" + interpolation.rawValue, profile,
                    .cpp(profile))
            }
        }
        let external = try MaskProvenance(
            kind: .externalAnnotation,
            identifier: .init(name: "example-annotation", version: 1))
        try add("selection.annotation", external, external.identity())
        let statistics: [CPPSStatisticProfile] = try [
            .init(
                measurement: whole, population: .allEligible,
                selection: .init(), provenances: [], aggregation: .equalFrameMean),
            .init(
                measurement: whole, population: .silenceExcluded,
                selection: .init(rejectedTags: [.silence]), provenances: [external]),
            .init(
                measurement: whole, population: .voiceOnly,
                selection: .init(selectionSources: [0]), provenances: [external]),
            .init(
                measurement: preview, population: .customSelection,
                selection: .init(selectionSources: [0]), provenances: [external],
                aggregation: .rollingFrameMean, rollingWindowSeconds: 1),
        ]
        for statistic in statistics {
            try add(
                "cpps-summary." + statistic.population.rawValue, statistic, statistic.identity(),
                outputs: [(.cpps, .decibelsRatio)])
        }
        return preview
    }

    mutating func cycles() throws {
        let contour = try PulseF0Contour(
            sampleRate: 16000, sampleCount: 1600,
            firstCenterSeconds: 0.01, stepSeconds: 0.01, ceilingHz: 700,
            frequenciesHz: [0, 200, 200, 200, 200, 200, 200, 200, 0])
        try add("pulses.contour", contour, contour.identity())
        for support in [PulseSupportDefinition.completeInterval, .independentlyAnchoredBlock] {
            let profile = try PulseConfiguration(sampleRate: 16000, support: support)
            try add("pulses." + support.rawValue, profile, profile.identity())
        }
        for rolling in [false, true] {
            let name = rolling ? "rolling" : "sustained"
            let jitter = try JitterConfiguration(
                sampleRate: 16000,
                applicability: rolling ? .exploratoryRolling : .sustainedPhonation,
                rollingWindowSampleCount: rolling ? 16000 : nil)
            let shimmer = try ShimmerConfiguration(
                sampleRate: 16000,
                applicability: rolling ? .exploratoryRolling : .sustainedPhonation,
                rollingWindowSampleCount: rolling ? 16000 : nil)
            try add(
                "jitter." + name, jitter, jitter.identity(),
                outputs: JitterVariant.allCases.map { ($0.measurementKind, $0.unit) })
            try add(
                "shimmer." + name, shimmer, shimmer.identity(),
                outputs: ShimmerVariant.allCases.map { ($0.measurementKind, $0.unit) })
        }
    }

    mutating func vocalTract() throws {
        let pitch = try YINConfiguration(
            sampleRate: 16000, pitchFloorHz: 80,
            pitchCeilingHz: 450, integrationLength: 599, hopLength: 160)
        try archived("yin.matched", pitch, .yin(pitch))
        let burg = try BurgFormantProfile(sourceSampleRate: 16000)
        try archived("formants.burg", burg, .burgFormants(burg))
        let bound = try SessionArchiveProfile.pitchBoundBurgFormants(
            burg, pitchProfile: pitch.identity(), supportMatched: true)
        try archived("formants.pitch-bound", bound, bound)
        let fit = try HarmonicFitProfile(sourceSampleRate: 16000, pitch: .yin(pitch))
        try archived("harmonics.fit", fit, .harmonicFit(fit))
        let correction = try HarmonicCorrectionProfile(fit: fit, formants: burg)
        try archived("correction.f1-f2", correction, .harmonicCorrection(correction))
    }

    mutating func schedule(_ preview: CPPSProfile) throws {
        let fixture = try levelExample()
        try archived("levels.example", fixture, .levels(fixture))
        let levels = try LevelConfiguration(
            sampleRate: 16000, inputPrecision: .float64,
            windowLength: 400, hopLength: 160, accumulation: .direct, weighting: .none)
        try archived("levels.direct", levels, .levels(levels))
        let weighted = try LevelConfiguration(
            sampleRate: 16000, inputPrecision: .float64,
            windowLength: 400, hopLength: 160, accumulation: .compensatedSliding,
            weighting: .bs1770Revision5(warmupSampleCount: 480))
        try archived("levels.weighted", weighted, .levels(weighted))
        let energy = try EnergyEligibilityConfiguration(
            sampleRate: 16000,
            declaredInputBandwidthHz: 8000, windowSamples: 160)
        try add("energy.gate", energy, energy.provenance().identity())
        let speech = try LTSFConfiguration(sampleRate: 16000, declaredInputBandwidthHz: 8000)
        try add("activity.flatness", speech, speech.identity())
        for backend in YINDifferenceBackend.allCases {
            let value = try YINConfiguration(
                sampleRate: 16000, hopLength: 160, differenceBackend: backend)
            try archived("yin." + backend.rawValue, value, .yin(value))
        }
        let tracker = try YINTrackerConfiguration()
        try add("yin.tracker", tracker, tracker.identity())
        let tracked = try YINProfile(
            estimator: YINConfiguration(
                sampleRate: 16000,
                hopLength: 160), tracker: tracker)
        try archived("yin.tracked", tracked, .trackedYIN(tracked))
        let swipe = try SWIPEPrimeConfiguration(sampleRate: 16000, hopLength: 160)
        try archived("swipe.prime", swipe, .swipePrime(swipe))
        for method in HNRMethod.allCases {
            for mode in [HNRNormalizationDefinition.wholeInterval, .causalWindow] {
                let hnr = try HNRConfiguration(
                    method: method, sampleRate: 16000, normalization: mode)
                try archived("hnr." + method.rawValue + "-" + mode.rawValue, hnr, .hnr(hnr))
            }
        }
        let causal = try HNRConfiguration(
            method: .autocorrelation, sampleRate: 16000,
            normalization: .causalWindow)
        let cc = try HNRConfiguration(method: .forwardCrossCorrelation, sampleRate: 16000)
        let external = try MaskProvenance(
            kind: .externalAnnotation,
            identifier: .init(name: "example-annotation", version: 1))
        let selections: [HNRStatisticProfile] = try [
            .init(
                measurement: causal, population: .allEligible, selection: .init(), provenances: []),
            .init(
                measurement: cc, population: .silenceExcluded,
                selection: .init(rejectedTags: [.silence]), provenances: [external]),
            .init(
                measurement: cc, population: .voiceOnly,
                selection: .init(selectionSources: [0]), provenances: [external]),
            .init(
                measurement: causal, population: .customSelection,
                selection: .init(selectionSources: [0]), provenances: [external]),
        ]
        for selection in selections {
            try archived(
                "hnr-summary." + selection.population.rawValue, selection, .hnrStatistic(selection))
        }
        let profile = try AnalysisScheduleProfile(
            inputFormat: .init(sampleRate: 16000, channelCount: 1, encoding: .float64),
            channels: .arithmeticMean, levels: weighted, pitch: tracked, cpps: preview,
            hnr: causal, swipePrime: swipe)
        try archived("schedule.shared", profile, .schedule(profile))
    }

    func document() throws -> Data {
        let acceptedUnits = try units(
            MeasurementKind.allCases.flatMap { kind in
                MeasurementUnit.allCases.filter(kind.accepts).map { (kind, $0) }
            })
        let rows = try entries.sorted { $0.key < $1.key }.map { name, value in
            "    " + (try json(name)) + ": " + value
        }.joined(separator: ",\n")
        let signposts = DiagnosticStage.allCases.map { String(describing: $0.signpostName) }
            .sorted()
        let warnings: [MeasurementWarning] = [
            .clipping, .lowConfidence, .partialCoverage, .exploratoryApplicability,
        ]
        let fixture = try #require(
            Bundle.module.url(
                forResource: "profile-v1", withExtension: "json", subdirectory: "Fixtures"))
        let generic = try JSONDecoder().decode(
            AnalysisProfile.self, from: Data(contentsOf: fixture))
        let document = """
            {
              "schemaVersion": 1,
              "results": \(try json(results())),
              "contractExample": \(try json(generic)),
              "feedbackControls": \(try json(PersonalTargetFeedbackConfiguration())),
              "contextMetrics": \(try json(PersonalTargetContextMetric.allCases)),
              "units": \(try json(MeasurementUnit.allCases)),
              "acceptedUnits": \(try json(acceptedUnits)),
              "warnings": \(try json(warnings)),
              "unavailable": \(try json(UnavailabilityReason.allCases)),
              "signposts": \(try json(signposts)),
              "recipes": {
            \(rows)
              }
            }

            """
        return Data(document.utf8)
    }
}

@Test func measurementDossierMatchesNativeProfiles() throws {
    let mode: DiagnosticMode =
        ProcessInfo.processInfo.environment["HDXL_PROFILE_SIGNPOSTS"] == "1"
        ? .detailed : .disabled
    let data = try WorkerDiagnostics(mode: mode).withInterval(.referenceValidation) {
        var examples = ProfileExamples()
        try examples.transforms()
        let preview = try examples.cepstra()
        try examples.cycles()
        try examples.vocalTract()
        try examples.schedule(preview)
        return try examples.document()
    }
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    if ProcessInfo.processInfo.environment["HDXL_PRINT_PROFILE_RECIPES"] == "1" {
        print(
            "BEGIN NATIVE RECIPES\n" + String(decoding: data, as: UTF8.self) + "END NATIVE RECIPES")
    }
    let committed = try Data(
        contentsOf: root.appending(path: "Documentation/Profiles/recipes-v1.json"))
    #expect(committed == data)
}
