import Foundation
import HDXLVoiceProcessingAudio

/// The formatter only needs the public failure reason, even when a provider
/// carries richer recovery context.
protocol HostCaptureProblem: Error {
    var reason: MacOSCaptureFailureReason { get }
}

extension MacOSCaptureFailure: HostCaptureProblem {}

/// Recovery objects may contain device IDs or file paths. Render only an allowlist
/// of categories and numeric codes; never interpolate an arbitrary Error/domain.
enum HostErrorReport {
    static func message(for error: any Error) -> String {
        guard let capture = error as? any HostCaptureProblem else { return "operation failed" }
        switch capture.reason {
        case .alreadyRunning: return "capture already running"
        case .configurationChanged: return "input configuration changed"
        case .preparation: return "capture preparation failed"
        case .integration(.permissionDenied): return "microphone permission denied"
        case .integration: return "capture permission or configuration rejected"
        case .tapInstallation(_, let code): return "tap installation failed (code \(code))"
        case .engineStart(_, let code): return "engine start failed (code \(code))"
        case .callback: return "capture callback failed"
        }
    }
}
