import Foundation
import HDXLVoiceProcessing
import Testing

private func replayClip(
    recording: UUID = UUID(), sequence: UInt64 = 0, start: Int64 = (1 << 54) + 55,
    length: Int64 = 48_000, rate: Double = 48_000, file: Int64 = 17,
    wall: Double = 12, bytes: Data = Data([1])
) throws -> ReplayClip {
    let epoch = StreamEpoch(streamID: recording, sequence: sequence)
    let source = try SourceInterval(
        epoch: epoch, startSample: start, sampleCount: length, sampleRate: rate)
    return try ReplayClip(
        media: CalibrationMediaReference(
            referenceIdentifier: "synthetic-replay", originalRecordingID: recording,
            content: CalibrationDigest(bytes: bytes), byteCount: Int64(bytes.count)),
        recording: SessionArchiveSource(
            origin: AnalysisScheduleOrigin(
                source: SourceInterval(
                    epoch: epoch, startSample: start, sampleCount: 0, sampleRate: rate),
                continuityEpoch: StreamEpoch(streamID: UUID()), hostStartNanoseconds: UInt64.max,
                wallClockStartUnixSeconds: wall),
            acquisition: SessionAcquisitionMetadata(conditions: CalibrationRecordingConditions())),
        mapping: SessionArchiveMediaMapping(sourceIndex: 0, source: source, fileStartSample: file))
}

@Test func replayClocksPreserveLargeFileAndAcquisitionCoordinatesAtEveryBoundary() throws {
    let clip = try replayClip(start: Int64.max - 48_000, file: Int64.max - 48_000)
    for offset: Int64 in [0, 1, 1599, 1600, 1601, 47_999, 48_000] {
        let cursor = try clip.cursor(atOffset: offset)
        #expect(cursor.startSample == Int64.max - 48_000 + offset)
        #expect(try clip.cursor(atFileSample: clip.fileSample(of: cursor)) == cursor)
        #expect(try clip.cursor(atSeconds: Double(offset) / 48000) == cursor)
    }
    #expect(clip.end.startSample == Int64.max)
    for invalid in [-1.0, .nan, .infinity, 1.01] {
        #expect(throws: ReplayError.invalidPosition) { try clip.cursor(atSeconds: invalid) }
    }
    #expect(throws: ReplayError.invalidPosition) { try clip.cursor(atFileSample: .min) }
    #expect(throws: ReplayError.invalidPosition) { try clip.interval(offset: 1, count: .max) }
    #expect(throws: ReplayError.invalidPosition) { try clip.cursor(atOffset: .min) }
    #expect(throws: ReplayError.invalidClip) { try replayClip(length: 1_000_000_001) }
}

@Test func replayAlignmentPreservesSameSourceTrimsAndRefusesGapsAndEpochChanges() throws {
    let id = UUID()
    let primary = try replayClip(recording: id)
    let start = primary.source.startSample
    let trimmed = try replayClip(recording: id, start: start + 7, length: 10_003, file: 24)
    let link = try ReplayLink(primary: primary, secondary: trimmed, alignment: .sharedSource)
    #expect(link.toPrimary(trimmed.source) == trimmed.source)
    #expect(link.toSecondary(primary.start) == nil)
    #expect(link.toSecondary(primary.source) == nil)
    #expect(link.toSecondary(trimmed.end) == trimmed.end)
    #expect(link.secondaryStartSecondsFromPrimary == 7.0 / 48000)
    #expect(throws: ReplayError.invalidAlignment) {
        try ReplayLink(primary: primary, secondary: trimmed, alignment: .elapsed)
    }
    for other in [
        try replayClip(recording: id, sequence: 1),
        try replayClip(recording: id, start: start + 48_010, file: 48_027),
        try replayClip(recording: id, file: 18),
        try replayClip(recording: id, bytes: Data([2])),
        try replayClip(recording: id, rate: 16000),
        try replayClip(),
    ] {
        #expect(throws: ReplayError.invalidAlignment) {
            try ReplayLink(primary: primary, secondary: other, alignment: .sharedSource)
        }
    }
}

@Test func replayTakeAlignmentIsExplicitReversibleAndIgnoresWallTime() throws {
    let a = try replayClip(wall: 9_000_000_000)
    let b = try replayClip(start: 9, length: 16000, rate: 16000, file: 10, wall: -2_000_000)
    let elapsed = try ReplayLink(primary: a, secondary: b, alignment: .elapsed)
    #expect(elapsed.toSecondary(a.source) == b.source)
    #expect(elapsed.toPrimary(b.end) == a.end)
    let short = try a.interval(offset: 0, count: 1)
    #expect(elapsed.toSecondary(short) == nil)
    let first = try a.cursor(atOffset: 12_000)
    let second = try b.cursor(atOffset: 8000)
    let anchored = try ReplayLink(
        primary: a, secondary: b, alignment: .anchors(primary: first, secondary: second))
    #expect(anchored.secondaryStartSecondsFromPrimary == -0.25)
    #expect(anchored.toSecondary(first) == second)
    #expect(anchored.toPrimary(second) == first)
    let selection = try a.interval(offset: 6000, count: 6000)
    let expected = try b.interval(offset: 6000, count: 2000)
    #expect(anchored.toSecondary(selection) == expected)
    #expect(anchored.toPrimary(expected) == selection)
    #expect(anchored.toSecondary(a.end) == nil)
    #expect(anchored.toPrimary(b.start) == nil)
    #expect(anchored.toPrimary(first) == nil)
    #expect(try elapsed.toSecondary(first) == b.cursor(atOffset: 4000))
    for bad in [a.source, second] {
        #expect(throws: ReplayError.invalidAlignment) {
            try ReplayLink(
                primary: a, secondary: b, alignment: .anchors(primary: bad, secondary: second))
        }
    }
}

@Test func replayRenderClockResamplesPlayerFramesAndRejectsRegressions() throws {
    let clip = try replayClip(length: 16000, rate: 16000)
    let origin = Int64.max - 100_000
    var clock = try ReplayRenderClock(
        clip: clip, start: clip.cursor(atOffset: 17), firstPlayerSample: origin)
    func accept(sample: Int64, sampleRate: Double, hostTicks: UInt64?) -> Bool {
        clock.observe(sample: sample, sampleRate: sampleRate, hostTicks: hostTicks)
    }
    #expect(accept(sample: origin + 3, sampleRate: 48000, hostTicks: 11))
    #expect(try clip.offset(of: clock.position) == 18)
    #expect(!accept(sample: origin + 2, sampleRate: 48000, hostTicks: 12))
    #expect(!accept(sample: origin + 6, sampleRate: 48000, hostTicks: 10))
    #expect(!accept(sample: origin + 6, sampleRate: 16000, hostTicks: 12))
    #expect(!accept(sample: origin + 6, sampleRate: .nan, hostTicks: nil))
    #expect(clock.hostTicks == 11)
    #expect(try clip.offset(of: clock.position) == 18)
    #expect(accept(sample: origin + 4800, sampleRate: 48000, hostTicks: nil))
    #expect(try clip.offset(of: clock.position) == 1617)
    #expect(accept(sample: .max, sampleRate: 48000, hostTicks: .max))
    #expect(clock.position == clip.end)
}

@Test func replayFractionalRateAlignmentPreservesExactTerminalAnchors() throws {
    let a = try replayClip(start: Int64.max - 7, length: 7, rate: 44_100.1)
    let b = try replayClip(length: 7, rate: 48_000)
    let link = try ReplayLink(
        primary: a, secondary: b, alignment: .anchors(primary: a.end, secondary: b.end))
    #expect(link.toSecondary(a.end) == b.end)
    #expect(link.toPrimary(b.end) == a.end)
    #expect(try link.toSecondary(a.interval(offset: 1, count: 6)) == b.source)
    #expect(link.toSecondary(a.source) == nil)
    #expect(try link.toPrimary(b.interval(offset: 6, count: 1)) == a.interval(offset: 6, count: 1))
    let swapped = try ReplayLink(
        primary: b, secondary: a, alignment: .anchors(primary: b.end, secondary: a.end))
    #expect(swapped.toPrimary(a.end) == b.end)
    #expect(swapped.toSecondary(b.end) == a.end)
}

@Test func replayFractionalRateProjectionRespectsTheExactDurationBoundary() throws {
    let a = try replayClip(start: Int64.max - 7, length: 7, rate: 44_100.1)
    let b = try replayClip(length: 14, rate: 88_200.2)
    for mode: ReplayAlignment in [.elapsed, .anchors(primary: a.end, secondary: b.end)] {
        let link = try ReplayLink(primary: a, secondary: b, alignment: mode)
        #expect(link.toSecondary(a.end) == b.end)
        #expect(link.toPrimary(b.start) == a.start)
        #expect(link.toSecondary(a.source) == b.source)
        #expect(link.toPrimary(b.source) == a.source)
    }
    // These products round to the same Double despite a genuinely shorter B.
    let longer = try replayClip(length: 51, rate: 44_100.1)
    let shorter = try replayClip(length: 102, rate: Double(88_200.2).nextUp)
    let elapsed = try ReplayLink(primary: longer, secondary: shorter, alignment: .elapsed)
    #expect(elapsed.toSecondary(longer.end) == nil)
    #expect(elapsed.toPrimary(shorter.source) == longer.source)
    let anchored = try ReplayLink(
        primary: longer, secondary: shorter,
        alignment: .anchors(primary: longer.end, secondary: shorter.end))
    #expect(anchored.toSecondary(longer.start) == nil)
    #expect(anchored.toPrimary(shorter.source) == longer.source)
}
