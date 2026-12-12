import Foundation
import HDXLVoiceProcessing
import HDXLVoiceProcessingAudio
import Testing

@Test func replayImportBoundsAndCancellationCleanPrivateStorage() throws {
    let directory = try sessionFileTestDirectory()
    let file = try schedulingWAV([Int16](repeating: 1, count: 40_000), rate: 16000, channels: 1)
    defer {
        try? FileManager.default.removeItem(at: directory)
        try? FileManager.default.removeItem(at: file)
    }
    let limits = try SessionArchiveReplayLimits(decodedChunkCapacity: 31)
    let missing = directory.appendingPathComponent("missing.wav")
    for count: Int64 in [.min, -1, 0] {
        #expect(throws: ReplayError.invalidClip) {
            try ReplayAudioAsset.importFile(
                at: missing, scratchDirectory: directory, limits: limits, sampleCount: count)
        }
    }
    #expect(throws: ReplayError.invalidClip) {
        try ReplayAudioAsset.importFile(
            at: missing, scratchDirectory: directory, limits: limits, fileStartSample: .max - 1,
            sampleCount: 2)
    }
    #expect(throws: ReplayError.capacityExceeded) {
        try ReplayAudioAsset.importFile(
            at: missing, scratchDirectory: directory, limits: limits,
            sampleCount: limits.maximumSourceSamples + 1)
    }
    #expect(throws: ReplayError.unavailableMedia) {
        try ReplayAudioAsset.importFile(
            at: missing, scratchDirectory: directory, limits: limits,
            sampleCount: limits.maximumSourceSamples)
    }
    #expect(throws: ReplayError.capacityExceeded) {
        try ReplayAudioAsset.importFile(
            at: file, scratchDirectory: directory, limits: limits, maximumMediaBytes: 100)
    }
    #expect(throws: ReplayError.invalidClip) {
        try ReplayAudioAsset.importFile(
            at: file, scratchDirectory: directory, limits: limits, fileStartSample: 40_000)
    }
    #expect(throws: ReplayError.invalidClip) {
        try ReplayAudioAsset.importFile(
            at: file, scratchDirectory: directory, limits: limits, waveformBuckets: 4097)
    }
    #expect(throws: ReplayError.capacityExceeded) {
        try ReplayAudioAsset.importFile(
            at: file, scratchDirectory: directory,
            limits: SessionArchiveReplayLimits(maximumSourceSeconds: 2))
    }
    for allowed in [0, 2, 10] {
        var calls = 0
        #expect(throws: ReplayError.cancelled) {
            try ReplayAudioAsset.importFile(at: file, scratchDirectory: directory, limits: limits) {
                calls += 1
                return calls <= allowed
            }
        }
        #expect(calls == allowed + 1)
    }
    #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path).isEmpty)
}

@Test func replayImportRequiresOneContinuousMaskRegion() throws {
    let directory = try sessionFileTestDirectory()
    let file = try schedulingWAV([Int16](repeating: 8192, count: 512), rate: 16000, channels: 1)
    defer {
        try? FileManager.default.removeItem(at: directory)
        try? FileManager.default.removeItem(at: file)
    }
    let id = UUID()
    let epoch = StreamEpoch(streamID: id)
    let mask = try PreparedAnalysisMask(
        timeline: MaskTimeline(
            MaskPlan(
                source: SourceInterval(
                    epoch: epoch, startSample: 0, sampleCount: 512, sampleRate: 16000),
                provenances: [
                    MaskProvenance(
                        kind: .externalAnnotation,
                        identifier: VersionedIdentifier(name: "synthetic-gap", version: 1))
                ],
                policy: MaskSelectionPolicy(),
                observations: [
                    MaskObservation(
                        source: SourceInterval(
                            epoch: epoch, startSample: 99, sampleCount: 3, sampleRate: 16000),
                        provenanceIndex: 0, tags: [.missingAcquisition])
                ])),
        scope: .allEligible)
    let limits = try SessionArchiveReplayLimits()
    #expect(throws: ReplayError.invalidClip) {
        try ReplayAudioAsset.importFile(
            at: file, scratchDirectory: directory, limits: limits, originalRecordingID: id,
            mask: mask)
    }
    let after = try ReplayAudioAsset.importFile(
        at: file, scratchDirectory: directory, limits: limits, originalRecordingID: id,
        fileStartSample: 102, mask: mask)
    #expect(after.recording.clip.start.startSample == 102)
    #expect(after.recording.clip.end.startSample == 512)
    #expect(after.recording.waveform.count == 410)
    #expect(after.recording.waveform.allSatisfy { $0.minimum == 0.25 && $0.maximum == 0.25 })
}

@Test func replayImportValidatesEveryChannelIncludingTheOneOutsideTheEnvelope() throws {
    let directory = try sessionFileTestDirectory()
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).wav")
    defer {
        try? FileManager.default.removeItem(at: directory)
        try? FileManager.default.removeItem(at: file)
    }
    // Independent stereo IEEE Float32 WAVE. Only the final right sample
    // changes, so an envelope-only reader cannot distinguish these files.
    func write(_ right: Float) throws {
        var bytes = Data("RIFF".utf8)
        func integer<T: FixedWidthInteger>(_ value: T) {
            var little = value.littleEndian
            withUnsafeBytes(of: &little) { bytes.append(contentsOf: $0) }
        }
        let frames = 33
        integer(UInt32(48 + frames * 8))
        bytes.append(contentsOf: "WAVEfmt ".utf8)
        integer(UInt32(16))
        integer(UInt16(3))
        integer(UInt16(2))
        integer(UInt32(16000))
        integer(UInt32(128000))
        integer(UInt16(8))
        integer(UInt16(32))
        bytes.append(contentsOf: "fact".utf8)
        integer(UInt32(4))
        integer(UInt32(frames))
        bytes.append(contentsOf: "data".utf8)
        integer(UInt32(frames * 8))
        for index in 0..<frames {
            integer(Float(0.25).bitPattern)
            integer((index == frames - 1 ? right : Float(-0.5)).bitPattern)
        }
        try bytes.write(to: file)
    }
    func read() throws -> ReplayRecording {
        try ReplayAudioAsset.importFile(
            at: file, scratchDirectory: directory,
            limits: SessionArchiveReplayLimits(decodedChunkCapacity: 16)
        ).recording
    }
    try write(0.5)
    let valid = try read()
    #expect(valid.decoder.decodedPCM.channelCount == 2)
    #expect(valid.waveform.count == 33)
    #expect(valid.waveform.allSatisfy { $0.minimum == 0.25 && $0.maximum == 0.25 })
    for invalid: Float in [.nan, .infinity, -.infinity] {
        try write(invalid)
        #expect(throws: ReplayError.unavailableMedia) { try read() }
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path).isEmpty)
    }
}
