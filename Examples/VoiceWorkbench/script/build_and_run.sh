#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mode="${1:-run}"
case "$mode" in
    run|--debug|--logs|--telemetry|--verify) ;;
    *) echo "usage: $0 [run|--debug|--logs|--telemetry|--verify]" >&2; exit 2 ;;
esac
derived="$PWD/.build/Run"
app="$derived/Build/Products/Debug/VoiceWorkbench.app"

# Ask only this checkout's own prior Run build to quit gracefully. Never
# terminate an Xcode test host, a different checkout or a same-named process.
check_workbench_instance() {
    xcrun swift - "$app" "$1" <<'SWIFT'
import AppKit

let location = URL(fileURLWithPath: CommandLine.arguments[1]).resolvingSymlinksInPath().path
let stopping = CommandLine.arguments[2] == "stop"
func instances() -> [NSRunningApplication] {
    NSRunningApplication.runningApplications(withBundleIdentifier: "org.hdxl.voice-processing.workbench")
        .filter { $0.bundleURL?.resolvingSymlinksInPath().path == location && !$0.isTerminated }
}
if stopping { for app in instances() { _ = app.terminate() } }
let deadline = Date().addingTimeInterval(10)
repeat {
    let matches = instances()
    if stopping ? matches.isEmpty : matches.contains(where: { $0.isFinishedLaunching }) { exit(0) }
    RunLoop.current.run(until: Date().addingTimeInterval(0.1))
} while Date() < deadline
print(stopping ? "Close the previous Run window and try again." : "Launch could not be verified.")
exit(1)
SWIFT
}

if [[ -d "$app" ]]; then check_workbench_instance stop; fi
xcodebuild -project VoiceWorkbench.xcodeproj -scheme VoiceWorkbench -configuration Debug \
    -derivedDataPath "$derived" -destination 'platform=macOS' build
if [[ "$mode" == --debug ]]; then
    exec xcrun lldb "$app/Contents/MacOS/VoiceWorkbench"
fi
/usr/bin/open -n "$app"
case "$mode" in
    --verify) check_workbench_instance verify ;;
    --logs) /usr/bin/log stream --info --style compact --predicate 'process == "VoiceWorkbench"' ;;
    --telemetry) /usr/bin/log stream --info --style compact --predicate 'subsystem == "org.hdxl.voice-processing" AND process == "VoiceWorkbench"' ;;
esac
