import SwiftUI

/// A launch-time alternative to the #59 screen so that two owners can never
/// request the microphone simultaneously. Launching alone never starts a trial.
@MainActor @Observable final class SustainedPanelModel {
    let plan: SustainedPlan?
    private(set) var status = "Ready"
    private(set) var busy = false
    private(set) var report: URL?
    private(set) var needsRelaunch = false
    private var control: SustainedControl?
    private var task: Task<Void, Never>?

    init(arguments: [String] = CommandLine.arguments) {
        if let index = arguments.firstIndex(of: "--sustained") {
            plan = try? SustainedPlan(Array(arguments.dropFirst(index + 1).prefix(5)))
        } else {
            plan = nil
        }
    }

    func start() {
        guard let plan, !busy, !needsRelaunch else { return }
        busy = true
        report = nil
        status = "Running in foreground"
        let control = SustainedControl()
        self.control = control
        task = Task {
            defer {
                busy = false
                task = nil
                self.control = nil
            }
            do {
                let result = try await SustainedProbe.run(plan, control: control)
                try Task.checkCancellation()
                let url = FileManager.default.temporaryDirectory
                    .appendingPathComponent("trial-\(result.trialID).json")
                try await write(result, to: url)
                if Task.isCancelled {
                    try? FileManager.default.removeItem(at: url)
                    throw CancellationError()
                }
                report = url
                if result.interrupted {
                    status = "Interrupted. Keep this record for review."
                } else if result.failed {
                    status = "Trial failed. Check the private report for losses and delivery gaps."
                } else {
                    status = "Trial complete. Review the private report for gaps."
                }
            } catch SustainedError.permission {
                status = "Use the capture check to grant permission first."
            } catch is CancellationError {
                status = "Stopped. No complete trial was produced."
            } catch {
                status =
                    "Trial failed. Check the route, input format and session. Relaunch before retrying."
                needsRelaunch = true
            }
        }
    }

    @concurrent private func write(_ result: SustainedReport, to url: URL) async throws {
        try result.write(to: url)
    }

    func stop(background: Bool = false) {
        guard busy else { return }
        status = "Stopping"
        if !background { task?.cancel() }
        control?.stop(background: background)
    }
}

struct SustainedPanel: View {
    @Environment(\.scenePhase) private var phase
    let model: SustainedPanelModel

    var body: some View {
        NavigationStack {
            Form {
                if let plan = model.plan {
                    Section("Requested workload") {
                        LabeledContent("Source", value: plan.source.rawValue)
                        LabeledContent("Profile", value: plan.tier.rawValue)
                        LabeledContent("Duration", value: "\(plan.seconds) s")
                        LabeledContent("Rate", value: "\(plan.rate) Hz")
                        LabeledContent("Diagnostics", value: plan.diagnostics)
                    }
                    Section("Foreground trial") {
                        Text(model.status)
                        if plan.source.usesInput {
                            Text(
                                "This uses the microphone. Samples are discarded after processing.")
                        }
                        Button(plan.source.usesInput ? "Start capture" : "Start trial") {
                            model.start()
                        }.disabled(model.busy || model.needsRelaunch || phase != .active)
                        Button("Stop", role: .cancel) { model.stop() }.disabled(!model.busy)
                    }
                    if let report = model.report {
                        Section("Local evidence") {
                            Text("Contains device and timing information. Keep the file private.")
                            ShareLink("Export trial", item: report)
                        }
                    }
                } else {
                    Text("Invalid trial settings. Check the five arguments after --sustained.")
                }
            }
            .navigationTitle("Performance check")
        }
    }
}
