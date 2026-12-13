import Testing

@testable import HDXLVoiceProcessingVisualization

@Suite struct PlotNumberTests {
    @Test @MainActor func spokenNumbersIdentifyTheMeasureAndRetainExactValues() {
        let pitch = PlotNumber(
            value: 169.67461707363245, unit: "Hz", label: "Fundamental frequency")
        #expect(pitch.accessibilityText == "Fundamental frequency, 169.67461707363245\u{a0}Hz")
        let selected = PlotNumber(value: 0, unit: "dB")
        #expect(selected.accessibilityText == "Selected value, 0.0\u{a0}dB")
    }
}
