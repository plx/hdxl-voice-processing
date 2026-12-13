#if os(macOS) || os(iOS)
    import HDXLVoiceProcessing
    import SwiftUI

    /// Inspection and transport controls for one recording or two aligned lanes.
    /// The host routes commands to its players and publishes fresh observations
    /// to the workspace. No timer, audio session, file or task is owned here.
    public struct ReplayComparisonView: View {
        public typealias Command = @MainActor (ReplaySide, ReplayCommand) throws -> ReplayPlayback
        private let workspace: ReplayWorkspace
        private let command: Command

        public init(workspace: ReplayWorkspace, command: @escaping Command) {
            self.workspace = workspace
            self.command = command
        }

        public var body: some View {
            ReplayContent(workspace: workspace, command: command)
                .id(ObjectIdentifier(workspace))
        }
    }

    private struct ReplayContent: View {
        let workspace: ReplayWorkspace
        let command: ReplayComparisonView.Command
        @State private var draft: Double?

        private func cursor(_ side: ReplaySide) -> SourceInterval? {
            guard let draft,
                let preview = try? workspace.playback.clip.cursor(
                    atOffset: Int64(draft.rounded()))
            else { return workspace.cursor(on: side) }
            if side == workspace.active { return preview }
            return side == .primary
                ? workspace.link?.toPrimary(preview) : workspace.link?.toSecondary(preview)
        }

        var body: some View {
            VStack(alignment: .leading, spacing: 16) {
                ReplayControls(workspace: workspace, command: command, draft: $draft)
                ReplayLaneView(
                    lane: workspace.primary, side: .primary,
                    cursor: cursor(.primary), link: workspace.link,
                    waveformScale: workspace.waveformScale)
                if let secondary = workspace.secondary {
                    Divider()
                    ReplayLaneView(
                        lane: secondary, side: .secondary,
                        cursor: cursor(.secondary), link: workspace.link,
                        waveformScale: workspace.waveformScale)
                    comparison(secondary)
                }
            }
        }

        @ViewBuilder private func comparison(_ secondary: ReplayLane) -> some View {
            Text("Selection comparison").font(.headline).accessibilityAddTraits(.isHeader)
            let differences = workspace.differences
            if !differences.isEmpty {
                Text("Mean difference withheld").font(.subheadline.weight(.medium))
                ForEach(differences, id: \.self) { reason in
                    Label(reason.explanation, systemImage: "info.circle").font(.callout)
                    if reason == .profile,
                        let a = workspace.primary.track?.analysis.request.recipe.profile,
                        let b = secondary.track?.analysis.request.recipe.profile
                    {
                        Text(changedSettings(a, b)).font(.caption)
                    }
                }
            } else if let delta = workspace.meanDifference,
                let unit = workspace.primary.summary?.measurement?.unit
            {
                Text(
                    "B minus A · \(delta.formatted(.number.precision(.significantDigits(1...6)))) \(VisualizationUnitLabel.native(unit).symbol)"
                )
            } else {
                Text("Analyze both clips and select an aligned interval to compare frame means.")
            }
            Text("Preferred and ordinary are personal annotations. They carry no clinical meaning.")
                .font(.caption).foregroundStyle(.secondary)
        }

        private func changedSettings(_ a: AnalysisScheduleProfile, _ b: AnalysisScheduleProfile)
            -> String
        {
            var fields: [String] = []
            if a.inputFormat != b.inputFormat { fields.append("input format") }
            if a.channels != b.channels { fields.append("channel selection") }
            if a.levels != b.levels { fields.append("levels") }
            if a.pitch != b.pitch { fields.append("YIN pitch") }
            if a.swipePrime != b.swipePrime { fields.append("SWIPE′ pitch") }
            if a.cpps != b.cpps { fields.append("CPPS") }
            if a.hnr != b.hnr { fields.append("harmonicity") }
            return fields.joined(separator: " · ")
        }
    }

    private struct ReplayControls: View {
        let workspace: ReplayWorkspace
        let command: ReplayComparisonView.Command
        @Environment(\.acousticPlotDiagnostics) private var diagnostics
        @State private var start: SourceInterval?
        @State private var first: SourceInterval?
        @State private var second: SourceInterval?
        @Binding var draft: Double?
        @State private var editing = false
        @State private var problem: String?

        private var playback: ReplayPlayback { workspace.playback }
        private var clip: ReplayClip { playback.clip }
        private var offset: Int64 { playback.position.startSample - clip.source.startSample }
        private var playing: Bool { playback.phase == .playing }

        var body: some View {
            VStack(alignment: .leading, spacing: 12) {
                Text(workspace.active == .primary ? "A · Playback" : "B · Playback")
                    .font(.headline).accessibilityAddTraits(.isHeader)
                transport
                seek
                Group {
                    selection
                    if let link = workspace.link { alignment(link) }
                }
                .disabled(draft != nil)
                if let problem { Label(problem, systemImage: "exclamationmark.triangle") }
            }
            .buttonBorderShape(.capsule)
            #if os(iOS)
                .buttonStyle(.bordered)
                .controlSize(.large)
            #endif
        }

        private var transport: some View {
            ViewThatFits(in: .horizontal) {
                HStack { buttons }
                VStack(alignment: .leading) { buttons }
            }
        }

        @ViewBuilder private var buttons: some View {
            Button(playing ? "Pause" : "Play", systemImage: playing ? "pause.fill" : "play.fill") {
                send(playing ? .pause : .play)
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.space, modifiers: .option)
            Button("Restart", systemImage: "backward.end.fill") { send(.restart) }
            Button("Stop", systemImage: "stop.fill") { send(.stop) }
            #if os(macOS)
                Picker(
                    "Speed", selection: Binding(get: { playback.rate }, set: { send(.rate($0)) })
                ) {
                    ForEach(ReplayRate.allCases, id: \.self) { rate in
                        Text("\(rate.rawValue.formatted())×").tag(rate)
                    }
                }
                .fixedSize()
            #endif
        }

        @ViewBuilder private var seek: some View {
            let value = draft ?? Double(offset)
            let total = clip.source.sampleCount
            #if os(iOS)
                ReplaySpeedButtons(rate: playback.rate) { send(.rate($0)) }
                ReplayScrubber(offset: offset, total: total, draft: $draft) { seek(to: $0) }
            #else
                Slider(
                    value: Binding(
                        get: { value },
                        set: { next in
                            if editing { draft = next } else { seek(to: Int64(next.rounded())) }
                        }),
                    in: 0...Double(total)
                ) {
                    Text("Seek by source frame")
                } onEditingChanged: { changing in
                    editing = changing
                    if !changing, let draft {
                        self.draft = nil
                        seek(to: Int64(draft.rounded()))
                    }
                }
                .accessibilityValue("Frame \(Int64(value.rounded())) of \(total)")
                .labelsHidden()
            #endif
            HStack {
                Button("Previous frame", systemImage: "chevron.backward") {
                    seek(to: max(offset - 1, 0))
                }
                .labelStyle(.iconOnly)
                .disabled(offset == 0)
                .keyboardShortcut(.leftArrow, modifiers: .option)
                Text(
                    "Frame \(Int64(value.rounded())) of \(total) · \((value / clip.source.sampleRate).formatted()) s"
                )
                .monospacedDigit()
                Button("Next frame", systemImage: "chevron.forward") {
                    seek(to: min(offset + 1, total))
                }
                .labelStyle(.iconOnly)
                .disabled(offset == total)
                .keyboardShortcut(.rightArrow, modifiers: .option)
            }
            .disabled(draft != nil)
            if draft != nil { Text("Seek preview · release to move playback").font(.caption) }
        }

        @ViewBuilder private var selection: some View {
            ViewThatFits(in: .horizontal) {
                HStack { selectionButtons }
                VStack(alignment: .leading) { selectionButtons }
            }
            if let start { Text("First mark at source frame \(start.startSample)") }
        }

        @ViewBuilder private var selectionButtons: some View {
            Button("Mark start") { start = playback.position }
            Button("Mark end") {
                guard let start else { return }
                perform {
                    let range = try clip.interval(
                        offset: clip.offset(of: start),
                        count: playback.position.startSample - start.startSample)
                    try workspace.select(range, on: workspace.active)
                    self.start = nil
                }
            }
            .disabled(start == nil || (start?.startSample ?? 0) >= playback.position.startSample)
            Button("Select all") {
                perform {
                    try workspace.select(clip.source, on: workspace.active)
                    start = nil
                }
            }
            Button("Clear selection") {
                perform {
                    try workspace.select(nil, on: workspace.active)
                    start = nil
                }
            }
        }

        @ViewBuilder private func alignment(_ link: ReplayLink) -> some View {
            let other: ReplaySide = workspace.active == .primary ? .secondary : .primary
            let target = workspace.cursor(on: other)
            Button(
                target == nil
                    ? "Switch to \(other.rawValue) at start"
                    : "Switch to \(other.rawValue) at cursor"
            ) {
                perform {
                    guard let lane = workspace.lane(other) else { return }
                    let next = try command(other, .seek(target ?? lane.clip.start))
                    try workspace.activate(other, playback: next)
                    start = nil
                    draft = nil
                }
            }
            .disabled(playing || editing)
            switch link.alignment {
            case .sharedSource:
                Text("Same recording · shared source frames")
            case .elapsed:
                Text("Different takes · elapsed time from each trim")
            case .anchors(let a, let b):
                Text(
                    "User alignment · frame \(a.startSample) in A matches frame \(b.startSample) in B"
                )
            }
            if link.alignment != .sharedSource {
                Text("Time alignment does not establish matching content. Pause to switch takes.")
                    .font(.caption).foregroundStyle(.secondary)
                Button(workspace.active == .primary ? "Mark A anchor here" : "Mark B anchor here") {
                    if workspace.active == .primary {
                        first = playback.position
                    } else {
                        second = playback.position
                    }
                }
                if let first { Text("A anchor · frame \(first.startSample)") }
                if let second { Text("B anchor · frame \(second.startSample)") }
                Button("Align anchors") {
                    if let first, let second {
                        perform { try workspace.align(.anchors(primary: first, secondary: second)) }
                    }
                }
                .disabled(first == nil || second == nil)
                Button("Align trim starts") { perform { try workspace.align(.elapsed) } }
            }
        }

        private func seek(to offset: Int64) {
            perform { try route(.seek(clip.cursor(atOffset: offset))) }
        }

        private func send(_ action: ReplayCommand) { perform { try route(action) } }

        private func route(_ action: ReplayCommand) throws {
            let side = workspace.active
            let next = try command(side, action)
            guard workspace.observe(next, on: side) else { throw ReplayError.invalidClip }
        }

        private func perform(_ action: () throws -> Void) {
            measurePlot(diagnostics, .inputResponse) {
                do {
                    try action()
                    problem = nil
                } catch {
                    problem = "Replay action unavailable. Check the selection and audio output."
                }
            }
        }
    }

    #if os(iOS)
        // Keep rate and frame controls available in rendered SwiftUI snapshots
        // as well as on screen. A drag updates the inspection cursor only.
        private struct ReplaySpeedButtons: View {
            let rate: ReplayRate
            let change: (ReplayRate) -> Void

            var body: some View {
                ViewThatFits(in: .horizontal) {
                    HStack { choices }
                    VStack(alignment: .leading) { choices }
                }
            }

            @ViewBuilder private var choices: some View {
                Text("Speed")
                ForEach(ReplayRate.allCases, id: \.self) { value in
                    Button {
                        change(value)
                    } label: {
                        HStack {
                            if rate == value { Image(systemName: "checkmark") }
                            Text("\(value.rawValue.formatted())×")
                        }
                    }
                    .accessibilityLabel("Playback speed \(value.rawValue.formatted()) times")
                    .accessibilityAddTraits(rate == value ? [.isSelected] : [])
                }
            }
        }

        private struct ReplayScrubber: View {
            let offset: Int64
            let total: Int64
            @Binding var draft: Double?
            let commit: (Int64) -> Void
            @GestureState private var dragging = false

            private var value: Double { draft ?? Double(offset) }

            var body: some View {
                GeometryReader { proxy in
                    let width = max(1, proxy.size.width - 24)
                    let filled = width * (value / Double(total))
                    ZStack(alignment: .leading) {
                        Capsule().fill(.secondary.opacity(0.25))
                            .frame(width: width, height: 6).offset(x: 12)
                        Capsule().fill(.tint)
                            .frame(width: filled, height: 6).offset(x: 12)
                        Circle().fill(.tint)
                            .frame(width: 24, height: 24).offset(x: filled)
                    }
                    .frame(width: proxy.size.width, height: 44, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture(coordinateSpace: .local) { point in
                        commit(Int64(target(point.x, width: width)))
                    }
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 8)
                            .updating($dragging) { _, active, _ in active = true }
                            .onChanged { event in
                                guard abs(event.translation.width) > abs(event.translation.height)
                                else {
                                    draft = nil
                                    return
                                }
                                draft = target(event.location.x, width: width)
                            }
                            .onEnded { event in
                                draft = nil
                                guard abs(event.translation.width) > abs(event.translation.height)
                                else { return }
                                commit(Int64(target(event.location.x, width: width)))
                            })
                }
                .frame(height: 44)
                .environment(\.layoutDirection, .leftToRight)
                .onChange(of: dragging) { _, active in if !active { draft = nil } }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Seek by source frame")
                .accessibilityValue("Frame \(Int64(value)) of \(total)")
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: commit(min(total, offset + 1))
                    case .decrement: commit(max(0, offset - 1))
                    @unknown default: break
                    }
                }
            }

            private func target(_ x: CGFloat, width: CGFloat) -> Double {
                (min(1, max(0, (x - 12) / width)) * Double(total)).rounded()
            }
        }
    #endif

    extension ReplayDifference {
        fileprivate var explanation: String {
            switch self {
            case .profile: "Analysis settings differ."
            case .metric: "Metrics, estimators or units differ."
            case .segmentation: "Segmentation or mask provenance differs."
            case .device: "Recording devices differ."
            case .platform: "Recording platforms differ."
            case .route: "Audio routes differ."
            case .room: "Rooms differ."
            case .microphoneDistance: "Microphone distances differ."
            case .gain: "Input gains differ."
            case .recordingSettings: "Recording settings differ."
            case .notes: "Capture notes differ."
            case .unreportedConditions: "Some capture conditions are unreported."
            case .selectionProjection:
                "The entire selection must fit in both clips and span at least one sample in each."
            case .incompleteSession: "A saved session was incomplete."
            case .incompleteCoverage: "Mask coverage is incomplete."
            case .missingEstimates: "Some estimates are unavailable."
            case .warnings: "One or more estimates carry warnings."
            }
        }
    }
#endif
