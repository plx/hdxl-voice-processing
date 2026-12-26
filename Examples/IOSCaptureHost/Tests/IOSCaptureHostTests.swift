import Synchronization
import XCTest

@testable import IOSCaptureHost

final class IOSCaptureHostTests: XCTestCase {
    @MainActor func testSessionStorageRemainsSerializedAcrossDestinations() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let release = DispatchSemaphore(value: 0)
        let worker = Mutex((calls: 0, mayPublish: false))
        // Hold the first operation before publication while its destination goes
        // away. A new destination must observe the same owner and busy guard.
        let model = SessionStorageModel {
            let call = worker.withLock { state in
                state.calls += 1
                return state.calls
            }
            if call == 1 {
                // Early teardown must unblock the worker without allowing a late write.
                guard release.wait(timeout: .now() + 120) == .success,
                    worker.withLock({ $0.mayPublish })
                else {
                    throw CancellationError()
                }
            }
            return root
        }
        defer { release.signal() }
        var destination: SessionStorageView? = SessionStorageView(model: model)
        destination?.model.create(includeAudio: false)
        try await waitForStorage(.workerDidNotStart) { worker.withLock { $0.calls > 0 } }
        destination = nil
        let reopened = SessionStorageView(model: model)
        XCTAssertTrue(reopened.model === model)
        XCTAssertTrue(reopened.model.isBusy)
        reopened.model.delete()
        reopened.model.prepareShare(includeAudio: false)
        XCTAssertEqual(reopened.model.status, "Working…")
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: root.path).isEmpty)
        XCTAssertEqual(worker.withLock { $0.calls }, 1)
        worker.withLock { $0.mayPublish = true }
        release.signal()
        try await waitForStorage(.createDidNotFinish) { !model.isBusy }
        XCTAssertEqual(model.inspection?.measurements, 99)
        XCTAssertNil(model.shareURL)
        XCTAssertTrue(
            FileManager.default.fileExists(atPath: root.appendingPathComponent("session.hvps").path)
        )
        reopened.model.delete()
        try await waitForStorage(.deleteDidNotFinish) { !model.isBusy }
        XCTAssertNil(model.inspection)
        XCTAssertEqual(model.status, "Local session and sharing copies deleted.")
        XCTAssertEqual(worker.withLock { $0.calls }, 2)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: root.path).isEmpty)
    }

    private enum StorageTimeout: Error {
        case workerDidNotStart, createDidNotFinish, deleteDidNotFinish
    }

    // A cold simulator can delay the utility task. Observe the actual state on
    // resumption and stop at the failed phase if it never arrives.
    @MainActor private func waitForStorage(
        _ failure: StorageTimeout, until ready: () -> Bool
    ) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(60))
        while !ready() {
            guard ContinuousClock.now < deadline else { throw failure }
            try await Task.sleep(for: .milliseconds(25))
        }
    }

    @MainActor func testSyntheticHostWithoutMicrophoneAccess() async throws {
        let result = try await HostSelfTest.run()
        XCTAssertEqual(result.status, "passed")
        XCTAssertEqual(
            result.checks,
            [
                "late-start-intent-rejected", "late-lifecycle-intent-rejected",
                "idempotent-lifecycle-finish",
                "bounded-lifecycle-display-completion", "independent-lifecycle-strict-delivery",
                "private-error-redacted",
                "permission-states-distinct",
                "bounded-pcm-samples-preserved",
                "closed-transfer-drained", "worker-rejects-gap",
            ])
    }
}
