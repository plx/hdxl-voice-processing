import AVFAudio
import Foundation
import HDXLVoiceProcessing
import HDXLVoiceProcessingAudio
import HDXLVoiceProcessingVisualization

enum ExampleTake: String, CaseIterable, Sendable {
    case first = "PVQD · BL01"
    case second = "PVQD · BL02"

    var resource: String {
        self == .first ? "corpus-bl01-vowel-a" : "corpus-bl02-vowel-a"
    }
}

/// The long-lived originals are needed for explicit archive inclusion and
/// frozen inspection. Keep only a bounded copy in a private temporary folder.
/// A picker URL, security scope and original name never enter app state.
final class TemporaryFolder: Sendable {
    let url: URL

    private let parent: TemporaryFolder?

    init(parent: TemporaryFolder? = nil) throws {
        self.parent = parent
        url = (parent?.url ?? FileManager.default.temporaryDirectory)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: url, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    }

    func remove() { try? FileManager.default.removeItem(at: url) }
    deinit { remove() }

    func stage(_ selection: URL, as name: String, maximum: Int) throws -> URL {
        let scoped = selection.startAccessingSecurityScopedResource()
        defer { if scoped { selection.stopAccessingSecurityScopedResource() } }
        guard selection.isFileURL else { throw ReplayError.unavailableMedia }
        let descriptor = selection.withUnsafeFileSystemRepresentation { path in
            path.map { Darwin.open($0, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK) } ?? -1
        }
        guard descriptor >= 0 else { throw ReplayError.unavailableMedia }
        let input = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? input.close() }
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
            (1...Int64(maximum)).contains(info.st_size)
        else { throw ReplayError.capacityExceeded }
        var data = Data()
        while let chunk = try input.read(upToCount: 65_536), !chunk.isEmpty {
            try Task.checkCancellation()
            guard chunk.count <= maximum - data.count else { throw ReplayError.capacityExceeded }
            data.append(chunk)
        }
        guard data.count == info.st_size else { throw ReplayError.unavailableMedia }
        let target = url.appendingPathComponent(name)
        try data.write(to: target, options: .withoutOverwriting)
        return target
    }
}

struct Recording: Sendable {
    let demo: ExampleTake?
    let folder: TemporaryFolder
    let asset: ReplayAudioAsset
    let overview: ReplayOverview
    var original: URL { folder.url.appendingPathComponent("take.wav") }
    var title: String { demo?.rawValue ?? "Private file" }
    var clip: ReplayClip { asset.recording.clip }
    static let byteLimit = 4 * 1024 * 1024

    init(demo: ExampleTake, session: TemporaryFolder? = nil) throws {
        guard let url = Bundle.main.url(forResource: demo.resource, withExtension: "wav")
        else { throw ReplayError.unavailableMedia }
        try self.init(file: url, demo: demo, session: session)
    }

    init(file: URL, demo: ExampleTake? = nil, session: TemporaryFolder? = nil) throws {
        self.demo = demo
        folder = try TemporaryFolder(parent: session)
        let copy = try folder.stage(file, as: "take.wav", maximum: Self.byteLimit)
        let file = try AVAudioFile(forReading: copy)
        defer { file.close() }
        let format = file.fileFormat
        guard format.channelCount == 1,
            format.streamDescription.pointee.mFormatID == kAudioFormatLinearPCM,
            (16_000...48_000).contains(format.sampleRate),
            Int(exactly: format.sampleRate) != nil
        else { throw ReplayError.incompatibleProfile }
        asset = try ReplayAudioAsset.importFile(
            at: copy, scratchDirectory: session?.url ?? FileManager.default.temporaryDirectory,
            limits: SessionArchiveReplayLimits(
                maximumSourceSamples: 480_000, maximumSourceSeconds: 10),
            maximumMediaBytes: Int64(Self.byteLimit), shouldContinue: { !Task.isCancelled })
        overview = try ReplayOverview(asset.recording)
    }

    func analyze(_ request: ReplayRequest) throws -> ReplayTrack {
        let analysis = try asset.analyze(request, shouldContinue: { !Task.isCancelled })
        return try ReplayTrack(analysis, overview: overview)
    }
}

/// Serial, non-UI owner of bounded file and analysis work. A cancelled caller
/// cannot publish a late result into a different workspace.
actor FileWorker {
    typealias Analyze = @Sendable (Recording, ReplayRequest) throws -> ReplayTrack
    private let analyzeRecording: Analyze
    nonisolated let operations = FileOperations()
    private var session: TemporaryFolder?
    private var closed = false

    init(analyze: @escaping Analyze = { try $0.analyze($1) }) {
        self.analyzeRecording = analyze
    }

    func stagingArea() throws -> TemporaryFolder {
        try Task.checkCancellation()
        guard !closed else { throw CancellationError() }
        if let session { return session }
        let folder = try TemporaryFolder()
        session = folder
        return folder
    }

    /// Called only after all readers, writers and playback have stopped.
    /// SwiftUI may still retain an obsolete view containing a recording.
    func finish() {
        closed = true
        session?.remove()
        session = nil
    }

    func demoPair() throws -> (Recording, Recording) {
        try Task.checkCancellation()
        let root = try stagingArea()
        return try (Recording(demo: .first, session: root), Recording(demo: .second, session: root))
    }

    func open(_ url: URL) throws -> Recording {
        try Task.checkCancellation()
        return try Recording(file: url, session: stagingArea())
    }

    func analyze(_ take: Recording, _ request: ReplayRequest) throws -> ReplayTrack {
        try Task.checkCancellation()
        return try analyzeRecording(take, request)
    }
}
