#if os(macOS) || os(iOS)
    import Foundation
    import HDXLVoiceProcessing
    import SwiftUI

    /// Synthetic-only comparison. Use the real schedule identity on the
    /// generated measurements, and label the source as a preview.
    @MainActor enum ReplayPreview {
        static func make() throws -> ReplayWorkspace {
            let fixture = try AcousticPlotFixtures()
            let values = try fixture.frames.filter { $0.algorithm == .levels }.map {
                try $0.export(.rms)
            }
            guard let first = values.first else { throw VisualizationError.incompatibleSeries }
            let source = fixture.source
            let bytes = fixture.pcm.withUnsafeBytes { Data($0) }
            let clip = try ReplayClip(
                media: CalibrationMediaReference(
                    referenceIdentifier: "synthetic-preview-only",
                    originalRecordingID: source.epoch.streamID,
                    content: CalibrationDigest(bytes: bytes),
                    byteCount: Int64(bytes.count)),
                recording: SessionArchiveSource(
                    origin: first.origin,
                    acquisition: SessionAcquisitionMetadata(
                        conditions: CalibrationRecordingConditions())),
                mapping: SessionArchiveMediaMapping(
                    sourceIndex: 0, source: source, fileStartSample: 0))
            var waveform: [ReplayEnvelope] = []
            for start in stride(from: 0, to: fixture.pcm.count, by: 8) {
                let chunk = fixture.pcm[start..<min(start + 8, fixture.pcm.count)]
                guard let low = chunk.min(), let high = chunk.max() else { continue }
                waveform.append(
                    try ReplayEnvelope(
                        source: clip.interval(offset: Int64(start), count: Int64(chunk.count)),
                        minimum: Float(low), maximum: Float(high)))
            }
            let decoder = try CalibrationDecoderProvenance(
                identifier: "synthetic-preview-only", runtime: "synthetic", storage: [:],
                decodedPCM: fixture.schedule.inputFormat,
                fileSampleCount: fixture.source.sampleCount)
            let recording = ReplayRecording(
                clip: clip, decoder: decoder, archive: nil, mask: nil, waveform: waveform)
            let overview = try ReplayOverview(recording)
            let workspace = try ReplayWorkspace(
                primary: overview, secondary: overview, alignment: .sharedSource)
            func install(
                _ frames: [ScheduledMeasurementExport], metric: ScheduledMetric, lane: ReplayLane
            )
                throws
            {
                let request = try lane.begin(
                    ReplayRecipe(profile: fixture.schedule, metric: metric))
                let result = ReplayAnalysis(
                    request: request, recording: recording, decoder: decoder, frames: frames)
                try lane.publish(ReplayTrack(result, overview: overview))
            }
            try install(values, metric: .rms, lane: workspace.primary)
            if let secondary = workspace.secondary {
                let pitch = try fixture.frames.filter { $0.algorithm == .yin }.map {
                    try $0.export(.fundamentalFrequency)
                }
                try install(pitch, metric: .fundamentalFrequency, lane: secondary)
            }
            try workspace.select(clip.interval(offset: 800, count: 1600), on: .primary)
            workspace.observe(
                try ReplayPlayback(
                    clip: clip, position: clip.cursor(atOffset: 1600), phase: .paused),
                on: .primary)
            return workspace
        }
    }

    #Preview("Replay · synthetic-preview-only") {
        let workspace = try! ReplayPreview.make()
        ScrollView {
            ReplayComparisonView(workspace: workspace) { _, action in
                let clip = workspace.primary.clip
                if case .seek(let cursor) = action {
                    return try ReplayPlayback(clip: clip, position: cursor, phase: .paused)
                }
                throw ReplayError.outputUnavailable
            }
            .padding()
        }
    }
#endif
