import AVFAudio
import Foundation
import HDXLVoiceProcessing

/// Worker-side immutable source for replay and independent finite analyses.
/// The host supplies private scratch space. The last owner releases the copy.
/// No original filename or decoder error escapes to the inspection snapshot.
///
/// Synchronization audit. The immutable snapshot is published after writer
/// closure. Analysis creates an independent decoder and scheduler per call.
/// ReplayPlayer retains the asset and closes its own file on the main actor
/// before releasing the asset. Readers share neither buffers nor file offsets.
/// The host must keep the private scratch directory immutable for this lifetime.
public final class ReplayAudioAsset: Sendable {
    public let recording: ReplayRecording
    let snapshot: CalibrationMediaSnapshot
    let limits: SessionArchiveReplayLimits

    private init(
        snapshot: CalibrationMediaSnapshot, recording: ReplayRecording,
        limits: SessionArchiveReplayLimits
    ) {
        self.snapshot = snapshot
        self.recording = recording
        self.limits = limits
    }

    /// Import an explicit host-selected file. With no acquisition anchor the
    /// source clock is the file clock, including the trim. Reuse the original
    /// recording ID when opening another trim of the same file.
    public static func importFile(
        at url: URL, scratchDirectory: URL, limits: SessionArchiveReplayLimits,
        maximumMediaBytes: Int64 = 256 * 1024 * 1024, originalRecordingID: UUID = UUID(),
        fileStartSample: Int64 = 0, sampleCount: Int64? = nil,
        origin: AnalysisScheduleOrigin? = nil, acquisition: SessionAcquisitionMetadata? = nil,
        mask: PreparedAnalysisMask? = nil, waveformBuckets: Int = 1024,
        shouldContinue: () -> Bool = { true }
    ) throws -> ReplayAudioAsset {
        guard (1...4_294_967_296).contains(maximumMediaBytes),
            (1...4096).contains(waveformBuckets), (0..<Int64.max).contains(fileStartSample)
        else { throw ReplayError.invalidClip }
        if let sampleCount {
            guard sampleCount > 0, sampleCount <= Int64.max - fileStartSample else {
                throw ReplayError.invalidClip
            }
            guard sampleCount <= limits.maximumSourceSamples else {
                throw ReplayError.capacityExceeded
            }
        }
        do {
            guard shouldContinue() else { throw ReplayError.cancelled }
            let snapshot = try CalibrationMediaSnapshot(
                original: url, scratchDirectory: scratchDirectory,
                maximumMediaBytes: maximumMediaBytes, expected: nil
            ) { _ in shouldContinue() }
            let media = try CalibrationMediaReference(
                referenceIdentifier: "replay-import", originalRecordingID: originalRecordingID,
                content: snapshot.digest, byteCount: snapshot.byteCount)
            let file = try AVAudioFile(
                forReading: snapshot.url, commonFormat: .pcmFormatFloat32, interleaved: false)
            defer { file.close() }
            let rate = file.processingFormat.sampleRate
            guard fileStartSample < file.length else { throw ReplayError.invalidClip }
            let count = sampleCount ?? (file.length - fileStartSample)
            guard count > 0, count <= file.length - fileStartSample else {
                throw ReplayError.invalidClip
            }
            let epoch = StreamEpoch(streamID: originalRecordingID)
            let anchor =
                try origin
                ?? AnalysisScheduleOrigin(
                    source: SourceInterval(
                        epoch: epoch, startSample: fileStartSample, sampleCount: 0, sampleRate: rate
                    ),
                    continuityEpoch: epoch)
            let metadata =
                try acquisition
                ?? SessionAcquisitionMetadata(conditions: CalibrationRecordingConditions())
            let source = try SourceInterval(
                epoch: anchor.source.epoch, startSample: anchor.source.startSample,
                sampleCount: count, sampleRate: rate)
            let clip = try ReplayClip(
                media: media,
                recording: SessionArchiveSource(origin: anchor, acquisition: metadata),
                mapping: SessionArchiveMediaMapping(
                    sourceIndex: 0, source: source, fileStartSample: fileStartSample))
            return try prepare(
                snapshot, file: file, clip: clip, archive: nil, mask: mask, limits: limits,
                waveformBuckets: waveformBuckets, shouldContinue: shouldContinue)
        } catch CalibrationFileFailure.cancelled {
            throw ReplayError.cancelled
        } catch CalibrationFileFailure.mediaTooLarge {
            throw ReplayError.capacityExceeded
        } catch { throw (error as? ReplayError) ?? .unavailableMedia }
    }

    /// Explicitly open one verified embedded mapping. Inspection of a session
    /// with omitted audio is still available through SessionArchiveFiles.inspect.
    public static func openSession(
        at url: URL, planIndex: UInt32, scratchDirectory: URL,
        archiveLimits: SessionArchiveLimits, replayLimits: SessionArchiveReplayLimits,
        waveformBuckets: Int = 1024, shouldContinue: () -> Bool = { true }
    ) throws -> ReplayAudioAsset {
        guard (1...4096).contains(waveformBuckets) else {
            throw SessionArchiveError.invalidConfiguration
        }
        return try SessionArchiveAudioReplay.withPlan(
            at: url, planIndex: planIndex, scratchDirectory: scratchDirectory,
            archiveLimits: archiveLimits, replayLimits: replayLimits, shouldContinue: shouldContinue
        ) { mediaURL, id, completion, plan, series, profile, source, reference, mapping, mask in
            do {
                let snapshot = try CalibrationMediaSnapshot(
                    original: mediaURL, scratchDirectory: scratchDirectory,
                    maximumMediaBytes: Int64(archiveLimits.maximumEmbeddedMediaBytes),
                    expected: reference.media
                ) { _ in shouldContinue() }
                _ = try SessionArchiveAudioReplay.inspectDecoder(
                    snapshot.url, profile: profile, expected: reference.decoder)
                let (metric, algorithm) = try SessionArchiveAudioReplay.metric(
                    for: series, profile: profile)
                let receipt = try ReplayArchiveReceipt(
                    archiveID: id, planIndex: planIndex, seriesIndex: plan.seriesIndex,
                    completion: completion, originalDecoder: reference.decoder,
                    recipe: ReplayRecipe(profile: profile, metric: metric, algorithm: algorithm),
                    measurement: series.measurement)
                let file = try AVAudioFile(
                    forReading: snapshot.url, commonFormat: .pcmFormatFloat32, interleaved: false)
                defer { file.close() }
                let clip = try ReplayClip(
                    media: reference.media, recording: source, mapping: mapping)
                return try prepare(
                    snapshot, file: file, clip: clip, archive: receipt, mask: mask,
                    limits: replayLimits, waveformBuckets: waveformBuckets,
                    shouldContinue: shouldContinue)
            } catch CalibrationFileFailure.cancelled, ReplayError.cancelled {
                throw SessionArchiveError.cancelled
            } catch ReplayError.capacityExceeded {
                throw SessionArchiveError.sizeLimitExceeded
            } catch { throw (error as? SessionArchiveError) ?? .incompatibleMedia }
        }
    }

    private static func prepare(
        _ snapshot: CalibrationMediaSnapshot, file: AVAudioFile, clip: ReplayClip,
        archive: ReplayArchiveReceipt?, mask: PreparedAnalysisMask?,
        limits: SessionArchiveReplayLimits, waveformBuckets: Int, shouldContinue: () -> Bool
    ) throws -> ReplayAudioAsset {
        let source = clip.source
        guard source.sampleCount <= limits.maximumSourceSamples,
            source.durationSeconds <= limits.maximumSourceSeconds
        else { throw ReplayError.capacityExceeded }
        let format = file.processingFormat
        guard format.sampleRate == source.sampleRate, (1...32).contains(format.channelCount),
            try clip.fileSample(of: clip.end) <= file.length
        else { throw ReplayError.invalidClip }
        if let mask {
            let region =
                try mask.provenance.scope == .selected
                ? mask.timeline.selectedRegion(containing: source)
                : mask.timeline.eligibleRegion(containing: source)
            guard region != nil else { throw ReplayError.invalidClip }
        }
        let decoder = try CalibrationDecoderProvenance(
            AudioFileDecodingProvenance(
                url: snapshot.url, storage: AudioFileStorageFormat(file.fileFormat),
                decodedPCM: PCMFormat(
                    sampleRate: format.sampleRate, channelCount: Int(format.channelCount),
                    layout: .planar),
                fileSampleCount: file.length, decoderIdentifier: "apple-avaudiofile-native-pcm-v1",
                platformVersion: ProcessInfo.processInfo.operatingSystemVersionString))
        let waveform = try envelope(
            file, clip: clip, capacity: limits.decodedChunkCapacity, buckets: waveformBuckets,
            shouldContinue: shouldContinue)
        let recording = ReplayRecording(
            clip: clip, decoder: decoder, archive: archive, mask: mask, waveform: waveform)
        return ReplayAudioAsset(snapshot: snapshot, recording: recording, limits: limits)
    }

    /// One bounded pass. The bucket grid is independent of decoder read sizes.
    private static func envelope(
        _ file: AVAudioFile, clip: ReplayClip, capacity: Int, buckets: Int,
        shouldContinue: () -> Bool
    ) throws -> [ReplayEnvelope] {
        let format = file.processingFormat
        guard
            let buffer = AVAudioPCMBuffer(
                pcmFormat: format, frameCapacity: AVAudioFrameCount(capacity))
        else { throw ReplayError.unavailableMedia }
        file.framePosition = clip.mapping.fileStartSample
        guard file.framePosition == clip.mapping.fileStartSample else {
            throw ReplayError.invalidClip
        }
        let total = clip.source.sampleCount
        let count = min(Int64(buckets), total)
        var waveform: [ReplayEnvelope] = []
        waveform.reserveCapacity(Int(count))
        var offset: Int64 = 0
        var start: Int64 = 0
        var end = total / count
        var low = Float.infinity
        var high = -Float.infinity
        while offset < total {
            guard shouldContinue() else { throw ReplayError.cancelled }
            let requested = AVAudioFrameCount(min(total - offset, Int64(capacity)))
            try file.read(into: buffer, frameCount: requested)
            guard buffer.frameLength > 0, buffer.frameLength <= requested,
                let planes = buffer.floatChannelData
            else { throw ReplayError.unavailableMedia }
            for index in 0..<Int(buffer.frameLength) {
                for channel in 0..<Int(format.channelCount) {
                    guard planes[channel][index].isFinite else {
                        throw ReplayError.unavailableMedia
                    }
                }
                low = min(low, planes[0][index])
                high = max(high, planes[0][index])
                offset += 1
                if offset == end {
                    waveform.append(
                        try ReplayEnvelope(
                            source: clip.interval(offset: start, count: end - start),
                            minimum: low, maximum: high))
                    start = end
                    end = total * (Int64(waveform.count) + 1) / count
                    low = .infinity
                    high = -.infinity
                }
            }
        }
        guard shouldContinue() else { throw ReplayError.cancelled }
        return waveform
    }
}
