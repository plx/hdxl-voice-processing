import AVFAudio
import Foundation
import HDXLVoiceProcessing
import HDXLVoiceProcessingAudio
import Observation

/// Shared by both players and the input owner. No player or capture is
/// retained here. An unsuccessful release blocks all new reservations.
@MainActor @Observable
final class AudioPolicy: ReplaySessionOwner {
    private(set) var inputReserved = false
    private(set) var output: UUID?
    private(set) var needsRestart = false
    var active = false
    private var attemptedActivation = false

    var available: Bool { active && !needsRestart && !inputReserved && output == nil }

    func reserveInput() throws {
        guard available else { throw ReplayError.outputUnavailable }
        inputReserved = true
    }

    // guide: activation
    func activateInput() async throws -> IOSCaptureHostLease? {
        guard active && inputReserved else { throw CancellationError() }
        #if os(iOS)
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: [])
            attemptedActivation = true
            guard try await session.activate() else {
                throw CaptureIntegrationError.inputUnavailable
            }
            return IOSCaptureHostLease(activity: .active)
        #else
            return nil
        #endif
    }
    // end-guide

    func releaseInput() async {
        guard inputReserved else { return }
        #if os(iOS)
            if attemptedActivation {
                let cleanup = Task { @MainActor in
                    try await AVAudioSession.sharedInstance().deactivate()
                }
                if (try? await cleanup.value) != true { needsRestart = true }
                attemptedActivation = false
            }
        #endif
        inputReserved = false
    }

    func acquireReplay(_ id: UUID) throws {
        guard available else { throw ReplayError.outputUnavailable }
        output = id
        #if os(iOS)
            do {
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.playback, mode: .default, options: [])
                attemptedActivation = true
                try session.setActive(true)
            } catch {
                releaseReplay(id)
                throw ReplayError.outputUnavailable
            }
        #endif
    }

    func releaseReplay(_ id: UUID) {
        guard output == id else { return }
        #if os(iOS)
            if attemptedActivation {
                do {
                    try AVAudioSession.sharedInstance().setActive(
                        false, options: .notifyOthersOnDeactivation)
                } catch { needsRestart = true }
                attemptedActivation = false
            }
        #endif
        output = nil
    }
}
