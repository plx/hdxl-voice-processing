# How to read a voice measurement

Use the [v1 register](Profiles/README.md) to find a measurement, its exact
settings, reference inputs, tolerances, observed discrepancies and performance
cases. Choose the estimator **and the population it summarizes** before
comparing two recordings. Even a perfectly reproduced number can answer the
wrong question.

## Four different claims

| Question | What would support an answer? | Example limit |
| --- | --- | --- |
| Did the code compute the specified result? | A fixed algorithm version, settings, input, independent reference or equation, agreement rule, status counts and error distribution | Agreement on supplied periods checks the jitter formula. It leaves the pulse detector untested. |
| What property of this recording changed? | The acoustic definition, comparable source windows, stable task and acquisition, plausible inputs and sufficient coverage | A higher CPP means the chosen peak stands farther above its fitted background in dB. The peak, background or both may have changed. |
| Did a study find a population or clinical association? | A cited sample, task, method and outcome. Preserve those conditions when describing the finding. | [Murton et al.](https://pmc.ncbi.nlm.nih.gov/articles/PMC7893528/) studied clinical classification with sustained vowels and speech. Decision points depended on task and software. No diagnostic operating point has been established for this package. |
| Does the result predict a particular listener's judgments? | A labeled personal dataset, a frozen choice of features and coverage rules, and successful evaluation on unseen recordings and later sessions | Treat behavioral use as unvalidated by default. Even a successful personal evaluation applies to the tested conditions and labels. |

**CPP and HNR are not universal pleasantness scores.** Neither an acoustic
measurement nor agreement with a reference establishes vocal health, physiology,
attractiveness or a desirable direction of change. Keep population cutoffs out
of personal traffic-light defaults.

## Compare like with like

- **Task and intensity.** Record the microphone, distance, gain, processing,
  task, pitch and elicited intensity. Keep sustained phonation and connected
  speech separate. The [ASHA expert panel](https://pubs.asha.org/doi/10.1044/2018_AJSLP-17-0009)
  describes reproducible acquisition and elicitation. In 92 young adults,
  [Awan et al.](https://pubmed.ncbi.nlm.nih.gov/22480754/) found higher smoothed
  prominence in louder conditions and for /ɑ/ and /æ/ than for /i/ and /u/.
  If a take changes vowel or gets louder, repeat the matched task before
  attributing a CPP change to phonation. Digital dBFS describes recorded level.
  Recovering sound pressure would require calibration.
- **Direction.** In a [within-speaker phonation study](https://pmc.ncbi.nlm.nih.gov/articles/PMC13252592/),
  pressed production could have higher CPP than typical production. Effects
  varied across tasks and speakers. Do not tell a speaker to maximize CPP.
  [HNR](HNR.md) measures a correlation-derived ratio with its own pitch floor,
  amplitude reference and silence competition. A capped extreme can conceal
  very different periodicities.
- **Selection.** Suppose two equal-weight regions yield 4 and 12 dB. The
  arithmetic mean is 8 dB. Excluding the first region raises it to 12 dB
  with identical audio. This is an arithmetic example. If a mask changes
  conditioning or normalization support, reanalyze each selected region.
  Report acquired, missing, excluded, selected and actually measured support,
  including the denominator. A speech-activity decision cannot stand in for a
  voice-only annotation. See [masks](Masks.md) and [CPPS populations](CPPS.md).
- **Cycles.** Use [jitter](Jitter.md) and [shimmer](Shimmer.md) on suitable
  sustained phonation with inspectable [pulse support](Pulses.md).
  Continuous speech displays are exploratory. Count rejected pairs and
  unusable neighborhoods. An octave error or a missed pulse can change
  several successive estimates.
- **Dependencies.** [Burg formants](BurgFormants.md) are untracked model
  estimates. A missing F1 leaves a hole. F2 keeps its rank.
  [Corrected H1–H2](HarmonicDifference.md) needs compatible pitch, time,
  bandwidth and credible F1 and F2. With a valid raw fit, an absent formant
  frame gives `insufficientData`, an absent required rank gives `excluded`,
  and a rejected rank can give `lowConfidence`. Keep the raw result and the
  failed correction side by side. A successful but sensitive correction can
  instead return a value with a warning.

## What travels with a number

The [example records](Profiles/README.md#example-on-the-sample-clock) come from
the native level worker. Unit-peak PCM with one 0.5 impulse in eight samples
has mean square 0.25 / 8 = 0.03125. On silence RMS is zero. The dBFS logarithm
has no finite result, so the record carries `unavailable(.silence)`. A display
floor must never overwrite that outcome.

Preserve the measurement kind, unit and versioned algorithm separately from the
full profile identity. Preserve source epoch, half-open sample interval,
included count, effective delay and applicable selection identity. Window length
sets support. Hop sets spacing. A centered frame needs future samples relative
to its center. Conditioning, smoothing, queueing and delivery can add more
delay. See the [session format](SessionArchiveFormat.md) for the archive
contract and [result delivery](ResultDelivery.md) for freshness.

The [native export](Profiles/recipes-v1.json) contains the following fields.

- `recipes` keyed by family and variant. `settings` is the Swift encoding of
  `type`. Follow `upstream` for an external spectral grid. `identity` is
  the native profile digest and version, which may bind dependencies.
  A transport wrapper and the underlying recipe can share an identity.
  Recompute through the Swift API when changing a parameter.
- `outputs` on each recipe for its scalar descriptors. Empty maps identify
  intermediate products or configuration components. `acceptedUnits` is the
  wider public kind/unit contract. The `units`, `warnings` and `unavailable`
  arrays give the vocabulary for interpretation. Profile identifiers and file hashes have
  different inputs. Keep both when archiving a run.
- `contractExample`, the generic [AnalysisProfile fixture](../Tests/HDXLVoiceProcessingTests/Fixtures/profile-v1.json).
  Its invented fixture algorithm exists solely to exercise serialization.
  `CPPConfiguration` and `CPPSConfiguration` appear inside their profiles.
  `feedbackControls` and `contextMetrics` describe the personal policy layer.

[Personal calibration](Calibration.md) distinguishes production instructions
from listening labels. [Personal targets](PersonalTargets.md) use the lower
median of eligible observations per take and check context, coverage and
held-out groups. A rolling frame mean cannot replace that statistic. Preserve
the reason for a refused activation. [Feedback](PersonalTargetFeedback.md)
requires an accepted target and fresh compatible evidence. Its persistence
and cooldown settings control presentation.

## Release evidence

Read the family label together with its scope and the linked failure cases.
The [reference routes](../Tools/Reference/ROUTES.md) separate independent
calculations from the native examples. Praat comparisons here refer to the
named **7.0.02** recipe. Historical 6.x parity remains unestablished.

- [CPPS](Evidence/cpps.md) includes an unmasked dropout with a passing mean
  and a failing frame. [HNR](HNR.md) retains single-impulse disagreements.
  [YIN](Evidence/yin.md) and [SWIPE′](Evidence/swipe-prime.md) include cases
  where agreement with an implementation coexists with a gross pitch error.
- The [partition and precision procedure](Evidence/algorithm-equivalence.md)
  covers macOS and iOS Simulator on arm64. It compares identical inputs
  across delivery schedules and precision, with separate spectral bounds.
  Read the actual shard receipts for the revision under review. A build,
  missing shard or timed-out worker supplies no measured comparison.
  [Watch coverage](WatchFeasibility.md) is narrower. Physical routes, energy,
  heat and sustained on-device behavior are [pending physical validation](https://github.com/plx/hdxl-voice-processing/issues/74).
- For [#25 workloads](Evidence/voice-algorithm-catalog.json) use the operation
  plus a recorded case ID and the corresponding
  [#18 instrumentation](Instrumentation.md). Separate preparation, prepared
  runs, allocation counting, diagnostics and exports. For example the
  [hosted CPPS checkpoint](Evidence/voice-algorithm-benchmarks.md) includes
  the exact `cpps.interval` digest. For six seconds of Float64 at 16 kHz
  (1,000-sample analysis window at 10 kHz, 2 ms hop), the arm64 macOS 27.0.1
  runner recorded p99 preparation of 5.770 ms and p99 run time of 15.872 s
  with a maximum of zero measured prepared-run mallocs. That historical run
  used a three-second all-eligible rolling statistic. Check the later
  [worker distributions and missed deadlines](Evidence/worker-performance.md)
  before drawing timing conclusions. Neither result predicts another device.

The [shared schedule](../Tools/Scheduling/README.md) postdates the algorithm
catalog. The registry's `scheduleRegistration` binds its 24 Run IDs to
the source files and the two workload manifest hashes from the local
[timing and allocation checks for #290](https://github.com/plx/hdxl-voice-processing/pull/290)
at `3db5c2f2cf5d4a08cd37ba447ff05756d1a12277`. The registration sources
are unchanged. This records case membership only. After a registration
change, compare both fresh manifests and the independent expected cases
before revising these pins.


## Verify or propose a revision

Use the [pinned toolchain](../Configuration/build.json) at the repository
root. The Python gate is offline. The Swift test uses the package fixtures,
without a microphone, engine, UI or network service. For a release, also
check the public symbol graph. This example targets the arm64 macOS build.

```sh
swift test --filter measurementDossierMatchesNativeProfiles
python3 Tools/ProfileDossier/report.py
python3 -m unittest discover -s Tools/Tests -p test_measurement_dossier.py

candidate=$(mktemp -d .build/dossier.XXXXXXXX)
products=$(swift build --show-bin-path)
xcrun swift-symbolgraph-extract -module-name HDXLVoiceProcessing \
  -minimum-access-level public -target arm64-apple-macosx27.0 \
  -sdk "$(xcrun --sdk macosx --show-sdk-path)" \
  -I "$products" -I "$products/Modules" -output-dir "$candidate"
python3 Tools/ProfileDossier/report.py \
  --symbols "$candidate/HDXLVoiceProcessing.symbols.json"
```

Provide a fresh symbol graph inside the checkout using a repository-relative
path without parent traversal or symlinks. The two import directories cover
SwiftPM layouts with flat and nested module output.

Edit [family metadata](Profiles/registry-v1.json) and the
[Swift examples](../Tests/HDXLVoiceProcessingTests/MeasurementDossierTests.swift)
together. For a deliberate profile change, set `HDXL_PRINT_PROFILE_RECIPES=1`
on the filtered test and inspect the JSON between the native recipe markers.
A difference fails the comparison. Review the candidate in a fresh directory
under `.build` before replacing the metadata. Recheck the reference and
version implications independently. The witness export supplies no golden
measurements for algorithm validation.

Each registry variant also pins `recipeSHA256`, a checksum of that complete
recipe object. It distinguishes settings with a common algorithm name. It
covers the output contract and any upstream link in addition to the Swift
profile. To inspect a proposed recipe, supply its parsed JSON object to
`recipe_hash` in [the reader](../Tools/ProfileDossier/report.py). This uses
Python's sorted compact JSON with literal UTF-8 and finite numbers. Change
a pin only after reviewing the affected settings and claims.

After review, run `python3 Tools/ProfileDossier/report.py --markdown` to
print a Markdown candidate. Review the diff against [the register](Profiles/README.md)
and rerun both gates. The default Python command checks the tracked bytes and
the public configuration names in source. The compiled check also verifies
exported enum cases, named types, identity parameters and return types. Neither check
can determine whether a prose interpretation is scientifically justified.

Measure the reader separately from Swift compilation, native export and
symbol extraction. This example times repeated validation and rendering of
the committed inputs in a warmed Python process, including file reads.

```sh
python3 -m timeit -r 7 -n 10 -s 'from Tools.ProfileDossier import report' 'report.render()'
```

For attribution, `HDXL_PROFILE_SIGNPOSTS=1` on the filtered Swift test
enables one outer `ReferenceValidation` interval for construction, fixture
checks and encoding. It excludes the tracked-file comparison. No sample
events or PCM payloads are added.
