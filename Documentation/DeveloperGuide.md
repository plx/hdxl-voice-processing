# Developer guide

Start with a clean checkout on macOS 27 or later. Keep the examples beside
the root package. Select the full Xcode 27.0 (27A266a), Swift 6.4 and
CPython 3.14.8 specified in [the build configuration](../Configuration/build.json).
Run commands from the repository root.

## Follow a signal from PCM to a view

```sh
swift run --package-path Examples/VoiceGuide VoiceGuide
python3 Tools/Documentation/build.py
open .build/VoiceProcessing.doccarchive
```

The first command runs the [standalone consumer](../Examples/VoiceGuide/README.md).
The second compares the Core and VoiceGuide clients, checks the measurement
register and compiles all three catalogs from the actual macOS and iOS
dependencies. On an arm64 Mac it writes the full public declarations to
`.build/VoiceProcessing.api.json`. The iOS build is unsigned. See the
[API inventory](API/Inventory.md), [compatibility policy](Architecture/0005-public-api.md)
and [ownership review](API/Ownership.md) before adapting a client.
For each new run choose a fresh pair of paths by passing
`--output .build/SecondGuide.doccarchive`. No hosting or
publication step is needed. In Xcode, choose **VoiceGuide** under Tutorials.

| Goal | Where to begin |
| --- | --- |
| Measure a normalized PCM buffer, configure CPPS and keep timing and warnings | [HDXLVoiceProcessing](../Sources/HDXLVoiceProcessing/HDXLVoiceProcessing.docc/HDXLVoiceProcessing.md) and [Offline.swift](../Examples/VoiceGuide/Sources/VoiceGuide/Offline.swift) |
| Read files or capture in a foreground app | [HDXLVoiceProcessingAudio](../Sources/HDXLVoiceProcessingAudio/HDXLVoiceProcessingAudio.docc/HDXLVoiceProcessingAudio.md) and [the host contract](HostCaptureIntegration.md) |
| Inspect a frozen spectrum or cepstrum and compare aligned recordings | [HDXLVoiceProcessingVisualization](../Sources/HDXLVoiceProcessingVisualization/HDXLVoiceProcessingVisualization.docc/HDXLVoiceProcessingVisualization.md), [the inspector](AlgorithmInspector.md) and [replay](Replay.md) |
| Add an opt-in personal target | [Evaluation](PersonalTargets.md), [feedback](PersonalTargetFeedback.md) and [the synthetic lesson](../Examples/VoiceWorkbench/Sources/Workbench/TargetLesson.swift) |

The public app workflows target macOS 27 and iOS 27. The separate
[watchOS 27 probe](WatchFeasibility.md) exercises Core and a bounded,
recorded segment with a level reading. Its simulator result does not
qualify continuous analysis, the other algorithms or a Watch app for
release. Watch, iPhone and Mac hardware journeys remain pending
[physical validation](https://github.com/plx/hdxl-voice-processing/issues/74).

## Move from a number to an explanation

1. Try the two PCM lengths in the example. Keep the value, unit, source
   timing, profile and warnings together. Replace zero sentinels and
   interpolation across gaps with the reason a measurement is missing.
2. Compare the unsmoothed and smoothed cepstral curves on the same
   frame. Switch the time window and check that the profile changes.
   Separate the new series from the old one. See
   [how to read a measurement](../Sources/HDXLVoiceProcessing/HDXLVoiceProcessing.docc/ReadingMeasurements.md).
3. Record the acquisition settings alongside numerical settings. Changing
   microphone gain differs from changing how someone speaks. A missing
   gain history may make comparison inappropriate even with identical
   analysis settings. Keep historical measurements separately if their
   provenance cannot be recovered.

For definitions and applicability, open **Measurement catalog** inside the
core module. The [register](Profiles/README.md) links the settings, precision,
inputs, failure policies, evidence and named workload for each family.
The [measurement guide](MeasurementProfiles.md) explains how to distinguish
reference agreement from evidence for a personal decision.

## Follow the host examples

Open the [VoiceWorkbench project](../Examples/VoiceWorkbench/README.md)
and run its shared scheme on My Mac or an iPhone simulator. Start with
the two recordings, freeze a frame and change a setting. Try the gap and
reversed preference in Target lab. The two modified PVQD v3 excerpts by
Patrick R. Walden are licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).
Keep the [attribution and modification notice](../THIRD_PARTY_NOTICES.md)
with those files. VoiceGuide itself generates its own signal.

To test denial and recovery with a disposable iOS 27.0 simulator, install
that runtime and run the following from the root. The full run also tests
the Mac host and compiles for a generic iOS device.

```sh
Examples/VoiceWorkbench/script/test_denied_input.sh --all
```

For a foreground integration, set the microphone usage description and
local signing. Give a sandboxed Mac app the audio input entitlement.
The host requests permission only on explicit action, manages session
activation on iOS, and supplies the observed format to analysis. Keep
rendering and file operations off the input callback. Stop on closure
or interruption, invalidate outstanding starts, await completion and
release the session. After a gap, show loss and reset dependent state.
Check the effective route and format again on a new start. See the
[Mac](MacOSCapture.md), [iOS](IOSCapture.md) and [lifecycle](CaptureLifecycle.md)
guides and the [hardware checklist](VoiceWorkbench.md#physical-mac-and-iphone-checklist).

## Reproduce a result

Check the committed fixtures offline, compare the public recipes to the
native examples and run the package tests.

```sh
python3 Tools/Reference/verify.py
swift test --filter measurementDossierMatchesNativeProfiles
python3 Tools/ProfileDossier/report.py
swift test
```

For independent regeneration on an arm64 Mac, follow the
[Praat setup and version lock](../Tools/Reference/README.md). Setup
downloads the pinned executable. Choose fresh output paths under `.build`.
A candidate on one generated signal is a worked example. Use each
[method's reference route](../Tools/Reference/ROUTES.md) for its full
comparison, with the original status counts, limits and discrepancies.

```sh
python3 Tools/Reference/setup.py
python3 Tools/Reference/fixtures.py --output .build/reference-inputs
python3 Tools/Reference/run.py --input .build/reference-inputs/saw-120ms.wav --output .build/cpps-candidate
python3 Tools/Reference/benchmark.py --output .build/reference-evidence
```

## Reproduce a benchmark

Start with the [host benchmark workspace](../Benchmarks/README.md).
Initial package resolution needs network access. These commands exercise
the default workloads in separate optimized builds.

```sh
python3 Tools/benchmark.py timing
python3 Tools/benchmark.py allocation
```

Save the artifacts under `Benchmarks/.build/artifacts` before repeating a
mode. Use the [workload protocol](BenchmarkProtocol.md) to find the
per-algorithm commands for a catalog entry. Compare runs only after matching
the device, toolchain, profile, input, precision, operation count and measured
region. A desktop processing time gives no guarantee about a live callback
or a device's energy use. See [continuous integration](ContinuousIntegration.md)
for reproduction and artifact boundaries.
