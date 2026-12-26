# iOS Capture Check development host

Open `IOSCaptureHost.xcodeproj`, choose the shared `IOSCaptureHost` scheme and an
iOS 27 iPhone/iPad destination. For a physical device, select your own development
team/signing configuration in Xcode. Do not commit signing assets. The project
uses the root package through a local path; it is outside the library products.

Nothing requests permission or starts audio on app launch. Tap **Start capture**
to request permission if needed, explicitly configure and activate the host's
shared recording/measurement session, then start the host-managed adapter. Inspect
the effective tap/session rates, native channels, encoding/layout, processing
observations and accepted chunk count. The worker consumes and discards PCM; this
fixture does not record, play, export or upload audio. Tap **Stop** to close capture,
await callback/worker completion, and let the host deactivate its own session.
Backgrounding stops capture and never automatically resumes it.

This app is the sole owner of its audio session. Its explicit cleanup is unsuitable
for copying unchanged into a host that shares the session with playback or another
recorder; such a host must arbitrate its features. Cleanup failure disables Start
until this development app is restarted. Route IDs and arbitrary system error
descriptions are not rendered. [Adapter contract](../../Documentation/IOSCapture.md).

Launch with the five arguments after `--sustained` in the
[foreground performance protocol](../../Documentation/SustainedPerformance.md)
to use a separate developer screen for idle, replay, capture or integrated measurements.
Native trials require prior permission and exclusive use of an inactive session.

## Automated software checks

```sh
python3 Tools/Capture/ios_host.py --install-runtime
```

The optional flag asks Xcode to download iOS 27.0 only if CoreSimulator does not
already report it available; an existing runtime is reused without downloading.
The script builds unsigned device code, creates its own disposable Simulator, runs
the capture-host, session-interchange and storage tests, then denies microphone
access to its installed test app alone. The `--self-test --denied-replay` launch
checks ten synthetic capture cases and verifies that permission remains denied
before and after opening an embedded recording, locating its midpoint, preparing
its waveform and reanalyzing the stored recipe. It then deletes only its own
device. Xcode 27.0 and Python 3.14.8 are required. The synthetic mode
disables capture controls and persists only its allowlisted synthetic result in
the app's local Documents directory. No microphone permission prompt, shared-session
activation or engine capture runs. CI retains JSON/log summaries, not raw xcresults
or simulator containers. App and Simulator builds do not qualify device signing.

The session test runs the same public-API fixture probe as
[SessionWorkflow](../SessionWorkflow/README.md) on macOS: canonical byte round trips,
exact source/host clocks, statuses/intermediates/gaps, partial/interrupted recovery,
original-PCM replay with a pinned recipe, explicit audio absence and private-copy
cleanup, and calibration/target inspection without activation. Its resources live
only in the test bundle. Two additional shared storage lifecycle tests exercise
real synthetic analysis, audio opt-in, verified import/replacement, sharing copies,
delete and replay. A host regression holds a storage operation across destination
replacement and verifies that publication and deletion remain serialized by the
app-owned model. Three sustained workload tests cover the prepared worker, pacing,
cancellation, queue loss and the XCTest measurement operation using synthetic input.
The evidence driver checks all eight exact
test names, successful execution, exact counts, no skips and the iOS 27.0 runtime;
compilation alone cannot satisfy this gate.

## Signed device tests

Both this host and [Voice Workbench](../VoiceWorkbench/README.md) have
application-hosted unit tests. A signed test build can embed Swift package
frameworks even when a regular app build runs without them. The **app**
must be able to load those frameworks before XCTest can start. Both iOS
app targets include `@executable_path/Frameworks` in the inherited runpath
search paths in Debug and Release. See [#321](https://github.com/plx/hdxl-voice-processing/issues/321).

To reproduce from the repository root, choose a trusted development iPhone
and a team that can sign the app and test target. Set `phone` to the Xcode
destination identifier and `team` to the team ID in the local shell. Use
dedicated test identities on the device. The test action installs a copy
of the app. Keep the output, including the test plan and results, private.

```sh
scheme=IOSCaptureHost  # Or VoiceWorkbench for its 15 native tests
out=$(mktemp -d)
xcodebuild -project "Examples/$scheme/$scheme.xcodeproj" -scheme "$scheme" \
  -configuration Release -destination "platform=iOS,id=$phone" \
  -derivedDataPath "$out" -jobs 1 -parallel-testing-enabled NO \
  DEVELOPMENT_TEAM="$team" ENABLE_TESTABILITY=YES build-for-testing
xcodebuild test-without-building \
  -xctestrun "$out/Build/Products/${scheme}_iphoneos"*.xctestrun \
  -destination "platform=iOS,id=$phone" -jobs 1 -parallel-testing-enabled NO \
  -resultBundlePath "$out/Device.xcresult"
xcrun xcresulttool get test-results summary --path "$out/Device.xcresult"
xcrun xcresulttool get test-results tests --path "$out/Device.xcresult"
```

Check the destination, exact test names and counts, including skips,
runtime warnings and failures. If the app exits before any tests execute,
inspect the app executable with `otool -L` and `otool -l`, and check that
each referenced package framework exists in the app's Frameworks folder.
Run the regular app scheme again after testing to install a normal build.
The [on-device results](https://github.com/plx/hdxl-voice-processing/issues/74#issuecomment-8094565769)
cover bundled fixtures and synthetic operations. Physical microphone checks
require a separate user action.

## Storage and user-controlled sharing

Open **Session storage and sharing** to create an audio-free synthetic session,
optionally include its original generated PCM, inspect a Files import, explicitly
prepare/share a verified copy, replay the first plan, or delete local files. The
screen shows whether audio is present and never activates imported targets. Its
private Application Support directory is excluded from backups; sharing copies
remain there until explicit deletion. This does not record the microphone host's
buffers. See [SessionWorkflow](../SessionWorkflow/README.md) for API ownership,
limits, the equivalent macOS CLI and the shared tests.

## Physical protocol

[Built-in microphone checks on one iPhone](../../Documentation/Evidence/iphone-capture.md)
cover a subset of [#74](https://github.com/plx/hdxl-voice-processing/issues/74).
Keep each additional device, route and configuration separate.
Record device/OS/Xcode build, actual input route,
preferred and effective format, session category/mode/options, processing knowns
and unknowns, buffer budget, foreground state and test duration. Obtain consent
before recording any private voice; this baseline fixture discards its audio.

1. Exercise first permission grant, denial, Settings revocation and delayed response
   after Stop/background. Confirm no late startup and repeatable start/stop.
2. Test built-in input and available wired/USB/Bluetooth routes without assuming
   measurement compatibility. Record typed failures and exact actual format.
3. During capture, disconnect/switch inputs, change system configuration, trigger
   an incoming interruption, lock/background/foreground, and perform the supported
   media-services reset journey. Confirm admission closes, a fresh start uses a new
   epoch, loss extent remains unknown when unmeasured, and nothing auto-resumes.
4. Use Instruments Allocations and Time Profiler/signposts on the actual device
   callback. Separate SDK work before delivery from `PreparedCaptureTap.accept`;
   include allocator capability controls, idle/overload worker conditions, callback
   frame-size distributions, duration percentiles/maxima, queue depth/high-water,
   overflow/oversized counts and any gaps. Do not infer allocations from timing or
   count absence as zero without a positive instrumentation control.
5. Repeat sustained foreground runs and report thermal/power/latency context under
   #64. Record duration and all failures; do not claim background support from a
   successful foreground run. Review buffer/session-policy adjustments under #135.

Summaries must distinguish physical execution from fake-controller, Simulator and
compile evidence. Keep private raw traces/audio and route identifiers local; share
only reviewed, consented summaries in #74 and revise support claims as needed.

The [native capture acceptance protocol](../../Documentation/NativeCaptureAcceptance.md) describes the physical trial forms, resource samples and route-specific outcomes.
