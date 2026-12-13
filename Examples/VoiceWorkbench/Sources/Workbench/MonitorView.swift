import HDXLVoiceProcessing
import HDXLVoiceProcessingAudio
import HDXLVoiceProcessingVisualization
import SwiftUI

struct MonitorView: View {
    @Bindable var monitor: Monitor
    let visible: Bool
    @State private var enabled = false
    @State private var announcements = false

    private func value(_ observation: CaptureObservation<Bool>) -> String {
        switch observation {
        case .observed(let flag): flag ? "On" : "Off"
        case .unknown: "Unknown"
        }
    }

    var body: some View {
        Panel {
            Heading(monitor.status, symbol: monitor.feed == nil ? "mic.slash" : "mic.fill")
                .accessibilityIdentifier("input-status")
            Text(InputStatus.permission(monitor.permission)).font(.callout)
            if monitor.audio.inputReserved {
                Button("Stop microphone", systemImage: "stop.fill") { monitor.stop() }
                    .buttonStyle(.borderedProminent).disabled(monitor.stopping)
            } else {
                Toggle("Enable microphone for live analysis", isOn: $enabled)
                if enabled {
                    Button("Start microphone", systemImage: "mic.fill") { monitor.start() }
                        .buttonStyle(.borderedProminent)
                        .disabled(!monitor.audio.available)
                }
            }
            Text(
                "Live audio is discarded. Leaving this page stops capture. Start again to use a new route."
            )
            .font(.callout).foregroundStyle(.primary.opacity(0.76))
        }
        .onChange(of: visible, initial: true) { _, active in
            if active { monitor.refreshPermission() } else { enabled = false }
        }

        Panel {
            Heading("Streaming preview", symbol: "waveform.path.ecg")
            Text("CPPS · YIN pitch · unweighted level")
            Text(
                "The input must supply a native rate of 16–96 kHz. The host requests measurement mode and averages channels. Previews need time to fill each window."
            )
            .font(.callout)
            LabeledContent("Diagnostics") {
                Picker("Diagnostics", selection: $monitor.diagnostics) {
                    Text("Off").tag(RuntimeDiagnosticMode.disabled)
                    Text("Sampled").tag(RuntimeDiagnosticMode.sampled)
                    Text("Detailed").tag(RuntimeDiagnosticMode.detailed)
                }
                .labelsHidden().disabled(monitor.audio.inputReserved)
            }
            Text("Optional timing events can add overhead and appear in local system traces.")
                .font(.caption).foregroundStyle(.primary.opacity(0.76))
            Toggle("Announce changes in plot availability", isOn: $announcements)
            if let report = monitor.report {
                if report.hasReportedAcquisitionLoss {
                    Notice(
                        "Input loss reported. The plots restart at each gap. Missing audio has no estimated value."
                    )
                }
                if let profile = monitor.profile {
                    let format = profile.inputFormat
                    Text(
                        "\(format.sampleRate.formatted()) Hz · \(format.channelCount) channel(s) · \(format.encoding.rawValue)"
                    )
                    if let configuration = report.configuration {
                        let processing = configuration.capture.processing
                        DisclosureGroup("Observed processing and profile") {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(
                                    "Engine voice processing · \(value(processing.engineVoiceProcessing))"
                                )
                                Text("Automatic gain · \(value(processing.automaticGainControl))")
                                Text("Noise suppression · \(value(processing.noiseSuppression))")
                                Text("Echo cancellation · \(value(processing.echoCancellation))")
                                TechnicalText(configuration.analysisIdentity.sha256)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                DisclosureGroup("Capture details") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Gap events · \(report.loss.gapEvents)")
                        Text("Known missing frames · \(report.loss.knownMissingFrames)")
                        Text("Unknown extents · \(report.loss.unknownExtentGaps)")
                        Text("Diagnostics · \(report.runtime.mode.rawValue)")
                        if let capture = report.runtime.capture {
                            Text("Dropped frames · \(capture.droppedFrames)")
                            Text("Overflow chunks · \(capture.overflowChunks)")
                            Text("Peak occupied slots · \(capture.highWaterSlots)")
                        }
                        if report.runtime.mode != .disabled {
                            Text("Worker turns · \(report.runtime.workerTurns)")
                        }
                    }
                    .font(.callout.monospacedDigit())
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        if let feed = monitor.feed {
            Panel {
                AcousticLivePlots<LiveWindow>(
                    visible: visible && !monitor.stopping, announceStatus: announcements,
                    subscribe: { try feed.publisher.subscribe($0) },
                    prepare: { try $0.plots() }
                )
                .id(ObjectIdentifier(feed))
            }
        }
        Notice(
            "Personal feedback unavailable. Streaming frames do not satisfy the target lab’s whole-take profile."
        )
    }
}
