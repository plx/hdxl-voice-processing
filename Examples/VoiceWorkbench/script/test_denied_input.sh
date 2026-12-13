#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ $# -gt 1 || ($# -eq 1 && $1 != --all) ]]; then
    echo "usage: $0 [--all]" >&2
    exit 2
fi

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
results="$derived/Results-$(uuidgen)"
mkdir "$results"
xcodebuild "${arguments[@]}" -resultBundlePath "$results/Journey.xcresult" test-without-building
python3 script/verify_results.py "$results/Journey.xcresult" journey --simulator "$destination"

if [[ ${1:-} == --all ]]; then
    project=(-project VoiceWorkbench.xcodeproj -scheme VoiceWorkbench)
    xcodebuild "${project[@]}" -configuration Release -destination "generic/platform=iOS" \
        -derivedDataPath "$PWD/.build/Device" CODE_SIGNING_ALLOWED=NO build
    tests=("${project[@]}" -configuration Debug -parallel-testing-enabled NO)
    xcodebuild "${tests[@]}" -destination "platform=macOS,arch=arm64" \
        -derivedDataPath "$PWD/.build/MacTests" -resultBundlePath "$results/Mac.xcresult" test
    python3 script/verify_results.py "$results/Mac.xcresult" mac
    xcodebuild "${tests[@]}" -destination "platform=iOS Simulator,id=$destination" \
        -derivedDataPath "$derived" -resultBundlePath "$results/Simulator.xcresult" test
    python3 script/verify_results.py "$results/Simulator.xcresult" simulator --simulator "$destination"
fi
