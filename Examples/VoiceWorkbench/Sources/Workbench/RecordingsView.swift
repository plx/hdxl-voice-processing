import HDXLVoiceProcessing
import HDXLVoiceProcessingVisualization
import SwiftUI
import UniformTypeIdentifiers

struct RecordingsView: View {
    let model: Workbench
    @Environment(\.dynamicTypeSize) private var type
    @State private var picking = false
    @State private var side: ReplaySide = .primary
    @State private var failed = false
    private var desk: Recordings { model.takes }

    var body: some View {
        Panel {
            if let pair = desk.pair {
                if type.isAccessibilitySize || pair.b == nil {
                    VStack(spacing: 12) { sources(pair) }
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) { sources(pair) }.frame(minWidth: 490)
                        VStack(spacing: 12) { sources(pair) }
                    }
                }
            } else {
                Heading("Choose a recording", symbol: "waveform")
                Button("Open WAV…") { pick(.primary) }
            }
            ViewThatFits(in: .horizontal) {
                HStack { files }
                VStack(alignment: .leading) { files }
            }
            .buttonStyle(.bordered)
            DisclosureGroup("Formats and demo credits") {
                VStack(alignment: .leading, spacing: 8) {
                    Text(
                        "Choose mono PCM WAV, 16–48 kHz, up to 10 seconds and 4 MiB. Private temporary copies support playback and inspection."
                    )
                    Text(Credits.attribution).textSelection(.enabled)
                }
                .font(.callout).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .onChange(of: desk.pair?.a.asset.recording.id) { _, _ in model.playbackNotice = nil }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.wav]) { result in
            switch result {
            case .success(let url): desk.open(url, on: side)
            case .failure: failed = true
            }
        }
        if failed {
            Notice("The picker couldn’t provide this file. Check its location and try again.")
        }
        if let pair = desk.pair { controls(pair) }
        if let activity = desk.activity {
            HStack {
                ProgressView().controlSize(.small)
                Text(activity)
                Spacer()
                Button("Cancel") { desk.cancel() }
            }
        }
        if let message = desk.message { Notice(message) }
        if let pair = desk.pair {
            if let notice = model.playbackNotice { Notice(notice) }
            Panel {
                PlaybackDeck(pair: pair, visible: model.page == .recordings && model.audio.active) {
                    model.playbackNotice = nil
                }
            }
            Notice(
                "Feedback unavailable for recordings. The target lab uses a separate synthetic calibration and complete take summaries."
            )
        }
    }

    @ViewBuilder private var files: some View {
        Button {
            desk.demos()
        } label: {
            Label("Load demos", systemImage: "arrow.counterclockwise")
                .fixedSize(horizontal: !type.isAccessibilitySize, vertical: true)
        }
        Spacer(minLength: 6)
        if let pair = desk.pair {
            Menu("Compare", systemImage: "rectangle.split.2x1") {
                Button("Open WAV as B…") { pick(.secondary) }
                Button("Use A in both lanes") { desk.duplicate() }
                if pair.b != nil { Button("Remove B") { desk.solo() } }
                Divider()
                Button("Forget recordings") {
                    model.playbackNotice = nil
                    desk.forget()
                }
            }
            .fixedSize(horizontal: !type.isAccessibilitySize, vertical: true)
        }
    }

    private func pick(_ value: ReplaySide) {
        failed = false
        side = value
        picking = true
    }

    @ViewBuilder private func sources(_ pair: Pair) -> some View {
        TakeButton(
            letter: "A", take: pair.a, color: .indigo, workspace: pair.workspace, side: .primary
        ) { pick(.primary) }
        if let b = pair.b {
            TakeButton(
                letter: "B", take: b, color: .teal, workspace: pair.workspace, side: .secondary
            ) { pick(.secondary) }
        }
    }

    private func controls(_ pair: Pair) -> some View {
        Panel {
            ViewThatFits(in: .horizontal) {
                HStack { measurement }
                VStack(alignment: .leading) { measurement }
            }
            if desk.measure.isCepstral {
                Toggle(
                    "Streaming preview on A",
                    isOn: Binding(
                        get: { desk.preview },
                        set: {
                            desk.change(to: desk.measure, preview: $0, alternate: desk.alternate)
                        })
                )
                .toggleStyle(.switch)
                if pair.b != nil {
                    Toggle(
                        "Use the other conditioning method on B",
                        isOn: Binding(
                            get: { desk.alternate },
                            set: {
                                desk.change(to: desk.measure, preview: desk.preview, alternate: $0)
                            })
                    )
                    .toggleStyle(.switch)
                }
                Text(conditions).font(.callout.weight(.medium))
            }
            Text(desk.measure.guidance).font(.callout).foregroundStyle(.primary.opacity(0.76))
            if desk.activity == nil,
                pair.workspace.primary.track == nil
                    || (pair.b != nil && pair.workspace.secondary?.track == nil)
            {
                Button("Run analysis") {
                    desk.change(to: desk.measure, preview: desk.preview, alternate: desk.alternate)
                }
            }
        }
    }

    private var conditions: String {
        let a = desk.preview ? "Streaming preview" : "Whole interval"
        let b = desk.preview ? "Whole interval" : "Streaming preview"
        if desk.pair?.b == nil { return "A · \(a)" }
        if !desk.alternate { return "A and B · \(a)" }
        return "A · \(a)    B · \(b)"
    }

    @ViewBuilder private var measurement: some View {
        Heading("Measurement", symbol: "chart.xyaxis.line")
        Spacer(minLength: 8)
        SelectionLabel(title: "Measurement", value: desk.measure.rawValue) {
            Picker(
                "Measurement",
                selection: Binding(
                    get: { desk.measure },
                    set: { desk.change(to: $0, preview: desk.preview, alternate: desk.alternate) })
            ) {
                ForEach(Measure.allCases, id: \.self) { metric in Text(metric.rawValue).tag(metric)
                }
            }
            .labelsHidden()
        }
        .fixedSize(horizontal: !type.isAccessibilitySize, vertical: true)
    }
}

private struct TakeButton: View {
    let letter: String
    let take: Recording
    let color: Color
    let workspace: ReplayWorkspace
    let side: ReplaySide
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(letter).font(.headline.monospaced())
                        .padding(6).background(color.opacity(0.15), in: .rect(cornerRadius: 6))
                    Text(take.title).font(.headline).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Image(systemName: "folder").foregroundStyle(.primary.opacity(0.76))
                }
                Thumbnail(bins: take.asset.recording.waveform, color: color)
                PlayheadReading(workspace: workspace, side: side)
                let source = take.clip.source
                Text(
                    "\(Readout.number(source.durationSeconds)) s · \((source.sampleRate / 1000).formatted()) kHz · Mono"
                )
                .font(.caption).monospacedDigit().foregroundStyle(.primary.opacity(0.76))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12).background(color.opacity(0.075), in: .rect(cornerRadius: 13))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Choose a WAV file for \(letter)")
        .help("Replace \(letter) with a WAV file")
    }
}

/// A nearest-frame readout only while the playhead has actual support.
private struct PlayheadReading: View {
    let workspace: ReplayWorkspace
    let side: ReplaySide

    var body: some View {
        if let track = workspace.lane(side)?.track {
            if let point = workspace.cursor(on: side), let frame = track.frame(at: point),
                let display = try? VisualizationValueFormat.standard.format(
                    frame.result.outcome, unit: frame.result.measurement.unit)
            {
                VStack(alignment: .leading, spacing: 2) {
                    Text(
                        "\(VisualizationText.measurement(frame.result.measurement.kind)) at playhead"
                    )
                    .font(.caption).foregroundStyle(.primary.opacity(0.76))
                    if let estimate = frame.result.outcome.estimate {
                        let value =
                            abs(estimate.value) < 0.001
                            ? Readout.number(estimate.value) : display.valueText
                        Text("\(value) \(display.unit.symbol)").font(
                            .title3.bold().monospacedDigit())
                        if !estimate.warnings.isEmpty {
                            Text(estimate.warnings.map(\.label).joined(separator: ", ")).font(
                                .caption)
                        }
                    } else {
                        Text(display.valueText).font(.headline)
                    }
                }
            } else {
                Text("No frame at playhead").font(.callout)
            }
        }
    }
}

extension MeasurementWarning {
    var label: String {
        switch self {
        case .clipping: "Clipping"
        case .lowConfidence: "Low confidence"
        case .partialCoverage: "Partial source coverage"
        case .exploratoryApplicability: "Exploratory estimate"
        }
    }
}

/// Decorative preview from the package's bounded min/max envelope. The
/// calibrated axes, cursor and accessible values belong to ReplayComparisonView.
private struct Thumbnail: View {
    let bins: [ReplayEnvelope]
    let color: Color

    var body: some View {
        Canvas { context, size in
            var line = Path()
            for (i, bin) in bins.enumerated() {
                let x = (CGFloat(i) + 0.5) * size.width / CGFloat(bins.count)
                let mid = size.height / 2
                line.move(to: CGPoint(x: x, y: mid - CGFloat(bin.maximum) * mid))
                line.addLine(to: CGPoint(x: x, y: mid - CGFloat(bin.minimum) * mid))
            }
            context.stroke(line, with: .color(color), lineWidth: 1)
        }
        .frame(height: 42).clipped().accessibilityHidden(true)
    }
}

private struct PlaybackDeck: View {
    let pair: Pair
    let visible: Bool
    let resume: () -> Void
    private var playing: Bool { visible && pair.workspace.playback.phase == .playing }

    var body: some View {
        ReplayComparisonView(workspace: pair.workspace) { side, command in
            let playback = try pair.send(side, command)
            if playback.phase == .playing { resume() }
            return playback
        }
        .task(id: playing) {
            while playing && !Task.isCancelled {
                pair.refresh()
                do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
            }
        }
        .id(ObjectIdentifier(pair))
    }
}
