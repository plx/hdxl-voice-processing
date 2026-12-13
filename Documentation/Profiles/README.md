# Measurement register v1

24 families · 70 exact recipes · 32 implemented scalar kinds. Start with the [interpretation and release guide](../MeasurementProfiles.md). The [registry](registry-v1.json) describes the methods. The [native export](recipes-v1.json) gives complete settings, digests, result records and the accepted unit vocabulary. Each example fixes one choice of parameters. Use the full identity to compare runs.

**Reference** identifies a bounded external comparison on the stated inputs. **Defined** identifies a package equation, product or aggregation with direct checks. **Limited** flags a discrepancy or narrower comparison. **Exploratory** flags extra interpretation risk even with numerical agreement. The scope follows each entry. A reference match for one stage cannot certify its inputs or downstream use.

The evidence links give the reference revisions, error rules and tested environments. See [platform and replay coverage](../Evidence/algorithm-equivalence.md) for the composition tests. Physical validation is [pending #74](https://github.com/plx/hdxl-voice-processing/issues/74). Each workload is a related benchmark operation or kernel prefix. The adjacent names are [diagnostic stages](../Instrumentation.md). Fixture counts describe inventory, including negative inputs. Hex prefixes identify fixture file contents or native profiles as labeled.

Family | Review scope | Public settings and adapters
--- | --- | ---
[Window and sample grid](#framing) | Defined | `FramingConfiguration`, `WindowSpecification`
[Fourier transform and one-sided spectrum](#fourier) | Defined | `FourierConfiguration`, `SpectrumConfiguration`
[Spectrogram, rolling products and long-term spectrum](#spectra) | Defined | `SpectralProductConfiguration`, `SpectrogramLayout`
[Spectral shape](#shape) | Defined | `SpectralShapeProfile`
[Resampling and pre-emphasis](#conditioning) | Limited | `ConditioningConfiguration`
[Digital levels and K-weighted energy](#levels) | Defined | `LevelConfiguration`
[Annotation and population masks](#selection) | Defined | `MaskProvenance`
[Energy eligibility](#energy) | Defined | `EnergyEligibilityConfiguration`
[Temporal flatness activity](#activity) | Limited | `LTSFConfiguration`
[Power cepstrum and cepstrogram](#cepstrum) | Reference | `CepstrogramConfiguration`, `PowerCepstrumConfiguration`, `SpectralProductConfiguration`
[Cepstral peak prominence](#cpp) | Limited | `CPPProfile`
[Smoothed cepstral peak prominence](#cpps) | Limited | `CPPSProfile`
[CPPS region and rolling statistics](#cpps-summary) | Defined | `CPPSStatisticProfile`
[YIN and continuity tracking](#yin) | Limited | `YINConfiguration`, `YINProfile`, `YINTrackerConfiguration`
[SWIPE-prime pitch](#swipe) | Limited | `SWIPEPrimeConfiguration`
[Harmonics-to-noise ratio](#hnr) | Limited | `HNRConfiguration`
[HNR selection and summaries](#hnr-summary) | Defined | `HNRStatisticProfile`
[Acoustic landmarks and cycle evidence](#pulses) | Limited | `PulseConfiguration`, `PulseF0Contour`
[Period perturbation](#jitter) | Exploratory | `JitterConfiguration`
[Cycle amplitude perturbation](#shimmer) | Exploratory | `ShimmerConfiguration`
[Burg resonances and bandwidths](#formants) | Limited | `BurgFormantProfile`, `SessionArchiveProfile`
[Raw H1−H2](#harmonics) | Exploratory | `HarmonicFitProfile`
[Measured-formant H1\*−H2\*](#correction) | Exploratory | `HarmonicCorrectionProfile`
[Shared PCM schedule](#schedule) | Defined | `AnalysisScheduleProfile`

## Reading an outcome

An `available` estimate keeps its raw value, optional algorithm confidence and any warnings (`clipping`, `exploratoryApplicability`, `lowConfidence`, `partialCoverage`). An `unavailable` result carries a reason (`insufficientData`, `silence`, `clipping`, `unsupportedRange`, `inapplicableTask`, `lowConfidence`, `invalidInput`, `discontinuity`, `analysisFailure`, `cancelled`, `missingAcquisition`, `excluded`, `stale`). Retain status, timing, included samples and profile together. The absent part of an interval contributes no artificial zero.

The generic contract also admits `calibratedSPL`, `spectralKurtosis`, `spectralSkewness`. No estimator ships for those kinds. The descriptor lists below use the units of the named recipes. A profile may declare an output that is inapplicable in a given mode. The native `acceptedUnits` map also includes allowed representations outside these examples. A fraction of 0.02 is 2 percent.

## Example on the sample clock

The [native results](recipes-v1.json) use `levels.example` over samples [0, 8) in separate streams for the impulse and silence in the [8 kHz rectangular fixture](../../Tests/HDXLVoiceProcessingTests/Fixtures/Reference/primitives.json). Eight included samples give a 1 ms window and 0.5 ms effective delay. The profile SHA-256 is `0ad09273fff5d0e24d8404cf6696e58cf972870870b3fc14fdf42ccd68a81b6f`.

Input | Scalar | Unit | Status | Value or reason
--- | --- | --- | --- | ---
Impulse | `meanSquare` | `normalizedSquaredAmplitude` | `available` | 0.03125
Silence | `rms` | `normalizedAmplitude` | `available` | 0
Silence | `levelDBFS` | `decibelsFullScale` | `unavailable` | silence

<a id="framing"></a>

## Window and sample grid · Defined

Multiply sample n by the declared rectangular, periodic or symmetric Hann/Hamming, Praat Gaussian 2 or Burg Gaussian coefficient (dimensionless). A singleton has weight one. The hop advances the start on an integer grid.

**Input and timing.** Finite mono samples, declared rate and precision. Supply the physical window length, including both halves of a Gaussian. At 16 kHz the 512-sample witness spans 32 ms and its 160-sample hop spans 10 ms. A complete frame needs the last sample.

**Coverage and failure.** Offsets, partial tails, resets and actual acquisition intervals stay visible. Discard and emit-unavailable are distinct tail policies. A gap starts a new grid.

**Evidence and limits.** Require exact integer positions. The seven Gaussian vectors allow 5e−15 absolute error for binary64 coefficient arithmetic. Other windows have their own equation checks. A fixed rounded hop can differ from the requested duration.

[Definition](../Framing.md) · [Evidence](../Evidence/framing.md) · [v1 · 7 cases](../../Tests/HDXLVoiceProcessingTests/Fixtures/Framing/gaussian2.json) (`199390ba80b0`) · [Swift checks](../../Tests/HDXLVoiceProcessingTests/FramingTests.swift) · [`Kernel.windowInPlace`](../Evidence/voice-algorithm-catalog.json) · `FrameAssembly`

Exact recipe | Public type | Profile ID | SHA-256 prefix
--- | --- | --- | ---
[framing.grid](recipes-v1.json#L43) | `FramingConfiguration` | `sample-grid-framing` v1 | `f2ddb2bb018c`
[framing.hamming-periodic](recipes-v1.json#L44) | `WindowSpecification` | `hamming-periodic` v1 | `c8db79eb7cbf`
[framing.hamming-symmetric](recipes-v1.json#L45) | `WindowSpecification` | `hamming-symmetric` v1 | `2cd52992b08b`
[framing.hann-periodic](recipes-v1.json#L46) | `WindowSpecification` | `hann-periodic` v1 | `576417bd3c64`
[framing.hann-symmetric](recipes-v1.json#L47) | `WindowSpecification` | `hann-symmetric` v1 | `a166472eab0f`
[framing.praat-burg-gaussian-physical](recipes-v1.json#L48) | `WindowSpecification` | `praat-burg-gaussian-physical` v1 | `ee018e69bb4e`
[framing.praat-gaussian-2-physical](recipes-v1.json#L49) | `WindowSpecification` | `praat-gaussian-2-physical` v1 | `bbbc70daffae`
[framing.rectangular](recipes-v1.json#L50) | `WindowSpecification` | `rectangular` v1 | `2d53f25a0de1`

<a id="fourier"></a>

## Fourier transform and one-sided spectrum · Defined

Use a negative-exponent unscaled forward transform and a 1/N inverse. For real one-sided energy, combine conjugate pairs once. DC and Nyquist are singletons. The window and transform length determine the power normalization. The unscaled coefficients are in input amplitude units.

**Input and timing.** The transform accepts powers of two from 2 through 4,194,304 at the stated sample rate. The example uses 512 real samples at 16 kHz. One observed window suffices, with no future frames. Explicit padding changes the grid spacing.

**Coverage and failure.** Retain the input precision. Reject unsupported lengths, nonfinite data and inconsistent inverse endpoints. A valid zero coefficient is data.

**Evidence and limits.** The component bounds scale with input L2 norm and log₂ N for butterfly rounding, with an additional 1/N on inverse. The 192 oracle cases cover 22 lengths. The direct-sum checks and round-trip checks answer different questions.

[Definition](../FourierTransforms.md) · [Evidence](../Evidence/fourier.md) · [v1 · 192 cases](../../Tests/HDXLVoiceProcessingTests/Fixtures/Fourier/oracles.json) (`89f89706746f`) · [Swift checks](../../Tests/HDXLVoiceProcessingTests/FourierTests.swift) · [`Kernel.fftForward`](../Evidence/voice-algorithm-catalog.json) · `FFT`

Exact recipe | Public type | Profile ID | SHA-256 prefix
--- | --- | --- | ---
[fourier.fft](recipes-v1.json#L41) | `FourierConfiguration` | `fourier-negative-forward-inverse-over-n` v1 | `849aad4e9dc5`
[fourier.power](recipes-v1.json#L42) | `SpectrumConfiguration` | `one-sided-window-spectrum` v1 | `1e886a3da3f1`

<a id="spectra"></a>

## Spectrogram, rolling products and long-term spectrum · Defined

Average one-sided linear bin power in FS² using equal-frame or newly covered sample weights. The 512-point, 16 kHz witness has 31.25 Hz bin spacing. Density divides by spacing to give FS²/Hz. Log display also needs a positive power reference.

**Input and timing.** Use one complete window at a time up to the smaller of source bandwidth and Nyquist. The power-cepstrogram variant uses the separate quefrency grid and support below. History capacity controls retention, without adding estimator lookahead.

**Coverage and failure.** Selection is explicit. Report weight, included rows, gaps, partial columns and eviction. An empty reduction has no numeric vector. Above-band queries return unsupportedRange. Maximum and mean display columns cannot substitute for the measurement.

**Evidence and limits.** The primitive fixture anchors transform scaling. The product tests check energy conservation to 1e−12 in their analytic case. The platform comparison bounds Float32 error per bin relative to the row peak, including an underflow term.

[Definition](../SpectralProducts.md) · [Evidence](../../Tools/SpectralProducts/README.md) · [v1 · 6 vectors](../../Tests/HDXLVoiceProcessingTests/Fixtures/Reference/primitives.json) (`df7debb58ba1`) · [Swift checks](../../Tests/HDXLVoiceProcessingTests/SpectralProductTests.swift) · [`SpectralProducts.LTAS`](../Evidence/voice-algorithm-catalog.json) · `Spectrogram`, `LongTermSpectrum`, `SpectralRetention`, `SpectralExport`

Exact recipe | Public type | Profile ID | SHA-256 prefix
--- | --- | --- | ---
[spectra.columns](recipes-v1.json#L74) | `SpectralProductConfiguration` | `bounded-one-sided-spectral-products` v1 | `2517e182ad78`
[spectra.duration](recipes-v1.json#L75) | `SpectrogramLayout` | `bounded-one-sided-spectral-products` v1 | `16a6e02b0de0`
[spectra.frames](recipes-v1.json#L76) | `SpectrogramLayout` | `bounded-one-sided-spectral-products` v1 | `2517e182ad78`

<a id="shape"></a>

## Spectral shape · Defined

Centroid and spread are the weighted mean and population deviation of frequency. Flatness compares geometric and arithmetic means. Roll-off locates cumulative mass. The band ratio uses 10 log₁₀ of a linear power quotient with cell overlap. Fit slope in dB against Hz or log₂ Hz.

**Input and timing.** One complete frame or a nonempty long-term spectrum. Use power or bin RMS weights and the declared DC, fit band, regression weight, relative floor and 0.85 roll-off settings. The examples require three fit bins and inherit their upstream grid and timing.

**Coverage and failure.** Keep zero spread for a single line distinct from absent mass. Missing band support, zero denominators and degenerate fits can invalidate individual outputs. A configured floor affects log operations. Do not extrapolate to missing bandwidth.

**Evidence and limits.** Analytic lines, fractional band cells and known slopes check the definitions. The cross-platform Float32 limits include 0.001 dB/octave for the slope and 0.05 dB for the ratio because small power errors propagate through logs. Roll-off and status must match exactly.

**Descriptors.** `spectralBandEnergyRatio` (`decibelsRatio`), `spectralCentroid` (`hertz`), `spectralFlatness` (`dimensionless`), `spectralRollOff` (`hertz`), `spectralSlope` (`decibelsPerHertz`, `decibelsPerOctave`), `spectralSpread` (`hertz`).

[Definition](../SpectralShape.md) · [Evidence](../Evidence/algorithm-equivalence.md) · [analytic test inputs](../../Tests/HDXLVoiceProcessingTests/SpectralShapeTests.swift) (`5e24757420e6`) · [Swift checks](../../Tests/HDXLVoiceProcessingTests/SpectralShapeTests.swift) · [`SpectralShape.SharedFrame`](../Evidence/voice-algorithm-catalog.json) · `SpectralShape`

Exact recipe | Public type | Profile ID | SHA-256 prefix
--- | --- | --- | ---
[shape.frame](recipes-v1.json#L70) + [spectra.frames](recipes-v1.json#L76) | `SpectralShapeProfile` | `spectral-shape-frame-power` v1 | `f1abf44512c3`
[shape.longTermSpectrum](recipes-v1.json#L71) + [spectra.duration](recipes-v1.json#L75) | `SpectralShapeProfile` | `spectral-shape-longTermSpectrum-binRMSMagnitude` v1 | `836621f398ed`

<a id="conditioning"></a>

## Resampling and pre-emphasis · Limited

Convert the source grid without peak normalization. The interval path uses Praat-style interpolation. Preview uses a Blackman polyphase FIR. Optional pre-emphasis subtracts the preceding unfiltered resampled sample scaled by exp(−2π f / rate).

**Input and timing.** Declare finite mono precision, source and target rates and available bandwidth. The 16 to 10 kHz witnesses require 5 kHz input bandwidth. Full-interval output depends on the entire region. Preview exposes FIR lookahead and preceding-sample support.

**Coverage and failure.** Carry boundary extension and actual source timing into downstream validity. Reject insufficient bandwidth or incompatible clocks. Distinct filter methods and gain policies must keep separate identities.

**Evidence and limits.** The 184-case comparison uses Praat 7.0.02 resampling with an independent raw gain equation. Maximum budget fractions were 0.017529 Float and 0.021067 Double. Long cases use selected positions. Preview is checked against direct convolution. Praat menu peak scaling is excluded.

[Definition](../Conditioning.md) · [Evidence](../Evidence/conditioning.md) · [v1 · 184 cases](../../Tests/HDXLVoiceProcessingTests/Fixtures/Conditioning/praat.json) (`feb8bafe6d2a`) · [Swift checks](../../Tests/HDXLVoiceProcessingTests/ConditioningReferenceTests.swift) · [`Kernel.resample`](../Evidence/voice-algorithm-catalog.json) · `Resample`, `PreEmphasis`

Exact recipe | Public type | Profile ID | SHA-256 prefix
--- | --- | --- | ---
[conditioning.interval](recipes-v1.json#L18) | `ConditioningConfiguration` | `praat7-whole-interval-conditioning` v1 | `371d86e6f9d3`
[conditioning.preview](recipes-v1.json#L19) | `ConditioningConfiguration` | `blackman-polyphase-preview-conditioning` v1 | `528066d885c7`

<a id="levels"></a>

## Digital levels and K-weighted energy · Defined

From rectangular windows compute mean square, its square root, peak absolute amplitude, peak/RMS, 20 log₁₀ RMS relative to unit peak and the fraction at or beyond unit magnitude. The optional BS.1770-5 filter precedes weighted mean square.

**Input and timing.** Use finite selected mono PCM at the declared rate and full-scale convention. One complete window suffices for direct levels. The weighted example uses a 400-sample window, 160-sample hop and 480-sample warm-up at 16 kHz. On a fresh grid its first complete eligible weighted window covers [480, 880). The causal filter has history and frequency-dependent phase delay.

**Coverage and failure.** Silence has zero RMS. Its scalar dBFS result is unavailable. Clipping can accompany a finite estimate. A disabled weighted channel yields inapplicableTask when requested as a scalar. Reset filter history on gaps. No microphone calibration is inferred.

**Evidence and limits.** Closed-form vectors check raw energy. The 240 weighted cases span ten rates. Independent high-precision filtering bounds coefficient error at 2e−12 and normalized mean square at 2e−9. Largest observed mean-square error was 5.4576e−12. These are digital quantities.

**Descriptors.** `clippingFraction` (`fraction`, `percent`), `crestFactor` (`decibelsRatio`, `dimensionless`), `kWeightedEnergy` (`normalizedSquaredAmplitude`), `levelDBFS` (`decibelsFullScale`), `meanSquare` (`normalizedSquaredAmplitude`), `peakAmplitude` (`normalizedAmplitude`), `rms` (`normalizedAmplitude`).

[Definition](../DigitalLevels.md) · [Evidence](../Evidence/levels.md) · [v1 · 240 cases](../../Tests/HDXLVoiceProcessingTests/Fixtures/Levels/k-weighting.json) (`3e85291e5662`) · [Swift checks](../../Tests/HDXLVoiceProcessingTests/LevelReferenceTests.swift) · [`Level.Analyze`](../Evidence/voice-algorithm-catalog.json) · `LevelEnergy`, `KWeighting`

Exact recipe | Public type | Profile ID | SHA-256 prefix
--- | --- | --- | ---
[levels.direct](recipes-v1.json#L62) | `LevelConfiguration` | `digital-level-windows` v1 | `c51160956d8c`
[levels.example](recipes-v1.json#L63) | `LevelConfiguration` | `digital-level-windows` v1 | `0ad09273fff5`
[levels.weighted](recipes-v1.json#L64) | `LevelConfiguration` | `digital-level-windows` v1 | `16141b78826c`

<a id="selection"></a>

## Annotation and population masks · Defined

Resolve sample intervals using explicit selection sources and all/any combination. Within a source, rejection takes precedence over positive votes. Independent tags can veto selection.

**Input and timing.** Use the same acquisition epoch, sample rate and half-open source interval as the consumer. Retain source identities, model version where applicable, and effective delay. The resolver adds no audio classifier.

**Coverage and failure.** Missing acquisition is always ineligible. No selected sources means all acquired samples subject to vetoes. With a selected source, absent votes cannot establish inclusion. Count excluded, missing and eligible support separately.

**Evidence and limits.** Hand-worked overlaps and boundary tests require exact integer counts and decisions. Different masks define different populations. A selected mean can rise simply because quiet or unvoiced material was removed.

[Definition](../Masks.md) · [Evidence](../Evidence/masks.md) · [analytic test inputs](../../Tests/HDXLVoiceProcessingTests/MaskTimelineTests.swift) (`b13f0c535663`) · [Swift checks](../../Tests/HDXLVoiceProcessingTests/MaskTimelineTests.swift) · [`Mask.Run`](../Evidence/voice-algorithm-catalog.json) · `MaskIntervals`, `MaskResolution`, `MaskRouting`

Exact recipe | Public type | Profile ID | SHA-256 prefix
--- | --- | --- | ---
[selection.annotation](recipes-v1.json#L69) | `MaskProvenance` | `example-annotation` v1 | `88157ce084b3`

<a id="energy"></a>

## Energy eligibility · Defined

Use the rectangular RMS level relative to unit peak. The example turns on after two windows at or above −40 dBFS and off after three strictly below −45 dBFS.

**Input and timing.** One disjoint 160-sample window at 16 kHz gives a 10 ms decision delay. Confirmation needs consecutive qualifying windows. The detector is causal and operates on the selected mono channel.

**Coverage and failure.** Start ineligible and change state on the confirming window. A partial tail is insufficient. No retroactive selection. A loud noise can pass the level gate without being speech or voiced.

**Evidence and limits.** Threshold equality, interrupted runs, precision, gaps and resets are discrete tests. Exact decisions protect the population denominator. The two thresholds are engineering settings for this example.

[Definition](../Masks.md) · [Evidence](../Evidence/masks.md) · [analytic test inputs](../../Tests/HDXLVoiceProcessingTests/EnergyEligibilityTests.swift) (`1fbb4ea0111c`) · [Swift checks](../../Tests/HDXLVoiceProcessingTests/EnergyEligibilityTests.swift) · [`Mask.Run`](../Evidence/voice-algorithm-catalog.json) · `EnergyEligibility`

Exact recipe | Public type | Profile ID | SHA-256 prefix
--- | --- | --- | ---
[energy.gate](recipes-v1.json#L38) | `EnergyEligibilityConfiguration` | `absolute-rms-eligibility-confirmed-windows` v1 | `3b54b7503932`

<a id="activity"></a>

## Temporal flatness activity · Limited

Compare temporal spectral flatness to a strict threshold, optionally combined with relative intensity and short-interval cleanup. The example uses −10 for flatness and −35 dB for relative intensity.

**Input and timing.** Supply a complete finite interval with the required band. The 16 kHz example requests 70–6000 Hz, a 10 ms hop, a 20 ms physical Hann window and 100/300 ms history. The centered grid and global maximum require finalization.

**Coverage and failure.** Use the effective bin bounds and rounded source boundaries. Unsupported short or degenerate grids and reference failures stay separate. Activity alone cannot supply the external voice-only label.

**Evidence and limits.** The 35 supported Praat 7.0.02 cases require exact source boundaries. Flatness allows 1e−8 absolute plus 1e−10 relative error for its log operations. Maximum observed budget use was 0.009483. Three pinned negative probes remain characterization only.

[Definition](../Masks.md) · [Evidence](../Evidence/masks.md) · [v1 · 35 cases](../../Tests/HDXLVoiceProcessingTests/Fixtures/Masks/manifest.json) (`6abf62964d6d`) · [Swift checks](../../Tests/HDXLVoiceProcessingTests/LTSFReferenceTests.swift) · [`Mask.Run`](../Evidence/voice-algorithm-catalog.json) · `SpeechActivity`

Exact recipe | Public type | Profile ID | SHA-256 prefix
--- | --- | --- | ---
[activity.flatness](recipes-v1.json#L13) | `LTSFConfiguration` | `praat-7.0.02-ltsf-supported-domain` v1 | `b7b394ecdf2b`

<a id="cepstrum"></a>

## Power cepstrum and cepstrogram · Reference

Remove the frame mean, apply Gaussian 2 and transform. Form natural log spectral power and square the rate-scaled inverse to obtain power in s⁻² on the quefrency axis. Preserve the signed stage separately.

**Input and timing.** With a 60 Hz construction floor the example uses 1,000 samples at 10 kHz, a 1,024-point FFT and 513 output bins. Require 5 kHz bandwidth. PCM recipes add 50 Hz pre-emphasis and 2 ms steps. Preview and whole conditioning have different support.

**Coverage and failure.** Retain undefined bins, partial prefixes and true timing. Zero input can have zero Nyquist power and undefined downstream values. An unobserved suffix contributes no energy estimate.

**Evidence and limits.** Praat 7.0.02 and decomposed operations cover 197 selected frames. The 2,898 native stage comparisons used at most 0.521791 of budget with no availability mismatch. Propagate signed error through squaring. The fixture retains 7,182 undefined bins. The reference scope excludes preview filtering.

[Definition](../Cepstrum.md) · [Evidence](../Evidence/cepstrum.md) · [v1 · 41 cases](../../Tests/HDXLVoiceProcessingTests/Fixtures/Cepstrum/manifest.json) (`adfe18b0e025`) · [Swift checks](../../Tests/HDXLVoiceProcessingTests/CepstrumReferenceTests.swift) · [`Cepstrum.Run`](../Evidence/voice-algorithm-catalog.json) · `Cepstrum`, `FFT`

Exact recipe | Public type | Profile ID | SHA-256 prefix
--- | --- | --- | ---
[cepstrum.columns](recipes-v1.json#L14) | `SpectralProductConfiguration` | `finite-fir-preview-cepstrogram` v1 | `9288b8b28ea3`
[cepstrum.frame](recipes-v1.json#L15) | `PowerCepstrumConfiguration` | `praat-7.0.02-power-cepstrum` v1 | `c9fb57cc044c`
[cepstrum.interval](recipes-v1.json#L16) | `CepstrogramConfiguration` | `praat-7.0.02-cepstrogram` v1 | `10f4ca1b5a60`
[cepstrum.preview](recipes-v1.json#L17) | `CepstrogramConfiguration` | `finite-fir-preview-cepstrogram` v1 | `9288b8b28ea3`

<a id="cpp"></a>

## Cepstral peak prominence · Limited

Find a peak of 10 log₁₀(power + 1e−30) and subtract the fitted straight background at that quefrency. Compare no interpolation with parabolic interpolation, least squares with the pinned Robust variant, complete Theil–Sen and complete Siegel.

**Input and timing.** One compatible power frame suffices. Require a supported pitch search and at least three fit points. The published-recipe witness searches 60–330 Hz. On its 10 kHz grid the 0.001–0 s autowindow fits bins 1–512. No extra temporal smoothing.

**Coverage and failure.** Require neither an F0 value nor successful voicing. Propagate the upstream status. Distinguish unsupported fit range from insufficient points. A negative dB residual is meaningful.

**Evidence and limits.** Of 216 inputs, 14 remain unavailable. The other 202 provide 1,414 comparisons. Isolated prominence tolerance is 1e−8 dB to cover numerical fitting error. The 32 randomized Theil exceptions remain visible. Complete medians have separate mathematical checks. Praat 7.0.02 Robust is a distinct estimator.

**Descriptors.** `cpp` (`decibelsRatio`).

[Definition](../CPP.md) · [Evidence](../Evidence/cpp.md) · [v1 · 216 cases](../../Tests/HDXLVoiceProcessingTests/Fixtures/CPP/manifest.json) (`3867b4acb558`) · [Swift checks](../../Tests/HDXLVoiceProcessingTests/CPPReferenceTests.swift) · [`CPP.Run`](../Evidence/voice-algorithm-catalog.json) · `CPP`

Exact recipe | Public type | Profile ID | SHA-256 prefix
--- | --- | --- | ---
[cpp.completeTheilSen-none](recipes-v1.json#L21) | `CPPProfile` | `complete-theil-sen-cpp-praat7-peak` v1 | `a81f90613185`
[cpp.completeTheilSen-parabolic](recipes-v1.json#L22) | `CPPProfile` | `complete-theil-sen-cpp-praat7-peak` v1 | `128df50c2f5d`
[cpp.interval](recipes-v1.json#L23) | `CPPProfile` | `praat-7.0.02-straight-cpp` v1 | `5f01ff326854`
[cpp.leastSquares-none](recipes-v1.json#L24) | `CPPProfile` | `praat-7.0.02-straight-cpp` v1 | `26337754efda`
[cpp.leastSquares-parabolic](recipes-v1.json#L25) | `CPPProfile` | `praat-7.0.02-straight-cpp` v1 | `dfbdb2ba2641`
[cpp.praat7002Robust-none](recipes-v1.json#L26) | `CPPProfile` | `praat-7.0.02-straight-cpp` v1 | `9ed6898ee887`
[cpp.praat7002Robust-parabolic](recipes-v1.json#L27) | `CPPProfile` | `praat-7.0.02-straight-cpp` v1 | `e1ad6a13f8c4`
[cpp.preview](recipes-v1.json#L28) | `CPPProfile` | `praat-7.0.02-straight-cpp` v1 | `56274b700e00`
[cpp.siegelRepeatedMedian-none](recipes-v1.json#L29) | `CPPProfile` | `siegel-repeated-median-cpp-praat7-peak` v1 | `7e24c047097c`
[cpp.siegelRepeatedMedian-parabolic](recipes-v1.json#L30) | `CPPProfile` | `siegel-repeated-median-cpp-praat7-peak` v1 | `ed6bac0750b6`

<a id="cpps"></a>

## Smoothed cepstral peak prominence · Limited

Smooth linear power in time and quefrency, then estimate prominence. The Murton recipe witness uses 10 ms by 1 ms smoothing, 2 ms hops, a 60–330 Hz peak search, a Robust background fit over the 0.001–0 s autowindow and no pretrend. Enabling trend subtraction changes the result and fingerprint.

**Input and timing.** Start with a complete compatible cepstral grid. The 2 ms hop requires an interpolation frame 6 ms ahead in the interior. Normalize by available support at edges. Preview includes filter and delivery dependencies. Whole-interval processing waits for finish.

**Coverage and failure.** Keep pitch tolerance in the identity even where the pinned matrix ignores it. Never smooth across acquisition gaps. Report an incomplete terminal window separately as unavailable. This is the Praat 7.0.02 route, without historical 6.x parity.

**Evidence and limits.** 18 isolated cases use 1e−8 dB fit tolerance. Of 18 PCM cases, 17 pass 12,923 final frame comparisons at 1e−4 dB with upstream conditioning, using ≤0.031161 of budget. The unmasked dropout exceeds a frame budget by 164.036032× despite a passing mean. Report it as failure.

**Descriptors.** `cpps` (`decibelsRatio`).

[Definition](../CPPS.md) · [Evidence](../Evidence/cpps.md) · [v1 · 36 catalog entries](../../Tests/HDXLVoiceProcessingTests/Fixtures/CPPS/manifest.json) (`ff4afbbf0bdd`) · [Swift checks](../../Tests/HDXLVoiceProcessingTests/CPPSReferenceTests.swift) · [`CPPS.Run`](../Evidence/voice-algorithm-catalog.json) · `CPPSSmoothing`, `CPPSFitting`

Exact recipe | Public type | Profile ID | SHA-256 prefix
--- | --- | --- | ---
[cpps.interval](recipes-v1.json#L35) | `CPPSProfile` | `praat-7.0.02-cpps` v1 | `e8a9a59d1989`
[cpps.pretrend](recipes-v1.json#L36) | `CPPSProfile` | `praat-7.0.02-cpps` v1 | `e2e5edbe9557`
[cpps.preview](recipes-v1.json#L37) | `CPPSProfile` | `finite-fir-preview-cpps` v1 | `3734184a6de1`

<a id="cpps-summary"></a>

## CPPS region and rolling statistics · Defined

An equal-frame mean and a mean of regional means weighted by original sample counts have distinct denominators. Rolling queries use an equal-frame window of 1–5 seconds. The per-frame fit has its own recipe.

**Input and timing.** The strict completion mean needs every emitted frame. Start conditioning independently for each selected region. For rolling results require mask coverage through the window and arrival of all dependencies through the query.

**Coverage and failure.** Report eligible, selected, missing, observed and excluded support. Voice-only needs explicit external labels. Old scores expire. A missing or excluded current sample, unavailable latest frame or no valid result since re-entry suppresses the value.

**Evidence and limits.** Require exact sample unions, expiry, status and denominator decisions. Use hand-computed means and the independent PCM cases for upstream accuracy. A passing mean cannot rescue the failed unmasked dropout. Selection changes can mimic acoustic improvement.

**Descriptors.** `cpps` (`decibelsRatio`).

[Definition](../CPPS.md) · [Evidence](../Evidence/cpps.md) · [v1 · 36 catalog entries](../../Tests/HDXLVoiceProcessingTests/Fixtures/CPPS/manifest.json) (`ff4afbbf0bdd`) · [Swift checks](../../Tests/HDXLVoiceProcessingTests/CPPSAggregationTests.swift) · [`CPPS.Run`](../Evidence/voice-algorithm-catalog.json) · `CPPSAggregation`

Exact recipe | Public type | Profile ID | SHA-256 prefix
--- | --- | --- | ---
[cpps-summary.allEligible](recipes-v1.json#L31) | `CPPSStatisticProfile` | `cpps-allEligible-equalFrameMean` v1 | `f3b1d3517eae`
[cpps-summary.customSelection](recipes-v1.json#L32) | `CPPSStatisticProfile` | `cpps-customSelection-rollingFrameMean` v1 | `6cc282c1e7c2`
[cpps-summary.silenceExcluded](recipes-v1.json#L33) | `CPPSStatisticProfile` | `cpps-silenceExcluded-regionDurationWeightedMean` v1 | `e80195f8e35c`
[cpps-summary.voiceOnly](recipes-v1.json#L34) | `CPPSStatisticProfile` | `cpps-voiceOnly-regionDurationWeightedMean` v1 | `66327ed0839f`

<a id="yin"></a>

## YIN and continuity tracking · Limited

Minimize cumulative-mean normalized squared difference. Refine the raw difference period and divide sample rate by period. Scalar and FFT backends share the fixed-time definition. The optional tracker reranks eligible candidates by continuity.

**Input and timing.** Pass unfiltered mono PCM. The estimator uses internal peak normalization and needs W + ceil(rate / floor) + 1. The 16 kHz, 50–700 Hz example requires 641 samples with W = 320. Earliest delivery is half a window after its center. A 160-sample hop sets spacing.

**Coverage and failure.** Distinguish voiced, uncertain with a numeric warning, unvoiced and unavailable. A low-confidence frequency retains its warning. A gap resets tracking. No future neighboring-time refinement or invented pitch across a gap.

**Evidence and limits.** The independent route allows 1e−9 CMND and 0.001 Hz for arithmetic and period refinement. In the published adversarial subset, the missing fundamental gave 8/8 voiced complete frames but 8/9 with the tail. The dominant second produced 8/8 octave errors. Native agreement does not establish the true F0.

**Descriptors.** `fundamentalFrequency` (`hertz`).

[Definition](../YIN.md) · [Evidence](../Evidence/yin.md) · [v1 · 77 cases](../../Tests/HDXLVoiceProcessingTests/Fixtures/YIN/manifest.json) (`1a55146753a6`) · [Swift checks](../../Tests/HDXLVoiceProcessingTests/YINReferenceTests.swift) · [`YIN.Run`](../Evidence/voice-algorithm-catalog.json) · `Pitch`, `PitchTracking`

Exact recipe | Public type | Profile ID | SHA-256 prefix
--- | --- | --- | ---
[yin.fft](recipes-v1.json#L78) | `YINConfiguration` | `hdxl-yin-fixed-time-2002-steps2to5` v1 | `965dead5d6e9`
[yin.matched](recipes-v1.json#L79) | `YINConfiguration` | `hdxl-yin-fixed-time-2002-steps2to5` v1 | `0a19053d364a`
[yin.scalar](recipes-v1.json#L80) | `YINConfiguration` | `hdxl-yin-fixed-time-2002-steps2to5` v1 | `a9d5c9ca1f5f`
[yin.tracked](recipes-v1.json#L81) | `YINProfile` | `yin-estimator-and-optional-tracker` v1 | `62bc8d991ee0`
[yin.tracker](recipes-v1.json#L82) | `YINTrackerConfiguration` | `causal-yin-candidate-continuity` v1 | `47ace377edb5`

<a id="swipe"></a>

## SWIPE-prime pitch · Limited

Blend centered Hann spectra on an ERB grid against prime-harmonic kernels. Choose the maximum signed strength, breaking ties toward lower frequency. The witness tests 96 candidates per octave over 50–700 Hz with threshold 0.2.

**Input and timing.** Use mono PCM, explicit precision and usable spectrum through Nyquist. Wait for the longest observed window, the smallest power of two ≥ 8 × rate / pitch floor. At 16 kHz and 50 Hz it is 4,096 samples or 256 ms. All shorter windows share its center. The intrinsic delay is half the longest support, independent of hop.

**Coverage and failure.** Report strength separately from confidence. Preserve numeric zero or negative strength. Below-threshold estimates can be uncertain. Silence and constant input are unvoiced. Short support and unusable windows remain unavailable.

**Evidence and limits.** Stage checks allow 2e−7 absolute strength and 0.01 Hz after interpolation. On the reference tone the voiced count was 3/3 complete or 3/4 with the tail. Dominant-second and dominant-fifth controls each had 3/3 gross errors. Speech agreement with YIN supplies no ground truth.

**Descriptors.** `fundamentalFrequency` (`hertz`).

[Definition](../SWIPEPrime.md) · [Evidence](../Evidence/swipe-prime.md) · [v1 · 74 cases](../../Tests/HDXLVoiceProcessingTests/Fixtures/SWIPE/manifest.json) (`8a6f33d2ca3c`) · [Swift checks](../../Tests/HDXLVoiceProcessingTests/SWIPEPrimeReferenceTests.swift) · [`SWIPEComparison.SWIPEPrime.Run`](../Evidence/voice-algorithm-catalog.json) · `Pitch`

Exact recipe | Public type | Profile ID | SHA-256 prefix
--- | --- | --- | ---
[swipe.prime](recipes-v1.json#L77) | `SWIPEPrimeConfiguration` | `hdxl-swipe-prime-centered-2008` v1 | `fa936aa38c21`

<a id="hnr"></a>

## Harmonics-to-noise ratio · Limited

Refine positive peaks of autocorrelation (AC) or forward cross-correlation (CC) and use 10 log₁₀(r / (1−r)) for finite periodicity r. Keep reflected peaks and numerical unity separate. An r of 0.5 is 0 dB.

**Input and timing.** Use unfiltered mono PCM. At a 75 Hz floor and 4.5 periods the nominal AC support is 9/75 seconds and CC needs (4.5 + 1)/75 including the forward lag. Each has 10 ms hops. Whole normalization depends on the full interval. Causal analysis uses acquired windows only.

**Coverage and failure.** Silence competition can reject a retained candidate. Low periodicity can carry warnings. No positive peak, short input and a reporting cap have different meanings. ±150 dB are presentation limits. No external pitch is needed.

**Evidence and limits.** Praat 7.0.02 comparisons retain 4,107 agreements and six proved single-impulse disagreements. Use 1e−4 dB in the moderate range, then compare extreme fractions to avoid log amplification near unity. Separate causal evidence covers 312 windows and 12 partial tails.

**Descriptors.** `harmonicToNoiseRatio` (`decibelsRatio`).

[Definition](../HNR.md) · [Evidence](../../Tools/HNR/README.md) · [v1 · 180 catalog entries](../../Tests/HDXLVoiceProcessingTests/Fixtures/HNR/manifest.json) (`9eafa75c88da`) · [Swift checks](../../Tests/HDXLVoiceProcessingTests/HNRContractTests.swift) · [`HNR.Run`](../Evidence/voice-algorithm-catalog.json) · `HNR`, `HNRNormalization`, `HNRCorrelation`, `HNRPeriodSearch`

Exact recipe | Public type | Profile ID | SHA-256 prefix
--- | --- | --- | ---
[hnr.ac-causalWindowMeanRemovedPeak](recipes-v1.json#L56) | `HNRConfiguration` | `hdxl-hnr-ac-causalWindowMeanRemovedPeak` v1 | `32ba235f2250`
[hnr.ac-wholeIntervalMeanRemovedPeak](recipes-v1.json#L57) | `HNRConfiguration` | `hdxl-hnr-ac-wholeIntervalMeanRemovedPeak` v1 | `203cee8e0de2`
[hnr.cc-causalWindowMeanRemovedPeak](recipes-v1.json#L58) | `HNRConfiguration` | `hdxl-hnr-cc-causalWindowMeanRemovedPeak` v1 | `fa4b417ec871`
[hnr.cc-wholeIntervalMeanRemovedPeak](recipes-v1.json#L59) | `HNRConfiguration` | `hdxl-hnr-cc-wholeIntervalMeanRemovedPeak` v1 | `2ddf5f8864c0`

<a id="hnr-summary"></a>

## HNR selection and summaries · Defined

Give available frames equal weight in the ordinary uncapped dB mean. Keep finite-only and reference-capped summaries separate with their own counts.

**Input and timing.** Require the entire normalization dependency inside the selection. Reanalyze each disjoint region independently. Full-region and causal results have different grids, amplitude references and delay.

**Coverage and failure.** All-eligible, silence-excluded, voice-only and custom selections have distinct identities. Voice-only needs external annotations. Rejection preserves the raw frame. Numerical unity or cancellation suppresses the ordinary mean.

**Evidence and limits.** Check membership, denominator and support unions exactly. A loud excluded middle region can suppress quieter frames if the original normalization is reused. The 12 causal cases check normalized amplitude and periodicity within 2e−14 and ordinary dB within 1e−4.

**Descriptors.** `harmonicToNoiseRatio` (`decibelsRatio`).

[Definition](../HNR.md) · [Evidence](../../Tools/HNR/README.md) · [v1 · 12 catalog entries](../../Tests/HDXLVoiceProcessingTests/Fixtures/HNRCausal/manifest.json) (`56384cf26b9d`) · [Swift checks](../../Tests/HDXLVoiceProcessingTests/HNRMaskTests.swift) · [`HNR.Run`](../Evidence/voice-algorithm-catalog.json) · `HNR`, `HNRNormalization`

Exact recipe | Public type | Profile ID | SHA-256 prefix
--- | --- | --- | ---
[hnr-summary.allEligible](recipes-v1.json#L52) | `HNRStatisticProfile` | `hnr-ac-allEligible-frame-mean` v1 | `dfcec56f7c80`
[hnr-summary.customSelection](recipes-v1.json#L53) | `HNRStatisticProfile` | `hnr-ac-customSelection-frame-mean` v1 | `aa35dd33b169`
[hnr-summary.silenceExcluded](recipes-v1.json#L54) | `HNRStatisticProfile` | `hnr-cc-silenceExcluded-frame-mean` v1 | `3ef918f91705`
[hnr-summary.voiceOnly](recipes-v1.json#L55) | `HNRStatisticProfile` | `hnr-cc-voiceOnly-frame-mean` v1 | `a445074cad5b`

<a id="pulses"></a>

## Acoustic landmarks and cycle evidence · Limited

Anchor in a voiced interval, then match neighboring waveform cycles in both directions using the supplied F0 contour. Retain sample positions, attempts, periods in seconds, pair validity and RMS cycle amplitudes in full-scale units. A landmark does not directly measure glottal closure.

**Input and timing.** Use finite mono PCM within ±1 and a matching contour clock, ceiling and sample count. Complete intervals and independently anchored blocks wait for all declared samples. Center delay is at least half the block duration.

**Coverage and failure.** Contour zero denotes unvoiced. Require intact reliable cycles, in-range periods and matching support. Do not connect across silence, a failed attempt or a new block. Two constant waveforms require zero eligible observations regardless of raw point positions.

**Evidence and limits.** The 110-case supplied-contour catalog checks 8,521 positions within 1e−6 samples and 8,142 amplitudes within 2e−12 + 1e−10 × |RMS|. This checks the algorithm. A generated 16 kHz, 600 Hz source showed up to 1.3797372 samples of timing error against its actual source centers. One endpoint seed retains a −0.25-sample phase bias. A YIN-driven contour adds another source of error.

[Definition](../Pulses.md) · [Evidence](../Evidence/pulses.md) · [v1 · 110 catalog entries](../../Tests/HDXLVoiceProcessingTests/Fixtures/Pulses/manifest.json) (`6244bc17a8a8`) · [Swift checks](../../Tests/HDXLVoiceProcessingTests/PulseReferenceTests.swift) · [`Pulse.Run`](../Evidence/voice-algorithm-catalog.json) · `Pulses`, `PulseMatching`, `PulseInterpolation`, `PulseSequences`

Exact recipe | Public type | Profile ID | SHA-256 prefix
--- | --- | --- | ---
[pulses.completeInterval](recipes-v1.json#L65) | `PulseConfiguration` | `hdxl-acoustic-pulses-waveform-cc-v1-completeInterval` v1 | `64a550d56222`
[pulses.contour](recipes-v1.json#L66) | `PulseF0Contour` | `hdxl-pulse-supplied-f0` v1 | `710556553ce0`
[pulses.independentlyAnchoredBlock](recipes-v1.json#L67) | `PulseConfiguration` | `hdxl-acoustic-pulses-waveform-cc-v1-independentlyAnchoredBlock` v1 | `0968107dfa6d`

<a id="jitter"></a>

## Period perturbation · Exploratory

Absolute jitter is the mean absolute adjacent period difference in seconds. Local jitter normalizes by mean period. RAP and PPQ5 use center deviations from three- and five-period means. DDP is three times RAP. Relative results are fractions.

**Input and timing.** Use supplied periods or matched acoustic pulses. Require 2 consecutive periods for local and absolute, 3 for RAP and DDP, 5 for PPQ5. The examples use 0.1–20 ms periods and a maximum adjacent ratio of 1.3. A one-second rolling query still inherits upstream support.

**Coverage and failure.** Use sustained phonation for interpretation. Continuous display is exploratory. Never bridge rejected edges. The mean-period denominator has a separate neighbor rule. A valid constant sequence gives zero. Insufficient neighborhoods are unavailable.

**Evidence and limits.** 69 pinned point-process cases check membership and availability exactly. The arithmetic bound grows with input count, binary64 roundoff and maximum-to-mean period ratio. Compare acoustic tracking separately. Agreement on supplied periods cannot validate all inferred periods.

**Descriptors.** `jitterAbsolute` (`seconds`), `jitterDDP` (`fraction`), `jitterLocal` (`fraction`), `jitterPPQ5` (`fraction`), `jitterRAP` (`fraction`).

[Definition](../Jitter.md) · [Evidence](../../Tools/Jitter/README.md) · [v1 · 69 catalog entries](../../Tests/HDXLVoiceProcessingTests/Fixtures/Jitter/manifest.json) (`4f6580f552f1`) · [Swift checks](../../Tests/HDXLVoiceProcessingTests/JitterKernelTests.swift) · [`Jitter.Combined`](../Evidence/voice-algorithm-catalog.json) · `Perturbation`

Exact recipe | Public type | Profile ID | SHA-256 prefix
--- | --- | --- | ---
[jitter.rolling](recipes-v1.json#L60) | `JitterConfiguration` | `hdxl-jitter-period-statistics-v1-exploratoryRolling` v1 | `91e46f2289c5`
[jitter.sustained](recipes-v1.json#L61) | `JitterConfiguration` | `hdxl-jitter-period-statistics-v1-sustainedPhonation` v1 | `a0024894c17b`

<a id="shimmer"></a>

## Cycle amplitude perturbation · Exploratory

Local shimmer averages absolute adjacent differences relative to the normalization mean. Local dB averages 20 |log₁₀(A₂/A₁)|. APQ3/5/11 normalize central deviations from neighborhood means. DDA is three times APQ3. Use cycle amplitudes from the declared source.

**Input and timing.** Use supplied amplitudes or pulse-derived RMS with compatible period support. Local and dB require two consecutive positive amplitudes. APQs require the named length and DDA needs three. The example amplitude factor is 1.6. Pulse-derived values can require the full source block.

**Coverage and failure.** Do not reconnect across rejected edges. The pinned mean uses selected amplitudes except the final one and can include zeros. Track this asymmetry separately from numerator eligibility. Missing, zero-energy and insufficient inputs stay unavailable. Rolling speech is exploratory.

**Evidence and limits.** 94 supplied cases and 80 PCM cases distinguish arithmetic from RMS extraction. Of the PCM cases, 32 matched populations and neighborhoods for 176 direct scalar comparisons. Another 36 had reliability exclusions, two had gaps, and ten had no executed reference query. The native audit retains 4,030 accepted RMS observations. Propagate extraction error through ratios/logs and require exact membership within each population.

**Descriptors.** `shimmerAPQ11` (`fraction`), `shimmerAPQ3` (`fraction`), `shimmerAPQ5` (`fraction`), `shimmerDB` (`decibelsRatio`), `shimmerDDA` (`fraction`), `shimmerLocal` (`fraction`).

[Definition](../Shimmer.md) · [Evidence](../../Tools/Shimmer/README.md) · [v1 · 94 catalog entries](../../Tests/HDXLVoiceProcessingTests/Fixtures/Shimmer/manifest.json) (`4946c46543ff`) · [Swift checks](../../Tests/HDXLVoiceProcessingTests/ShimmerKernelTests.swift) · [`Shimmer.Combined`](../Evidence/voice-algorithm-catalog.json) · `Perturbation`

Exact recipe | Public type | Profile ID | SHA-256 prefix
--- | --- | --- | ---
[shimmer.rolling](recipes-v1.json#L72) | `ShimmerConfiguration` | `hdxl-shimmer-amplitude-statistics-v1-exploratoryRolling` v1 | `34e3dfa78deb`
[shimmer.sustained](recipes-v1.json#L73) | `ShimmerConfiguration` | `hdxl-shimmer-amplitude-statistics-v1-sustainedPhonation` v1 | `a738960385f8`

<a id="formants"></a>

## Burg resonances and bandwidths · Limited

Fit a Burg predictor. Convert conjugate pole angle to frequency and radius to bandwidth. These are untracked model estimates. The reference comparison precedes the package credibility filter.

**Input and timing.** Declare usable bandwidth through the ceiling. The example resamples 16 kHz mono to twice the 5.5 kHz ceiling, applies 50 Hz pre-emphasis, uses order 10 and a 50 ms physical Gaussian window with a 10 ms hop. Require a complete window and the whole conditioning interval.

**Coverage and failure.** Retain the original rank. Missing F1 never relabels F2. Low gain, broad poles, edge rules and support-matched pitch can exclude estimates. Preserve pitch cautions and nonconvergence. Count credible ranks separately from raw poles.

**Evidence and limits.** Seven synthetic signals and three speech excerpts produced 198 frames and 1,165 raw candidates. Require exact counts, <0.01 Hz frequency and <0.02 Hz bandwidth error against Praat 7.0.02 to allow numerical root solving. Of 1,113 edge-filtered poles only 921 passed credibility.

**Descriptors.** `formantBandwidth` (`hertz`), `formantFrequency` (`hertz`).

[Definition](../BurgFormants.md) · [Evidence](../../Tools/Formants/README.md) · [v1 · 7 cases](../../Tests/HDXLVoiceProcessingTests/Fixtures/Formants/burg.json) (`6d4eb4cacfbc`) · [Swift checks](../../Tests/HDXLVoiceProcessingTests/BurgFormantTests.swift) · [`BurgFormants.Analyze`](../Evidence/voice-algorithm-catalog.json) · `BurgFormants`, `BurgLPC`, `FormantRoots`, `FormantSelection`

Exact recipe | Public type | Profile ID | SHA-256 prefix
--- | --- | --- | ---
[formants.burg](recipes-v1.json#L39) | `BurgFormantProfile` | `burg-formants-untracked` v1 | `296a356c50cc`
[formants.pitch-bound](recipes-v1.json#L40) | `SessionArchiveProfile` | `burg-formants-untracked` v1 | `acdd94a8271f`

<a id="harmonics"></a>

## Raw H1−H2 · Exploratory

Fit a constant and both quadratures at F0 and 2F0 jointly under symmetric Hann weights. Compute 20 log₁₀(A₁/A₂) from resolved peak amplitudes. Equal nonzero amplitudes give 0 dB.

**Input and timing.** Use unfiltered PCM and a complete unqualified raw pitch observation on exactly the same source window. The fit requests three or five periods within 250 ms. Require 2F0 strictly below both usable bandwidth and Nyquist. Delivery inherits pitch support.

**Coverage and failure.** Reject misaligned pitch, inadequate support and unresolved harmonics. Keep an individual resolved amplitude inspectable when the ratio cannot be formed. A tracked history cannot replace the raw frame.

**Evidence and limits.** Eight PCM16 mixtures compare fitted peaks with Praat 7.0.02 whole-period Fourier bins within 4e−6 FS. Off-grid analytic tones are separate checks. Residual and detectability tests can prevent an estimate despite a supplied F0.

**Descriptors.** `h1MinusH2` (`decibelsRatio`).

[Definition](../HarmonicDifference.md) · [Evidence](../../Tools/Harmonics/README.md) · [v1 · 8 cases](../../Tests/HDXLVoiceProcessingTests/Fixtures/Harmonics/h1-h2.json) (`fff6aa9f2ec2`) · [Swift checks](../../Tests/HDXLVoiceProcessingTests/HarmonicDifferenceTests.swift) · [`HarmonicDifference.RawFit`](../Evidence/voice-algorithm-catalog.json) · `HarmonicFit`

Exact recipe | Public type | Profile ID | SHA-256 prefix
--- | --- | --- | ---
[harmonics.fit](recipes-v1.json#L51) | `HarmonicFitProfile` | `h1-h2-joint-hann` v1 | `fe33fb1092cb`

<a id="correction"></a>

## Measured-formant H1\*−H2\* · Exploratory

Subtract the modeled F1 and F2 pole-pair gains in dB at each harmonic before differencing. The digital Iseli correction uses measured bandwidths. It does not establish a physiological state.

**Input and timing.** Require both credible Burg ranks, the pitch-bound identity, matching F0 and observation, and enclosing conditioning support. The example YIN frame spans 800 source samples at 16 kHz to match the physical Burg window. Inherit conditioning delay.

**Coverage and failure.** Missing rank means excluded. Rejected credibility can yield lowConfidence. Preserve failed upstream reasons and the raw difference. Exclude F0 ≥300 Hz and excessive modeled gain. A near-pole correction can carry a warning.

**Evidence and limits.** Separate complex transfer calculations require per-pole gains within 1e−8 dB. The eligible quantized mixtures allow 0.004 dB on the difference for extraction error. High pitch intentionally retains the raw result only. Supplied-pole checks do not guarantee fitted-formant accuracy.

**Descriptors.** `correctedH1MinusH2` (`decibelsRatio`).

[Definition](../HarmonicDifference.md) · [Evidence](../../Tools/Harmonics/README.md) · [v1 · 8 cases](../../Tests/HDXLVoiceProcessingTests/Fixtures/Harmonics/h1-h2.json) (`fff6aa9f2ec2`) · [Swift checks](../../Tests/HDXLVoiceProcessingTests/HarmonicDifferenceTests.swift) · [`HarmonicDifference.SuppliedCorrection`](../Evidence/voice-algorithm-catalog.json) · `HarmonicCorrection`

Exact recipe | Public type | Profile ID | SHA-256 prefix
--- | --- | --- | ---
[correction.f1-f2](recipes-v1.json#L20) | `HarmonicCorrectionProfile` | `h1-h2-iseli-measured-f1-f2` v1 | `e2c0b431c959`

<a id="schedule"></a>

## Shared PCM schedule · Defined

Project a declared channel or arithmetic mean onto independent levels, raw or tracked YIN, CPPS with raw CPP, HNR and optional SWIPE-prime. The schedule identity binds the enabled recipes. Each scalar retains its own estimator identity.

**Input and timing.** Use a common source rate and precision. Different lanes have different support. Whole-interval recipes require the complete declared source. Keep native lookahead, batching bounds, queue delay and callback timing distinct.

**Coverage and failure.** Preserve acquisition and continuity clocks, coverage, selection and failed or partial slots. Restart the local grid on discontinuity. Never infer simultaneity from callback order or treat a stale result as a new zero.

**Evidence and limits.** The historical 20-workload comparison required exact native values, support and status across 63/173/whole partitions. The current workload matrix has 24 entries. Cross-platform composition checks are separate from independent accuracy tests and physical timing.

**Descriptors.** `clippingFraction` (`fraction`), `cpp` (`decibelsRatio`), `cpps` (`decibelsRatio`), `crestFactor` (`dimensionless`), `fundamentalFrequency` (`hertz`), `harmonicToNoiseRatio` (`decibelsRatio`), `kWeightedEnergy` (`normalizedSquaredAmplitude`), `levelDBFS` (`decibelsFullScale`), `meanSquare` (`normalizedSquaredAmplitude`), `peakAmplitude` (`normalizedAmplitude`), `rms` (`normalizedAmplitude`).

[Definition](../SharedScheduling.md) · [Evidence](../Evidence/scheduling.md) · [analytic test inputs](../../Tests/HDXLVoiceProcessingTests/AnalysisScheduleProcessingTests.swift) (`f5761b57c99c`) · [Swift checks](../../Tests/HDXLVoiceProcessingTests/AnalysisScheduleProcessingTests.swift) · [`Schedule.Run`](../../Benchmarks/Benchmarks/ScheduleBenchmarks/ScheduleBenchmarks.swift) · `FrameAssembly`, `AnalysisFrame`, `ResultPublication`

Exact recipe | Public type | Profile ID | SHA-256 prefix
--- | --- | --- | ---
[schedule.shared](recipes-v1.json#L68) | `AnalysisScheduleProfile` | `shared-pcm-analysis-schedule` v1 | `b6c8956999bb`

## Reproduction

Generated by [the offline reader](../../Tools/ProfileDossier/report.py) with [the Swift witnesses](../../Tests/HDXLVoiceProcessingTests/MeasurementDossierTests.swift). Follow the interpretation guide to validate or propose a change.

Native document SHA-256 `553ab5fa4984f2fb5a56dd36cceeb59de65a6adce94e3e7b57f9f167695093ff`
Registry SHA-256 `4dd835756391908fce1c358414e8b1ae65959591507bd5937cdfaef68fcc0da0`
