# Candidate support and limitations

This is a source package. Choose Core for an in-memory measurement. Add
Audio for recording or file decoding and Visualization for plots or
interactive replay. A user can adopt any one of these workflows without
building the demonstration apps. Depend directly on every imported product.

## Reading the evidence

The [qualification toolchain](../../Configuration/build.json) is Xcode
27.0 (27A266a), Swift 6.4 in language mode 6 and the 27.0 SDKs. The
[development exception](https://github.com/plx/hdxl-voice-processing/issues/163)
is Xcode 27.2 (27B52), Swift 6.4.2, SDKs 27.2. The deployment floors stay
at 27.0. Both use arm64 macOS 27 or newer and CPython 3.14.8 for the tools.
Consumers need neither Python nor the benchmark package at runtime.

- **Built** means compilation and linking for that destination. Generic
  device builds are unsigned. **Simulator-tested** means a program ran on
  a simulated OS. **Mac-tested** refers to local host execution.
- **Untested** means the stated combination has no qualifying evidence.
  **Unsupported** means it is outside this candidate’s scope.
  **Hardware-validated** requires a matching physical report for that device,
  OS, route, profile and workload. No microphone or sustained device row
  currently qualifies. Physical validation is pending under
  [#74](https://github.com/plx/hdxl-voice-processing/issues/74).
- The table summarizes the software evidence in
  [#313](https://github.com/plx/hdxl-voice-processing/pull/313) and
  [#70](https://github.com/plx/hdxl-voice-processing/issues/70) on
  [the reviewed tree](https://github.com/plx/hdxl-voice-processing/tree/8e4e40752fa9cda308ea04c0adea660f64b0edf9).
  The release receipt separately identifies the exact candidate and
  checks performed on its archive. Recheck both when the code changes.

## Product matrix

All Mac and iOS rows use the toolchains above. Simulator tests here refer
to arm64 iOS 27.0. Other chip families and later OS or compiler combinations
are untested unless an individual report says otherwise.

| SwiftPM product | Platform and minimum | Build and execution | Measurement or presentation scope | Microphone and known limits |
| --- | --- | --- | --- | --- |
| HDXLVoiceProcessing | macOS 27 arm64 | Built and Mac-tested in debug and release, including independent clients | Registered PCM profiles, finite and supported incremental analysis, calibration and archives | No input session. Supply PCM, clock and provenance. |
| HDXLVoiceProcessing | iOS 27 arm64 | Built for device and Simulator. Simulator-tested with scalar and tutorial clients, chunk replay and host fixtures | Same PCM contracts. See the [equivalence matrix](../Evidence/algorithm-equivalence.md) for the measured cases | No input session. The complete Mac test suite has not run on an iPhone. |
| HDXLVoiceProcessingAudio | macOS 27 arm64 | Built and Mac-tested with file analysis, lifecycle, delivery and synthetic host checks | Decoding, replay and bounded input delivery to Core. Valid formats, processing modes and channel policy matter | Native adapter present. Microphone, permissions and route behavior on actual hardware are untested. |
| HDXLVoiceProcessingAudio | iOS 27 arm64 | Built for device and Simulator. Simulator-tested with denied input, synthetic events, file replay and session interchange | Foreground capture control and file workflows using the selected Core schedule | Native adapter present. Physical route negotiation and interruption recovery are untested. Background operation is unsupported. |
| HDXLVoiceProcessingVisualization | macOS 27 arm64 | Built and Mac-tested with VoiceGuide, inspection, replay and Workbench | Presentation of owned results, finite histories and selected stages. No change to estimator identity | No input session. Rendering, selection and copying consume additional resources. |
| HDXLVoiceProcessingVisualization | iOS 27 arm64 | Built for device and Simulator. Simulator-tested with VoiceGuide and Workbench | Same plot and inspection contracts. Native app interaction and synthetic feedback paths exercised | No input session. Physical rendering cost, usability with assistive technologies and sustained operation are untested. |
| HDXLVoiceProcessing | watchOS 27, generic Watch and Simulator destinations | Developer probe built for both. Simulator-tested on a known file. No Watch hardware architecture is qualified for release | After recording, one bounded mono Float32 segment and a digital level result | Recorder belongs to the probe. Microphone and energy behavior untested. Continuous capture analysis, CPPS, pitch and coaching unsupported. |
| HDXLVoiceProcessingAudio and HDXLVoiceProcessingVisualization | watchOS 27 | Unsupported | No general file decoder, capture host, plots or Workbench offered for Watch | No physical claims. |

On Xcode 27.2 the unsigned Watch device build contains arm64. The
Simulator build contains arm64 and x86_64. These are binary slices.
There is no claim of execution on an Intel host or on Watch hardware.

The [Watch experiment](../WatchFeasibility.md) remains separate from the
Mac and iPhone candidate. The [probe result](https://github.com/plx/hdxl-voice-processing/issues/60)
records ten windows from one second of 16 kHz PCM and a last-window level
of −6.0206 dBFS. A declared deployment floor alone grants no broader Watch
support. macOS and iOS releases before 27, other Apple operating systems,
Linux and Windows are unsupported.

## What the results mean

Use the [measurement register](../Profiles/README.md) for the 24 families,
70 example recipes, available precision, units, configurations, task
restrictions, reference tolerances and covered variants. See the
[profile decisions](../Architecture/0005-public-api.md) for distinctions
between source, numerical, wire-format and fitted-target compatibility.
Look up an actual measurement by full identity, including settings.
Example identities do not enumerate every possible configuration.

Use the [schedule guide](../SharedScheduling.md) to distinguish finite
interval features from live previews. Keep unavailable results, warnings,
coverage and discontinuities visible. Short callbacks can lose input and
hop deadlines can be missed. The [worker measurements](../Evidence/worker-performance.md)
and [benchmark comparisons](../BenchmarkComparisons.md) do not establish
a real-time guarantee. No controlled timing baseline or physical budget
has been approved. Collect route, thermal, power and energy evidence
under the [sustained protocol](../SustainedPerformance.md) before making
a device claim.

The [personal feedback example](../PersonalTargets.md) uses synthetic
labels to test fitting, separate evaluation and refusal. A person’s target
may be unusable even when a signal measurement is valid. The package
makes no general judgment about vocal quality, health or preference.
