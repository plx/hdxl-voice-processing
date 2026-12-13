import HDXLVoiceProcessing
import SwiftUI

/// A host can opt in for a plot subtree. These synchronous intervals measure
/// drawing commands and input handling separately from DSP and delivery.
/// No text, samples, coordinates or measurement values enter a signpost.
@MainActor public final class AcousticPlotDiagnostics {
    public let mode: RuntimeDiagnosticMode
    private let drawing: WorkerDiagnostics
    private let input: WorkerDiagnostics
    public private(set) var drawings: UInt64 = 0
    public private(set) var inputs: UInt64 = 0
    private(set) var dataPaints: UInt64 = 0

    /// Count only completed acoustic draws that included a numeric mark or raster.
    func paintedData() {
        if mode != .disabled && dataPaints != .max { dataPaints += 1 }
    }

    public convenience init(mode: RuntimeDiagnosticMode = .sampled) {
        self.init(mode: mode, sink: nil)
    }

    init(mode: RuntimeDiagnosticMode, sink: (any DiagnosticSink)?) {
        self.mode = mode
        drawing = WorkerDiagnostics(mode: mode.facadeMode, sink: sink)
        input = WorkerDiagnostics(mode: mode.facadeMode, sink: sink)
    }

    func record(_ stage: DiagnosticStage, work: () -> Void) {
        guard mode != .disabled else {
            work()
            return
        }
        let render = stage == .rendering
        var metadata = DiagnosticMetadata()
        metadata.frameSequence = render ? drawings : inputs
        if render {
            if drawings != .max { drawings += 1 }
        } else {
            if inputs != .max { inputs += 1 }
        }
        (render ? drawing : input).withFrame(metadata, stage: stage, work)
    }
}

extension EnvironmentValues {
    /// Disabled by default. The host owns the diagnostic scope and its lifetime.
    @Entry public var acousticPlotDiagnostics: AcousticPlotDiagnostics? = nil
}

@MainActor func measurePlot(
    _ recorder: AcousticPlotDiagnostics?, _ stage: DiagnosticStage, work: () -> Void
) {
    if let recorder { recorder.record(stage, work: work) } else { work() }
}
