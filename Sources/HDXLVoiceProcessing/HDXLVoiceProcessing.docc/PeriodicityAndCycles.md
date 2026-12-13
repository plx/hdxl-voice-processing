# Choose a pitch or cycle measure

Match the method to the question. A pitch candidate, a point on a cycle and a perturbation statistic describe different things.

These estimators use Double arithmetic for Float and Double PCM.
The profile retains the original precision. **Profiles** links to exact
settings and numerical limits. The last link names a benchmark.
Use stable sustained phonation for cycle perturbation. In running speech,
changing pitch, emphasis, breath and unvoiced consonants can break the
cycle sequence. Treat rolling displays as exploratory.

## YIN and continuity tracking

Use ``PreparedYIN`` to compare a waveform with delayed copies of itself.
[YIN](https://pubmed.ncbi.nlm.nih.gov/12002874/) searches the cumulative-mean
normalized difference and refines the period. Divide the sample rate by the
period in samples to get F0. The scalar and FFT paths implement the same
fixed-time definition.

For the 16 kHz example a 320-sample comparison and 50 Hz floor require
641 input samples. A hop can be shorter than that support. Preserve
a numeric low-confidence warning, unvoiced state and missing estimate
separately. Optional tracking uses continuity to rerank candidates.
Reset history on gaps.

**Recorded scalars** `fundamentalFrequency` (`hertz`).

**Registered recipes** `fft`, `matched`, `scalar`, `tracked`, `tracker`.

[Profiles](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Profiles/README.md#yin) · [Source](https://github.com/plx/hdxl-voice-processing/blob/main/Sources/HDXLVoiceProcessing/YIN/PreparedYIN.swift) · [Method](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/YIN.md) · [Tests](https://github.com/plx/hdxl-voice-processing/blob/main/Tests/HDXLVoiceProcessingTests/YINReferenceTests.swift) · [Evidence](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Evidence/yin.md) · [`YIN.Run`](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Evidence/voice-algorithm-catalog.json)

## SWIPE-prime pitch

Use ``PreparedSWIPEPrime`` for an independent spectral pitch estimate.
[SWIPE′](https://pubmed.ncbi.nlm.nih.gov/19045655/) compares centered
spectra to kernels emphasizing the first and prime harmonics.
At 16 kHz with a 50 Hz floor, the longest window spans 4,096 samples.
Its half-window delay persists even at a short hop.

Require the usable frequency range. Keep signed strength separate
from confidence. Silence and constant input are unvoiced. A short
window can leave pitch unavailable.

**Recorded scalars** `fundamentalFrequency` (`hertz`).

**Registered recipes** `prime`.

[Profiles](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Profiles/README.md#swipe) · [Source](https://github.com/plx/hdxl-voice-processing/blob/main/Sources/HDXLVoiceProcessing/SWIPEPrime/PreparedSWIPEPrime.swift) · [Method](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/SWIPEPrime.md) · [Tests](https://github.com/plx/hdxl-voice-processing/blob/main/Tests/HDXLVoiceProcessingTests/SWIPEPrimeReferenceTests.swift) · [Evidence](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Evidence/swipe-prime.md) · [`SWIPEComparison.SWIPEPrime.Run`](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Evidence/voice-algorithm-catalog.json)

## Harmonics-to-noise ratio

Use ``PreparedHNR`` to estimate periodicity without an external pitch
track. For 0 < r < 1, compute 10 log₁₀(r/(1−r)). Thus r = 0.5 gives
a valid 0 dB. A weak peak can carry a warning. Silence competition can
reject a candidate, and numerical unity needs its own status.

At a 75 Hz floor with 4.5 periods, the nominal
[autocorrelation](https://praat.org/manual/Sound__To_Harmonicity__ac____.html)
support is 120 ms. [Forward cross-correlation](https://praat.org/manual/Sound__To_Harmonicity__cc____.html)
needs about 73 ms including the forward lag. Whole-interval normalization
depends on the entire region. Causal normalization changes both that
dependency and the amplitude reference.

**Recorded scalars** `harmonicToNoiseRatio` (`decibelsRatio`).

**Registered recipes** `ac-causalWindowMeanRemovedPeak`, `ac-wholeIntervalMeanRemovedPeak`, `cc-causalWindowMeanRemovedPeak`, `cc-wholeIntervalMeanRemovedPeak`.

[Profiles](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Profiles/README.md#hnr) · [Source](https://github.com/plx/hdxl-voice-processing/blob/main/Sources/HDXLVoiceProcessing/HNR/PreparedHNR.swift) · [Method](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/HNR.md) · [Tests](https://github.com/plx/hdxl-voice-processing/blob/main/Tests/HDXLVoiceProcessingTests/HNRContractTests.swift) · [Evidence](https://github.com/plx/hdxl-voice-processing/blob/main/Tools/HNR/README.md) · [`HNR.Run`](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Evidence/voice-algorithm-catalog.json)

## HNR selection and summaries

Use ``HNRRegionReport`` when summarizing selected intervals. Reanalyze
each disjoint region with its own normalization. Include a frame only
when its required support belongs to the selected population. Count
overlapping local support once. Voice-only selection needs external labels.

The ordinary dB mean weights available frames equally. Numerical unity
or cancellation can suppress it. Keep the finite-only mean, the capped
reference presentation and their counts separate. A displayed ±150 dB
limit does not establish a finite physical ratio.

**Recorded scalars** `harmonicToNoiseRatio` (`decibelsRatio`).

**Registered recipes** `allEligible`, `customSelection`, `silenceExcluded`, `voiceOnly`.

[Profiles](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Profiles/README.md#hnr-summary) · [Source](https://github.com/plx/hdxl-voice-processing/blob/main/Sources/HDXLVoiceProcessing/HNR/HNRRegionReport.swift) · [Method](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/HNR.md) · [Tests](https://github.com/plx/hdxl-voice-processing/blob/main/Tests/HDXLVoiceProcessingTests/HNRMaskTests.swift) · [Evidence](https://github.com/plx/hdxl-voice-processing/blob/main/Tools/HNR/README.md) · [`HNR.Run`](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Evidence/voice-algorithm-catalog.json)

## Acoustic landmarks and cycle evidence

Use ``PreparedPulseTracker`` with a pitch contour on the same clock as the
normalized mono source. Within voiced intervals, anchor a landmark
and [match neighboring cycles](https://praat.org/manual/Sound___Pitch__To_PointProcess__cc_.html)
in both directions. Contour zero denotes unvoiced input. Interpreting
a landmark as an observed glottal closure would require other evidence.

Retain fractional positions, attempts, period lengths in seconds, cycle
RMS amplitudes and pair validity. Wait for a complete interval or complete
independently anchored block. Never connect cycles across silence,
a failed edge or a block boundary.

**Registered recipes** `completeInterval`, `contour`, `independentlyAnchoredBlock`.

[Profiles](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Profiles/README.md#pulses) · [Source](https://github.com/plx/hdxl-voice-processing/blob/main/Sources/HDXLVoiceProcessing/Pulses/PreparedPulseTracker.swift) · [Method](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Pulses.md) · [Tests](https://github.com/plx/hdxl-voice-processing/blob/main/Tests/HDXLVoiceProcessingTests/PulseReferenceTests.swift) · [Evidence](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Evidence/pulses.md) · [`Pulse.Run`](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Evidence/voice-algorithm-catalog.json)

## Period perturbation

Use ``PreparedJitter`` on supplied periods or ``PreparedPCMJitter``
for the acoustic route. [Absolute jitter](https://praat.org/manual/Voice_2__Jitter.html)
averages absolute differences between successive periods. Local jitter
divides by mean period. RAP and PPQ5 average central deviations from
three- and five-period neighborhoods and normalize by mean period.
DDP is three times RAP.

Require two adjacent periods for local or absolute jitter and the
full named neighborhood for longer measures. DDP needs three.
Report rejected edges and the separately eligible denominator.
A constant valid sequence yields zero. A short sequence can be
unavailable even inside a full rolling window.

**Recorded scalars** `jitterAbsolute` (`seconds`), `jitterDDP` (`fraction`), `jitterLocal` (`fraction`), `jitterPPQ5` (`fraction`), `jitterRAP` (`fraction`).

**Registered recipes** `rolling`, `sustained`.

[Profiles](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Profiles/README.md#jitter) · [Source](https://github.com/plx/hdxl-voice-processing/blob/main/Sources/HDXLVoiceProcessing/Jitter/PreparedJitter.swift) · [Method](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Jitter.md) · [Tests](https://github.com/plx/hdxl-voice-processing/blob/main/Tests/HDXLVoiceProcessingTests/JitterKernelTests.swift) · [Evidence](https://github.com/plx/hdxl-voice-processing/blob/main/Tools/Jitter/README.md) · [`Jitter.Combined`](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Evidence/voice-algorithm-catalog.json)

## Cycle amplitude perturbation

Use ``PreparedShimmer`` for supplied amplitudes and ``PreparedPCMShimmer``
for pulse-derived cycle RMS. [Local shimmer](https://praat.org/manual/Voice_3__Shimmer.html)
normalizes adjacent absolute changes by mean amplitude. The dB form
averages 20 |log₁₀(A₂/A₁)|. APQ3, APQ5 and APQ11 normalize central
deviations from three, five and eleven amplitudes. DDA is three times APQ3.

Local and dB need two consecutive positive amplitudes. APQs require
intact neighborhoods. Keep the upstream block support. In the pinned
mean, the last selected amplitude is omitted and zeros can contribute
to the denominator. Preserve missing or rejected pairs as breaks.

**Recorded scalars** `shimmerAPQ11` (`fraction`), `shimmerAPQ3` (`fraction`), `shimmerAPQ5` (`fraction`), `shimmerDB` (`decibelsRatio`), `shimmerDDA` (`fraction`), `shimmerLocal` (`fraction`).

**Registered recipes** `rolling`, `sustained`.

[Profiles](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Profiles/README.md#shimmer) · [Source](https://github.com/plx/hdxl-voice-processing/blob/main/Sources/HDXLVoiceProcessing/Shimmer/PreparedShimmer.swift) · [Method](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Shimmer.md) · [Tests](https://github.com/plx/hdxl-voice-processing/blob/main/Tests/HDXLVoiceProcessingTests/ShimmerKernelTests.swift) · [Evidence](https://github.com/plx/hdxl-voice-processing/blob/main/Tools/Shimmer/README.md) · [`Shimmer.Combined`](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Evidence/voice-algorithm-catalog.json)
