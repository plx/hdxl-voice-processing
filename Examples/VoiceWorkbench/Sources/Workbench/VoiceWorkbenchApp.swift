import AVFAudio
import Combine
import HDXLVoiceProcessingAudio
import SwiftUI

@main
struct VoiceWorkbenchApp: App {
    @State private var model = Workbench()
    #if os(macOS)
        @NSApplicationDelegateAdaptor(WorkbenchDelegate.self) private var delegate
    #endif

    var body: some Scene {
        #if os(macOS)
            Window("Voice Workbench", id: "workbench") {
                WorkbenchView(model: model)
                    .onAppear { delegate.model = model }
                    .frame(minWidth: 810, minHeight: 590)
            }
            .defaultSize(width: 1150, height: 840)
        #else
            WindowGroup { WorkbenchView(model: model) }
        #endif
    }
}

#if os(macOS)
    @MainActor
    final class WorkbenchDelegate: NSObject, NSApplicationDelegate {
        weak var model: Workbench?

        func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
            true
        }

        func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
            guard let model else { return .terminateNow }
            let jobs = model.endSession()
            guard !jobs.isEmpty else { return .terminateNow }
            Task {
                for job in jobs { await job.value }
                sender.reply(toApplicationShouldTerminate: true)
            }
            return .terminateLater
        }
    }
#endif

enum Destination: String, CaseIterable, Identifiable {
    case recordings = "Recordings"
    case microphone = "Microphone"
    case inspector = "Inspector"
    case target = "Target lab"
    case sessions = "Sessions"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .recordings: "waveform"
        case .microphone: "mic"
        case .inspector: "magnifyingglass"
        case .target: "scope"
        case .sessions: "folder"
        }
    }

    var tab: String {
        switch self {
        case .recordings: "Takes"
        case .microphone: "Live"
        case .inspector: "Inspect"
        case .target: "Target"
        case .sessions: "Sessions"
        }
    }
}

@MainActor @Observable
final class Workbench {
    let audio = AudioPolicy()
    let worker = FileWorker()
    let takes: Recordings
    let monitor: Monitor
    var page: Destination = .recordings
    var playbackNotice: String?
    private var loaded = false

    init(reader: any MicrophoneAuthorizationProviding = SystemMicrophoneAuthorization()) {
        takes = Recordings(audio: audio, worker: worker)
        monitor = Monitor(audio: audio, reader: reader)
    }

    func appear() {
        guard !loaded, !worker.operations.closed else { return }
        loaded = true
        takes.demos()
    }

    func changePhase(_ phase: ScenePhase) {
        audio.active = !worker.operations.closed && phase == .active
        if audio.active {
            if page == .microphone { monitor.refreshPermission() }
        } else {
            pausePlayback()
            if phase == .background || !monitor.awaitingPermission {
                monitor.stop(background: phase == .background)
            }
        }
    }

    @discardableResult func endSession() -> [Task<Void, Never>] {
        audio.active = false
        let files = worker.operations.close()
        let input = monitor.task
        takes.forget()
        monitor.stop()
        let cleanup = Task { [worker] in
            for job in files { await job.value }
            await worker.finish()
        }
        return [cleanup, input].compactMap { $0 }
    }

    func pausePlayback() {
        guard let pair = takes.pair, pair.workspace.playback.phase == .playing else { return }
        pair.pause()
        playbackNotice =
            "Playback paused after an audio or activity change. Check the output before resuming."
    }
}

struct WorkbenchView: View {
    let model: Workbench
    @Environment(\.scenePhase) private var phase
    @Environment(\.colorScheme) private var appearance

    private var accent: Color {
        appearance == .dark
            ? Color(red: 0.71, green: 0.72, blue: 1)
            : Color(red: 0.27, green: 0.24, blue: 0.68)
    }

    var body: some View {
        navigation
            .tint(accent)
            .onAppear { model.appear() }
            .onChange(of: phase, initial: true) { _, phase in model.changePhase(phase) }
            .onChange(of: model.page) { previous, _ in
                if previous == .recordings { model.takes.pair?.pause() }
                if previous == .microphone { model.monitor.stop() }
            }
            .onDisappear {
                model.takes.pair?.pause()
                model.monitor.stop()
            }
            .onReceive(
                NotificationCenter.default.publisher(for: .AVAudioEngineConfigurationChange)
                    .receive(on: DispatchQueue.main)
            ) { _ in model.pausePlayback() }
            #if os(iOS)
                .onReceive(
                    NotificationCenter.default.publisher(
                        for: UIApplication.willTerminateNotification)
                ) { _ in
                    model.endSession()
                }
                .onReceive(
                    NotificationCenter.default.publisher(
                        for: AVAudioSession.interruptionNotification
                    )
                    .receive(on: DispatchQueue.main)
                ) { _ in model.pausePlayback() }
                .onReceive(
                    NotificationCenter.default.publisher(
                        for: AVAudioSession.routeChangeNotification
                    )
                    .receive(on: DispatchQueue.main)
                ) { note in
                    let reason = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
                    if reason != AVAudioSession.RouteChangeReason.categoryChange.rawValue {
                        model.pausePlayback()
                    }
                }
                .onReceive(
                    NotificationCenter.default.publisher(
                        for: AVAudioSession.mediaServicesWereLostNotification
                    )
                    .receive(on: DispatchQueue.main)
                ) { _ in model.pausePlayback() }
                .onReceive(
                    NotificationCenter.default.publisher(
                        for: AVAudioSession.mediaServicesWereResetNotification
                    )
                    .receive(on: DispatchQueue.main)
                ) { _ in model.pausePlayback() }
            #endif
    }

    @ViewBuilder private var navigation: some View {
        @Bindable var model = model
        #if os(macOS)
            NavigationSplitView {
                List(selection: $model.page) {
                    Section("Studio") {
                        ForEach(Destination.allCases) { item in
                            Label(item.rawValue, systemImage: item.icon)
                                .tag(item)
                                .padding(.vertical, 5)
                        }
                    }
                }
                .navigationSplitViewColumnWidth(min: 164, ideal: 196, max: 265)
                .navigationTitle("Voice Workbench")
                .safeAreaInset(edge: .bottom) {
                    Label(
                        model.audio.inputReserved ? "Input reserved" : "Microphone off",
                        systemImage: model.audio.inputReserved ? "mic.fill" : "mic.slash"
                    )
                    .font(.callout).foregroundStyle(.primary.opacity(0.76))
                    .padding()
                }
            } detail: {
                page(model.page).id(model.page)
            }
        #else
            TabView(selection: $model.page) {
                ForEach(Destination.allCases) { item in
                    Tab(item.tab, systemImage: item.icon, value: item) {
                        NavigationStack { page(item) }
                    }
                }
            }
            .tabViewStyle(.sidebarAdaptable)
        #endif
    }

    private func page(_ page: Destination) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if model.audio.needsRestart {
                    Notice(
                        "Audio session cleanup failed. Restart Voice Workbench before using audio again."
                    )
                }
                switch page {
                case .recordings: RecordingsView(model: model)
                case .microphone:
                    MonitorView(monitor: model.monitor, visible: model.page == .microphone)
                case .inspector: InspectorView(model: model)
                case .target: LessonView(worker: model.worker)
                case .sessions: SessionsView(model: model)
                }
            }
            .frame(maxWidth: 990, alignment: .leading)
            .padding()
            .frame(maxWidth: .infinity)
        }
        .background(Color.primary.opacity(0.025))
        .background(.background)
        .navigationTitle(page.rawValue)
    }
}

struct Panel<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background, in: .rect(cornerRadius: 18))
            .overlay { RoundedRectangle(cornerRadius: 18).stroke(.quaternary, lineWidth: 1) }
    }
}

/// A system menu picker uses a single-row label on iOS. At larger sizes
/// give the selection room to wrap, preserving the same native picker menu.
struct SelectionLabel<Choices: View>: View {
    @Environment(\.dynamicTypeSize) private var size
    let title: String
    let value: String
    @ViewBuilder let choices: Choices

    var body: some View {
        if size.isAccessibilitySize {
            Menu {
                choices.pickerStyle(.inline)
            } label: {
                HStack {
                    Text(value)
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption)
                }
            }
            .accessibilityLabel(title)
            .accessibilityValue(value)
        } else {
            choices.pickerStyle(.menu)
        }
    }
}

struct Heading: View {
    let title: String
    let symbol: String

    init(_ title: String, symbol: String) {
        self.title = title
        self.symbol = symbol
    }

    var body: some View {
        Label(title, systemImage: symbol)
            .font(.title3.bold()).labelStyle(.titleAndIcon)
            .symbolRenderingMode(.hierarchical)
            .accessibilityAddTraits(.isHeader)
    }
}

struct Notice: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Label(text, systemImage: "info.circle")
            .font(.callout).fixedSize(horizontal: false, vertical: true)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.indigo.opacity(0.08), in: .rect(cornerRadius: 12))
    }
}

/// Display quiet digital measurements and short offsets without confusing
/// nonzero values with silence or an exact source origin.
enum Readout {
    static func number(_ value: Double, locale: Locale = .current) -> String {
        let style = FloatingPointFormatStyle<Double>.number
            .locale(locale).precision(.significantDigits(1...8))
        if value != 0 && (abs(value) < 0.0001 || abs(value) >= 1e9) {
            return value.formatted(style.notation(.scientific))
        }
        return value.formatted(style)
    }
}

struct TechnicalText: View {
    let value: String
    init(_ value: String) { self.value = value }

    var body: some View {
        Text(value).font(.caption.monospaced()).textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }
}
