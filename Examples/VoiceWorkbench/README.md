# Voice Workbench

Open the [shared VoiceWorkbench scheme](VoiceWorkbench.xcodeproj/xcshareddata/xcschemes/VoiceWorkbench.xcscheme)
in `VoiceWorkbench.xcodeproj`. Choose My Mac, an
iPhone simulator, or your development device. Run opens two licensed vowels
with the microphone off. Test exercises the public products without granting
microphone permission. No server, downloads or access to a private recording
are needed by the app.

## Fresh checkout

Run from the repository root on macOS with the full Xcode 27.0 selected,
Swift 6.4 and the iOS 27.0 simulator runtime installed. Use
[the pinned environment](../../Configuration/build.json) for CI evidence.
The app uses local package references. Leave the examples beside the root
package and test fixtures.

```sh
swift build
swift test
project=Examples/VoiceWorkbench/VoiceWorkbench.xcodeproj
xcodebuild -project "$project" -scheme VoiceWorkbench -destination 'platform=macOS' test
Examples/VoiceWorkbench/script/build_and_run.sh --verify
```

The script closes only an earlier copy from its own Mac build directory.
Without a flag it builds and opens the app. `--verify` also checks launch.
`--debug`, `--logs` and `--telemetry` are optional local development modes.
Choose **Run** in Xcode to use the same scheme directly.

For iOS choose an installed simulator in Xcode, or create a new one. Keep
the shell variable for cleanup. Use a fresh English simulator for the separate
Files and denial journey.

```sh
device=$(xcrun simctl create "Voice Workbench" com.apple.CoreSimulator.SimDeviceType.iPhone-18-Pro com.apple.CoreSimulator.SimRuntime.iOS-27-0)
xcrun simctl bootstatus "$device" -b
open -a Simulator
derived=Examples/VoiceWorkbench/.build/Simulator
xcodebuild -project "$project" -scheme VoiceWorkbench -destination "platform=iOS Simulator,id=$device" -derivedDataPath "$derived" -parallel-testing-enabled NO test
xcrun simctl install "$device" "$derived/Build/Products/Debug-iphonesimulator/VoiceWorkbench.app"
xcrun simctl launch "$device" org.hdxl.voice-processing.workbench
```

After exploring, shut down and remove only that new device.

```sh
xcrun simctl shutdown "$device"
xcrun simctl delete "$device"
```

The **VoiceWorkbenchJourney** test scheme uses the same application. Its
[runner](script/test_denied_input.sh) creates a disposable iPhone 18 Pro,
installs the build, revokes this app’s microphone access and runs the UI
test. The test requires visible denial before it tries Start. It exports the
public BL01 demo without audio, relaunches and repeats with explicit
confirmation to include the original. It reopens each archive through
Files and checks the policy, measurement count and exact payload size
(0 or 176,444 bytes). The runner removes its simulator on exit.
The runner uses Python 3.14.8 and Xcode’s `xcresulttool` to require the
named journey to pass on that simulator. Run with `--all` on an Apple
silicon Mac to reproduce CI, including an unsigned iOS Release build and
all 15 native cases on each platform. Results stay in `.build/Journey`.
The final command below can also check device compilation separately.

```sh
Examples/VoiceWorkbench/script/test_denied_input.sh
xcodebuild -project "$project" -scheme VoiceWorkbench -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

For a physical iPhone select your own development team and unique bundle
identifier locally. Use the [signed device test procedure](../IOSCaptureHost/README.md#signed-device-tests)
with the `VoiceWorkbench` scheme to run its 15 native tests. The separate
Files journey requires the disposable Simulator. For live use on Mac,
choose a stable development signing identity so the OS can associate the
microphone decision with the build.
Keep signing changes and private data out of the repository. Both hosts
require OS 27. The Mac entitlement allows audio input. The app requests
no background audio mode. The [Watch decision](../../Documentation/WatchFeasibility.md)
retains a separate experimental probe.

## Try the workbench

1. **Recordings** opens take A and take B. On iPhone this is the Takes tab.
   Choose CPPS, YIN pitch or level. Set a cursor, mark a range, and switch
   lanes. Change conditioning on B or use A in both lanes. Look for the
   profile IDs, support, availability and the explanation when a comparison
   is withheld. Preview and whole-interval conditioning are different recipes.
   Tap either source to choose a mono PCM WAV. **Compare** also lets you
   remove B or forget the recordings.
2. **Inspector** freezes the midpoint or playhead. Try another YIN threshold,
   a different cepstral fit or smoothing window. Select a spectrogram bin,
   inspect harmonic correction and check pulse or perturbation eligibility.
3. **Target lab** fits synthetic examples and evaluates held-out recordings
   and sessions. Advance through matching, drift, silence, changed settings,
   a gap and stale input. Reverse the preference. No recording or live frame
   is scored against these examples.
4. **Sessions** exports the complete analysis of A. Choose **Export without
   audio** unless the entire original file and metadata may be copied. Open
   the saved archive and check its seal, profile, units, times and audio
   policy. Synthetic lessons have their own export in Target lab. Treat even
   audio-free archives as private. The format is unencrypted.
5. **Microphone** requires the enable control and **Start microphone**. Try
   this only with consent. Stop before leaving the page or switching inputs.
   The app discards microphone audio. For repeatable physical steps and
   evidence boundaries, see the [integration guide](../../Documentation/VoiceWorkbench.md).

## Credits

The bundled /a/ vowels are two-second excerpts modified from BL01 and BL02
of Patrick R. Walden’s [PVQD v3](https://doi.org/10.17632/9dz247gnyb.3)
(2020), Mendeley Data, supported by The Voice Foundation’s Advancing Scientific
Voice Research Grant. [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)
applies, including its disclaimer. No endorsement is implied. Retain the
[attribution and modification notice](../../THIRD_PARTY_NOTICES.md).
The synthetic lesson and project code remain subject to the separate
[owner license decision](https://github.com/plx/hdxl-voice-processing/issues/78).
