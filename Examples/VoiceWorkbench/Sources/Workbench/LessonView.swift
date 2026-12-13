import HDXLVoiceProcessing
import SwiftUI

struct LessonView: View {
    let worker: FileWorker
    @State private var example = PreferenceExample.separated
    @State private var requested = false

    var body: some View {
        Panel {
            Heading("Synthetic calibration", symbol: "person.crop.circle.badge.checkmark")
            Text(
                "Compare two hypothetical preferences for sustained vowels. Each uses fabricated labels and summaries. Neither applies to your files or microphone."
            )
            Picker("Preferred examples", selection: $example) {
                ForEach(PreferenceExample.allCases, id: \.self) { choice in
                    Text(choice.rawValue).tag(choice)
                }
            }
            .pickerStyle(.segmented)
            if !requested {
                Button("Run synthetic lesson", systemImage: "play.fill") { requested = true }
                    .buttonStyle(.borderedProminent)
            }
        }
        if requested {
            LessonRun(worker: worker, example: example).id(example)
        } else {
            Notice(
                "Feedback unavailable until a model passes fitting and evaluation. This lesson never activates an imported model."
            )
        }
    }
}

private struct LessonRun: View {
    let worker: FileWorker
    let example: PreferenceExample
    @State private var lesson: TargetLesson?
    @State private var failed = false
    @State private var busy = false
    @State private var index = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let lesson {
                let point = lesson.steps[index]
                Panel {
                    Label(
                        "Synthetic step \(index + 1) of \(lesson.steps.count)", systemImage: "clock"
                    )
                    .font(.caption.bold()).foregroundStyle(.primary.opacity(0.76))
                    Text(point.title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Stepper(
                        "Step through the virtual clock", value: $index,
                        in: 0...(lesson.steps.count - 1)
                    )
                    .accessibilityValue(
                        "Step \(index + 1) of \(lesson.steps.count) · \(point.result.state.text)")
                    ProgressView(value: Double(index + 1), total: Double(lesson.steps.count))
                        .accessibilityHidden(true)
                    FeedbackDetail(snapshot: point.result)
                }
                ModelDetails(lesson: lesson)
                SessionExport(
                    contents: .lesson(lesson), worker: worker, title: "Export synthetic lesson…")
            } else if busy {
                Notice(FileOperations.busy)
            } else if failed {
                Notice(
                    "Couldn’t verify the bundled evidence, fit the rule, or confirm holdout performance. Feedback is unavailable."
                )
            } else {
                ProgressView("Fitting and evaluating held-out takes…")
            }
        }
        .task {
            busy = false
            failed = false
            let admitted = await worker.operations.run {
                do {
                    let lesson = try await worker.lesson(example)
                    if !Task.isCancelled { self.lesson = lesson }
                } catch {
                    if !Task.isCancelled { failed = true }
                }
            }
            if !Task.isCancelled { busy = !admitted }
        }
    }
}

private struct FeedbackDetail: View {
    let snapshot: PersonalTargetFeedbackSnapshot

    @Environment(\.accessibilityDifferentiateWithoutColor) private var withoutColor

    private var symbol: String {
        switch snapshot.state {
        case .unavailable: "minus.circle"
        case .uncertain: "questionmark.circle"
        case .approachingTarget: "clock.fill"
        case .onTarget: "checkmark.circle.fill"
        case .departedTarget: "arrow.right.circle.fill"
        }
    }

    private var signal: Color {
        if withoutColor { return .primary }
        switch snapshot.state {
        case .unavailable, .uncertain: return .secondary
        case .approachingTarget: return .orange
        case .onTarget: return .green
        case .departedTarget: return .red
        }
    }

    var body: some View {
        // guide: reasons
        Label {
            Text(snapshot.state.text)
        } icon: {
            Image(systemName: symbol).foregroundStyle(signal)
        }
        .font(.title3.weight(.semibold))
        .accessibilityAddTraits(.isHeader)
        ForEach(snapshot.reasons, id: \.self) { reason in
            Text(description(reason)).font(.callout)
        }
        if let feature = snapshot.responsibleFeature {
            Text("Responsible feature · \(feature.rawValue)").font(.caption)
        }
        if let values = snapshot.values {
            Text(
                "CPPS \(values.cppsDB.formatted()) dB · F0 \(values.fundamentalFrequencyHz.formatted()) Hz · Level \(values.levelDBFS.formatted()) dBFS"
            )
            .monospacedDigit()
        } else {
            Text("No eligible values").foregroundStyle(.primary.opacity(0.76))
        }
        if let fraction = snapshot.coverage.qualifiedFraction {
            Text(
                "Cumulative qualified coverage · \(fraction.formatted(.percent.precision(.fractionLength(1))))"
            )
        }
        // end-guide
        DisclosureGroup("Reason codes and timing") {
            VStack(alignment: .leading) {
                TechnicalText(snapshot.reasons.map(\.rawValue).joined(separator: ", "))
                if !snapshot.modelReasons.isEmpty {
                    TechnicalText(snapshot.modelReasons.map(\.rawValue).joined(separator: ", "))
                }
                Text("Qualified · \(snapshot.progress.qualifiedSeconds.formatted()) s")
                Text("Entry · \(snapshot.progress.entryObservations) observations")
                Text("Exit · \(snapshot.progress.exitObservations) observations")
                if let age = snapshot.evidenceAgeNanoseconds {
                    Text("Age · \((Double(age) / 1e9).formatted()) s")
                }
                if let evidence = snapshot.evidence {
                    Text(
                        "Samples · \(evidence.source.startSample) up to \(evidence.source.endSample)"
                    )
                    if let profile = evidence.profile { TechnicalText("Input · \(profile.sha256)") }
                }
            }.font(.callout).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func description(_ reason: PersonalTargetFeedbackReason) -> String {
        switch reason {
        case .awaitingEvidence: "No complete observation has arrived."
        case .silence: "The selected interval contains silence. It cannot count as a match."
        case .incompatibleProfile:
            "The preview settings differ from the target’s validated analysis profile."
        case .droppedAudio: "A missing source interval resets the match."
        case .stale: "The last observation is too old."
        case .warmingUp: "More supported time is needed."
        case .entryPersistence: "A match needs consecutive observations."
        case .exitPersistence: "More observations are needed to confirm drift."
        case .targetMatch: "The synthetic observation met the preference and timing rules."
        case .targetDrift: "The observed value stayed outside this preference."
        case .hysteresisHeld: "The previous state is being held near the boundary."
        default: reason.rawValue
        }
    }
}

private struct ModelDetails: View {
    let lesson: TargetLesson

    var body: some View {
        let candidate = lesson.model.candidate
        let scope = candidate.scope
        let rule = candidate.rule
        Panel {
            Heading("Applicability", symbol: "ruler")
            Text("Lower median over the selected interval of each complete take.")
            Text("Preferred CPPS · \(range(rule.preferredInterval)) dB").font(.headline)
            Text("Observed CPPS · \(range(rule.observedCPPS)) dB")
            Text("F0 · \(range(scope.observedPitchHz)) Hz")
            Text("Level · \(range(scope.observedLevelDBFS)) dBFS")
            Text(
                "The policy requires two observations and 0.4 s for entry or exit. It expires evidence after 2 s."
            )
            .font(.callout).foregroundStyle(.primary.opacity(0.76))
            Divider()
            Heading("Synthetic holdouts", symbol: "square.stack.3d.up")
            Text(
                "\(lesson.inputs.training.count) fitting takes · \(lesson.inputs.evaluation.count) evaluation takes"
            )
            interval("Recordings", lesson.evaluation.recordingEvaluation.classification)
            interval("Later sessions", lesson.evaluation.sessionEvaluation.classification)
            Text(
                "Conditional 95% Wilson intervals for class recall assume independent acquisition groups. These simulated results cannot establish confidence for a person."
            )
            .font(.caption).foregroundStyle(.primary.opacity(0.76))
            DisclosureGroup("Profile and policy") {
                VStack(alignment: .leading, spacing: 6) {
                    TechnicalText("Statistic · \(scope.statistic.rawValue)")
                    TechnicalText("Schedule · \(scope.profile.sha256)")
                    TechnicalText("Evaluation · \(lesson.evaluation.evaluationIdentity.sha256)")
                    if let result = lesson.steps.first?.result {
                        TechnicalText("Model · \(result.targetIdentity.sha256)")
                        TechnicalText("Policy · \(result.configurationIdentity.sha256)")
                    }
                }
            }
        }
    }

    private func range(_ values: PersonalTargetInterval) -> String {
        if values.lower == values.upper { return values.lower.formatted() }
        return "\(values.lower.formatted()) – \(values.upper.formatted())"
    }

    private func interval(_ name: String, _ result: PersonalTargetClassificationReport) -> some View
    {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(name) · \(result.classifiedGroups) of \(result.totalGroups) classified")
                .fontWeight(.medium)
            Text("Preferred · \(limits(result.preferredConditionalInterval))")
            Text("Usual · \(limits(result.usualConditionalInterval))")
        }.font(.callout)
    }

    private func limits(_ item: PersonalTargetConditionalInterval?) -> String {
        guard let item else { return "Interval unavailable" }
        let format = FloatingPointFormatStyle<Double>.Percent.percent.precision(.fractionLength(1))
        return
            "\(item.successes)/\(item.trials) · \(item.lower.formatted(format)) – \(item.upper.formatted(format))"
    }
}
