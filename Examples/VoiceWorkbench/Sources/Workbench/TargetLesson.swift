import Foundation
import HDXLVoiceProcessing
import Synchronization

enum PreferenceExample: String, CaseIterable, Sendable {
    case separated = "Higher CPPS"
    case inverted = "Lower CPPS"
}

/// Only the two pinned synthetic scenarios enter the lab. Imported archives,
/// playback frames, microphone results and the PVQD vowels have no entry point.
struct TargetLesson: Sendable {
    let scenario: PreferenceExample
    let profile: AnalysisScheduleProfile
    let inputs: PreparedInputs
    let evaluation: PersonalTargetEvaluation
    let model: ActivatedPersonalTarget
    let settings: PersonalTargetFeedbackConfiguration
    let steps: [Step]

    struct Step: Sendable {
        let title: String
        let result: PersonalTargetFeedbackSnapshot
    }

    init(_ scenario: PreferenceExample) throws {
        let decoder = JSONDecoder()
        let evidence = try decoder.decode(
            CheckedEvidence.self,
            from: Self.checked(
                "checked-evidence",
                digest: "dabb4fb42d913185ce955f4543bbbe0573009cdf20ebbb972d38d36efe6bc858"))
        let fixture = try decoder.decode(
            ReferenceInputs.self,
            from: Self.checked(
                "fitting-reference",
                digest: "3f9d8a299237c3f520b44d9710231e7c6e468eb3f46942ba67fb18b30d2d6d99"))
        // guide: candidate
        let name = scenario == .separated ? "separated" : "inverted"
        guard fixture.syntheticOnly, fixture.schemaVersion == 1,
            let example = fixture.cases.first(where: { $0.name == name }), example.activated
        else { throw ExampleError.invalidInput }
        self.scenario = scenario
        profile = evidence.profile
        inputs = try PreparedInputs(rows: example.rows, evidence: evidence)
        evaluation = try inputs.evaluate(inputs.fit())
        guard let accepted = evaluation.activated else { throw ExampleError.verificationFailed }
        model = accepted
        settings = try PersonalTargetFeedbackConfiguration(
            warmupSeconds: 0.2, entryPersistenceSeconds: 0.4,
            exitPersistenceSeconds: 0.4, minimumObservations: 2, cooldownSeconds: 0)
        steps = try Self.simulate(accepted, profile: profile, settings: settings)
        // end-guide
    }

    private static func checked(_ file: String, digest: String) throws -> Data {
        guard let url = Bundle.main.url(forResource: file, withExtension: "json")
        else { throw ExampleError.invalidInput }
        let data = try Data(contentsOf: url)
        guard CalibrationDigest(bytes: data).sha256 == digest else {
            throw ExampleError.verificationFailed
        }
        return data
    }

    /// Virtual source clock for contiguous, complete 200 ms synthetic takes.
    /// A silence tag deliberately contradicts an otherwise matching number.
    private static func simulate(
        _ model: ActivatedPersonalTarget, profile: AnalysisScheduleProfile,
        settings: PersonalTargetFeedbackConfiguration
    ) throws -> [Step] {
        // guide: clock
        let clock = VirtualClock()
        let policy = try PersonalTargetFeedback(
            target: model, configuration: settings, clock: clock.read)
        // end-guide
        let rule = model.candidate.rule
        let scope = model.candidate.scope
        let matching = rule.preferredInterval.lower
        let other =
            matching == rule.observedCPPS.lower ? rule.observedCPPS.upper : rule.observedCPPS.lower
        let level = (scope.observedLevelDBFS.lower + scope.observedLevelDBFS.upper) / 2
        let pitch = (scope.observedPitchHz.lower + scope.observedPitchHz.upper) / 2
        var steps = [Step(title: "Waiting for evidence", result: policy.latest)]
        let epoch = StreamEpoch(streamID: identifier(68000))
        for index in 0...8 {
            let source = try SourceInterval(
                epoch: epoch, startSample: Int64(index * 3200), sampleCount: 3200, sampleRate: 16000
            )
            let end = UInt64(1_200_000_000 + index * 200_000_000)
            clock.set(end)
            // guide: gap
            if index == 6 {
                steps.append(
                    Step(
                        title: "Lost interval",
                        result: try policy.recordGap(
                            source, sourceEndHostNanoseconds: end)))
                continue
            }
            // end-guide
            let recipe =
                index == 5
                ? try Settings.live(format: profile.inputFormat, channels: profile.channels)
                : profile
            var take = try syntheticTake(
                id: 68001 + index, label: .preferred, profile: recipe, source: source)
            if index == 4 {
                let mask = try MaskPlan(
                    source: source,
                    provenances: [
                        MaskProvenance(
                            kind: .externalAnnotation,
                            identifier: .init(name: "workbench-script", version: 1))
                    ],
                    policy: MaskSelectionPolicy(selectionSources: [0]),
                    observations: [
                        MaskObservation(source: source, provenanceIndex: 0, selection: .selected),
                        MaskObservation(source: source, provenanceIndex: 0, tags: [.silence]),
                    ])
                take = try CalibrationTake(
                    id: take.id, media: take.media, task: take.task, repetition: take.repetition,
                    instruction: take.instruction, label: take.label, source: source,
                    conditions: take.conditions, profile: recipe, mask: mask)
            }
            // guide: feedback
            let value = (2...3).contains(index) ? other : matching
            let analysis = try syntheticAnalysis(
                take: take, cpps: value, pitch: pitch, level: level)
            let result = try policy.update(
                PersonalTargetFeedbackEvidence(
                    take: take, analysis: analysis, sourceEndHostNanoseconds: end))
            // end-guide
            let title =
                switch index {
                case 2, 3: "Outside the preferred range"
                case 4: "Silence tag"
                case 5: "Incompatible preview profile"
                default: "Inside the preferred range"
                }
            steps.append(Step(title: title, result: result))
        }
        // guide: stale
        clock.set(5_000_000_000)
        steps.append(Step(title: "No fresh observation", result: policy.poll()))
        policy.finish()
        // end-guide
        return steps
    }
}

private final class VirtualClock: Sendable {
    private let time = Mutex<UInt64>(0)
    func set(_ next: UInt64) { time.withLock { $0 = next } }
    func read() -> UInt64 { time.withLock { $0 } }
}

extension FileWorker {
    func lesson(_ example: PreferenceExample) throws -> TargetLesson {
        try Task.checkCancellation()
        return try TargetLesson(example)
    }
}
