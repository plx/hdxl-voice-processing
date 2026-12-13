import Foundation
import HDXLVoiceProcessing
import SwiftUI
import Synchronization
import Testing

@testable import HDXLVoiceProcessingVisualization

private final class PlotSink: DiagnosticSink {
    let starts = Mutex<[DiagnosticRecord]>([])
    let stops = Mutex<[DiagnosticRecord]>([])

    func begin(_ record: DiagnosticRecord) -> DiagnosticIntervalToken? {
        starts.withLock { $0.append(record) }
        return .recorded
    }
    func end(_ record: DiagnosticRecord, token: DiagnosticIntervalToken) {
        stops.withLock { $0.append(record) }
    }
    func event(_ record: DiagnosticRecord) -> Bool { false }
}

@Suite @MainActor struct PlotAccessibilityTests {
    @Test func descriptorIncludesAxesExactSelectionAndMissingReasonWithNoInventedData() throws {
        let measurements = try [
            visualizationResult(start: 100, outcome: .available(.init(value: 0))),
            visualizationResult(start: 130, outcome: .unavailable(.missingAcquisition)),
            visualizationResult(start: 170),
        ].map(VisualizationMeasurement.init)
        let axis = try VisualizationTimeAxis(origin: visualizationSource(100, 0))
        let series = measurements[0].id.series
        let plot = try AcousticPlotData(
            metric: .init(series: series, measurements: measurements), axis: axis)
        let zero = AcousticPlotIndex(column: 0, bin: 0)
        let missing = AcousticPlotIndex(column: 1, bin: 0)
        let input = plot.chart(
            xTitle: "Seconds from 100", yTitle: "Amplitude (FS)",
            x: .init(bounds: 0...1), y: .init(bounds: 0...1), active: missing)
        let chart = input.makeChartDescriptor()
        #expect(chart.title == plot.kind.title)
        #expect(chart.xAxis.title == "Seconds from 100")
        #expect(chart.yAxis?.title == "Amplitude (FS)")
        #expect(input.coordinates().map { $0.1 } == [0, 0.25])
        #expect(plot.selectedDescription(zero).contains("0.0"))
        let reason = VisualizationText.unavailability(.missingAcquisition)
        #expect(chart.summary?.contains(reason) == true)
        #expect(chart.summary?.contains("1 with warnings") == true)
        #expect(chart.series.count == 1 && chart.series[0].dataPoints.count == 2)
        #expect(!chart.series[0].isContinuous)
        let empty = try AcousticPlotData(metric: series, observations: [], axis: axis)
        let noData = empty.chart(
            xTitle: "Time", yTitle: "Amplitude", x: .init(bounds: 0...1), y: .init(bounds: 0...1),
            active: nil)
        noData.updateChartDescriptor(chart)
        #expect(chart.series.isEmpty)
        #expect(chart.summary?.contains("No observation") == true)
        #expect(chart.xAxis.title == "Time")
    }

    @Test func audioGraphCapsDensityAndDescribesPowerAtOneTime() throws {
        let wave = try plotTestWaveform(count: 32_770)
        let descriptor = wave.chart(
            xTitle: "Seconds", yTitle: "Amplitude", x: .init(bounds: 0...3),
            y: .init(bounds: -1...1),
            active: .init(column: 0, bin: 1))
        let points = descriptor.coordinates().map { $0.1 }
        #expect(points.count <= 128 && points.max() == 0.9 && points.min() == -0.85)
        #expect(descriptor.summary.contains(String((Int64(1) << 54) + 124)))
        let fixture = try AcousticPlotPrimaryTests.fixture.get()
        let heat = try AcousticPlotData(
            spectrogram: plotTestSpectra(count: 1), layout: fixture.spectralLayout,
            axis: fixture.axis,
            presentation: .decibels(referencePower: 1))
        let slice = heat.chart(
            xTitle: "Seconds", yTitle: "Hertz", x: .init(bounds: 0...1), y: .init(bounds: 0...8000),
            active: .init(column: 0, bin: 57))
        #expect(slice.horizontal == "Hertz" && slice.vertical.contains("Log power"))
        #expect(slice.title.contains("slice") && slice.summary.contains("Hz"))
        #expect(slice.coordinates().count == 2)
        #expect(slice.coordinates().allSatisfy { slice.yRange.contains($0.1) })
        let minimum = try #require(slice.coordinates().map { $0.1 }.min())
        let raw = try #require(heat.range)
        #expect(minimum < raw.lowerBound)
        #expect(compactPlotNumber(0) == "0")
        #expect(compactPlotNumber(248) == "248")
        #expect(compactPlotNumber(94.99962473581454) == "≈94.99962")
        #expect(compactPlotNumber(192.040386789254) == "≈192.0404")
    }

    @Test func keyboardAndAdjustableActionsSelectOneStepAndLeaveOtherKeysAlone() throws {
        let data = try plotTestWaveform(count: 512)
        let descriptor = data.chart(
            xTitle: "Time", yTitle: "Amplitude", x: .init(bounds: 0...1), y: .init(bounds: -1...1),
            active: nil)
        var column = 4
        var bin = 8
        let control = PlotNavigation(
            descriptor: descriptor, value: "Selection",
            previous: { column -= 1 }, next: { column += 1 },
            down: { bin -= 1 }, up: { bin += 1 })
        control.adjust(.increment)
        #expect(column == 5)
        control.adjust(.decrement)
        #expect(column == 4)
        #expect(control.handle(.rightArrow) == .handled && column == 5)
        #expect(control.handle(.leftArrow) == .handled && column == 4)
        #expect(control.handle(.upArrow) == .handled && bin == 9)
        #expect(control.handle(.downArrow) == .handled && bin == 8)
        #expect(control.handle(.return) == .ignored)
        let atEdge = PlotNavigation(descriptor: descriptor, value: "End", previous: nil, next: nil)
        #expect(atEdge.handle(.rightArrow) == .ignored)
        var transaction = Transaction(animation: .linear)
        PlotMotion.apply(false, to: &transaction)
        #expect(transaction.animation != nil && !transaction.disablesAnimations)
        PlotMotion.apply(true, to: &transaction)
        #expect(transaction.animation == nil && transaction.disablesAnimations)
    }

    @Test func paintAndInputHaveSeparateSamplingSequencesAndNoMeasurementMetadata() {
        for mode in [RuntimeDiagnosticMode.disabled, .sampled, .detailed] {
            let sink = PlotSink()
            let diagnostics = AcousticPlotDiagnostics(mode: mode, sink: sink)
            var actions = 0
            for _ in 0..<17 {
                measurePlot(diagnostics, .inputResponse) { actions += 1 }
                measurePlot(diagnostics, .rendering) { actions += 1 }
            }
            #expect(actions == 34)
            let records = sink.starts.withLock { $0 }
            #expect(records == sink.stops.withLock { $0 })
            #expect(records.count == (mode == .disabled ? 0 : mode == .sampled ? 4 : 34))
            for (i, record) in records.enumerated() {
                #expect(record.stage == (i.isMultiple(of: 2) ? .inputResponse : .rendering))
                var onlySequence = DiagnosticMetadata()
                onlySequence.frameSequence = UInt64(i / 2) * (mode == .sampled ? 16 : 1)
                #expect(record.metadata == onlySequence)
            }
        }
    }
}
