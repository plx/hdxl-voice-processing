import HDXLVoiceProcessing

extension ReplayAudioAsset {
    /// Run on a worker. Cancellation and measurement capacity are independent
    /// of the player, and neither case publishes a partial series.
    public func analyze(
        _ request: ReplayRequest, maximumMeasurements: Int = 4096,
        shouldContinue: () -> Bool = { true }
    ) throws -> ReplayAnalysis {
        guard request.recordingID == recording.id else { throw ReplayError.invalidClip }
        guard (1...65_536).contains(maximumMeasurements) else { throw ReplayError.capacityExceeded }
        guard shouldContinue() else { throw ReplayError.cancelled }
        let profile = request.recipe.profile
        do {
            let count = Int(recording.clip.source.sampleCount)
            if let cpps = profile.cpps, cpps.cepstrogram.previewHopLength == nil {
                _ = try IntervalCepstrogramLayout(
                    configuration: cpps.cepstrogram, inputSampleCount: count)
            }
            if let hnr = profile.hnr, hnr.normalization == .wholeInterval {
                _ = try HNRIntervalLayout(configuration: hnr, sampleCount: count)
            }
            if profile.inputPrecision == .float32 {
                return try process(Float.self, request, maximumMeasurements, shouldContinue)
            }
            return try process(Double.self, request, maximumMeasurements, shouldContinue)
        } catch { throw (error as? ReplayError) ?? .analysisFailure }
    }

    private func process<Sample: BinaryFloatingPoint & Sendable>(
        _: Sample.Type, _ request: ReplayRequest, _ maximum: Int, _ shouldContinue: () -> Bool
    ) throws -> ReplayAnalysis {
        let clip = recording.clip
        let recipe = request.recipe
        // Retain the snapshot until the independent reader has torn down.
        defer { withExtendedLifetime(snapshot) {} }
        let worker = try PreparedAudioFileSchedule<Sample>(
            url: snapshot.url, profile: recipe.profile, origin: clip.recording.origin,
            fileStartSample: clip.mapping.fileStartSample, sampleCount: clip.source.sampleCount,
            chunkCapacity: limits.decodedChunkCapacity,
            sourceTileCapacity: limits.sourceTileCapacity,
            mask: recording.mask, maskRouting: .singleContinuityRegion)
        defer { worker.cancel() }
        let decoder = try CalibrationDecoderProvenance(worker.decoding)
        guard worker.source == clip.source, decoder.storage == recording.decoder.storage,
            decoder.fileSampleCount == recording.decoder.fileSampleCount,
            decoder.decodedPCM == recipe.profile.inputFormat
        else { throw ReplayError.unavailableMedia }
        var frames: [ScheduledMeasurementExport] = []
        var decoded: Int64 = 0
        var failure: ReplayError?
        while worker.completion == nil {
            guard shouldContinue() else { throw ReplayError.cancelled }
            let progress = try worker.read(maximumChunks: 1) { output in
                guard failure == nil else { return }
                do {
                    guard shouldContinue() else { throw ReplayError.cancelled }
                    guard output.frame.algorithm == recipe.algorithm else { return }
                    guard frames.count < maximum else { throw ReplayError.capacityExceeded }
                    let value = try output.frame.export(recipe.metric)
                    guard value.origin == clip.recording.origin,
                        value.result.profile == recipe.identity,
                        clip.contains(value.dependencyTiming.source)
                    else { throw ReplayError.incompatibleProfile }
                    if let archive = recording.archive, archive.recipe == recipe,
                        value.result.measurement != archive.measurement
                    {
                        throw ReplayError.incompatibleProfile
                    }
                    frames.append(value)
                } catch {
                    failure = (error as? ReplayError) ?? .analysisFailure
                    worker.cancel()
                }
            }
            if let failure { throw failure }
            decoded += progress.decodedSampleCount
        }
        guard !worker.isCancelled, decoded == clip.source.sampleCount else {
            throw ReplayError.analysisFailure
        }
        guard shouldContinue() else { throw ReplayError.cancelled }
        return ReplayAnalysis(
            request: request, recording: recording, decoder: decoder, frames: frames)
    }
}
