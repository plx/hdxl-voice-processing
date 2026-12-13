import Foundation
import HDXLVoiceProcessing
import HDXLVoiceProcessingAudio

enum SessionContents: Sendable {
    case recording(Recording, ReplayAnalysis, includeOriginal: Bool)
    case lesson(TargetLesson)
}

/// A small, read-only projection of a fully verified archive. The reader's
/// seal establishes structural integrity, never the truth of imported claims.
struct SessionInspection: Sendable {
    let header: SessionArchiveHeader
    let seal: SessionArchiveSeal
    let audioBytes: UInt64
    let profiles: [ProfileIdentity]
    let targetCount: Int
    let seriesCount: Int
    let first: SessionArchiveMeasurement?
    let last: SessionArchiveMeasurement?
    let unavailable: Int
}

extension FileWorker {
    private static func processing() -> Bool { !Task.isCancelled }

    private static let limit = 16 * 1024 * 1024
    private static func limits() throws -> SessionArchiveLimits {
        try SessionArchiveLimits(
            maximumArchiveBytes: UInt64(limit), maximumRecordBytes: 1024 * 1024,
            maximumCatalogBytes: 4 * 1024 * 1024, maximumRecords: 8192,
            maximumEmbeddedMediaBytes: UInt64(Recording.byteLimit))
    }

    func export(_ contents: SessionContents) throws -> Data {
        try Task.checkCancellation()
        let folder = try TemporaryFolder(parent: stagingArea())
        defer { withExtendedLifetime(folder) {} }
        let file = folder.url.appendingPathComponent("export.hvps")
        switch contents {
        case .recording(let take, let analysis, let include):
            try write(take, analysis: analysis, include: include, to: file)
        case .lesson(let lesson):
            try write(lesson, to: file)
        }
        _ = try read(file)
        return try Data(contentsOf: file)
    }

    func inspectSession(at selected: URL) throws -> SessionInspection {
        let folder = try TemporaryFolder(parent: stagingArea())
        defer { withExtendedLifetime(folder) {} }
        let file = try folder.stage(selected, as: "inspect.hvps", maximum: Self.limit)
        return try read(file)
    }

    private func read(_ file: URL) throws -> SessionInspection {
        var profiles: [ProfileIdentity] = []
        var targets = 0
        var series = 0
        var unavailable = 0
        var first: SessionArchiveMeasurement?
        var last: SessionArchiveMeasurement?
        let reader = try SessionArchiveFiles.inspect(
            at: file, limits: Self.limits(), shouldContinue: Self.processing
        ) { event in
            switch event {
            case .profile(_, let profile): profiles.append(try profile.identity())
            case .target: targets += 1
            case .series: series += 1
            case .measurement(_, let measurement):
                if first == nil { first = measurement }
                last = measurement
                if case .unavailable = measurement.result.outcome { unavailable += 1 }
            default: break
            }
        }
        guard let seal = reader.seal else { throw SessionArchiveError.truncated }
        return SessionInspection(
            header: reader.header, seal: seal, audioBytes: reader.statistics.embeddedMediaBytes,
            profiles: profiles, targetCount: targets, seriesCount: series,
            first: first, last: last, unavailable: unavailable)
    }

    private func write(
        _ take: Recording, analysis: ReplayAnalysis, include: Bool, to file: URL
    ) throws {
        defer { withExtendedLifetime(take) {} }
        guard take.asset.recording.id == analysis.request.recordingID,
            let first = analysis.frames.first
        else { throw SessionArchiveError.incompatibleMedia }
        let clip = take.clip
        let reference = try SessionArchiveMediaReference(
            media: clip.media, decoder: analysis.decoder, inclusion: include ? .embedded : .omitted,
            provenance: VersionedIdentifier(
                name: take.demo == nil ? "selected-file" : "pvqd-v3-excerpt", version: 1),
            mappings: [clip.mapping])
        let credit =
            take.demo.map {
                " \($0.resource). \(Credits.attribution)"
            } ?? ""
        let header = try SessionArchiveHeader(
            id: UUID(), producer: .init(name: "voice-workbench", version: 1),
            createdAtUnixSeconds: Date().timeIntervalSince1970,
            audioPolicy: include ? .explicitlyInclude : .omit,
            notes: "One file analysis. No target or feedback policy was applied." + credit)
        try SessionArchiveFiles.write(
            to: file, header: header, limits: Self.limits(),
            shouldContinue: Self.processing
        ) { writer in
            try writer.addProfile(.schedule(analysis.request.recipe.profile))
            try writer.addSource(clip.recording)
            let series = try writer.addSeries(
                SessionArchiveSeries(
                    profileIndex: 0, sourceIndex: 0, measurement: first.result.measurement,
                    clock: .secondsFromOrigin, isScheduled: true))
            for frame in analysis.frames {
                try Task.checkCancellation()
                try writer.append(frame, to: series)
            }
            let index =
                include
                ? try SessionArchiveFiles.appendMediaFile(
                    at: take.original, reference: reference,
                    to: writer, shouldContinue: Self.processing)
                : try writer.addMediaReference(reference)
            try writer.addReplayPlan(
                SessionArchiveReplayPlan(
                    seriesIndex: series, mediaReferenceIndex: index, mappingIndex: 0))
        }
    }

    private func write(_ lesson: TargetLesson, to file: URL) throws {
        guard let snapshot = lesson.steps.first?.result else { throw ExampleError.invalidInput }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let settings = try String(decoding: encoder.encode(lesson.settings), as: UTF8.self)
        let header = try SessionArchiveHeader(
            id: UUID(), producer: .init(name: "synthetic-feedback-lesson", version: 1),
            createdAtUnixSeconds: Date().timeIntervalSince1970,
            notes: """
                Synthetic preferences and summaries only. No listening study or actual personal validation.
                Feedback policy v1 · \(snapshot.configurationIdentity.sha256)
                \(settings)
                Model · \(snapshot.targetIdentity.sha256)
                """)
        let inputs = lesson.inputs
        try SessionArchiveFiles.write(
            to: file, header: header, limits: Self.limits(),
            shouldContinue: Self.processing
        ) { writer in
            try writer.addProfile(.schedule(lesson.profile))
            try writer.addCalibrationDataset(inputs.dataset)
            try writer.addCalibrationSplit(
                SessionArchiveCalibrationSplit(datasetIndex: 0, plan: inputs.split))
            let records = inputs.training.merging(inputs.evaluation) { left, _ in left }
            for (id, record) in records.sorted(by: { $0.key.uuidString < $1.key.uuidString }) {
                try writer.addCalibrationAnalysis(
                    SessionArchiveCalibrationAnalysis(datasetIndex: 0, takeID: id, record: record))
            }
            try writer.addTarget(
                SessionArchiveTarget(
                    datasetIndex: 0, splitIndex: 0, candidate: lesson.model.candidate,
                    validation: inputs.validation,
                    claimedEvaluationIdentity: lesson.evaluation.evaluationIdentity))
        }
    }
}

enum Credits {
    static let attribution = """
        Patrick R. Walden (2020), Perceptual Voice Qualities Database (PVQD), Mendeley Data, V3.
        https://doi.org/10.17632/9dz247gnyb.3
        Modified material · two-second vowel excerpts. Supported by The Voice Foundation’s Advancing Scientific Voice Research Grant.
        CC BY 4.0 · https://creativecommons.org/licenses/by/4.0/
        Supplied as is, without warranties or endorsement. The license disclaimer applies.
        """
}
