import Foundation

/// A single metric and producer in a finite file schedule. A profile may
/// contain both pitch estimators, in which case the producer must be explicit.
public struct ReplayRecipe: Sendable, Hashable {
    public let profile: AnalysisScheduleProfile
    public let identity: ProfileIdentity
    public let metric: ScheduledMetric
    public let algorithm: ScheduledAlgorithm

    public init(
        profile: AnalysisScheduleProfile, metric: ScheduledMetric,
        algorithm: ScheduledAlgorithm? = nil
    ) throws {
        try profile.validate(mode: .finite)
        let selected: ScheduledAlgorithm
        switch metric {
        case .meanSquare, .rms, .peakAmplitude, .crestFactor, .levelDBFS, .clippingFraction,
            .kWeightedEnergy:
            guard profile.levels != nil else { throw ReplayError.incompatibleProfile }
            selected = .levels
        case .fundamentalFrequency:
            if profile.pitch != nil, profile.swipePrime != nil, algorithm == nil {
                throw ReplayError.incompatibleProfile
            }
            if profile.swipePrime != nil, algorithm != .yin {
                selected = .swipePrime
            } else if profile.pitch != nil {
                selected = .yin
            } else {
                throw ReplayError.incompatibleProfile
            }
        case .trackedFundamentalFrequency:
            guard profile.pitch?.tracker != nil else { throw ReplayError.incompatibleProfile }
            selected = .yin
        case .cpp, .cpps:
            guard profile.cpps != nil else { throw ReplayError.incompatibleProfile }
            selected = .cpps
        case .harmonicToNoiseRatio:
            guard profile.hnr != nil else { throw ReplayError.incompatibleProfile }
            selected = .hnr
        }
        guard algorithm == nil || algorithm == selected else {
            throw ReplayError.incompatibleProfile
        }
        self.profile = profile
        identity = try profile.identity()
        self.metric = metric
        self.algorithm = selected
    }
}

/// Provenance of the chosen persisted replay plan, including the original
/// (possibly partial) session status. File imports have no archive receipt.
public struct ReplayArchiveReceipt: Sendable, Hashable {
    public let archiveID: UUID
    public let planIndex: UInt32
    public let seriesIndex: UInt32
    public let completion: SessionArchiveCompletion
    public let originalDecoder: CalibrationDecoderProvenance
    public let recipe: ReplayRecipe
    public let measurement: MeasurementDescriptor

    package init(
        archiveID: UUID, planIndex: UInt32, seriesIndex: UInt32,
        completion: SessionArchiveCompletion, originalDecoder: CalibrationDecoderProvenance,
        recipe: ReplayRecipe, measurement: MeasurementDescriptor
    ) {
        self.archiveID = archiveID
        self.planIndex = planIndex
        self.seriesIndex = seriesIndex
        self.completion = completion
        self.originalDecoder = originalDecoder
        self.recipe = recipe
        self.measurement = measurement
    }
}

/// A peak-preserving summary of the first decoded channel, independent of
/// the channel selection used by a particular analysis.
public struct ReplayEnvelope: Sendable, Hashable {
    public let source: SourceInterval
    public let minimum: Float
    public let maximum: Float

    package init(source: SourceInterval, minimum: Float, maximum: Float) {
        self.source = source
        self.minimum = minimum
        self.maximum = maximum
    }
}

/// A private inspection snapshot without file locations. Extrema can
/// reconstruct the first decoded channel exactly for single-sample buckets.
/// Releasing the audio asset does not erase retained snapshots or results.
public struct ReplayRecording: Sendable, Identifiable {
    public let id: UUID
    public let clip: ReplayClip
    public let decoder: CalibrationDecoderProvenance
    public let archive: ReplayArchiveReceipt?
    public let mask: PreparedAnalysisMask?
    public let waveform: [ReplayEnvelope]

    package init(
        clip: ReplayClip, decoder: CalibrationDecoderProvenance,
        archive: ReplayArchiveReceipt?, mask: PreparedAnalysisMask?, waveform: [ReplayEnvelope]
    ) {
        id = UUID()
        self.clip = clip
        self.decoder = decoder
        self.archive = archive
        self.mask = mask
        self.waveform = waveform
    }

    public func request(_ recipe: ReplayRecipe) throws -> ReplayRequest {
        let format = recipe.profile.inputFormat
        guard format.sampleRate == clip.source.sampleRate,
            format.channelCount == decoder.decodedPCM.channelCount
        else { throw ReplayError.incompatibleProfile }
        return ReplayRequest(recordingID: id, recipe: recipe)
    }
}

/// Each analysis gets a fresh identity, including retries of the same recipe.
public struct ReplayRequest: Sendable, Hashable, Identifiable {
    public let id: UUID
    public let recordingID: UUID
    public let recipe: ReplayRecipe

    fileprivate init(recordingID: UUID, recipe: ReplayRecipe) {
        id = UUID()
        self.recordingID = recordingID
        self.recipe = recipe
    }
}

/// Published only on successful completion of a finite schedule.
public struct ReplayAnalysis: Sendable {
    public let request: ReplayRequest
    public let recording: ReplayRecording
    public let decoder: CalibrationDecoderProvenance
    public let frames: [ScheduledMeasurementExport]

    package init(
        request: ReplayRequest, recording: ReplayRecording, decoder: CalibrationDecoderProvenance,
        frames: [ScheduledMeasurementExport]
    ) {
        self.request = request
        self.recording = recording
        self.decoder = decoder
        self.frames = frames
    }
}
