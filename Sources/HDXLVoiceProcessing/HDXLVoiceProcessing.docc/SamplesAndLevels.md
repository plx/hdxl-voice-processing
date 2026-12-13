# Choose input, levels and coverage

Establish which samples arrived and which ones answer the question before measuring a voice.

For each entry, open **Profiles** to find the exact versioned settings, units,
upstream identities, timing, limits and tolerances. Recipe names below identify
worked examples within that family. The last link names a performance workload.
Keep the full identity of your configuration when departing from an example.

## Window and sample grid

Use ``PCMFramer`` on a finite Float or Double mono stream. A hop advances
the integer start by a fixed count. Window weights multiply successive
samples. Specify the entire physical length of a Gaussian and distinguish
periodic coefficients from symmetric ones. A 512-sample window at 16 kHz
spans 32 ms even when starts are only 10 ms apart.

Choose how to handle a short tail explicitly. An unavailable tail retains
the reason. A discard policy drops the partial window. Begin a new grid
after a discontinuity.

**Registered recipes** `grid`, `hamming-periodic`, `hamming-symmetric`, `hann-periodic`, `hann-symmetric`, `praat-burg-gaussian-physical`, `praat-gaussian-2-physical`, `rectangular`.

[Profiles](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Profiles/README.md#framing) · [Source](https://github.com/plx/hdxl-voice-processing/blob/main/Sources/HDXLVoiceProcessing/Framing/PCMFramer.swift) · [Method](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Framing.md) · [Tests](https://github.com/plx/hdxl-voice-processing/blob/main/Tests/HDXLVoiceProcessingTests/FramingTests.swift) · [Evidence](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Evidence/framing.md) · [`Kernel.windowInPlace`](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Evidence/voice-algorithm-catalog.json)

## Resampling and pre-emphasis

Use ``PreparedIntervalConditioner`` when a reference measurement needs the complete
region. For incremental work, ``PreparedPreviewConditioner`` uses a different
filter with finite lookahead. Match the source precision (Float or Double)
and declare both rates and the bandwidth actually present. The 16 to 10 kHz
examples require input through 5 kHz.

Resampling changes the grid. Optional pre-emphasis subtracts a scaled
preceding sample and adds history to the dependency. Keep the original
clock, edge support and gain convention. Upsampling cannot create missing
bandwidth.

**Registered recipes** `interval`, `preview`.

[Profiles](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Profiles/README.md#conditioning) · [Source](https://github.com/plx/hdxl-voice-processing/blob/main/Sources/HDXLVoiceProcessing/Conditioning/PreparedIntervalConditioner.swift) · [Method](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Conditioning.md) · [Tests](https://github.com/plx/hdxl-voice-processing/blob/main/Tests/HDXLVoiceProcessingTests/ConditioningReferenceTests.swift) · [Evidence](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Evidence/conditioning.md) · [`Kernel.resample`](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Evidence/voice-algorithm-catalog.json)

## Digital levels and K-weighted energy

Use ``PreparedLevelAnalyzer`` for digital amplitude and clipping. This worker
accumulates in Double for both Float and Double PCM. Per window, RMS is
the square root of mean squared amplitude. Peak uses absolute magnitude.
Crest compares peak with RMS. Clipping counts samples at or beyond full
scale. A clipped window may still provide an estimate with a warning.

Level in dBFS is 20 log₁₀ of RMS relative to unit peak. Digital silence has
zero RMS and no finite level. A change in recording gain can move dBFS with
no change in the speaker. Sound pressure in dB SPL requires acoustic
calibration. K-weighting adds filter history and warmup before energy is
eligible. Report the weighted energy separately from perceived loudness.

**Recorded scalars** `clippingFraction` (`fraction`, `percent`), `crestFactor` (`decibelsRatio`, `dimensionless`), `kWeightedEnergy` (`normalizedSquaredAmplitude`), `levelDBFS` (`decibelsFullScale`), `meanSquare` (`normalizedSquaredAmplitude`), `peakAmplitude` (`normalizedAmplitude`), `rms` (`normalizedAmplitude`).

**Registered recipes** `direct`, `example`, `weighted`.

[Profiles](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Profiles/README.md#levels) · [Source](https://github.com/plx/hdxl-voice-processing/blob/main/Sources/HDXLVoiceProcessing/Levels/PreparedLevelAnalyzer.swift) · [Method](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/DigitalLevels.md) · [Tests](https://github.com/plx/hdxl-voice-processing/blob/main/Tests/HDXLVoiceProcessingTests/LevelReferenceTests.swift) · [Evidence](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Evidence/levels.md) · [`Level.Analyze`](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Evidence/voice-algorithm-catalog.json)

## Annotation and population masks

Resolve annotations with ``MaskPlan`` on the original integer sample
clock. Choose how the sources combine and which tags veto inclusion.
A rejection within a source wins over a positive vote. When a source is
required, absence of its vote cannot establish inclusion from that source.

Keep missing acquisition, acquired but excluded samples and eligible
support separate. Masks describe populations without joining their audio.
A voice-only summary needs an appropriate label source and its provenance.

**Registered recipes** `annotation`.

[Profiles](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Profiles/README.md#selection) · [Source](https://github.com/plx/hdxl-voice-processing/blob/main/Sources/HDXLVoiceProcessing/Masks/MaskContracts.swift) · [Method](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Masks.md) · [Tests](https://github.com/plx/hdxl-voice-processing/blob/main/Tests/HDXLVoiceProcessingTests/MaskTimelineTests.swift) · [Evidence](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Evidence/masks.md) · [`Mask.Run`](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Evidence/voice-algorithm-catalog.json)

## Energy eligibility

Use ``PreparedEnergyEligibility`` to select windows by RMS level in dBFS. The detector
uses disjoint windows with Double arithmetic on Float or Double input.
In the registered example two qualifying windows turn it on and three
below the lower threshold turn it off. A 160-sample decision window at
16 kHz lasts 10 ms.

Keep the initial ineligible state through warmup. Changes begin at the
confirming window. A partial tail lacks support. Noise can exceed the
threshold, so this decision cannot establish voicing.

**Registered recipes** `gate`.

[Profiles](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Profiles/README.md#energy) · [Source](https://github.com/plx/hdxl-voice-processing/blob/main/Sources/HDXLVoiceProcessing/Masks/EnergyEligibility.swift) · [Method](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Masks.md) · [Tests](https://github.com/plx/hdxl-voice-processing/blob/main/Tests/HDXLVoiceProcessingTests/EnergyEligibilityTests.swift) · [Evidence](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Evidence/masks.md) · [`Mask.Run`](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Evidence/voice-algorithm-catalog.json)

## Temporal flatness activity

Use ``PreparedLTSFDetector`` to study temporal spectral flatness over a complete
interval. The detector can also use intensity relative to a global maximum
and postprocess short runs. Float samples are promoted to Double. Its
centered grid, frequency range and short and long histories all matter.

Keep the final source boundaries and supported frequency bins. A short,
degenerate or out-of-band grid can prevent a decision. Activity cannot
supply a voice-only annotation by itself.

**Registered recipes** `flatness`.

[Profiles](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Profiles/README.md#activity) · [Source](https://github.com/plx/hdxl-voice-processing/blob/main/Sources/HDXLVoiceProcessing/Masks/PreparedLTSFDetector.swift) · [Method](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Masks.md) · [Tests](https://github.com/plx/hdxl-voice-processing/blob/main/Tests/HDXLVoiceProcessingTests/LTSFReferenceTests.swift) · [Evidence](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Evidence/masks.md) · [`Mask.Run`](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Evidence/voice-algorithm-catalog.json)

## Shared PCM schedule

Use ``PreparedAnalysisSchedule`` to share one input between levels, pitch, prominence
and HNR. Select a channel or an arithmetic mean. Each enabled estimator
must accept the same source rate and Float or Double precision. A whole-interval recipe requires a declared complete interval.

Compare frame centers on the source clock. Different hops, support,
lookahead and batching make arrival order a poor alignment rule. A gap
resets continuity. Preserve unavailable slots and coverage as well as
each algorithm’s own identity.

**Recorded scalars** `clippingFraction` (`fraction`), `cpp` (`decibelsRatio`), `cpps` (`decibelsRatio`), `crestFactor` (`dimensionless`), `fundamentalFrequency` (`hertz`), `harmonicToNoiseRatio` (`decibelsRatio`), `kWeightedEnergy` (`normalizedSquaredAmplitude`), `levelDBFS` (`decibelsFullScale`), `meanSquare` (`normalizedSquaredAmplitude`), `peakAmplitude` (`normalizedAmplitude`), `rms` (`normalizedAmplitude`).

**Registered recipes** `shared`.

[Profiles](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Profiles/README.md#schedule) · [Source](https://github.com/plx/hdxl-voice-processing/blob/main/Sources/HDXLVoiceProcessing/Scheduling/PreparedAnalysisSchedule.swift) · [Method](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/SharedScheduling.md) · [Tests](https://github.com/plx/hdxl-voice-processing/blob/main/Tests/HDXLVoiceProcessingTests/AnalysisScheduleProcessingTests.swift) · [Evidence](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Evidence/scheduling.md) · [`Schedule.Run`](https://github.com/plx/hdxl-voice-processing/blob/main/Benchmarks/Benchmarks/ScheduleBenchmarks/ScheduleBenchmarks.swift)
