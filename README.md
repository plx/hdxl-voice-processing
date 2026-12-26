# HDXLVoiceProcessing

A Swift package for reproducible acoustic voice measurements on macOS 27 and
iOS 27. Analyze PCM directly or use the native audio adapters and optional
visualizations. Physical capture validation remains pending.

Follow the [developer guide](Documentation/DeveloperGuide.md) to build the
three DocC catalogs and work through six tutorials. The standalone
[VoiceGuide example](Examples/VoiceGuide/README.md) generates its own PCM.
For integration or upgrades, check the [API inventory](Documentation/API/Inventory.md),
[ownership review](Documentation/API/Ownership.md) and
[compatibility policy](Documentation/Architecture/0005-public-api.md).

Start with the [measurement guide](Documentation/MeasurementProfiles.md)
to interpret values, missing data and coverage. The
[v1 register](Documentation/Profiles/README.md) links each family to exact
settings, units, sample timing, numerical tests and known discrepancies.
Acoustic measurements alone cannot establish vocal health or pleasantness.

Open [Voice Workbench](Examples/VoiceWorkbench/README.md) on macOS or iOS
to compare two licensed recordings, freeze a frame, or explore a synthetic
target. The [host guide](Documentation/VoiceWorkbench.md) explains how the
three products fit together. The demos work with the microphone off.

Requires Xcode 27.0 / Swift 6.4, using Swift 6 language mode.

| Product | Purpose |
| --- | --- |
| `HDXLVoiceProcessing` | PCM contracts and deterministic algorithms |
| `HDXLVoiceProcessingAudio` | Optional Apple audio integration |
| `HDXLVoiceProcessingVisualization` | Optional SwiftUI components |

```sh
swift build
swift test
swift run --package-path Examples/CoreConsumer CoreConsumer
```

The independent consumer demonstrates contracts, masks and selected-region scheduling. Importing
core does not link capture/UI frameworks or require reference/benchmark tooling.

The optional SwiftUI product displays waveforms, spectra, spectrograms, power
cepstrograms and acoustic metric histories. Shared selections expose the original
sample, bin or estimate, its units, and its source support. It also includes a
metric inspector, status views and capture-free previews. [Visualization guide](Documentation/Visualization.md)

The Audio product now includes [bounded PCM transfer](Documentation/PCMTransfer.md)
between a capture adapter and a serial worker, with explicit loss intervals and fixed
storage. Native [macOS](Documentation/MacOSCapture.md) and
[iOS](Documentation/IOSCapture.md) adapters provide explicit foreground capture
and effective acquisition metadata. [Built-in microphone checks on one
iPhone](Documentation/Evidence/iphone-capture.md) cover first grant and repeated starts.
This library has no app bundle and does not start microphones. Host applications
own permissions, audio sessions, sandbox entitlements, and lifecycle.
The [host integration contract](Documentation/HostCaptureIntegration.md) defines
platform/evidence limits, read-only capture preflight, explicit session delegation,
and requested versus observed acquisition metadata.
The [capture lifecycle coordinator](Documentation/CaptureLifecycle.md) owns native
capture and a serial analysis worker, with explicit reconfiguration, cancellation
and host-controlled recovery.
Its [bounded result subscriptions](Documentation/ResultDelivery.md) preserve current
metric and fault state through display coalescing, with explicit overflow and runtime diagnostics.

[Shared scheduling](Documentation/SharedScheduling.md) now feeds Levels, YIN and CPP/CPPS
from memory, files, isolated file batches and worker-side PCM transfer. Matching profiles
share numerical execution, with explicit gaps, masks, coverage and timing requirements.

[Personal calibration records](Documentation/Calibration.md) separate production
instructions from listening labels, preserve acquisition conditions and raw metrics,
and freeze whole-recording/session holdouts. The Audio product verifies file hashes
before analysis or cache reuse. A [synthetic workflow example](Examples/CalibrationWorkflow/README.md)
demonstrates collection, labeling, comparisons and evaluation without private recordings.

See [contribution instructions](CONTRIBUTING.md),
[architecture](Documentation/Architecture/0001-package-boundaries.md), and the
[roadmap](https://github.com/plx/hdxl-voice-processing/issues/1).
The [watchOS 27 feasibility probe](Documentation/WatchFeasibility.md) exercises bounded segment replay. Remaining physical-device validation
is tracked in [follow-up #74](https://github.com/plx/hdxl-voice-processing/issues/74).

Pinned developer-only Praat runners, original synthetic goldens, and offline Swift
fixture checks are described in [reference tooling](Tools/Reference/README.md).
[Assigned reference routes](Tools/Reference/ROUTES.md) cover the planned algorithms.
The [framing guide](Documentation/Framing.md) specifies sample grids, windows,
discontinuities, partial support, and borrowed-buffer ownership.
The [Fourier guide](Documentation/FourierTransforms.md) defines transform scaling,
real/complex storage, window-normalized spectra, and independent accuracy bounds.
The [conditioning guide](Documentation/Conditioning.md) defines raw pre-emphasis, whole-interval
Praat compatibility, streaming preview, bandwidth checks, boundary support, and recorded delay.
The [digital-level guide](Documentation/DigitalLevels.md) defines peak/RMS/dBFS, clipping
diagnostics, continuous K-weighting, warm-up, numeric limits, and source timing.
The [spectral product guide](Documentation/SpectralProducts.md) covers bounded spectrograms, canonical cepstrogram slices, linear LTAS, selection coverage, and owned exports. The [spectral shape guide](Documentation/SpectralShape.md) gives six frame and LTAS descriptors with equations, units and PCM examples.
The [Burg formant guide](Documentation/BurgFormants.md) shows how to estimate untracked resonance frequencies and bandwidths from PCM, interpret rejected ranks, and verify the Praat comparison.
The [harmonic difference guide](Documentation/HarmonicDifference.md) covers raw H1–H2, measured-formant correction, dependency failures and full-scale references.

The [cepstral guide](Documentation/Cepstrum.md) defines the pinned power/log/transform recipe,
Double arithmetic for both PCM precisions, whole-interval/preview profiles, finite-stage
availability, borrowed data and bounded exports. The [CPP guide](Documentation/CPP.md)
defines peak search, inspectable background fits, explicit reference versus mathematical
robust estimators, and prepared PCM-pipeline consumption. The [CPPS guide](Documentation/CPPS.md)
defines the pinned smoothing recipe, whole-interval and preview PCM paths, selected-region
statistics, bounded rolling windows, and explicit freshness/coverage.
The [YIN guide](Documentation/YIN.md) defines PCM pitch estimation, raw candidates,
periodicity, actual observed support, optional causal tracking and separate history timing.
The [SWIPE-prime guide](Documentation/SWIPEPrime.md) defines the optional multi-window
pitch estimator, signed strength, bounded intermediate exports and independent parity evidence.
The [pulse guide](Documentation/Pulses.md) defines injected-F0 waveform matching,
explicit period/pair eligibility, cycle amplitudes, and bounded chunked delivery.
The [jitter guide](Documentation/Jitter.md) defines local, absolute, RAP, PPQ5 and
DDP statistics, coverage-aware PCM analysis and incremental exploratory windows
with explicit denominator context and source timing.
The [shimmer guide](Documentation/Shimmer.md) defines local, dB, APQ3/5/11 and
DDA statistics, shared cycle RMS extraction, explicit amplitude eligibility and
bounded exploratory histories with coverage.
The [masking guide](Documentation/Masks.md) defines independent annotation, energy,
and spectral-flatness sources, original-timeline coverage, separate-region routing,
and inspectable exclusions without an implicit periodicity gate.
The [personal-target guide](Documentation/PersonalTargets.md) defines training-only
CPPS intervals, exact-profile validation, held-out recording/session evaluation,
confound checks, abstention and the limits of personal-label associations.
The [feedback policy](Documentation/PersonalTargetFeedback.md) adds source-time
persistence, hysteresis, explicit uncertainty and bounded observers without changing
the accepted target's measurement semantics.
The [session interchange guide](Documentation/SessionInterchange.md) describes
bounded result/calibration archives, audio-free export, explicit original-media
inclusion, private atomic file storage, verified PCM replay and inspection separate
from target activation.
[Replay and comparison](Documentation/Replay.md) links playback, waveforms,
segments and measurements to original sample frames. Compare two profiles on
one recording or align separate takes by elapsed time or user anchors.
The [licensed voice corpus](Documentation/VoiceCorpus.md) supplies pinned PVQD originals,
sample-exact speech/vowel excerpts, simulated defects, explicit negative cases, and
offline load/decode checks without adding resources to runtime products.

Dependency and fixture provenance is documented in [the policy](Documentation/ProvenancePolicy.md)
and [third-party notices](THIRD_PARTY_NOTICES.md). The project license is pending
[owner decision #78](https://github.com/plx/hdxl-voice-processing/issues/78); no
redistribution license is granted by the public development repository alone.

Check the [product support matrix](Documentation/Release/Support.md) for
tested combinations and limits. The [release rehearsal](Documentation/Release/README.md)
builds a local consumer package and a draft checklist from a clean checkout.
The [0.1.0-rc.1 acceptance review](Documentation/Release/Acceptance.md)
records the tested revision, numerical exceptions and remaining release decisions.

The [macOS capture adapter guide](Documentation/MacOSCapture.md) describes native input, explicit start/stop, worker channel selection, timing, and the signed development host.

The [PCM conformance guide](Documentation/Evidence/algorithm-equivalence.md) defines partition, precision, gap and platform expectations for each algorithm family and explains how to reproduce the comparisons.
