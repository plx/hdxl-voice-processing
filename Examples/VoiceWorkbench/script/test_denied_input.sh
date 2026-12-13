#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

# Nothing from an existing simulator is reused or erased.
destination=$(xcrun simctl create "HDXL Voice Workbench Journey" \
    com.apple.CoreSimulator.SimDeviceType.iPhone-18-Pro com.apple.CoreSimulator.SimRuntime.iOS-27-0)
cleanup_simulator() {
    xcrun simctl shutdown "$destination" >/dev/null 2>&1 || true
    xcrun simctl delete "$destination"
}
trap cleanup_simulator EXIT
xcrun simctl bootstatus "$destination" -b

derived="$PWD/.build/Journey"
arguments=(-project VoiceWorkbench.xcodeproj -scheme VoiceWorkbenchJourney
    -destination "platform=iOS Simulator,id=$destination" -configuration Debug
    -derivedDataPath "$derived" -parallel-testing-enabled NO)
xcodebuild "${arguments[@]}" build-for-testing
xcrun simctl install "$destination" "$derived/Build/Products/Debug-iphonesimulator/VoiceWorkbench.app"
xcrun simctl privacy "$destination" revoke microphone org.hdxl.voice-processing.workbench
xcodebuild "${arguments[@]}" test-without-building
