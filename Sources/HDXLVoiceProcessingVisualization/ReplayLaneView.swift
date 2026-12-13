import Foundation
import HDXLVoiceProcessing
import SwiftUI

struct ReplayLaneView: View {
    let lane: ReplayLane
    let side: ReplaySide
    let cursor: SourceInterval?
    let link: ReplayLink?
    let waveformScale: Double

    @Environment(\.locale) private var locale
    private var clip: ReplayClip { lane.clip }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(side == .primary ? "A · Primary" : "B · Comparison")
                .font(.headline).accessibilityAddTraits(.isHeader)
            if let annotation = lane.annotation {
                Text("User annotation · \(annotation.rawValue)").font(.subheadline)
            }
            Text(
                "Waveform · channel 1 · ±\(waveformScale.formatted()) FS · \(clip.source.durationSeconds.formatted()) s"
            )
            plot(lane.overview.waveform, waveform: true, title: "Waveform", unit: "full scale")
            Text("Each bar covers the sample minimum and maximum in a time bin.")
                .font(.caption)
            if let cursor {
                let seconds =
                    Double(cursor.startSample - clip.source.startSample) / clip.source.sampleRate
                Text("Source frame \(cursor.startSample) · \(seconds.formatted()) s from trim")
                    .monospacedDigit()
                if let segment = lane.overview.segment(at: cursor) {
                    let tags = segment.tags.map(\.rawValue).joined(separator: ", ")
                    Text(segment.isSelected ? "Selected by mask" : "Excluded by mask")
                    if !tags.isEmpty { Text(tags) }
                    Text(
                        "Segment from frame \(segment.source.startSample) up to \(segment.source.endSample)"
                    )
                }
            } else {
                Text("Cursor outside this clip").foregroundStyle(.secondary)
            }
            if let mask = lane.overview.recording.mask {
                Text(
                    "Mask · \(mask.provenance.scope.rawValue) · top stripe selected, bottom stripe excluded"
                )
            }
            if let track = lane.track {
                metric(track)
            } else if let request = lane.pending {
                Text(
                    "Analyzing \(request.recipe.metric.rawValue) · \(request.recipe.identity.sha256.prefix(12))"
                )
            } else {
                Text("No analysis loaded").foregroundStyle(.secondary)
            }
            if let selection = lane.selection {
                Text("Selection from frame \(selection.startSample) up to \(selection.endSample)")
                    .font(.subheadline.weight(.medium))
                if let summary = lane.summary { summaryView(summary) }
            }
            provenance
        }
        .font(.callout)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func plot(
        _ plot: ReplayPlot, waveform: Bool, title: String, unit: String,
        selected: String? = nil
    ) -> some View {
        ReplayPlotView(
            title: "\(side == .primary ? "A" : "B") · \(title)", unit: unit,
            selectedValue: selected,
            placement: ReplayPlotPlacement(side: side, link: link), plot: plot, clip: clip,
            cursor: cursor, selection: lane.selection, waveform: waveform,
            waveformScale: waveformScale)
    }

    static func selectedDescription(_ result: MeasurementResult) -> String {
        let unit = VisualizationUnitLabel.native(result.measurement.unit).spoken
        switch result.outcome {
        case .available(let estimate):
            return (["\(estimate.value) \(unit)"] + estimate.warnings.map(visualizationWarningText))
                .joined(separator: ", ")
        case .unavailable(let reason):
            return "\(unit) unavailable, \(VisualizationText.unavailability(reason))"
        }
    }

    @ViewBuilder private func metric(_ track: ReplayTrack) -> some View {
        let recipe = track.analysis.request.recipe
        if let descriptor = track.analysis.frames.first?.result.measurement {
            Text(
                "\(VisualizationText.measurement(descriptor.kind)) · \(recipe.algorithm.rawValue) · \(recipe.identity.sha256.prefix(12))"
            )
            .font(.subheadline.weight(.medium))
            if let range = track.plot.range {
                Text(
                    "\(range.lowerBound.formatted()) to \(range.upperBound.formatted()) \(VisualizationUnitLabel.native(descriptor.unit).symbol)"
                )
            }
            let observation = cursor.flatMap { track.frame(at: $0) }
            let unit = VisualizationUnitLabel.native(descriptor.unit).spoken
            let description = observation.map { Self.selectedDescription($0.result) }
            plot(
                track.plot, waveform: false, title: VisualizationText.measurement(descriptor.kind),
                unit: unit, selected: description ?? "No observation here")
            Text(
                "Dots show frame extrema at their original times. Crosses mark unavailable values and triangles mark warnings."
            )
            .font(.caption).foregroundStyle(.secondary)
            if let frame = observation {
                DisclosureGroup {
                    VisualizationMeasurementReadout(VisualizationMeasurement(frame))
                } label: {
                    if let display = try? VisualizationValueFormat.standard.format(
                        frame.result.outcome, unit: descriptor.unit, locale: locale)
                    {
                        Text("At cursor · \(display.valueText) \(display.unit.symbol)")
                            .font(.headline.monospacedDigit())
                    } else {
                        Text("Display conversion unavailable")
                    }
                }
                if let estimate = frame.result.outcome.estimate {
                    ForEach(estimate.warnings, id: \.self) { warning in
                        Label(visualizationWarningText(warning), systemImage: "info.circle").font(
                            .caption)
                    }
                }
            } else if cursor != nil {
                Text("No observation here").foregroundStyle(.secondary)
            }
        } else {
            Text("This recipe emitted no frames.")
        }
        DisclosureGroup("Analysis settings") {
            VStack(alignment: .leading) {
                Text(recipe.identity.sha256)
                Text(track.analysis.decoder.identifier)
                Text(track.analysis.decoder.runtime)
                if let text = track.profile.canonicalRecipe { Text(verbatim: text) }
            }
            .font(.caption.monospaced())
        }
    }

    @ViewBuilder private func summaryView(_ value: ReplaySelectionSummary) -> some View {
        let coverage = value.coverage
        if value.mask == nil {
            Text("\(coverage.source) source samples · no mask applied")
        } else {
            Text(
                "\(coverage.source) source samples · \(coverage.eligible) eligible · \(coverage.selected) mask selected"
            )
        }
        Text("\(value.availableCount) of \(value.frameCount) frame centers with an estimate")
        if let mean = value.mean, let unit = value.measurement?.unit {
            Text(
                "Frame mean \(mean.formatted(.number.precision(.significantDigits(1...6)))) \(VisualizationUnitLabel.native(unit).symbol)"
            )
            .monospacedDigit()
        } else {
            Text("No frame mean available")
        }
        ForEach(value.unavailable.keys.sorted { $0.rawValue < $1.rawValue }, id: \.self) { reason in
            Text(
                "\(value.unavailable[reason, default: 0]) unavailable · \(VisualizationText.unavailability(reason))"
            )
        }
        ForEach(value.warnings.keys.sorted { $0.rawValue < $1.rawValue }, id: \.self) { warning in
            Text(
                "\(value.warnings[warning, default: 0]) frames · \(visualizationWarningText(warning))"
            )
        }
    }

    private var provenance: some View {
        let recording = lane.overview.recording
        let acquisition = clip.recording.acquisition
        let conditions = acquisition.conditions
        return DisclosureGroup("Recording and capture conditions") {
            VStack(alignment: .leading) {
                Text("Recording \(clip.media.originalRecordingID.uuidString)")
                Text(
                    "File starts at frame \(clip.mapping.fileStartSample) · \(clip.source.sampleRate.formatted()) Hz"
                )
                if let start = clip.recording.origin.wallClockStartUnixSeconds {
                    Text("Acquisition · \(start.formatted()) Unix seconds")
                }
                if let archive = recording.archive {
                    Text(
                        "Saved session · \(archive.completion.rawValue) · plan \(archive.planIndex)"
                    )
                    Text("Original decoder · \(archive.originalDecoder.runtime)")
                }
                Text("Device · \(acquisition.deviceIdentifier ?? "unreported")")
                Text("Platform · \(acquisition.platformDescription ?? "unreported")")
                Text("Route · \(conditions.routeIdentifier ?? "unreported")")
                Text("Room · \(conditions.roomIdentifier ?? "unreported")")
                if let distance = conditions.microphoneDistanceMeters {
                    Text("Microphone distance · \(distance.formatted()) m")
                } else {
                    Text("Microphone distance unreported")
                }
                if let gain = conditions.inputGainDB {
                    Text("Input gain · \(gain.formatted()) dB")
                } else {
                    Text("Input gain unreported")
                }
                if let settings = conditions.recordingSettings {
                    if settings.isEmpty { Text("No extra recording settings") }
                    ForEach(settings.keys.sorted(), id: \.self) { key in
                        if let value = settings[key] {
                            Text("\(key) · \(String(describing: value))")
                        }
                    }
                } else {
                    Text("Recording settings unreported")
                }
                if !conditions.notes.isEmpty { Text(verbatim: conditions.notes) }
            }
            .font(.caption)
        }
    }
}
