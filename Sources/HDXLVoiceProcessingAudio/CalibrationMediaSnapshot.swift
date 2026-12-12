import CryptoKit
import Darwin
import Foundation
import HDXLVoiceProcessing

/// One transient private copy, explicitly requested by the file-analysis API.
/// Decoding never reopens the mutable original. Only this copy's verified bytes
/// are used, even if the original is edited/replaced during or after copying.
///
/// Synchronization audit. Initialization finishes hashing and closes the only
/// writer before publication. All stored properties are immutable. Every
/// reader opens its own decoder at the private URL and must retain this owner
/// through decoder teardown. There are no shared seek cursors or file handles.
/// Hosts must reserve private scratch space and never modify or remove a live
/// copy. Only final release removes the directory.
final class CalibrationMediaSnapshot: Sendable {
    let url: URL
    let directory: URL
    let byteCount: Int64
    let maximumChunkBytes: Int

    let digest: CalibrationDigest

    convenience init(
        take: CalibrationTake, original: URL, scratchDirectory: URL, limits: CalibrationFileLimits,
        shouldContinue: (CalibrationFileCheckpoint) -> Bool
    ) throws {
        try self.init(
            original: original, scratchDirectory: scratchDirectory,
            maximumMediaBytes: limits.maximumMediaBytes, expected: take.media
        ) { count in
            shouldContinue(
                CalibrationFileCheckpoint(
                    takeID: take.id, stage: .snapshot, copiedBytes: count,
                    nextSourceSample: take.source.startSample))
        }
    }

    init(
        original: URL, scratchDirectory: URL, maximumMediaBytes: Int64,
        expected: CalibrationMediaReference?, shouldContinue: (Int64) -> Bool
    ) throws {
        guard original.isFileURL, scratchDirectory.isFileURL else {
            throw CalibrationFileFailure.unreadableMedia
        }
        let descriptor = original.withUnsafeFileSystemRepresentation { path in
            path.map { Darwin.open($0, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC) } ?? -1
        }
        guard descriptor >= 0 else {
            throw errno == ENOENT ? CalibrationFileFailure.missingMedia : .unreadableMedia
        }
        let input = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? input.close() }
        var info = stat()
        guard fstat(descriptor, &info) == 0 else { throw CalibrationFileFailure.unreadableMedia }
        guard (info.st_mode & S_IFMT) == S_IFREG else {
            throw CalibrationFileFailure.notRegularFile
        }
        guard info.st_size <= maximumMediaBytes else {
            throw CalibrationFileFailure.mediaTooLarge
        }
        if let expected, info.st_size != expected.byteCount {
            throw CalibrationFileFailure.audioLengthMismatch
        }
        directory = scratchDirectory.appendingPathComponent(
            "calibration-\(UUID())", isDirectory: true)
        // Generic extension avoids retaining a sensitive source filename. AVAudioFile
        // identifies supported containers from their headers, not this extension.
        url = directory.appendingPathComponent("media.audio", isDirectory: false)
        do {
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: false,
                attributes: [.posixPermissions: 0o700])
            guard
                FileManager.default.createFile(
                    atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600])
            else { throw CalibrationFileFailure.snapshotFailed }
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw CalibrationFileFailure.snapshotFailed
        }
        do {
            let output = try FileHandle(forWritingTo: url)
            defer { try? output.close() }
            var hash = SHA256()
            var count: Int64 = 0
            var peak = 0
            while true {
                guard shouldContinue(count) else { throw CalibrationFileFailure.cancelled }
                let bytes: Data
                do {
                    bytes =
                        try input.read(upToCount: CalibrationFileLimits.snapshotChunkCapacity)
                        ?? Data()
                } catch { throw CalibrationFileFailure.unreadableMedia }
                if bytes.isEmpty { break }
                guard Int64(bytes.count) <= maximumMediaBytes - count else {
                    throw CalibrationFileFailure.mediaTooLarge
                }
                if let expected, Int64(bytes.count) > expected.byteCount - count {
                    throw CalibrationFileFailure.audioLengthMismatch
                }
                count += Int64(bytes.count)
                peak = max(peak, bytes.count)
                hash.update(data: bytes)
                try output.write(contentsOf: bytes)
            }
            if let expected, count != expected.byteCount {
                throw CalibrationFileFailure.audioLengthMismatch
            }
            let digest = hash.finalize().map { String(format: "%02x", $0) }.joined()
            self.digest = try CalibrationDigest(sha256: digest)
            if let expected, digest != expected.content.sha256 {
                throw CalibrationFileFailure.audioDigestMismatch
            }
            // Closing the writer before decoding also detects a reported close failure.
            try output.close()
            byteCount = count
            maximumChunkBytes = peak
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw (error as? CalibrationFileFailure) ?? .snapshotFailed
        }
    }

    deinit { try? FileManager.default.removeItem(at: directory) }
}
