import HDXLVoiceProcessing
import HDXLVoiceProcessingVisualization
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    fileprivate static let voiceSession = UTType(
        importedAs: "org.hdxl.voice-processing.session", conformingTo: .data)
}

private struct ExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.voiceSession] }
    let data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { throw CocoaError(.fileReadUnsupportedScheme) }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct SessionExport: View {
    let contents: SessionContents
    let worker: FileWorker
    let title: String
    @State private var confirm = false
    @State private var document: ExportDocument?
    @State private var exporting = false
    @State private var message: String?
    @State private var operation: Task<Void, Never>?

    private var includesOriginal: Bool {
        if case .recording(_, _, true) = contents { return true }
        return false
    }

    var body: some View {
        VStack(alignment: .leading) {
            Button(
                title, systemImage: includesOriginal ? "waveform.badge.plus" : "square.and.arrow.up"
            ) {
                if includesOriginal { confirm = true } else { prepare() }
            }
            .buttonStyle(.bordered).disabled(operation != nil || exporting)
            if operation != nil { ProgressView("Verifying export…").controlSize(.small) }
            if let message { Text(message).font(.callout) }
        }
        .confirmationDialog(
            "Include the complete original file?", isPresented: $confirm, titleVisibility: .visible
        ) {
            Button("Include original audio") { prepare() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                "The unencrypted session will contain all audio and metadata, including any identifying information in the file. Choose a private destination."
            )
        }
        .fileExporter(
            isPresented: $exporting, document: document, contentTypes: [.voiceSession],
            defaultFilename: includesOriginal ? "Session with audio" : "Session"
        ) { result in
            document = nil
            switch result {
            case .success: message = "Export saved."
            case .failure: message = "Export failed. Check the destination and free space."
            }
        } onCancellation: {
            document = nil
            message = "Export cancelled."
        }
        .onDisappear {
            operation?.cancel()
            operation = nil
        }
    }

    private func prepare() {
        message = nil
        operation = worker.operations.submit {
            do {
                let data = try await worker.export(contents)
                guard !Task.isCancelled else { return }
                document = ExportDocument(data: data)
                exporting = true
            } catch {
                guard !Task.isCancelled else { return }
                message = "Couldn’t create a verified session. Check the take and available space."
            }
            operation = nil
        }
        if operation == nil { message = FileOperations.busy }
    }
}

/// Archive details belong to exactly one completed selection. A replacement
/// retires the old result synchronously, even if admission or reading fails.
@MainActor @Observable
final class SessionReader {
    private(set) var inspection: SessionInspection?
    private(set) var message: String?
    private(set) var reading: Task<Void, Never>?

    func open(_ selection: Result<URL, any Error>, using worker: FileWorker) {
        cancel()
        inspection = nil
        message = nil
        guard case .success(let url) = selection else {
            message = "Couldn’t open the selected session."
            return
        }
        reading = worker.operations.submit {
            do {
                let item = try await worker.inspectSession(at: url)
                guard !Task.isCancelled else { return }
                self.inspection = item
            } catch {
                guard !Task.isCancelled else { return }
                self.message = "Couldn’t read a sealed, supported session within the size limits."
            }
            self.reading = nil
        }
        if reading == nil { message = FileOperations.busy }
    }

    func cancel() {
        guard let reading else { return }
        reading.cancel()
        self.reading = nil
        message = "Inspection cancelled."
    }
}

struct SessionsView: View {
    let model: Workbench
    @State private var picking = false
    @State private var reader = SessionReader()

    var body: some View {
        Panel {
            Heading("Export take A", symbol: "square.and.arrow.up")
            if let pair = model.takes.pair, let result = pair.workspace.primary.track?.analysis,
                !result.frames.isEmpty
            {
                VStack(alignment: .leading, spacing: 10) {
                    Text(
                        "\(pair.a.title) · \(model.takes.measure.rawValue) · \(result.frames.count) observations"
                    )
                    Text(
                        "Saves the whole analyzed take’s settings, measurements, timing, validity, and media fingerprint. These may be sensitive even without audio. Choose a private destination."
                    )
                    .font(.callout)
                    SessionExport(
                        contents: .recording(pair.a, result, includeOriginal: false),
                        worker: model.worker, title: "Export without audio…")
                    SessionExport(
                        contents: .recording(pair.a, result, includeOriginal: true),
                        worker: model.worker, title: "Export with audio…")
                }.id(result.request.id)
            } else {
                Text("Complete an analysis with at least one frame in Recordings.")
            }
            Text(
                "Microphone audio, the comparison lane, annotations, and playhead stay out of this export. Export the synthetic policy separately from Target lab."
            )
            .font(.caption).foregroundStyle(.primary.opacity(0.76))
        }
        Panel {
            Heading("Inspect a session", symbol: "doc.text.magnifyingglass")
            Text(
                "Open an HVPS archive up to 16 MiB. This checks its structure and shows a read-only summary. Imported targets remain inactive and embedded media stays silent."
            )
            .font(.callout)
            Button("Open session…", systemImage: "folder") { picking = true }
                .buttonStyle(.borderedProminent).disabled(reader.reading != nil)
            if reader.reading != nil { ProgressView("Checking archive…") }
            if let message = reader.message { Notice(message) }
            if let inspection = reader.inspection { ArchiveDetail(item: inspection) }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.voiceSession]) { result in
            reader.open(result, using: model.worker)
        }
        .onDisappear { reader.cancel() }
    }
}

private struct ArchiveDetail: View {
    let item: SessionInspection

    var body: some View {
        Divider()
        Text("Seal · \(item.seal.completion.rawValue)").font(.headline)
        Text(
            "Media policy · \(item.header.audioPolicy.rawValue) · \(item.audioBytes) embedded bytes"
        )
        .accessibilityIdentifier("archive-media")
        Text(
            "\(item.seriesCount) series · \(item.seal.measurementCount) measurements · \(item.unavailable) unavailable · \(item.seal.gapCount) gaps"
        )
        .accessibilityIdentifier("archive-measurements")
        Text("\(item.targetCount) target claims · none activated")
        if let first = item.first { point("First record", first) }
        if let last = item.last { point("Last record", last) }
        DisclosureGroup("Imported metadata and policy claims") {
            VStack(alignment: .leading, spacing: 8) {
                TechnicalText(
                    "Producer · \(item.header.producer.name) v\(item.header.producer.version)")
                if let seconds = item.header.createdAtUnixSeconds {
                    TechnicalText("Created · \(seconds) Unix seconds")
                }
                if let first = item.profiles.first {
                    TechnicalText("First profile · \(first.sha256)")
                }
                TechnicalText(item.header.notes)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func point(_ title: String, _ item: SessionArchiveMeasurement) -> some View {
        let result = item.result
        return VStack(alignment: .leading, spacing: 4) {
            Text("\(title) · \(VisualizationText.measurement(result.measurement.kind))").font(
                .headline)
            if let t = item.timestamp.secondsFromOrigin {
                Text("\(Readout.number(t)) s from origin")
            } else if let t = item.timestamp.sourceSample {
                Text("Source sample \(t)")
            }
            let unit = VisualizationUnitLabel.native(result.measurement.unit).symbol
            switch result.outcome {
            case .available(let estimate):
                Text("\(Readout.number(estimate.value)) \(unit)")
                if let confidence = estimate.confidence {
                    Text("Confidence · \(Readout.number(confidence))")
                }
                if !estimate.warnings.isEmpty {
                    Text(estimate.warnings.map(\.label).joined(separator: ", "))
                }
            case .unavailable(let reason):
                Text("\(VisualizationText.unavailability(reason)) · \(unit)")
            }
        }.font(.callout)
    }
}
