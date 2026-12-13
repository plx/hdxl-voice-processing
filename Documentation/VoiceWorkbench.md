# Integrate Voice Workbench

[Build and launch the example](../Examples/VoiceWorkbench/README.md) on
macOS or iOS 27. **VoiceWorkbench** opens a pair of licensed recordings.
Try the whole file workflow without granting microphone access. The
**VoiceWorkbenchJourney** test scheme exercises denied input and Files on
a fresh English simulator. No capture or listening hardware is required for
these tests.

## Choose the smallest set of products

The root [Swift package](../Package.swift) defines the reusable products.
Add the local package in Xcode and select the products your target imports.
The [app project](../Examples/VoiceWorkbench/VoiceWorkbench.xcodeproj/project.pbxproj)
links all three. Example sources use their public interfaces.

| Product | Use it for | Follow the code |
| --- | --- | --- |
| `HDXLVoiceProcessing` | PCM, prepared analysis, schedules, measurement validity, calibration, feedback and session records | [Recipes](../Examples/VoiceWorkbench/Sources/Workbench/Recipes.swift), [target lab](../Examples/VoiceWorkbench/Sources/Workbench/TargetLesson.swift) |
| `HDXLVoiceProcessingAudio` | Native capture, recorded-file decoding, playback, replay plans and file-backed archives | [Monitor](../Examples/VoiceWorkbench/Sources/Workbench/Monitor.swift), [recording](../Examples/VoiceWorkbench/Sources/Workbench/Recording.swift), [sessions](../Examples/VoiceWorkbench/Sources/Workbench/SessionFiles.swift) |
| `HDXLVoiceProcessingVisualization` | Plot projections, live SwiftUI views, synchronized comparison and frozen inspection | [Recordings](../Examples/VoiceWorkbench/Sources/Workbench/RecordingsView.swift), [inspector](../Examples/VoiceWorkbench/Sources/Workbench/InspectorView.swift) |

A core-only client can supply its own PCM. Keep the declared source rate,
channel policy, epoch, sample intervals and encoding with the samples. Pass
ordered blocks to one prepared owner, copy borrowed values you need beyond
each callback and finish the operation to resolve trailing support.
See [scheduling](SharedScheduling.md) and the [independent
clients](../Examples/README.md).

The app owns its SwiftUI scenes, signing, usage description, permission,
audio policy and user files. Its resource build phase copies two PVQD
excerpts, the fitting scenarios, evidence receipt and third-party notices. These example inputs
stay outside the library products. See Apple's [standalone package
guide](https://developer.apple.com/documentation/xcode/creating-a-standalone-swift-package-with-xcode),
[resource model](https://developer.apple.com/documentation/xcode/bundling-resources-with-a-swift-package),
[SwiftUI App](https://developer.apple.com/documentation/swiftui/app)
and [capture authorization](https://developer.apple.com/documentation/avfoundation/requesting-authorization-to-capture-and-save-media).
The [platform matrix](HostCaptureIntegration.md) describes the package
boundaries. The [Watch probe decision](WatchFeasibility.md) leaves Watch
outside this workbench.

## Recordings and comparison

1. **Load a source.** The bundled A and B vowels are two-second modified
   excerpts of Patrick R. Walden's PVQD v3, mono 44.1 kHz PCM16. Keep the
   [corpus provenance](VoiceCorpus.md) and [CC BY 4.0
   notice](../THIRD_PARTY_NOTICES.md) with copies. For your own recording,
   choose a readable mono linear PCM WAV at a whole-number rate from 16 to
   48 kHz. The host caps each import at 4 MiB, 10 seconds and 480,000
   samples. These are demonstration limits.
2. **Keep one immutable source per take.** A serial file actor stages a
   bounded local copy during file access. `ReplayAudioAsset` supplies the
   decoded source for analysis and playback. Preserve the decoder, profile,
   media identity and sample clock. Changing a recipe or replacing a take
   invalidates outstanding requests. Only current work can install tracks.
   The [session](../Examples/VoiceWorkbench/Sources/Workbench/FileOperations.swift)
   admits up to eight file operations in total, including work that is
   running, queued or finishing cancellation. If all slots are occupied,
   the app reports that it is busy. Retry after the earlier work finishes.
   Each successful lane stays available if its partner fails. Comparison
   needs both tracks.
   The waveform shows digital amplitude. It supplies no acoustic estimate.
3. **Choose a recipe.** Compare [CPPS](CPPS.md) with [CPP](CPP.md), use
   [YIN](YIN.md) or [SWIPE′](SWIPEPrime.md) for F0, or inspect
   [HNR](HNR.md) and [levels](DigitalLevels.md). F0 search spans
   60–550 Hz. Level uses an unweighted window of `rate / 40` samples
   and a hop of `rate / 100`, both integer divisions. RMS, crest factor
   and clipping answer different questions. dBFS describes digital scale.
   Sound pressure requires its own calibration.
4. **Change one setting at a time.** For CPP or CPPS, choose **Use A in both
   lanes**. This selects the other conditioning method on B automatically.
   Turn that setting off to compare identical recipes. The cepstral presets use a 10 ms
   requested hop and a least-squares trend. CPPS uses a 20 ms smoothing
   setting. Whole-interval and [streaming preview](Conditioning.md)
   conditioning have distinct identities and boundary behavior. The
   demonstration declares Nyquist as input bandwidth. Check the actual
   acquisition bandwidth before applying a recipe to other material.
5. **Read support with the value.** Check units, profile ID, time, source
   coverage and any unavailable reason. A partial window may still have
   an estimate. An unvoiced frame, silence, an uncovered playhead or a
   missing estimate must never become an inferred zero or a successful
   match. A range highlights support within an analysis of the entire
   file. Use the source sample intervals for exact bounds.

[Replay](Replay.md) aligns independent takes by elapsed time and two views
of the same asset by shared source. Elapsed alignment alone says nothing
about phonetic correspondence. Only one lane plays. Refresh the display
from the player while visible, allowing for output latency. The 50 ms
refresh loop is a UI convenience. Keep timing anchored to the source.

### Inspect a frozen interval

The [inspection worker](../Examples/VoiceWorkbench/Sources/Workbench/Inspection.swift)
uses the midpoint or a covered playhead. It shifts the complete interval
inward at file edges and rejects insufficient duration. It decodes native
rate Float32 and widens those samples to Double for independent experiments.
That conversion cannot restore source precision. Inspect the displayed
sample bounds and settings before comparing a result to a scheduled value.

- Compare a YIN threshold on its required support or cepstral fitting and
  smoothing on 300 ms. Spectrograms and power cepstrograms use 300 ms too.
- Follow the 50 ms [spectrum](SpectralProducts.md), [shape](SpectralShape.md),
  [Burg formants](BurgFormants.md) and [raw or corrected H1 − H2](HarmonicDifference.md).
  Check eligibility for a correction before interpreting the difference.
- Explore [pulses](Pulses.md), [jitter](Jitter.md) and [shimmer](Shimmer.md)
  on 500 ms. A contour seeded from full YIN windows uses voiced estimates
  only. Insufficient periods or rejected cycles can leave a result unavailable.

Durations above are nominal, rounded down to whole samples by the host.
See [the inspector](AlgorithmInspector.md) and the [profile
catalog](Profiles/README.md) for applicable references and limits.

## Live input and playback

The [audio policy](../Examples/VoiceWorkbench/Sources/Workbench/AudioPolicy.swift)
serializes input and playback. The [app](../Examples/VoiceWorkbench/Sources/Workbench/VoiceWorkbenchApp.swift)
also owns scene changes and interruption handling. The microphone is off
at launch. The bundle includes a microphone usage description and the
Mac audio input entitlement. There is no background capture mode.

1. Enable the microphone and choose **Start microphone**. Reserve input,
   prepare a new `CaptureLifecycle` intent, then request access from the
   OS. Return to Recordings if access is denied or restricted. After a
   settings change, check permission again with the app active.
2. On [iOS](IOSCapture.md), the foreground host selects record and
   measurement mode and activates its own audio session before passing
   the lease to capture. Replay uses playback and default mode. On
   [Mac](MacOSCapture.md), use the selected input and the system
   authorization decision. A missing route or unsupported format calls
   for a new start after checking the input.
3. Build the schedule from the negotiated format. The live preset
   requires a whole-number native rate from 16 to 96 kHz, averages
   channels and requests measurement processing. Open **Observed
   processing and profile** for the actual report. Unknown is a valid
   answer. The app makes no promise of unprocessed input or of route
   support based solely on sample rate.
4. Keep the tap on the package's [bounded transfer path](PCMTransfer.md).
   The host does no UI work, file I/O or analysis inside that callback.
   The worker produces scheduled frames. The control path receives them
   after processing and caps history at 360 frames across the three
   algorithms, dropping 30 oldest entries at capacity. Offer snapshots
   at most every 100 ms, plus immediate clears. The [publisher](ResultDelivery.md)
   supports two subscribers here and replays the latest window. A slow
   view may skip displays. Acquisition loss is reported separately.
   Gaps and resets clear the display. Live microphone audio is discarded.
5. Stop on leaving the page, losing foreground activity during capture
   or ending the session. A pending prompt can temporarily make the app
   inactive. Recheck activity and cancellation before using its result.
   Await [finish and reconciliation](CaptureLifecycle.md), examine the
   failure and loss reports, finish publication and release the session.
   The app asks for a restart if audio session cleanup fails. It never
   silently resumes after an interruption. Check the route and use Start
   again. Playback pauses when leaving Recordings or losing activity.

Optional [diagnostics](Instrumentation.md) are off initially. Choose sampled
or detailed timing before starting. Timing events add overhead and may be
visible in local system traces. Check **Capture details** for known missing
frames and unknown extents. Follow [plot inspection](PlotRendering.md) for
accessible navigation and opt-in status announcements.

## Personal feedback requires applicable evidence

The Target lab is a separate, synthetic lesson. Choose a higher or lower
CPPS preference and run it. The example fits the selected fabricated
training rows, evaluates held-out recordings and later sessions and uses
only an activated model. The displayed intervals describe those synthetic
holdouts. Each observation uses the lower median over the selected part of
a complete take under the exact 16 kHz recipe. The lab shows the observed
CPPS, F0 and level scope and the reason for each decision. There is no
human preference claim, voice-quality scale or clinical interpretation.

In this optional lesson, a traffic light follows the policy state. Orange indicates
a pending match, green an established match and red target drift. During
exit persistence the previous match can still hold. Read the reason with
the state. Unavailable and uncertain inputs have neutral symbols. Each
state has its own text and symbol, also used with Differentiate Without
Color. None of the colors indicates a health or safety judgment.

The virtual clock advances in 200 ms steps. The [policy](PersonalTargetFeedback.md)
uses 0.2 s warm-up, at least two observations and 0.4 s for entry or exit.
Step through drift, a silence tag on an otherwise matching number, a preview
profile, a gap and expiration after 2 s. Preserve unavailable and stale
states. Neither a live frame nor a replay estimate satisfies this lesson's
evidence contract. Neither can enter the lab. For a real integration
establish [consent, masks and independent splits](Calibration.md), then
[fit and evaluate](PersonalTargets.md) for that person and recording setup.
Retain the possibility that evaluation withholds activation.

### Reproduce the lesson inputs

[TargetLesson](../Examples/VoiceWorkbench/Sources/Workbench/TargetLesson.swift)
checks the bytes of both bundled inputs before decoding. The
[fitting tool](../Tools/PersonalTargets/README.md) generates the
[profile receipt](../Examples/VoiceWorkbench/Fixtures/checked-evidence.json)
used with the synthetic scenarios. Reproduce from the indicated source
revision in a clean checkout. Use an empty output directory.

```sh
python3 Tools/PersonalTargets/evidence.py --output .build/workbench-evidence
shasum -a 256 .build/workbench-evidence/checked-evidence.json
```

The receipt SHA-256 is
`dabb4fb42d913185ce955f4543bbbe0573009cdf20ebbb972d38d36efe6bc858`.
It records component-wise fractions of the frozen comparison budgets.
Generated 2026-12-13 UTC from
`8c34e0f3e6ad33cc615986baf2a281970f36dc92` with the
[#163 local development pin](https://github.com/plx/hdxl-voice-processing/issues/163)
on Mac13,1 arm64, macOS 27.0.1 (26A434), Xcode 27.2 (27B52), Swift
6.4.2 (swiftlang-6.4.2.1.9) and Python 3.14.8. The same library sources
are in merge `d9cfeaffb3d9b7e6c87d8282df913d8a511e8f57`.
The pull request tracks hosted checks separately. This is a point-in-time
software receipt. The source identity includes core Swift file contents.
For changed sources, regenerate and review the reports and controls before
updating the receipt, its [fixture record](../Configuration/provenance.json)
and the application digest together. Never substitute an imported
claim for new evidence.

## What a saved session contains

**Sessions** exports the complete current analysis of A. Export without
audio to keep an external media reference, profile, source mapping, series
and replay plan. The series carries units, support, clock offsets, results
and unavailable reasons. To carry the actual audio, request inclusion,
confirm the entire original file including metadata and choose a destination.
A selection on a graph does **not** redact the recording. Cancel if you do
not have consent for that copy.

The separate Target lab export retains the synthetic dataset, split,
analysis records, profile, candidate and validation claims. Header notes
carry the policy settings, policy identity and model identity. To inspect
either export, open the `.hvps` file. A strict read verifies the archive
before displaying a summary with any first and last measurements. Choosing
another archive removes the previous summary immediately, even if the new
inspection fails or is cancelled. The seal
establishes structural integrity. Inspection never activates an imported
target, trusts a validation claim as independent evidence or plays embedded
media. See [session interchange](SessionInterchange.md) and the
[archive format](SessionArchiveFormat.md) for verified replay and recovery.

This example limits an archive to 16 MiB, a record to 1 MiB, the catalog
and embedded media to 4 MiB each, and the record count to 8,192. An export
can be held in memory. Even audio-free archives can be sensitive. The
format is unencrypted. Protect the destination, sharing and retention
yourself. Files providers may sync or retain their own copies. The app
discards its temporary copies as the last users release them. **Forget
recordings** releases the workspace and cancels pending analysis. During a
normal Mac quit, the host waits for file operations, including cancelled
exports, before removing the session staging directory. iOS termination
callbacks are best effort. Temporary data may survive suspension, errors or
abnormal termination. No secure erasure is promised.

## Verify the integration

Use the [fresh-checkout commands](../Examples/VoiceWorkbench/README.md#fresh-checkout).
App tests cover both bundled sources, recipe changes, inspection, synthetic
capture events, denied access, cancellation, target eligibility, archive
round trips and opt-in media. On the simulator use the dedicated Files
journey. These checks exercise software. They cannot qualify a microphone,
playback latency or spoken accessibility.

Reuse the [native capture acceptance gates](NativeCaptureAcceptance.md)
and [sustained workload protocol](SustainedPerformance.md) for an input
route. [Plot checks](PlotRendering.md) and the [phase measurement
runner](../Tools/Visualization/README.md#plot-phase-measurements) isolate
projection, delivery, drawing and replay costs. See the software evidence
for [capture](https://github.com/plx/hdxl-voice-processing/issues/59)
and [plot rendering](https://github.com/plx/hdxl-voice-processing/pull/310).
Do not extrapolate those component measurements to this host on a phone.

### Physical Mac and iPhone checklist

Both journeys are **pending physical validation** under
[#74](https://github.com/plx/hdxl-voice-processing/issues/74). Use a
locally signed build and consenting participants. Record the commit, UTC
date, build configuration, toolchain, device model, OS build, route,
observed processing, permission state, accessibility settings and observed
outcome per step. Use the [route trial record](NativeCaptureAcceptance.md#trial-record-and-outcome)
for capture. Link redacted observations to the trial. Keep identifying
route names, personal files, speech and raw traces private.

1. Deny input and try Start. Check the explanation and both public files.
   Try a missing route where possible. Restore permission with consent,
   start afresh and check CPPS, F0 and level through voiced and quiet input.
2. Stop, restart, disconnect an available input, interrupt the audio
   session, leave the foreground and return. Check gap and stop reasons,
   no automatic restart, and fresh plots after a new Start. Record any
   step impossible on this setup as untested.
3. Play each vowel at a safe output level. Pause, seek, switch lanes,
   compare two recipes on A and interrupt playback. Confirm the cursor
   and support in Inspector. Verify that short input and unvoiced spans
   cannot fabricate estimates.
4. Run both synthetic lessons through silence, mismatch, loss and stale
   evidence. Reopen the lesson and an audio-free recording export. Check
   timestamps, units and identities. Cancel inclusion, then exercise it
   with a public demo only. Verify the reported embedded byte counts.
5. Repeat navigation with VoiceOver, larger type, keyboard where available,
   reduced motion and enhanced contrast. Verify spoken units, unavailable
   reasons, selection and focus order. Check that live updates do not
   flood announcements. End the session and verify input has stopped.
