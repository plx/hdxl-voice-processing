import Foundation
import Testing

@testable import HDXLVoiceProcessing
@testable import HDXLVoiceProcessingVisualization

/// Synthetic source with energy in one narrow spectral bin, optionally followed
/// by silence, a rejected analysis or a skipped time cell.
func plotTestSpectra(
    count: Int, unavailable: Int? = nil, gapAfter: Int? = nil
) throws -> [SpectrogramFrame] {
    let f = try AcousticPlotPrimaryTests.fixture.get()
    let layout = f.spectralLayout
    let origin = f.source.startSample
    let hop = Int64(layout.framing.hopLength)
    let length = Int64(layout.framing.window.sampleCount)
    var lastMeasuredEnd = origin
    return try (0..<count).map { index in
        let step = gapAfter.map { index > $0 ? index + 1 : index } ?? index
        let source = try SourceInterval(
            epoch: f.source.epoch, startSample: origin + Int64(step) * hop,
            sampleCount: length, sampleRate: f.source.sampleRate)
        let missing = index == unavailable
        let covered = missing ? 0 : source.endSample - max(lastMeasuredEnd, source.startSample)
        if !missing { lastMeasuredEnd = source.endSample }
        let info = SpectralFrameInfo(
            epochStartSample: origin, frameIndex: UInt64(step), source: source,
            selectionProfile: nil,
            status: missing ? .unavailable(.analysisFailure) : .measured,
            newlyCoveredSamples: covered,
            weight: missing ? 0 : (layout.weighting == .equalFrames ? 1 : covered))
        var power = [Double](repeating: 0, count: layout.frequency.count)
        power[57] = index.isMultiple(of: 2) ? 1 : 9
        power[200] = index == 0 ? 50 : 0.5
        return SpectrogramFrame(layout: layout, info: info, binPower: missing ? [] : power)
    }
}

@Suite struct HeatmapReductionTests {
    @Test func verticalAndTemporalMeansAreOfPowerBeforeLogOrRMS() throws {
        let f = try AcousticPlotPrimaryTests.fixture.get()
        let frames = try plotTestSpectra(count: 2)
        let data = try AcousticPlotData(
            spectrogram: frames, layout: f.spectralLayout, axis: f.axis,
            presentation: .decibels(referencePower: 1))
        let original = try JSONEncoder().encode(frames)
        let n = data.binCount
        let row = Int((57.0 * 127 / Double(n - 1)).rounded())
        let cells = (0..<n).filter { Int((Double($0) * 127 / Double(n - 1)).rounded()) == row }
        #expect(cells.count > 1)
        let powers = data.columns.indices.map { i in
            HeatPower(
                column: data.columns[i], bins: n, span: data.imageCell(at: i),
                center: data.centers[i])
        }
        let merged = HeatPower(powers[0], powers[1])
        let expected = 5.0 / Double(cells.count)
        #expect(merged.mean.count == 128)
        #expect(abs(merged.mean[row] - expected) < 1e-14)
        let db = try #require(
            merged.values(presentation: .decibels(referencePower: 1), spacing: data.binStep)[row])
        let rms = try #require(
            merged.values(presentation: .binRMSAmplitude, spacing: data.binStep)[row])
        #expect(abs(db - 10 * log10(expected)) < 1e-12)
        #expect(abs(rms - sqrt(expected)) < 1e-14)
        #expect(
            merged.values(presentation: .decibels(referencePower: 1), spacing: data.binStep)[0]
                == nil)
        #expect(merged.values(presentation: .binPower, spacing: data.binStep)[0] == 0)
        let raw = try JSONDecoder().decode([SpectrogramFrame].self, from: original)
        for i in raw.indices {
            #expect(data.columns[i] == .spectral(raw[i], .decibels(referencePower: 1)))
        }
        let spectrum = try AcousticPlotData(spectrum: frames[0], axis: f.axis)
        let trace = try #require(spectrum.display.trace)
        let peak = trace.summary(0..<spectrum.binCount, sample: spectrum.traceSample)
        #expect(peak.high == 200)
        #expect(spectrum.coordinate(of: .init(column: 0, bin: peak.high)) == 200 * spectrum.binStep)
    }

    @Test func syntheticCoverageChargesOnlyTheNewPartOfEachMeasuredWindow() throws {
        let gap = try plotTestSpectra(count: 8, gapAfter: 2)
        let rejected = try plotTestSpectra(count: 8, unavailable: 2)
        let layout = try AcousticPlotPrimaryTests.fixture.get().spectralLayout
        let window = Int64(layout.framing.window.sampleCount)
        let hop = Int64(layout.framing.hopLength)
        let recovered = min(window, 2 * hop)
        #expect(
            gap.map(\.info.newlyCoveredSamples) == [
                window, hop, hop, recovered, hop, hop, hop, hop,
            ])
        #expect(
            rejected.map(\.info.newlyCoveredSamples) == [
                window, hop, 0, recovered, hop, hop, hop, hop,
            ])
    }

    @Test func holesAndUnavailableColumnsInterruptEveryCoarseTile() throws {
        let f = try AcousticPlotPrimaryTests.fixture.get()
        for frames in [
            try plotTestSpectra(count: 8, unavailable: 2),
            try plotTestSpectra(count: 8, gapAfter: 2),
        ] {
            let data = try AcousticPlotData(
                spectrogram: frames, layout: f.spectralLayout, axis: f.axis)
            let heat = try #require(data.display.heatmap)
            let whole = try #require(data.horizontalRange)
            var tiles: [AcousticIntensityColumn] = []
            heat.visit(whole, centers: data.centers, limit: 1) { tiles.append($0) }
            #expect(tiles.count == 1 && tiles[0].missing != nil && tiles[0].image == nil)
            let unaffected = data.centers[4]...data.centers[7]
            tiles = []
            heat.visit(unaffected, centers: data.centers, limit: 1) { tiles.append($0) }
            #expect(tiles.count == 1 && tiles[0].image != nil && tiles[0].missing == nil)
            let cursor = try #require(data.cursor(atSeconds: data.centers[2] + 0.01))
            if frames[2].info.status == .measured {
                #expect(data.inspect(cursor) == nil)
            } else {
                let exact = try #require(data.cursor(for: .init(column: 2, bin: 3)))
                #expect(data.inspect(exact, bin: 3)?.column == 2)
                #expect(data.columns[2].value(at: 3) == nil)
            }
        }
    }

    @Test func denseOddSizedMatrixBoundsRetainedPixelsAndClipsBothViewportEdges() throws {
        let f = try AcousticPlotPrimaryTests.fixture.get()
        let count = 1019
        let frames = try plotTestSpectra(count: count)
        let data = try AcousticPlotData(spectrogram: frames, layout: f.spectralLayout, axis: f.axis)
        let heat = try #require(data.display.heatmap)
        let tiles = heat.levels.flatMap { $0 }
        #expect(tiles.count < 2 * count)
        #expect(tiles.allSatisfy { $0.image?.height == 128 })
        #expect(tiles.reduce(0) { $0 + $1.slice.count } == 128 * count)
        let low = try #require(data.imageCell(at: 13))
        let high = try #require(data.imageCell(at: 1006))
        for width in [1, 3, 17, 350, 800, 2400] {
            var spans: [Range<Double>] = []
            heat.visit(low.lowerBound...high.upperBound, centers: data.centers, limit: width) {
                if let span = $0.span { spans.append(span) }
            }
            #expect(spans.count <= width + heat.levels.count * 2)
            #expect(spans.first?.lowerBound == low.lowerBound)
            #expect(spans.last?.upperBound == high.upperBound)
            #expect(zip(spans, spans.dropFirst()).allSatisfy { $0.upperBound == $1.lowerBound })
        }
        for i in stride(from: 0, to: count, by: 7) {
            let cursor = try #require(data.cursor(for: .init(column: i, bin: 57)))
            #expect(data.inspect(cursor, bin: 57) == .init(column: i, bin: 57))
        }
    }
}
