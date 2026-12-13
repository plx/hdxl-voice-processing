#if os(macOS) || os(iOS)
    @testable import HDXLVoiceProcessing
    import SwiftUI
    import Testing

    @testable import HDXLVoiceProcessingVisualization

    #if os(macOS)
        import AppKit
    #endif

    @Test @MainActor func selectedReplayFrameDescribesItsOwnWarningsAndAbsence() throws {
        let warned = try visualizationResult()
        let clear = try visualizationResult(outcome: .available(.init(value: 0.25)))
        let absent = try visualizationResult(outcome: .unavailable(.missingAcquisition))
        let unit = VisualizationUnitLabel.native(warned.measurement.unit).spoken
        let expected = "0.25 \(unit)"
        #expect(ReplayLaneView.selectedDescription(clear) == expected)
        #expect(
            ReplayLaneView.selectedDescription(warned)
                == expected + ", " + visualizationWarningText(.partialCoverage))
        #expect(
            ReplayLaneView.selectedDescription(absent)
                == "\(unit) unavailable, " + VisualizationText.unavailability(.missingAcquisition))
    }

    @Test @MainActor func replayRefreshIsBoundedBeforeAskingThePlayerAndCommandsBypassIt() throws {
        let workspace = try ReplayPreview.make()
        let clip = workspace.playback.clip
        let initial = try ReplayPlayback(clip: clip, position: clip.start, phase: .playing)
        #expect(workspace.observe(initial, on: workspace.active))
        let start = ContinuousClock.now
        var calls = 0
        func read(_ side: ReplaySide) -> ReplayPlayback {
            calls += 1
            return initial
        }
        for millisecond in 0..<1000 {
            let time = start.advanced(by: .milliseconds(millisecond))
            #expect(!workspace.refreshPlayback(visible: false, at: time, read: read))
            let changed = workspace.refreshPlayback(visible: true, at: time, read: read)
            #expect(changed == millisecond.isMultiple(of: 50))
        }
        #expect(calls == 20)
        #expect(workspace.observe(.init(stoppedAtStartOf: clip), on: workspace.active))
        #expect(workspace.playback.phase == .stopped)
        #expect(
            !workspace.refreshPlayback(
                visible: true, at: start.advanced(by: .seconds(3)), read: read))
        #expect(calls == 20)
    }

    @Test @MainActor func replayComparisonRendersNarrowAndWideWithoutStartingPlayback() throws {
        #if os(macOS)
            _ = NSApplication.shared
        #endif
        let workspace = try ReplayPreview.make()
        let view = ReplayComparisonView(workspace: workspace) { _, _ in
            Issue.record("Rendering cannot issue a command")
            throw ReplayError.outputUnavailable
        }
        let output = ProcessInfo.processInfo.environment["HDXL_VISUALIZATION_PREVIEW_OUTPUT"].map {
            URL(fileURLWithPath: $0, isDirectory: true)
        }
        if let output {
            try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        }
        for width in [350, 800] {
            try verifyVisualizationRender(
                view, width: width, name: "replay-\(width).png", output: output)
        }
        #expect(workspace.differences == [.metric, .warnings])
        #expect(workspace.meanDifference == nil)
        let track = try #require(workspace.primary.track)
        let waveform = workspace.primary.overview.waveform
        for plot in [track.plot, waveform] {
            let finest = plot.columns(width: 4096)
            for width in [1, 2, 17, 120, 511, 4096] {
                let columns = plot.columns(width: Double(width))
                #expect(columns.count <= width)
                #expect(columns.first?.start == 0 && columns.last?.end == 1)
                #expect(columns.compactMap(\.values?.lowerBound).min() == plot.range?.lowerBound)
                #expect(columns.compactMap(\.values?.upperBound).max() == plot.range?.upperBound)
                #expect(
                    columns.contains(where: \.hasUnavailable)
                        == finest.contains(where: \.hasUnavailable))
            }
            #expect(plot.columns(width: .infinity).isEmpty)
        }
        let left = ReplayPlotPlacement(side: .primary, link: workspace.link)
        let right = ReplayPlotPlacement(side: .secondary, link: workspace.link)
        #expect(left.start == right.start && left.width == right.width)
    }

    @Test @MainActor func replaySelectionDoesNotRoundFractionalCentersAcrossAnIntegerBoundary()
        throws
    {
        let workspace = try ReplayPreview.make()
        let lane = try #require(workspace.secondary)
        let original = try #require(lane.track)
        let clip = lane.clip
        let split = try clip.cursor(atOffset: 2002)
        let frame = try #require(original.frame(at: split))
        let time = 2002.0 / 16_000
        #expect(time * clip.source.sampleRate < 2002)
        func place(_ center: Double) -> ScheduledMeasurementExport {
            ScheduledMeasurementExport(
                result: frame.result, origin: frame.origin,
                observationWindow: frame.observationWindow,
                centerIsWindowMidpoint: false, dependencyTiming: frame.dependencyTiming,
                dependencyCoverage: frame.dependencyCoverage, mask: frame.mask,
                frameCenterSecondsFromOrigin: center,
                workerBatchingUpperBoundSeconds: frame.workerBatchingUpperBoundSeconds)
        }
        let stamps = [place(time - 0.25 / 16_000), place(time), place(time + 0.25 / 16_000)]
        let synthetic = ReplayAnalysis(
            request: original.analysis.request, recording: original.analysis.recording,
            decoder: original.analysis.decoder, frames: stamps)
        let track = try ReplayTrack(synthetic, overview: lane.overview)
        #expect(try track.summary(in: clip.interval(offset: 2001, count: 1)).frameCount == 1)
        #expect(try track.summary(in: clip.interval(offset: 2002, count: 1)).frameCount == 2)
        #expect(track.frame(at: split) == stamps[1])
    }
#endif
