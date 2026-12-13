import HDXLVoiceProcessing
import HDXLVoiceProcessingVisualization
import SwiftUI

struct InspectorView: View {
    let model: Workbench
    @State private var side: ReplaySide = .primary
    @State private var stage: Stage = .pitch
    @State private var useCursor = false

    var body: some View {
        if let pair = model.takes.pair {
            let take = side == .secondary ? pair.b ?? pair.a : pair.a
            let lane: ReplaySide = pair.b == nil ? .primary : side
            let point =
                useCursor
                ? pair.workspace.cursor(on: lane)
                : try? take.clip.cursor(atOffset: take.clip.source.sampleCount / 2)
            Panel {
                Heading("Freeze an interval", symbol: "viewfinder")
                if let b = pair.b {
                    SelectionLabel(
                        title: "Recording", value: "\(side == .primary ? "A" : "B") · \(take.title)"
                    ) {
                        Picker("Recording", selection: $side) {
                            Text("A · \(pair.a.title)").tag(ReplaySide.primary)
                            Text("B · \(b.title)").tag(ReplaySide.secondary)
                        }
                    }
                } else {
                    Text("A · \(pair.a.title)")
                }
                Picker("Position", selection: $useCursor) {
                    Text("Midpoint").tag(false)
                    Text("Playhead").tag(true)
                }
                .pickerStyle(.segmented)
                SelectionLabel(title: "Stage", value: stage.rawValue) {
                    Picker("Stage", selection: $stage) {
                        ForEach(Stage.allCases, id: \.self) { item in Text(item.rawValue).tag(item)
                        }
                    }
                }
                Text(stage.guidance).font(.callout)
                Text(
                    "Independent Float64 analysis on decoded samples. Windows shift inward at the file edges. Move the playhead in Recordings."
                )
                .font(.caption).foregroundStyle(.primary.opacity(0.76))
            }
            if let point, model.page == .inspector {
                StageView(worker: model.worker, take: take, cursor: point, stage: stage)
                    .id(StageID(recording: take.asset.recording.id, point: point, stage: stage))
            } else if point == nil {
                Notice(
                    "This recording doesn’t cover the other playhead. Choose Midpoint or move the playhead in Recordings."
                )
            }
        } else {
            ContentUnavailableView(
                "No recording", systemImage: "waveform",
                description: Text("Load a demo or WAV in Recordings."))
        }
    }

    private struct StageID: Hashable {
        let recording: UUID
        let point: SourceInterval
        let stage: Stage
    }
}

private struct StageView: View {
    let worker: FileWorker
    let take: Recording
    let cursor: SourceInterval
    let stage: Stage
    @State private var result: StageResult?
    @State private var failed = false
    @State private var busy = false
    @State private var selection: VisualizationSelection?

    var body: some View {
        Panel {
            if let result {
                let source = result.dependency
                Text(
                    "Support · \(source.startSample) up to \(source.endSample) samples at \(source.sampleRate.formatted()) Hz"
                )
                .font(.caption.monospacedDigit())
                switch result {
                case .experiment(let trial, let choice):
                    if let view = try? FrozenInspectionExperimentView(trial, alternatives: [choice])
                    {
                        view
                    } else {
                        Notice("No compatible alternative for this recipe.")
                        AlgorithmInspectorView(trial.original)
                    }
                case .image(let plot, _):
                    AcousticPlotView(plot, selection: $selection)
                case .detail(let report, let plot):
                    if let plot { AcousticPlotView(plot, selection: $selection) }
                    AlgorithmInspectorView(report)
                }
            } else if busy {
                Notice(FileOperations.busy)
            } else if failed {
                Notice(
                    "Insufficient support or incompatible input for this stage. Try a longer interval, another stage, or a demo."
                )
            } else {
                ProgressView("Preparing \(stage.rawValue)…")
            }
        }
        .task {
            busy = false
            failed = false
            let admitted = await worker.operations.run {
                do {
                    let prepared = try await worker.inspect(take, at: cursor, stage: stage)
                    if !Task.isCancelled { result = prepared }
                } catch {
                    if !Task.isCancelled { failed = true }
                }
            }
            if !Task.isCancelled { busy = !admitted }
        }
    }
}
