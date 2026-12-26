# Foreground iPhone capture at startup

On 2026-12-26 UTC the signed Capture Check host opened the built-in
microphone on an iPhone 14 Pro Max (`iPhone15,3`, arm64 app, arm64e device), iOS 27.2.1
(`24B156`). After the [startup correction](https://github.com/plx/hdxl-voice-processing/issues/320),
ten short captures on the same owner finished with ten distinct epochs.
The longer run delivered 122 seconds of audio. Its formal acceptance
remains deferred because callback durations were not measured.

## Results

| Run | Active time | Accepted / drained chunks | Consumed frames | Outcome |
| --- | ---: | ---: | ---: | --- |
| Original, first grant | 3.054 s | 30 / 30 | 144,000 | Passed |
| Original, first restart | 4.81 ms | 0 / 0 | 0 | Failed, route boundary |
| Original, new launch with permission | 2.03 ms | 0 / 0 | 0 | Failed, route boundary |
| Original, route reason observed | 5.93 ms | 0 / 0 | 0 | Failed, category change |
| Corrected, ten starts and stops | 20.180 s total | 200 / 200 | 960,000 | Passed |
| Corrected, continuous foreground | 122.015 s | 1,220 / 1,220 | 5,856,000 | Deferred, missing callback timing |

The original package was `a0f84ea00f4493c121a5d6d3028c7fcdc6ec30be`,
the tree merged by [#319](https://github.com/plx/hdxl-voice-processing/pull/319).
The first correction was `603dadbeb3b02d1861c845123f77b266101606d1`.
The branch started from `95013f4e3ee0cf4d7ad4835ba467e5c70d51aea3`.
All three failed starts reported unknown loss extent. The host stopped
each attempt. No accessory was switched. On the diagnostic repetition,
iOS delivered reason 3 (category change) after the first control reading.
The previous route had speaker output and no input. The observed recording
route had built-in microphone input and no output. The same transition
occurred on all ten successful starts after the correction.

The foreground host owned activation and deactivation. It requested the
record category, measurement mode, no category options, the native format
and arithmetic channel mean. The session and tap both reported 48 kHz,
with a 23 ms session I/O buffer. Tap data was mono planar Float32. The
engine reported voice processing disabled and the session reported its
echo-cancelled input feature disabled. Other echo cancellation, gain
control, noise suppression and the rest of the device path remain unknown.

The tap hint was 4,096 frames, the limit was 32,768 frames per chunk
and the queue had 16 slots. In the corrected runs above, peak queue
usage was one slot (6.25% of capacity). Each closed queue drained to zero.
There were no dropped frames, invalid chunks, overflows, oversized
chunks, gaps or producer violations.
Each two-second capture consumed 96,000 frames. The average of 4,800 frames
per delivered chunk does not establish the size of each callback.

## Permission and session checks

The signed, unmodified example passed its ten synthetic checks on the
phone before the microphone tests. Its development entitlements identified
the app and team and allowed debugging. The app had a microphone purpose
string and no background modes.

At `0e5b50b33e2eff76f22711aeeb43888fece0319a` the package code was
unchanged from the first correction. Two fresh test identities let the
operator exercise both orders of events without resetting phone privacy
settings.

- On the first identity the grant arrived before the scheduled Stop. The
  host completed a first grant, delivering 20 chunks and 96,000 frames.
  After the operator revoked that grant in Settings, another Start reported
  denial with zero epochs and no activation or retry. A private build also
  enabled the example's synthetic stored-session replay on device. All 11
  self-checks passed, including access denied before and after replay.
- On the second identity the host issued Stop about 128 ms after Start
  while authorization was still undecided. After the user granted access,
  the host remained idle with the original session category and mode.
  No activation, route transition or capture epoch was observed.

At `deac4a30da73cf71a0b3154a658efe9d11822143` the control check also
rules out a producer that has started but has yet to publish its count.
A second series of ten starts on one owner passed with ten distinct
epochs, 20.356 s of active capture, 200 chunks accepted and drained,
960,000 frames, peak one slot and no gaps or drops. Both series observed
the category transition from speaker output to built-in input on every
start. The 122-second run remains specific to the first correction.

With the host in front, launching a second idle test app caused a
background boundary. The old epoch closed and drained all 27 chunks
(129,600 frames). The boundary reported unknown loss extent. Returning
to the same process left it idle. An explicit launch for recovery
delivered another 40 chunks (192,000 frames) without loss in a new epoch.
This covers the background repetition of the interruption protocol.
An actual call or other system audio interruption remains untested.

Both versions of the correction also completed a separate delegated
check. The host supplied an inactive lease with explicit activation
and deactivation grants. Each run observed session activation, 30
chunks accepted and drained (144,000 frames), and session deactivation.
These are control observations on one route. They do not establish
interoperability with an independently mutating host.

## Collection and limits

The phone was wired to the development Mac with Low Power Mode off.
Xcode 27.2 (`27B52`, iPhoneOS 27.2 SDK) built Release with one job.
The tools were Apple Swift 6.4.2 (`swiftlang-6.4.2.1.9 clang-2100.4.1.1`)
and CPython 3.14.8.
Capture began in the foreground without an attached debugger. The
operator authorized the microphone checks. There was no prescribed
speech or calibrated stimulus. The worker discarded audio in memory.

1. Build the [iOS host](../../Examples/IOSCaptureHost/README.md) with
   development signing. Verify the signed app's microphone usage
   description and absence of background audio. Launch idle, request
   permission explicitly, grant it and stop after three seconds.
2. Use the [native protocol](../NativeCaptureAcceptance.md) with the same
   owner for each two-second start. Leave at least 450 ms after each stop.
   Relaunch for the continuous 122-second trial. Preserve any failed
   attempt and stop the sequence at an unexpected boundary.
3. These runs used a private control screen to call the example's Start
   and Stop actions, retain each terminal snapshot and sample history,
   and observe route reasons and port types. The capture worker, audio
   adapter and callback came from the indicated source revisions.
   Authorization on the first launch was undetermined until the user
   explicitly started the check. Launches with preapproved microphone
   capture ran only in the foreground with permission already granted.
4. Evaluate the individual private forms with
   `python3 Tools/Capture/device_trial.py evaluate <trial.json>`.
   Cross-check monotonic epoch order, terminal admissions, worker totals,
   sample depths against peak occupancy and readings during the active
   end window. The continuous run had 120 readings including the final
   drain. The last active reading was at 121.326 seconds.

The 122.015 s run delivered 122 s of frames. The 14.744 ms difference
used 5.90% of the 250 ms functional allowance at the acquisition
boundaries. No frozen per-device performance budget applies. Keep the
current baseline, cycle count and minimum duration for further
[route trials](https://github.com/plx/hdxl-voice-processing/issues/264).
The restart caught a failure missed by first grant alone. One run
cannot characterize different acoustic inputs or competing workloads.

These observations apply to one phone and route. They establish no
background support, processing deadline, power budget, acoustic accuracy or
general support tier. [#74](https://github.com/plx/hdxl-voice-processing/issues/74)
tracks further physical checks. [#316](https://github.com/plx/hdxl-voice-processing/issues/316)
tracks deferred resource measurements. The earlier release acceptance
report describes the original candidate.

## Reproduction record

See the [redacted results on #74](https://github.com/plx/hdxl-voice-processing/issues/74#issuecomment-8093588812).
The pull request for #320 links its hosted software checks separately. Raw device
receipts and the control screen stay with the operator. The public host
supports manual Start and Stop for the procedure above. The screen provided sequencing,
separate per-attempt snapshots and control-side observations of the
notification reason, port classes and session activity.

These were the Release build and launch commands for the private screen.
The variables stand for the local project copy, Xcode destination,
development team, device handle, private output directory, bundle ID
and case. Check out the corresponding revision first. For an independent
permission identity, the build also passed
`PRODUCT_BUNDLE_IDENTIFIER="$bundle"`. Use a new private output directory
for a new collection.

```sh
umask 077
nice -n 15 xcodebuild -project "$project" -scheme IOSCaptureHost \
  -configuration Release -destination "platform=iOS,id=$destination" \
  -derivedDataPath "$out/DD" -jobs 1 -disableAutomaticPackageResolution \
  -skipPackageUpdates DEVELOPMENT_TEAM="$team" COMPILER_INDEX_STORE_ENABLE=NO \
  SWIFT_COMPILATION_MODE=wholemodule SWIFT_NUM_THREADS=1 \
  'OTHER_SWIFT_FLAGS=$(inherited) -num-threads 1' DEBUG_INFORMATION_FORMAT=dwarf \
  HDXL_CAPTURE_REVISION="$(git rev-parse HEAD)" \
  HDXL_CAPTURE_SOURCE_STATE=instrumented build
app="$out/DD/Build/Products/Release-iphoneos/IOSCaptureHost.app"
codesign --verify --strict "$app"
codesign -d --entitlements - --xml "$app" > "$out/entitlements.plist"
xcrun devicectl device install app "$app" --device "$device" \
  --timeout 45 -j "$out/install-$caseID.json" -q
xcrun devicectl device process launch --device "$device" --timeout 40 -q \
  --json-output "$out/launch-$caseID.json" --terminate-existing \
  "$bundle" -- --phone-check "$caseID"
```

| Revision | Manual Start | Previously approved foreground launch |
| --- | --- | --- |
| `a0f84ea` | `baseline`, `continuity1`, `short1` | — |
| `603dadb` | — | `repeat1`, `continuity2`, `delegate1` |
| `0e5b50b` | `pending2`, `pending3` | `deny1` |
| `deac4a3` | — | `repeat2`, `interrupt1`, `recover2`, `delegate2` |

For the last column append `--approved-foreground-check` after the case
ID. This private switch required prior operator approval and a foreground
scene. The public host has no such launch action. For the background
check, bring a different test app forward and return with the same
launch command ending at `"$bundle"`, omitting `--terminate-existing`.
Confirm the same process returned and remained idle before explicitly
starting recovery. For the denied-replay self-test replace the arguments
after `--` with `--self-test --denied-replay` and read
`Documents/synthetic-self-test.json` in the app container. This physical
test used the same replay implementation as the Simulator test with the
platform guard relaxed only in the private host.

After each terminal reading, copy the private observation, fill a separate
[protocol form](../NativeCaptureAcceptance.md#trial-record-and-outcome)
for the case, and evaluate it with the repository tool.

```sh
xcrun devicectl device copy from --domain-type appDataContainer \
  --domain-identifier "$bundle" --source "Library/Caches/hdxl-$caseID.json" \
  --destination "$out/$caseID-final.json" --device "$device" \
  --timeout 45 -j "$out/download-$caseID-final.json" -q
python3 Tools/Capture/device_trial.py evaluate "$trial"
```
