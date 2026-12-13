import Foundation
import SwiftUI
import Testing

@testable import HDXLVoiceProcessing
@testable import HDXLVoiceProcessingVisualization

@Suite struct PlotReductionTests {
    @Test func flatInspectorCurveJoinsExactOrdinatesOnlyAtFullResolution() throws {
        let samples = try IntermediateSnapshot(
            stage: VersionedIdentifier(name: "curve", version: 1), source: visualizationSource(),
            xUnit: .seconds, yUnit: .normalizedAmplitude, xOrigin: 0, xStep: 1.0 / 16000,
            values: [1, 1, 1, 1])
        let curve = InspectionCurve(samples, explanation: "Constant")
        var full: [Path.Element] = []
        curve.path(in: CGSize(width: 100, height: 100)).forEach { full.append($0) }
        #expect(
            full == [
                .move(to: .init(x: 12.5, y: 50)), .line(to: .init(x: 37.5, y: 50)),
                .line(to: .init(x: 62.5, y: 50)), .line(to: .init(x: 87.5, y: 50)),
            ])
        var dense: [Path.Element] = []
        curve.path(in: CGSize(width: 2, height: 100)).forEach { dense.append($0) }
        #expect(
            dense == [
                .move(to: .init(x: 0.5, y: 50)), .line(to: .init(x: 0.5, y: 51)),
                .move(to: .init(x: 1.5, y: 50)), .line(to: .init(x: 1.5, y: 51)),
            ])
    }

    @Test func clippedExtremaAndStatusMatchAnIndependentScanAtEveryResolution() throws {
        let count = 4177
        let sample: (Int) -> TraceSample = { i in
            if i == 1025 || i.isMultiple(of: 197) { return TraceSample(value: nil) }
            let value = i == 1024 ? 501 : (i == 1026 ? -500 : (i * 97) % 111)
            return TraceSample(value: Double(value), warning: i == 1023 || i.isMultiple(of: 79))
        }
        let index = AcousticTraceIndex(count: count, sample: sample)
        #expect(index.blockCount < count / 8)
        for width in [1, 2, 3, 31, 350, 800, 4096] {
            for visible in [
                0..<count, 17..<4098, 1024..<1027, 1025..<1026, 1027..<2111, 4176..<4177,
            ] {
                var covered = 0
                var groups = 0
                PlotPartition(visible, limit: width).blocks { block in
                    let marks = index.summary(block, sample: sample)
                    let values = block.compactMap { sample($0).value }
                    let low = marks.low < 0 ? nil : sample(marks.low).value
                    let high = marks.high < 0 ? nil : sample(marks.high).value
                    #expect(low == values.min() && high == values.max())
                    #expect(marks.missing == (block.first { sample($0).value == nil } ?? -1))
                    #expect(marks.warned == (block.first { sample($0).warning } ?? -1))
                    #expect(marks.indices.allSatisfy { block.contains($0) })
                    #expect(block.lowerBound == visible.lowerBound + covered)
                    covered += block.count
                    groups += 1
                }
                #expect(covered == visible.count && groups <= width)
            }
        }
    }

    @Test func denseWaveformExcludesOffscreenPeaksAndKeepsExactLargeSamplePositions() throws {
        let count = VisualizationLimits.standard.maximumFrameScalars
        let data = try plotTestWaveform(count: count)
        let trace = try #require(data.display.trace)
        #expect(trace.blockCount < count / 8)
        let middle = count / 2
        var reads = 0
        let marks = trace.summary(0..<count) { i in
            reads += 1
            return data.traceSample(i)
        }
        #expect(reads <= 8)
        #expect(marks.indices == [middle - 1, middle])
        let clipped = data.tracePartition(
            Double(middle) / 16000...Double(middle + 51) / 16000, limit: 1)
        #expect(clipped.range == middle..<(middle + 52))
        let edge = trace.summary(clipped.range, sample: data.traceSample)
        #expect(edge.low == middle && edge.high == middle + 1)
        for i in [0, middle - 1, middle, count - 1] {
            let point = AcousticPlotIndex(column: 0, bin: i)
            let cursor = try #require(data.cursor(for: point))
            #expect(cursor.source.startSample == (1 << 54) + 123 + Int64(i))
            #expect(data.inspect(cursor) == point)
        }
        #expect(data.columns[0].rawValue(at: middle - 1) == 0.9)
        #expect(throws: VisualizationError.capacityExceeded) {
            try plotTestWaveform(count: count + 1)
        }
        #expect(PlotPartition.density(.infinity) == 1)
        #expect(PlotPartition.density(65_536) == 4096)
    }

    @Test func nestedSupportAndMergedSampleGapsMatchBruteForceForRepeatedSeeks() throws {
        let template = try visualizationResult()
        let start = Int64(1 << 54) + 19
        var input: [AcousticMetricObservation] = []
        for i in 0..<97 {
            let length = Int64((i * 11) % 113 + 1)
            let interval = try visualizationSource(start + Int64(i * 5), length)
            let result = try MeasurementResult(
                measurement: template.measurement, profile: template.profile,
                timing: .init(source: interval, includedSampleCount: length),
                outcome: .available(.init(value: Double(i))))
            input.append(.init(result))
        }
        let gaps = try [(96, 4), (7, 1), (93, 5), (100, 1)].map { offset, count in
            try SourceDiscontinuity(
                previousEpoch: visualizationEpoch, nextEpoch: visualizationEpoch.successor(),
                reason: .droppedAudio,
                missingSource: visualizationSource(start + Int64(offset), Int64(count)))
        }
        let data = try AcousticPlotData(
            metric: input[0].measurement.id.series, observations: input,
            axis: .init(origin: visualizationSource(start, 0)), boundaries: gaps)
        #expect(data.display.sampleGaps.count == 2)
        var visible: [ClosedRange<Double>] = []
        let edge = 101.0 / 16000
        data.display.visibleGaps(.init(bounds: edge...1), limit: 1) { visible.append($0) }
        #expect(visible.isEmpty)
        data.display.visibleGaps(.init(bounds: edge.nextDown...1), limit: 1) { visible.append($0) }
        #expect(visible == [(93.0 / 16000)...edge])
        for offset in 0..<600 {
            let cursor = try VisualizationSelection(
                source: visualizationSource(start + Int64(offset), 0))
            let x = Double(offset) / 16000
            let matches = data.columns.indices.filter {
                cursor.intersects(data.columns[$0].support)
            }
            let excluded = gapContains(offset)
            let nearest = matches.min { abs(data.centers[$0] - x) < abs(data.centers[$1] - x) }
            #expect(data.inspect(cursor)?.column == (excluded ? nil : nearest))
        }
        func gapContains(_ offset: Int) -> Bool { offset == 7 || (93...100).contains(offset) }
    }

    @Test func replayBinsKeepOriginalTimeAndExceptionalStatusThroughEveryResize() throws {
        var bins = (0..<4096).map { i in
            ReplayBin(start: Double(i) / 4096, end: Double(i + 1) / 4096)
        }
        bins[0].include(42...42, minimum: 0, maximum: 0)
        bins[1].unavailablePosition = 1.0 / 4096
        bins[2].warningPosition = 2.0 / 4096
        bins[3].include(-7 ... -7, minimum: 3.0 / 4096, maximum: 3.0 / 4096)
        let plot = ReplayPlot(bins)
        #expect(plot.levels.reduce(0) { $0 + $1.count } < 2 * bins.count)
        for i in 0..<1024 {
            let width = 1 + (i * 31) % 2048
            let row = plot.columns(width: Double(width))
            #expect(row.count <= width)
            #expect(row.first?.maximumPosition == 0)
            #expect(row.first?.unavailablePosition == 1.0 / 4096)
        }
        let all = try #require(plot.columns(width: 1).first)
        #expect(all.minimumPosition == 3.0 / 4096 && all.maximumPosition == 0)
        #expect(all.warningPosition == 2.0 / 4096 && all.hasUnavailable)
        #expect(all.values == -7...42)
    }
}
