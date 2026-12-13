#if os(macOS) || os(iOS)
    import Foundation
    import HDXLVoiceProcessing
    import SwiftUI
    import Testing

    @testable import HDXLVoiceProcessingVisualization
    #if os(macOS)
        import AppKit
    #endif

    /// Synthetic control-path trial. Keep DSP, mailbox, offscreen rasterization and
    /// synchronous hit testing separate. No timing threshold is a correctness gate.
    @Test @MainActor func plotPhaseMeasurements() async throws {
        #if os(macOS)
            _ = NSApplication.shared
        #endif
        let destination = ProcessInfo.processInfo.environment["HDXL_PLOT_REPORT"]
        let extended = destination != nil
        let warmups = extended ? 4 : 1
        let iterations = extended ? 48 : 2
        let burst = extended ? 4096 : 64
        let fixture = try AcousticPlotPrimaryTests.fixture.get()
        let wave = try plotTestWaveform(count: extended ? 262_144 : 8192)
        let heat = try AcousticPlotData(
            spectrogram: plotTestSpectra(count: extended ? 1019 : 29),
            layout: fixture.spectralLayout, axis: fixture.axis)
        let replay = try ReplayPreview.make()
        let track = try #require(replay.primary.track)
        let clip = track.analysis.recording.clip
        let recorder = AcousticPlotDiagnostics(mode: .sampled)
        // Equal warmups and an independent sampling sequence for each plot at each width.
        let narrow = (
            AcousticPlotDiagnostics(mode: .sampled), AcousticPlotDiagnostics(mode: .sampled)
        )
        let wide = (
            AcousticPlotDiagnostics(mode: .sampled), AcousticPlotDiagnostics(mode: .sampled)
        )
        var draws: [[UInt64]] = []
        let worker = try PreparedLevelAnalyzer<Double>(
            configuration: .init(
                sampleRate: 16_000, inputPrecision: .float64, windowLength: 400, hopLength: 160,
                accumulation: .direct, weighting: .none),
            epoch: fixture.source.epoch)
        let publisher = try BoundedResultPublisher<AcousticPlotData>()
        let subscription = try publisher.subscribe(.newest(capacity: 1))
        var iterator = subscription.makeAsyncIterator()
        var durations: [String: [UInt64]] = [:]
        var energy = 0.0
        var frameCount = 0
        var unavailable = 0
        var replayHits = 0
        let total = iterations + warmups
        for i in 0..<total {
            let width = i.isMultiple(of: 2) ? 350 : 800
            let (wavePaint, heatPaint) = width == 350 ? narrow : wide
            func record(_ name: String, since start: UInt64) {
                let elapsed = DispatchTime.now().uptimeNanoseconds - start
                if i >= warmups { durations[name, default: []].append(elapsed) }
            }

            let interval = try SourceInterval(
                epoch: fixture.source.epoch, startSample: worker.nextInputSample,
                sampleCount: Int64(fixture.pcm.count), sampleRate: 16_000)
            let analysisStart = DispatchTime.now().uptimeNanoseconds
            try fixture.pcm.withUnsafeBufferPointer { samples in
                _ = try worker.process(samples, interval: interval) { frame in
                    frameCount += 1
                    switch frame.unweighted.meanSquare {
                    case .available(let estimate): energy += estimate.value
                    case .unavailable: unavailable += 1
                    }
                }
            }
            record("levelAnalysis", since: analysisStart)

            let start = DispatchTime.now().uptimeNanoseconds
            for j in 0..<burst {
                publisher.publish(j.isMultiple(of: 2) ? wave : heat)
            }
            let last = try await iterator.next()
            record("coalescedDelivery", since: start)
            #expect(last?.value.kind == heat.kind)
            #expect(last?.statistics.highWater == 1)

            let index = (i * 97) % heat.columns.count
            let cursor = try #require(heat.cursor(for: .init(column: index, bin: 57)))
            let replayCursor = try clip.cursor(atOffset: Int64(i * 137) % clip.source.sampleCount)
            var selected: AcousticPlotIndex?
            let input = DispatchTime.now().uptimeNanoseconds
            measurePlot(recorder, .inputResponse) {
                selected = heat.inspect(cursor, bin: 57)
                if track.frame(at: replayCursor) != nil { replayHits += 1 }
            }
            record("hitAndSeek", since: input)
            #expect(selected == .init(column: index, bin: 57))

            let content = VStack(spacing: 0) {
                AcousticPlotDrawing(
                    data: wave, horizontal: .init(bounds: wave.horizontalRange ?? 0...1),
                    vertical: .init(bounds: -1...1), selection: nil, focused: nil, envelope: true
                )
                .environment(\.acousticPlotDiagnostics, wavePaint)
                AcousticPlotDrawing(
                    data: heat, horizontal: .init(bounds: heat.horizontalRange ?? 0...1),
                    vertical: .init(bounds: 0...8000), selection: cursor, focused: selected,
                    envelope: true
                )
                .environment(\.acousticPlotDiagnostics, heatPaint)
            }
            .frame(width: CGFloat(width), height: 308)
            let renderer = ImageRenderer(content: content)
            renderer.scale = 1
            let beforeWave = wavePaint.dataPaints
            let beforeHeat = heatPaint.dataPaints
            let paintStart = DispatchTime.now().uptimeNanoseconds
            let image = renderer.cgImage
            record("twoPlots\(width)", since: paintStart)
            try #require(image?.width == width && image?.height == 308)
            try #require(wavePaint.dataPaints > beforeWave && heatPaint.dataPaints > beforeHeat)
            draws.append([wavePaint.dataPaints - beforeWave, heatPaint.dataPaints - beforeHeat])
        }
        publisher.finish()
        try #require(unavailable == 0)
        #expect(frameCount == (total * fixture.pcm.count - 400) / 160 + 1)
        #expect(energy.isFinite && energy > 0)
        #expect(recorder.inputs == UInt64(total))
        #expect(subscription.statistics.coalesced == UInt64((burst - 1) * total))
        #expect(subscription.statistics.delivered == UInt64(total))
        #expect(subscription.statistics.rejected == 0 && subscription.statistics.buffered == 0)
        #expect(
            durations.count == 5 && durations.values.reduce(0) { $0 + $1.count } == iterations * 4)
        if let destination {
            #expect(replayHits == total)
            let evidence: [String: Any] = [
                "schemaVersion": 1, "scope": "synthetic-offscreen-plot-phases",
                "timing": "DispatchTime uptime nanoseconds", "warmups": warmups,
                "iterations": iterations,
                "waveSamples": wave.binCount, "matrixColumns": heat.columns.count,
                "matrixBins": heat.binCount,
                "dspSamplesPerIteration": fixture.pcm.count,
                "measurementWindowsIncludingWarmups": frameCount,
                "offersPerIteration": burst,
                "coalescedIncludingWarmups": subscription.statistics.coalesced,
                "bufferHighWater": subscription.statistics.highWater,
                "replayHitsIncludingWarmups": replayHits,
                "unavailableWindowsIncludingWarmups": unavailable,
                "waveAndHeatDrawsIncludingWarmups": draws,
                "inputCallsIncludingWarmups": recorder.inputs,
                "diagnostics": "sampled drawing per width and plot, sampled input",
                "durations": durations,
            ]
            let data = try JSONSerialization.data(withJSONObject: evidence, options: [.sortedKeys])
            try data.write(to: URL(fileURLWithPath: destination), options: .withoutOverwriting)
        }
    }
#endif
