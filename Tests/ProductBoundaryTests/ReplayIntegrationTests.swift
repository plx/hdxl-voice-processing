import Foundation
import HDXLVoiceProcessing
import HDXLVoiceProcessingAudio
import HDXLVoiceProcessingVisualization
import Testing

#if os(macOS)
    import Darwin
#endif

private func replayDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
    return url
}

/// Independent mono PCM16 fixture. The source file is removed immediately
/// after the import. Analysis has to use the same bytes as the overview.
private func recording(
    _ directory: URL, samples: [Int16], room: String? = "studio",
    id: UUID = UUID(), mask: PreparedAnalysisMask? = nil, buckets: Int = 100, rate: Int = 16_000
) throws -> ReplayAudioAsset {
    let url = directory.appendingPathComponent("synthetic.wav")
    var bytes = Data("RIFF".utf8)
    func write<T: FixedWidthInteger>(_ value: T) {
        var value = value.littleEndian
        withUnsafeBytes(of: &value) { bytes.append(contentsOf: $0) }
    }
    write(UInt32(samples.count * 2 + 36))
    bytes.append(contentsOf: "WAVEfmt ".utf8)
    write(UInt32(16))
    write(UInt16(1))
    write(UInt16(1))
    write(UInt32(rate))
    write(UInt32(rate * 2))
    write(UInt16(2))
    write(UInt16(16))
    bytes.append(contentsOf: "data".utf8)
    write(UInt32(samples.count * 2))
    for sample in samples { write(sample) }
    try bytes.write(to: url)
    defer { try? FileManager.default.removeItem(at: url) }
    let acquisition = try SessionAcquisitionMetadata(
        conditions: CalibrationRecordingConditions(
            routeIdentifier: "usb", roomIdentifier: room, microphoneDistanceMeters: 0.35,
            inputGainDB: -3, recordingSettings: [:]),
        deviceIdentifier: "test-device", platformDescription: "synthetic")
    return try ReplayAudioAsset.importFile(
        at: url, scratchDirectory: directory, limits: SessionArchiveReplayLimits(),
        originalRecordingID: id, acquisition: acquisition, mask: mask, waveformBuckets: buckets)
}

private func levels(
    window: Int = 100, hop: Int = 100, metric: ScheduledMetric = .rms
) throws -> ReplayRecipe {
    try ReplayRecipe(
        profile: AnalysisScheduleProfile(
            inputFormat: PCMFormat(sampleRate: 16_000, channelCount: 1, layout: .planar),
            channels: PCMChannelSelection(channelIndex: 0),
            levels: LevelConfiguration(
                sampleRate: 16_000, inputPrecision: .float32, windowLength: window, hopLength: hop,
                accumulation: .direct, weighting: .none)),
        metric: metric)
}

@MainActor private func publish(
    _ asset: ReplayAudioAsset, _ recipe: ReplayRecipe, to lane: ReplayLane
) throws {
    let request = try lane.begin(recipe)
    let track = try ReplayTrack(asset.analyze(request), overview: lane.overview)
    #expect(try lane.publish(track))
}

@Test @MainActor func replayWorkspaceKeepsAnalysisCancellationIndependentFromTransport() throws {
    let directory = try replayDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let asset = try recording(directory, samples: [Int16](repeating: 8192, count: 1000))
    let overview = try ReplayOverview(asset.recording)
    let workspace = try ReplayWorkspace(
        primary: overview, secondary: overview, alignment: .sharedSource)
    let a = workspace.primary
    let b = try #require(workspace.secondary)
    let original = try levels()
    let replacement = try levels(window: 200)
    let cursor = try a.clip.cursor(atOffset: 575)
    #expect(
        try workspace.observe(
            ReplayPlayback(clip: a.clip, position: cursor, phase: .playing), on: .primary))
    try workspace.select(a.clip.interval(offset: 100, count: 400), on: .primary)
    try publish(asset, original, to: a)
    try publish(asset, replacement, to: b)
    #expect(workspace.cursor(on: .secondary) == cursor)
    #expect(a.selection == b.selection && a.summary?.recipe == original)
    #expect(workspace.differences.contains(.profile) && workspace.meanDifference == nil)
    let old = try #require(b.track)
    let pending = try b.begin(original)
    #expect(b.track == nil && b.summary == nil)
    #expect(try !b.publish(old))
    let late = try ReplayTrack(asset.analyze(pending), overview: overview)
    b.cancel(pending)
    let retry = try b.begin(original)
    b.cancel(pending)
    #expect(try !b.publish(late))
    #expect(b.pending == retry && b.track == nil)
    #expect(try b.publish(ReplayTrack(asset.analyze(retry), overview: overview)))
    #expect(workspace.meanDifference == 0)
    #expect(workspace.playback.position == cursor && workspace.playback.phase == .playing)
    #expect(throws: VisualizationError.incompatibleSource) {
        try workspace.activate(.secondary, playback: ReplayPlayback(stoppedAtStartOf: b.clip))
    }
    #expect(
        try workspace.observe(
            ReplayPlayback(clip: a.clip, position: cursor, phase: .paused), on: .primary))
    try workspace.activate(
        .secondary, playback: ReplayPlayback(clip: b.clip, position: cursor, phase: .paused))
    #expect(!workspace.observe(ReplayPlayback(stoppedAtStartOf: a.clip), on: .primary))
    #expect(workspace.cursor(on: .primary) == cursor)
    #expect(
        a.track?.profile.identity == original.identity
            && b.track?.profile.identity == original.identity)
}

@Test @MainActor func replayTakeMeansRequireCompatibleSettingsAndAlignedSupport() throws {
    let directory = try replayDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let a = try recording(directory, samples: [Int16](repeating: 8192, count: 1000))
    let recipe = try levels()
    for room: String? in ["studio", "hall", nil] {
        let b = try recording(directory, samples: [Int16](repeating: 16384, count: 800), room: room)
        let first = try ReplayOverview(a.recording)
        let second = try ReplayOverview(b.recording)
        let workspace = try ReplayWorkspace(primary: first, secondary: second, alignment: .elapsed)
        let secondary = try #require(workspace.secondary)
        #expect(workspace.waveformScale == 1)
        let left = try #require(workspace.primary.overview.recording.waveform.first)
        let right = try #require(secondary.overview.recording.waveform.first)
        #expect(Double(left.maximum) / workspace.waveformScale == 0.25)
        #expect(Double(right.maximum) / workspace.waveformScale == 0.5)
        workspace.primary.annotation = .preferred
        secondary.annotation = .ordinary
        try publish(a, recipe, to: workspace.primary)
        try publish(b, recipe, to: secondary)
        let range = try a.recording.clip.interval(offset: 50, count: 400)
        try workspace.select(range, on: .primary)
        let summary = try #require(workspace.primary.summary)
        #expect(summary.mean == 0.25 && summary.frameCount == 4 && summary.availableCount == 4)
        #expect(summary.recipe == recipe && summary.measurement?.unit == .normalizedAmplitude)
        #expect(summary.coverage.eligible == 400 && summary.coverage.selected == 400)
        #expect(secondary.summary?.mean == 0.5)
        if room == "studio" {
            #expect(workspace.differences.isEmpty && workspace.meanDifference == 0.25)
        } else {
            #expect(workspace.differences.contains(.room) && workspace.meanDifference == nil)
            #expect(workspace.differences.contains(.unreportedConditions) == (room == nil))
        }
        try workspace.align(
            .anchors(primary: a.recording.clip.start, secondary: b.recording.clip.end))
        #expect(secondary.selection == nil && secondary.summary == nil)
        #expect(workspace.differences.contains(.selectionProjection))
        #expect(workspace.differences.contains(.unreportedConditions) == (room == nil))
        #expect(workspace.meanDifference == nil)
        try workspace.align(.elapsed)
        #expect(!workspace.differences.contains(.selectionProjection))
        #expect(try secondary.selection == b.recording.clip.interval(offset: 50, count: 400))
        #expect(workspace.primary.selection == range)
        #expect(throws: VisualizationError.invalidSelection) {
            try workspace.select(b.recording.clip.source, on: .primary)
        }
        #expect(workspace.primary.selection == range)
        try workspace.select(secondary.clip.source, on: .secondary)
        #expect(workspace.primary.selection?.sampleCount == 800)
        try workspace.select(nil, on: .primary)
        #expect(secondary.summary == nil && workspace.primary.summary == nil)
    }
}

@Test func replaySelectionRetainsUnavailableZeroAndUniqueMaskCoverage() throws {
    let directory = try replayDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let id = UUID()
    let epoch = StreamEpoch(streamID: id)
    let source = try SourceInterval(
        epoch: epoch, startSample: 0, sampleCount: 400, sampleRate: 16_000)
    let silence = try SourceInterval(
        epoch: epoch, startSample: 100, sampleCount: 100, sampleRate: 16_000)
    let plan = try MaskPlan(
        source: source,
        provenances: [
            MaskProvenance(
                kind: .externalAnnotation, identifier: VersionedIdentifier(name: "mark", version: 1)
            )
        ],
        policy: MaskSelectionPolicy(rejectedTags: [.silence]),
        observations: [MaskObservation(source: silence, provenanceIndex: 0, tags: [.silence])])
    let mask = try PreparedAnalysisMask(timeline: MaskTimeline(plan), scope: .allEligible)
    let asset = try recording(
        directory, samples: [Int16](repeating: 0, count: 400), id: id, mask: mask)
    let clip = asset.recording.clip
    let overview = try ReplayOverview(asset.recording)
    #expect(try overview.segment(at: clip.cursor(atOffset: 123))?.source == silence)
    #expect(overview.segment(at: clip.end) == nil)
    func track(_ metric: ScheduledMetric) throws -> ReplayTrack {
        try ReplayTrack(
            asset.analyze(asset.recording.request(levels(hop: 50, metric: metric))),
            overview: overview)
    }
    let rms = try track(.rms)
    let range = try clip.interval(offset: 50, count: 250)
    let zero = try rms.summary(in: range)
    #expect(zero.mean == 0 && zero.availableCount == 5 && zero.frameCount == 5)
    #expect(zero.coverage.source == 250 && zero.coverage.eligible == 250)
    #expect(zero.coverage.selected == 150 && zero.coverage.samples(tag: .silence) == 100)
    #expect(zero.mask == mask.provenance)
    let db = try track(.levelDBFS)
    let unavailable = try db.summary(in: range)
    #expect(unavailable.mean == nil && unavailable.unavailable[.silence] == 5)
    #expect(try db.frame(at: clip.cursor(atOffset: 150))?.result.outcome == .unavailable(.silence))
    #expect(db.frame(at: clip.end) == nil)
    #expect(throws: VisualizationError.invalidSelection) { try rms.summary(in: clip.start) }
}

@Test func replayImportRejectsMismatchesAndPreservesShortClipUnavailability() throws {
    let directory = try replayDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let single = try recording(directory, samples: [0])
    let recipe = try levels()
    let request = try single.recording.request(recipe)
    let analysis = try single.analyze(request)
    #expect(single.recording.waveform.count == 1)
    let track = try ReplayTrack(analysis, overview: ReplayOverview(single.recording))
    let summary = try track.summary(in: single.recording.clip.source)
    #expect(summary.mean == nil && summary.unavailable[.insufficientData] == 1)
    let other = try recording(directory, samples: [Int16](repeating: 33, count: 2000))
    #expect(throws: ReplayError.invalidClip) { try other.analyze(request) }
    #expect(throws: VisualizationError.incompatibleSource) {
        try ReplayTrack(analysis, overview: ReplayOverview(other.recording))
    }
    let own = try other.recording.request(recipe)
    #expect(throws: ReplayError.capacityExceeded) { try other.analyze(own, maximumMeasurements: 2) }
    var allowed = 5
    #expect(throws: ReplayError.cancelled) {
        try other.analyze(own) {
            allowed -= 1
            return allowed > 0
        }
    }
    #expect(try other.analyze(own).frames.count == 20)
    #expect(throws: ReplayError.incompatibleProfile) { try levels(metric: .fundamentalFrequency) }
    #expect(throws: VisualizationError.capacityExceeded) {
        try ReplayOverview(
            other.recording,
            limits: VisualizationLimits(
                maximumMeasurements: 30, maximumFrameScalars: 4096, maximumSegments: 10,
                maximumMetadataBytes: 10))
    }
}

#if os(macOS)
    @MainActor private final class NoOutput: ReplaySessionOwner {
        func acquireReplay(_ id: UUID) throws {
            Issue.record("Scrubbing paused playback cannot start output")
            throw ReplayError.outputUnavailable
        }
        func releaseReplay(_ id: UUID) { Issue.record("No lease granted") }
    }

    /// Keep a small deterministic case in the ordinary suite. Opt in to the
    /// larger distribution on a development host, without a machine-specific gate.
    @Test @MainActor func replayScrubCostAndRetainedPayload() throws {
        let long = ProcessInfo.processInfo.environment["HDXL_REPLAY_MEASURE"] == "1"
        let seconds = long ? 600 : 4
        let trials = long ? 10_000 : 1000
        let directory = try replayDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let asset = try recording(
            directory, samples: [Int16](repeating: 8192, count: seconds * 16_000), buckets: 4096)
        let clip = asset.recording.clip
        let limits = try VisualizationLimits(
            maximumMeasurements: 65_536, maximumFrameScalars: 262_144,
            maximumSegments: 8192, maximumMetadataBytes: 64 * 1024 * 1024)
        let overview = try ReplayOverview(asset.recording, limits: limits)
        let workspace = ReplayWorkspace(primary: overview)
        let request = try workspace.primary.begin(levels(window: 160, hop: 160))
        let analysis = try asset.analyze(request, maximumMeasurements: limits.maximumMeasurements)
        let track = try ReplayTrack(analysis, overview: overview)
        #expect(try workspace.primary.publish(track))
        let player = ReplayPlayer(asset: asset, owner: NoOutput())
        var durations: [Double] = []
        durations.reserveCapacity(trials)
        let clock = ContinuousClock()
        var matches = 0
        for index in 0..<(trials + 100) {
            let offset = Int64(index * 15_485_863) % clip.source.sampleCount
            let before = clock.now
            let state = try player.send(.seek(clip.cursor(atOffset: offset)))
            let accepted = workspace.observe(state, on: .primary)
            let frame = track.frame(at: workspace.playback.position)
            let elapsed = before.duration(to: clock.now).components
            if accepted, frame?.observationWindow.startSample == (offset / 160) * 160,
                state.phase == .paused, state.position.startSample == offset
            {
                matches += 1
            }
            if index >= 100 {
                durations.append(Double(elapsed.seconds) * 1e9 + Double(elapsed.attoseconds) / 1e9)
            }
        }
        #expect(matches == trials + 100)
        #expect(asset.recording.waveform.count == 4096)
        #expect(analysis.frames.count == seconds * 100)
        if long {
            durations.sort()
            var usage = rusage()
            try #require(getrusage(RUSAGE_SELF, &usage) == 0)
            let frameBytes = analysis.frames.count * MemoryLayout<ScheduledMeasurementExport>.stride
            let waveBytes = asset.recording.waveform.count * MemoryLayout<ReplayEnvelope>.stride
            print(
                "Replay scrub · \(seconds) s · \(trials) seeks · p50 \(durations[trials / 2]) ns · p95 \(durations[trials * 95 / 100]) ns · p99 \(durations[trials * 99 / 100]) ns"
            )
            print(
                "Replay storage · \(frameBytes) inline export bytes · \(waveBytes) envelope bytes · \(usage.ru_maxrss) peak process resident bytes"
            )
        }
    }
#endif

@Test func replayResampledCepstralCentersAndHNRStayOnTheOriginalFileClock() throws {
    let directory = try replayDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let rate = 48_000
    let samples = (0..<14_400).map { index in
        Int16(8192 * sin(Double(index) * (2 * .pi * 160 / Double(rate))))
    }
    let asset = try recording(directory, samples: samples, rate: rate)
    let overview = try ReplayOverview(asset.recording)
    let source = asset.recording.clip.source
    for whole in [true, false] {
        let conditioning: ConditioningMethod =
            whole
            ? .praat7WholeInterval(interpolationDepth: 50)
            : .streamingPreview(lobes: 8, cutoffFraction: 0.9)
        let profile = try AnalysisScheduleProfile(
            inputFormat: PCMFormat(sampleRate: Double(rate), channelCount: 1, encoding: .float64),
            channels: .arithmeticMean,
            cpps: CPPSProfile(
                cepstrogram: CepstrogramConfiguration(
                    sourceSampleRate: rate, inputPrecision: .float64, hopSeconds: 0.01,
                    declaredInputBandwidthHz: Double(rate) / 2, conditioningMethod: conditioning),
                settings: CPPSConfiguration(
                    timeWindowSeconds: 0.02,
                    prominence: CPPConfiguration(fitMethod: .leastSquares))),
            hnr: HNRConfiguration(method: .forwardCrossCorrelation, sampleRate: rate))
        let recipe = try ReplayRecipe(
            profile: profile, metric: whole ? .cpps : .harmonicToNoiseRatio)
        let analysis = try asset.analyze(asset.recording.request(recipe))
        let track = try ReplayTrack(analysis, overview: overview)
        let frame = try #require(analysis.frames.dropFirst(3).first)
        let cursor = try asset.recording.clip.cursor(atSeconds: frame.frameCenterSecondsFromOrigin)
        #expect(frame.observationWindow.sampleRate == Double(rate))
        #expect(!frame.centerIsWindowMidpoint)
        #expect(track.frame(at: cursor) == frame)
        #expect(try track.summary(in: source).frameCount == analysis.frames.count)
        // Compare each half-open partition against the original scheduler
        // seconds. Include exact 145 ms and both neighboring sample boundaries.
        for boundary in [6959, 6960, 6961]
            + analysis.frames.map({
                Int(($0.frameCenterSecondsFromOrigin * Double(rate)).rounded())
            }) where boundary > 0 && boundary < samples.count
        {
            let split = Int64(boundary)
            let before = try asset.recording.clip.interval(offset: 0, count: split)
            let after = try asset.recording.clip.interval(
                offset: split, count: source.sampleCount - split)
            let expected = analysis.frames.filter {
                $0.frameCenterSecondsFromOrigin < Double(boundary) / Double(rate)
            }.count
            #expect(try track.summary(in: before).frameCount == expected)
            #expect(try track.summary(in: after).frameCount == analysis.frames.count - expected)
        }
        if whole {
            #expect(frame.dependencyTiming.source == source)
            #expect(frame.observationWindow != source)
        }
    }
}
