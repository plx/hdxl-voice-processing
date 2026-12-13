# Examples

[VoiceGuide](VoiceGuide/README.md) runs the offline DocC exercises with
generated PCM, a short unavailable case, inspection and two replay takes.

[Voice Workbench](VoiceWorkbench/README.md) is the native macOS and iOS
example for public-file analysis, comparison, inspection, personal feedback
and session export. Its live microphone path requires explicit opt-in.

`CoreConsumer` imports only the core product. Run it with
`swift run --package-path Examples/CoreConsumer CoreConsumer`.
Its [scalar CPPS example](CoreConsumer/Sources/CoreConsumer/ScalarCPPS.swift)
keeps frame 20 without copying curves. Compare its profile and dB line with
VoiceGuide's seven-curve inspection of the same generated signal.
See the [API checks](../Documentation/Architecture/0005-public-api.md)
for the automated comparison.

[MacOSCaptureHost](../Documentation/MacOSCapture.md) is an independently signed
development capture bundle. [IOSCaptureHost](IOSCaptureHost/README.md) is a minimal
foreground iPhone/iPad app with a synthetic-only Simulator test mode. Hosts own
permission descriptions, consent UX, entitlements, audio sessions and app lifecycle.
The root package produces libraries, not runnable application bundles. Physical
capture validation remains pending #74.

[WatchFeasibilityProbe](../Documentation/WatchFeasibility.md) is a standalone watchOS 27
experimental host for synthetic replay and explicit short foreground recording trials.
