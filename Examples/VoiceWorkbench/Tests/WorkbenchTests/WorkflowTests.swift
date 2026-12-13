import Foundation
import HDXLVoiceProcessing
import HDXLVoiceProcessingAudio
import HDXLVoiceProcessingVisualization
import Testing

@testable import VoiceWorkbench

@Suite(.serialized)
struct WorkflowTests {
    @Test func licensedVowelsAndEveryMetric() throws {
        for (example, fingerprint) in [
            (ExampleTake.first, "e0324936bb31890aeb8f2a4daff189d2ea0ea275f1f5d8b33ef0666da5502437"),
            (.second, "9e189f1bf2fa3ab53efb9ea3375afbc1318ced3823c9e534724dddfdce0ce045"),
        ] {
            let take = try Recording(demo: example)
            #expect(take.clip.media.content.sha256 == fingerprint)
            #expect(take.clip.source.durationSeconds == 2)
            for metric in Measure.allCases {
                let recipe = try metric.recipe(for: take.asset.recording, preview: false)
                let track = try take.analyze(take.asset.recording.request(recipe))
                let summary = try track.summary(in: take.clip.source)
                #expect(summary.availableCount > 0, "\(example) · \(metric)")
                #expect(summary.recipe == recipe)
                #expect(summary.frameCount == track.analysis.frames.count)
                #expect(track.analysis.frames.allSatisfy { $0.result.profile == recipe.identity })
            }
        }
    }

    @Test func inspectAllFamilies() async throws {
        let worker = FileWorker()
        for demo in ExampleTake.allCases {
            let take = try Recording(demo: demo)
            for stage in Stage.allCases {
                do {
                    let cursor = try take.clip.cursor(atSeconds: 1)
                    let result = try await worker.inspect(take, at: cursor, stage: stage)
                    #expect(take.clip.contains(result.dependency))
                    if case .image(let plot, _) = result {
                        #expect(plot.columns.count > 1)
                        #expect(plot.columns.allSatisfy { take.clip.contains($0.support) })
                    } else {
                        #expect(result.report?.context.origin == .recording)
                    }
                    if case .experiment(let frozen, let choice) = result {
                        let replay = try frozen.compare(choice.recipe)
                        #expect(!replay.settings.isEmpty)
                        #expect(replay.original.profile != replay.changed.profile)
                    }
                } catch { Issue.record(error, "\(demo) · \(stage)") }
            }
        }
    }

    @MainActor @Test func changeProfilesCancelAndReplace() async throws {
        let desk = Recordings(audio: AudioPolicy(), worker: FileWorker())
        desk.demos()
        await desk.task?.value
        let pair = try #require(desk.pair)
        let workspace = pair.workspace
        let a = try #require(workspace.primary.track)
        #expect(a.analysis.request.recipe.metric == .cpps)
        #expect(workspace.secondary?.track != nil)
        let position = try pair.a.clip.cursor(atSeconds: 1.25)
        let state = try pair.send(.primary, .seek(position))
        #expect(workspace.observe(state, on: .primary))
        #expect(workspace.cursor(on: .secondary)?.startSample == position.startSample)
        try workspace.select(pair.a.clip.interval(offset: 4410, count: 22050), on: .primary)
        #expect(workspace.secondary?.summary?.source.sampleCount == 22050)
        desk.change(to: .cpps, preview: false, alternate: true)
        #expect(workspace.primary.track == nil)
        await desk.task?.value
        #expect(workspace.differences.contains(.profile))
        #expect(workspace.meanDifference == nil)
        desk.change(to: .pitch, preview: false)
        desk.cancel()
        #expect(workspace.primary.pending == nil && workspace.primary.track == nil)
        desk.change(to: .rms, preview: false)
        await desk.task?.value
        #expect(workspace.primary.track?.analysis.request.recipe.metric == .rms)
        desk.open(pair.a.original, on: .secondary)
        await desk.task?.value
        #expect(desk.pair?.b?.demo == nil)
        #expect(desk.pair?.b?.clip.media.content == pair.a.clip.media.content)
        desk.duplicate()
        await desk.task?.value
        #expect(desk.pair?.workspace.link?.alignment == .sharedSource)
        desk.solo()
        await desk.task?.value
        #expect(desk.pair?.workspace.secondary == nil)
        #expect(desk.audio.available == false)
    }

    @MainActor @Test func isolatedLaneFailuresPreserveTheOtherTake() async throws {
        for failed in ExampleTake.allCases {
            let worker = FileWorker { take, request in
                guard take.demo != failed else { throw ReplayError.analysisFailure }
                return try take.analyze(request)
            }
            let desk = Recordings(audio: AudioPolicy(), worker: worker)
            desk.demos()
            await desk.task?.value
            let pair = try #require(desk.pair)
            let primary = pair.workspace.primary
            let secondary = try #require(pair.workspace.secondary)
            #expect(primary.pending == nil && secondary.pending == nil)
            #expect((primary.track == nil) == (failed == .first))
            #expect((secondary.track == nil) == (failed == .second))
            try pair.workspace.select(pair.a.clip.source, on: .primary)
            #expect(pair.workspace.meanDifference == nil)
            #expect(desk.message?.contains(failed == .first ? "Take A" : "Take B") == true)
            if failed == .second {
                let ready = try #require(primary.track?.analysis)
                let bytes = try await worker.export(
                    .recording(pair.a, ready, includeOriginal: false))
                #expect(!bytes.isEmpty)
            }
        }
    }

    @MainActor private func checkReplacement(_ url: URL, using worker: FileWorker) async throws {
        let reader = SessionReader()
        reader.open(.success(url), using: worker)
        await reader.reading?.value
        #expect(reader.inspection != nil && reader.message == nil)

        reader.open(.success(url), using: worker)
        let replacement = try #require(reader.reading)
        #expect(reader.inspection == nil && reader.message == nil)
        reader.cancel()
        await replacement.value
        #expect(reader.inspection == nil && reader.reading == nil && reader.message != nil)

        reader.open(.success(url), using: worker)
        await reader.reading?.value
        #expect(reader.inspection != nil && reader.message == nil)
        reader.open(.failure(CocoaError(.fileReadUnknown)), using: worker)
        #expect(reader.inspection == nil && reader.message != nil)
    }

    @Test func sessionPreservesMeasurementsAndConsent() async throws {
        let worker = FileWorker()
        let demo = try Recording(demo: .first)
        let file = try Recording(file: demo.original)
        let recipe = try Measure.pitch.recipe(for: file.asset.recording, preview: false)
        let analysis = try file.analyze(file.asset.recording.request(recipe)).analysis
        let folder = try TemporaryFolder()
        defer { withExtendedLifetime(folder) {} }
        let stored = folder.url.appendingPathComponent("session.hvps")
        for include in [false, true] {
            let data = try await worker.export(.recording(file, analysis, includeOriginal: include))
            try data.write(to: stored)
            let summary = try await worker.inspectSession(at: stored)
            #expect(summary.seal.completion == .completed)
            #expect(summary.audioBytes == (include ? UInt64(file.clip.media.byteCount) : 0))
            #expect(summary.header.audioPolicy == (include ? .explicitlyInclude : .omit))
            #expect(summary.header.createdAtUnixSeconds != nil)
            #expect(summary.profiles == [recipe.identity])
            #expect(summary.seal.measurementCount == analysis.frames.count)
            #expect(summary.first?.result == analysis.frames.first?.result)
            #expect(summary.last?.result == analysis.frames.last?.result)
            #expect(
                summary.first?.timestamp.secondsFromOrigin
                    == analysis.frames.first?.frameCenterSecondsFromOrigin)
            #expect(summary.targetCount == 0)
            if include {
                var replay: [ScheduledMeasurementExport] = []
                _ = try SessionArchiveAudioReplay.run(
                    at: stored, planIndex: 0, scratchDirectory: folder.url, archiveLimits: .init(),
                    replayLimits: .init(maximumSourceSeconds: 10)
                ) { replay.append($0) }
                #expect(replay == analysis.frames)
            }
            try await checkReplacement(stored, using: worker)
            try data.dropLast(12).write(to: stored)
            await #expect(throws: SessionArchiveError.truncated) {
                try await worker.inspectSession(at: stored)
            }
        }
    }
}
