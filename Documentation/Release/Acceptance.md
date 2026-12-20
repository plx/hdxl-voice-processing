# Acceptance review for 0.1.0-rc.1

**Ready for owner review. Publication is blocked.** Start with offline
measurement of supplied PCM on macOS or iOS 27. A host can add
file decoding, plots and synthetic replay independently. Live analysis still
needs route and sustained device evidence. Personal targets require separate
evidence for the person and recording conditions.

This review covers the source at [6a8c9cd2](https://github.com/plx/hdxl-voice-processing/commit/6a8c9cd27d4f1b502ae0219e91c072ea003f662c)
after [PR #318](https://github.com/plx/hdxl-voice-processing/pull/318). The version is a proposal. No tag or distribution was created.
The report and changes to the Workbench test and workflow are outside
this snapshot.

## Decisions before distribution

| Impact | Evidence and required action |
| --- | --- |
| Blocks publication | The project license is pending under [#78](https://github.com/plx/hdxl-voice-processing/issues/78). The publication check refused this candidate. Record the owner's choice, update the notices, repeat provenance and release checks on the exact proposed revision and obtain publication approval. |
| Limits hardware support | The owner deferred physical routes, restart, microphone, accessibility, thermal and energy journeys to [#74](https://github.com/plx/hdxl-voice-processing/issues/74). All are **pending physical validation**. A successful Simulator run cannot establish physical support. |
| Limits real-time claims | Existing measurements include losses and missed deadlines. Under the owner's shared-machine instructions, [#316](https://github.com/plx/hdxl-voice-processing/issues/316) tracks fresh benchmarks, allocations, latency, profiling and optimization on an idle machine. Neither a controlled baseline nor a device budget is approved. |
| Limits interpretation | The [register](../Profiles/README.md) defines the tested methods and exceptions. A reference match does not establish clinical meaning, a person's preference or the reliability of a different recipe. Keep experimental measures out of target feedback. |

## What was tested

The candidate tree is `a8ee94881878cb3ab601f2bdc2d88e200e5358cb`.
It matches the [local test commit](https://github.com/plx/hdxl-voice-processing/commit/031fd172d951fb9fdf50ca3d70743a7edab60ebb)
and GitHub's temporary merge `4f8cc61d1fd64ccf5aa4be1d6375fe39a5d019b9`.
Both used base `e887e243087b7947fa3bf52162105cd224f9abfd`.
The exact commit matters for archive generation because the package readme
embeds the revision.

| Scope | Passing evidence |
| --- | --- |
| [Local development](https://github.com/plx/hdxl-voice-processing/pull/318) | arm64 macOS 27.0.1, Xcode 27.2 (27B52) under [#163](https://github.com/plx/hdxl-voice-processing/issues/163), SDKs 27.2 and CPython 3.14.8. Serial debug and release each passed 803 Swift tests. All 746 applicable tooling tests, formatting, workflow syntax, Git checks, provenance, offline reference, synthetic and corpus checks passed. |
| [Pinned debug](https://github.com/plx/hdxl-voice-processing/actions/runs/50513750974/job/155863547439) and [release](https://github.com/plx/hdxl-voice-processing/actions/runs/50513750974/job/155863547236) | Xcode 27.0 (27A266a). Both regular Swift reports contained 810 passes. Each includes the same 803 local cases plus the seven resource cases excluded locally. Replaying the report checks verified 41 [algorithm regressions](../../Tools/Equivalence/regressions.py) and 20 [capture cases](../../Tools/Capture/acceptance.py) in six groups. |
| Builds and consumers | Two independent clients ran locally with graph, linkage and offline checks. Ten unsigned iOS builds covered three products and two clients on generic [device](https://github.com/plx/hdxl-voice-processing/actions/runs/50513750974/job/155863547271) and [Simulator](https://github.com/plx/hdxl-voice-processing/actions/runs/50513750974/job/155863547231) destinations. Simulator execution below was hosted. |
| [Mac host](https://github.com/plx/hdxl-voice-processing/actions/runs/50513751024/job/155863547248) and [iOS host](https://github.com/plx/hdxl-voice-processing/actions/runs/50513751086/job/155927323357) | Signed development host and synthetic adapters. The iOS receipt contains eight passing tests, eleven app checks and twelve portable workloads whose results equal the Mac results. Both Workbench suites passed all 15 named tests. |

The local run omitted fixture loading trials for the reference, synthetic and
corpus sets, plot and feedback timing, delivery trials and lifecycle resource
trials. Hosted test counts do not qualify resource use. Fuzzing, sanitizers
and similar checks are prospectively useful and deliberately skipped for
this work.

## Numerical acceptance

The [independent routes](../../Tools/Reference/ROUTES.md), [registered definitions](../Profiles/registry-v1.json)
and [native examples](../Profiles/recipes-v1.json) cover 24 families, 70 named
recipes and 32 implemented scalar kinds. Each register entry links its tests,
configuration, units, applicability, bounds and workload. Calibrated SPL,
spectral skewness and spectral kurtosis are reserved vocabulary. The examples
do not exhaust the space of possible settings.

| Measurement | What the comparisons support |
| --- | --- |
| [Grid](../Framing.md), [conditioning](../Conditioning.md) and [spectra](../FourierTransforms.md) | Exact sample placement, window conventions, one-sided normalization and independent transforms. The whole-interval and finite FIR preview filters have different support and identities. |
| [Digital levels](../DigitalLevels.md) and [selection](../Masks.md) | Peak, RMS, mean square, crest factor, clipping, dBFS and K-weighted energy. Annotation, energy and temporal flatness define different populations. Preserve warmup, threshold ties, silence and gaps. |
| [Power cepstrum](../Cepstrum.md), [CPP](../Evidence/cpp.md) and [CPPS](../Evidence/cpps.md) | Inspect the cepstrogram, peak, background and smoothing separately. CPP covers least squares, complete Theil–Sen, Siegel repeated median and the pinned robust fit with and without parabolic interpolation. Keep the 32 randomized reference exceptions and 14 unavailable inputs visible. |
| [YIN](../Evidence/yin.md), [SWIPE′](../Evidence/swipe-prime.md) and [HNR](../HNR.md) | Scalar and FFT YIN, raw and tracked candidates, prime-harmonic strength, AC and forward CC, causal and whole-interval normalization. A gross pitch error can agree with a reference. HNR retains six documented disagreements and distinguishes numerical limits from finite values. |
| [Pulses](../Pulses.md), [jitter](../Jitter.md) and [shimmer](../Shimmer.md) | Compare supplied contours, tracking, period eligibility and cycle amplitudes separately. Check absolute and local jitter, RAP, PPQ5, DDP, local and dB shimmer, APQ3/5/11 and DDA. Rolling and sustained estimates require eligible neighborhoods. Relative values use fractions with explicit percent conversion. Use on suitable sustained phonation. |
| [Spectral products](../SpectralProducts.md) and [shape](../SpectralShape.md) | Spectrogram and long-term spectrum (LTAS), frame and newly covered sample weights, centroid, spread, flatness, roll-off, band ratio and slope. Columns for presentation cannot replace the original bins or their support. |
| [Burg formants](../BurgFormants.md) and [harmonics](../HarmonicDifference.md) | Compare pole frequencies and bandwidths before applying credibility rules. These are untracked candidates. Raw H1−H2 and corrected H1\*−H2\* require separate evidence. Withhold correction when the matched pitch, formant or bandwidth evidence is missing. |

### CPPS from input to observation

[The pinned recipe](../CPPS.md) uses Praat 7.0.02, a 2 ms hop, 10 kHz
analysis and smoothing of linear power over 10 ms and 1 ms of quefrency.
Scalar CPP averaging is a different operation. Preview conditioning, pretrend,
population, weighting and rolling summaries must retain their own identities.

The isolated suite compares 18 cepstrograms and 222 frame fits. Seventeen
of 18 complete PCM cases pass 12,923 final frame comparisons at a 0.0001 dB
budget. Cases include vowels, sentences and independently conditioned
regions around a dropout. The largest passing frame error used about
0.031161 of its budget. **The deliberately unmasked dropout fails** a
frame by a factor of 164.036032 against its budget even though the mean
passes. It remains a characterization under [#112](https://github.com/plx/hdxl-voice-processing/issues/112). No tolerance changed.

The [applicability checks](../../Tests/HDXLVoiceProcessingTests/CPPSApplicabilityTests.swift)
preserve three selected regions, 1,600 missing samples and 1,600 excluded
eligible samples. Low periodicity can yield a valid small value. The
[aggregation checks](../../Tests/HDXLVoiceProcessingTests/CPPSAggregationTests.swift)
distinguish an empty population, a missing latest frame and a real zero.
Keep clipped, silent, unvoiced and uncertain inputs visible with their
own flags and coverage. Never fill a gap with samples or carry the last
valid estimate across a reset.

### Cross-platform replay

[All four groups](https://github.com/plx/hdxl-voice-processing/actions/runs/50513750976)
matched the [earlier comparison](../Evidence/worker-performance.md) at
`9a00ac8ed6cbf217d4161a71826c7e30bd9450dd` byte for byte.
The 35 synthetic, 20 corpus, seven edge and one duration reports cover
134 typed inputs. The manifest also identifies six unavailable inputs.
The [procedure](../Evidence/algorithm-equivalence.md) compares whole-buffer,
7-sample, 173-sample and seeded variable deliveries on macOS and the
iOS 27 Simulator. It checks support, status, float precision, tails,
discontinuities and completion records. Cross-platform equality alone
does not validate a method against an independent reference.

The first synthetic job lost its runner. A second reached a Simulator
inventory timeout after eight matches. Only the [complete retry](https://github.com/plx/hdxl-voice-processing/actions/runs/50513750976/job/155941284540)
counts for that group. The [checksum list](0.1.0-rc.1-pcm.sha256)
retains the manifest and 63 individual digests after hosted artifacts
expire. To compare a complete unsharded run on the reviewed checkout,
point `results` at the absolute path of the directory produced by
`python3 Tools/Equivalence/run.py .build/equivalence-results`. Run the
comparison from the checkout containing this review.

```sh
checks="$PWD/Documentation/Release/0.1.0-rc.1-pcm.sha256"
(cd "${results:?Set results to the full comparison directory}" && shasum -a 256 -c "$checks")
```

## Integration and use

- **Capture.** The [transfer contract](../PCMTransfer.md) bounds each copy
  by prepared capacity. The callback hands off PCM and records loss.
  Workers own the analysis. [Lifecycle checks](../CaptureLifecycle.md)
  cover interruption during activation, late permission, route change,
  explicit restart, fresh epochs and rejection of stale work.
  [Result delivery](../ResultDelivery.md) gives each observer a bounded
  queue. Cancellation, strict overflow and display coalescing have separate
  tests. These are synthetic event and file checks. Follow the
  [physical protocol](../NativeCaptureAcceptance.md) for real routes.
- **Comparison and playback.** The [replay tests](../../Tests/ProductBoundaryTests/ReplayIntegrationTests.swift)
  check seek position, aligned support, cancellation and unavailable
  intervals. [Workbench](../VoiceWorkbench.md) exercises two licensed vowels,
  alternate recipes and frozen inspection. Its [denied-input journey](../../Examples/VoiceWorkbench/Journeys/DeniedInputJourney.swift)
  starts each export in a fresh app state and checks 191 measurements
  after reopening, with zero or 176,444 embedded bytes according to consent.
  An initial wait for Save failed and a second job reached its time limit.
  The third passed unchanged. Keep the [failed attempts](https://github.com/plx/hdxl-voice-processing/pull/318)
  with that result. The [subsequent run on main](https://github.com/plx/hdxl-voice-processing/actions/runs/50546169309/job/155964708428)
  hit the same one-hour job limit in the Workbench step. It provides
  no additional journey pass. Physical listening and accessible operation
  remain open.
- **Calibration.** The [fixture workflow](../Evidence/calibration.md) uses
  16 generated takes, seven for fitting, five held-out recordings and four
  from a later session. The [exact 16 kHz target recipe](../Evidence/personal-targets.md)
  tests whole-interval CPPS, raw F0 and unweighted dBFS. Nine fabricated
  scenarios cover both preference directions, overlap, outliers, confounds
  and failed holdouts. The [fitting tests](../../Tests/HDXLVoiceProcessingTests/PersonalTargetFittingTests.swift)
  reject leakage and prevent retuning frozen bounds on evaluation data.
  The fitter can withhold activation. [Feedback](../PersonalTargetFeedback.md)
  can abstain even with an activated target. [Applicability tests](../../Tests/HDXLVoiceProcessingTests/PersonalTargetFeedbackApplicabilityTests.swift)
  preserve a valid zero and withhold feedback for silence and clipping.
  Text and symbols distinguish pending, established and departed targets
  from stale or uncertain evidence. The lesson never substitutes live
  preview measurements for complete takes. No private recording or human
  preference inference was used.

### What can be adopted independently

[Core](../../Examples/CoreConsumer/Package.swift) accepts PCM without microphone
ownership, a UI or development dependencies. Add Audio for file or foreground
capture integration, or Visualization for display of owned results. Each
depends on Core. [VoiceGuide](../../Examples/VoiceGuide/README.md) combines
the products. Neither add-on requires the other. The [support matrix](Support.md)
covers arm64 macOS and iOS 27. Follow the [developer guide](../DeveloperGuide.md)
for the six tutorials and host setup.

The [Watch probe](https://github.com/plx/hdxl-voice-processing/actions/runs/50513751029/job/155863547298)
built for both destinations. Its Simulator replay of a one-second, 16 kHz
mono file produced ten level windows and a final −6.0206 dBFS. The
[decision](../WatchFeasibility.md) limits this to a recorded-segment
experiment. Continuous capture analysis, Watch CPPS, pitch, coaching and
the Audio and Visualization products on watchOS are unsupported.

### Performance evidence carried forward

These measurements belong to their linked revisions. They supply the
scope for [#316](https://github.com/plx/hdxl-voice-processing/issues/316) and carry no timing guarantee for this candidate.

- The [algorithm catalog](../Evidence/voice-algorithm-benchmarks.md) records
  3,798 measured operations across 2,026 cases. The [kernel results](../Evidence/dsp-kernels.md)
  distinguish prepared work from allocation for owned copies. The
  [schedule registration](../MeasurementProfiles.md) adds 24 Run IDs.
- The [synthetic signpost probe](../Evidence/instrumentation-bootstrap.md)
  paired 64 frame and 64 FFT intervals. In that workload the disabled
  interface added a median paired 2.42 ns per frame. This observation
  cannot predict end-to-end capture cost.
- [Sustained replay](https://github.com/plx/hdxl-voice-processing/issues/64)
  drained 90,000 blocks in one quiet 900-second run with a 256 KiB change
  in warm median resident memory. The loaded run lost 639 blocks.
  [Later worker measurements](../Evidence/worker-performance.md) improved
  result age while the median trial still missed 115 of 181 hop deadlines.
  [The follow-up](https://github.com/plx/hdxl-voice-processing/pull/308)
  retained allocation and ARC maxima across 107 matched workloads. Repeat
  both the successful and adverse trials before extending support.

## Known limits that matter to users

The [follow-up epic](https://github.com/plx/hdxl-voice-processing/issues/73)
keeps these open. A successful fixture run cannot settle the following cases.

| Affected use | How to interpret the candidate |
| --- | --- |
| Aligning acquisitions | Rolling CPPS can omit supplied clock anchors ([#116](https://github.com/plx/hdxl-voice-processing/issues/116)). Standalone and scheduled YIN can differ by a nanosecond at a tie ([#164](https://github.com/plx/hdxl-voice-processing/issues/164)). Keep original source coordinates and verify the mapping before aligning streams. |
| Selecting or replaying spectra | [PR #317](https://github.com/plx/hdxl-voice-processing/pull/317) validates the selection namespace. [PR #318](https://github.com/plx/hdxl-voice-processing/pull/318) rejects a fingerprint on a conditioned LTAS grid. Imported histories still need independent checks of overlap weights and terminal filter support ([#185](https://github.com/plx/hdxl-voice-processing/issues/185), [#186](https://github.com/plx/hdxl-voice-processing/issues/186)). Keep the mask identity with plots ([#229](https://github.com/plx/hdxl-voice-processing/issues/229)). |
| Extreme or ambiguous inputs | Interpolated YIN ties can affect uncertain selection ([#120](https://github.com/plx/hdxl-voice-processing/issues/120)). Subnormal means and band ratios, roll-off boundaries and tiny spectral contrasts can lose precision ([#184](https://github.com/plx/hdxl-voice-processing/issues/184), [#193](https://github.com/plx/hdxl-voice-processing/issues/193), [#194](https://github.com/plx/hdxl-voice-processing/issues/194), [#195](https://github.com/plx/hdxl-voice-processing/issues/195), [#196](https://github.com/plx/hdxl-voice-processing/issues/196)). Do not interpret these boundary readings as exact. |
| Interpreting fitted peaks | [PR #315](https://github.com/plx/hdxl-voice-processing/pull/315) binds the declared pitch window to the actual source window. Archived formant scalars alone cannot prove which F0 qualified the pole ([#202](https://github.com/plx/hdxl-voice-processing/issues/202), [#203](https://github.com/plx/hdxl-voice-processing/issues/203)). Retain the frame. Abrupt offsets, short windows, malformed PCM, boundary pitches and underflow can affect harmonic availability or diagnostics ([#207](https://github.com/plx/hdxl-voice-processing/issues/207), [#209](https://github.com/plx/hdxl-voice-processing/issues/209), [#210](https://github.com/plx/hdxl-voice-processing/issues/210), [#211](https://github.com/plx/hdxl-voice-processing/issues/211), [#213](https://github.com/plx/hdxl-voice-processing/issues/213)). |
| Reading plots | A cursor at a sample edge can select a neighboring window ([#221](https://github.com/plx/hdxl-voice-processing/issues/221), [#222](https://github.com/plx/hdxl-voice-processing/issues/222)). Feedback belongs to the last evaluated interval. A later brush can be disjoint ([#228](https://github.com/plx/hdxl-voice-processing/issues/228)). Inspect the underlying record before comparison. |

## Release controls

[The rehearsal](README.md) used proposal and bare tag `0.1.0-rc.1`.
Two clean checkout paths produced identical review bundles and receipts.
[The pinned run](https://github.com/plx/hdxl-voice-processing/actions/runs/50546359974)
passed 29 release tests on 2026-12-20 UTC and produced the same source ZIP.
The API and documentation digests also matched. The toolchain metadata
and bundle checksums differed as expected. Each release client ran on
the Mac and built unsigned for iOS.
CoreConsumer and VoiceGuide reported 18.898642689720276 dB at CPPS frame 20
with zero and seven curves respectively. The [previous API review](https://github.com/plx/hdxl-voice-processing/pull/313)
also ran the clients on the iOS Simulator. The inventory still contains
5,808 declarations. DocC rendered 5,829 normalized pages.

| Item | SHA-256 |
| --- | --- |
| 2,400,552-byte source ZIP, 309 members | `36df22d7dfb390267ed433e38c5733330d4a90155ab8f1f49f696158a0e6e63d` |
| Local bundle's `SHA256SUMS` | `5297f6e95851fb30eee334be88d8dd3e2cdccf278a34e6ebe47271e43c44217f` |
| Pinned bundle's `SHA256SUMS` | `81569ec751569c7a7670f3f61c67e0c2b6f14856bb7e8cad24fbaf726033b0f9` |
| Local public API inventory | `c5b2de88d0f98641b75b8cf1303ae27a1f71749805720cbdf089a8bcb01900ce` |
| Local normalized DocC page index | `44442ff436774292a598c600814f6dcee74a3e7cfe2e4fc4597d901393e758aa` |
| Hosted `result.json` | `d7c8be0da0e6561ca1c2f8d93f35b020e08ac19e4ef5c3fd1c4d3b21b5970ee5` |

The evidence index binds 132 references and 2,956 fixtures, including
2,708 project files and 248 CC BY 4.0 files. The source ZIP omits fixture
payloads. Preserve the [third-party notices](../../THIRD_PARTY_NOTICES.md).
Negative controls rejected a mismatched tag, an unprepared change log and
an unpinned toolchain without the local development flag. The remote tag
list was empty at review.

[API and ownership policy](../Architecture/0005-public-api.md) separates
source, numerical, archive and calibration compatibility. Give changed
numerics a new profile, check readers and refuse incompatible cache or
target reuse. Before 1.0 record breaking changes and increment the minor
version. The [release procedure](README.md) covers fresh checks before
tagging any later revision.

### Program coverage

The review of [#1](https://github.com/plx/hdxl-voice-processing/issues/1) reconciled 81 issues, including 67 completed leaves before
[#72](https://github.com/plx/hdxl-voice-processing/issues/72). All 68 historical PR records in that review matched the first-parent
history and recorded trees. Seven closed leaves retained unchecked original
lists. Their evidence is in [package boundaries](../Architecture/0001-package-boundaries.md)
and [PR #75](https://github.com/plx/hdxl-voice-processing/pull/75), [contracts](../Evidence/contracts.md) and [PR #77](https://github.com/plx/hdxl-voice-processing/pull/77),
[provenance](../Evidence/provenance.md) and [PR #79](https://github.com/plx/hdxl-voice-processing/pull/79), [synthetic fixtures](../Evidence/synthetic-fixtures.md)
and [PR #90](https://github.com/plx/hdxl-voice-processing/pull/90), [references](../Evidence/references.md) and [PR #87](https://github.com/plx/hdxl-voice-processing/pull/87),
[CPP](../Evidence/cpp.md) and [PR #108](https://github.com/plx/hdxl-voice-processing/pull/108), and [pulse eligibility](../Evidence/pulses.md)
and [PR #153](https://github.com/plx/hdxl-voice-processing/pull/153). The remaining physical Workbench item in [#68](https://github.com/plx/hdxl-voice-processing/issues/68) stays under [#74](https://github.com/plx/hdxl-voice-processing/issues/74).
The [acceptance criteria](https://github.com/plx/hdxl-voice-processing/issues/72)
cover initial development. Licensing, fresh performance evidence and
hardware qualification remain open.

## Reproduction notes

The [#190](https://github.com/plx/hdxl-voice-processing/issues/190) checks ran on 2026-12-19 UTC. Local hardware was a Mac13,1
(Apple M1 Max), macOS 27.0.1 (26A434), Swift 6.4.2 (6.4.2.1.9). The
hosted PCM receipts identify arm64 VirtualMac2,1, the same host OS build,
Swift 6.4 (6.4.0.34.1), CPython 3.14.8 and iOS 27.0 Simulator (24A434).
The linked jobs identify each test revision. The [correctness workflow](../../.github/workflows/correctness.yml)
and [equivalence workflow](../../.github/workflows/algorithm-equivalence.yml)
record the pinned commands. Numerical exceptions and budget fractions
remain in the [reference tables](../Evidence/worker-performance.json)
and the linked family evidence. A fraction above one fails its bound.

These are the serial Swift commands for the local test commit. The build
used background priority, one job, one compiler thread for release and no
local Simulator launch. The seven omissions are listed explicitly so a
future run can restore them. Only the output directory below has been
changed to keep the original reports intact.

```bash
mkdir -p .build
dir=$(mktemp -d .build/rc-checks.XXXXXX)
flags=(--jobs 1 --scratch-path .build/bringup-light --disable-index-store -debug-info-format none)
skip='plotPhaseMeasurements|syntheticNativeValidationPerformance|feedbackPerformanceEvidenceTrials|referenceNativeValidationPerformance|corpusNativeLoadingAndDecodingPerformance|captureDeliveryEvidenceTrials|lifecycleResourceTrials'
swift test "${flags[@]}" -c release -Xswiftc -num-threads -Xswiftc 1 \
    --no-parallel --skip "$skip" --xunit-output "$dir/release.xml"
swift build "${flags[@]}"
swift test "${flags[@]}" -c debug --no-parallel --skip "$skip" --xunit-output "$dir/debug.xml"
```

The local release checks ran on 2026-12-19 UTC on the merged commit in two
clean checkout paths. Use the [local exception](https://github.com/plx/hdxl-voice-processing/issues/163)
only on the named Xcode 27.2 development toolchain. The serial launcher
limited Swift and Xcode builds to one job and release compilation to one
thread. The [hosted workflow](../../.github/workflows/release-dry-run.yml)
uses its pinned toolchain and omits the development flag.

```sh
python3 Tools/Release/dry_run.py --version 0.1.0-rc.1 --tag 0.1.0-rc.1 \
    --output .build/Release-72final --development-27-2
(cd .build/Release-72final/bundle && shasum -a 256 -c SHA256SUMS)
python3 Tools/verify-provenance.py --for-publication
```

The last command must still report the [#78](https://github.com/plx/hdxl-voice-processing/issues/78) blocker on this snapshot.
