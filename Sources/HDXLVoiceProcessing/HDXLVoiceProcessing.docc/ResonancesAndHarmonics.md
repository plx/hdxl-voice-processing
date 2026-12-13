# Separate harmonic amplitude from resonant gain

Investigate which parts of a measured spectrum might reflect the recording and vocal tract before attributing a change to a source.

Both PCM precisions are supported. Keep the original precision in the
profile. These examples use Double arithmetic. Open **Profiles** for
the exact identities, dependencies and numerical comparisons. The
last link names the corresponding benchmark.

## Burg resonances and bandwidths

Use ``PreparedBurgFormants`` to estimate resonances with a
[Burg predictor](https://praat.org/manual/Sound__To_Formant__burg____.html).
Conjugate pole angles encode frequencies and radii determine bandwidths.
The example uses a 5.5 kHz ceiling, order 10 and a 50 ms physical
Gaussian window at a 10 ms hop. Check the declared input bandwidth and
wait for the conditioning interval and complete window.

These estimates are untracked. Keep raw poles and credible ranks separate.
If F1 is rejected, preserve F2 at its own rank. Record low gain, edge
rejections, broad bandwidths, pitch cautions and convergence failures.
A blank rank cannot be interpreted as zero Hz.

**Recorded scalars** `formantBandwidth` (`hertz`), `formantFrequency` (`hertz`).

**Registered recipes** `burg`, `pitch-bound`.

[Profiles](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Profiles/README.md#formants) · [Source](https://github.com/plx/hdxl-voice-processing/blob/main/Sources/HDXLVoiceProcessing/Formants/PreparedBurgFormants.swift) · [Method](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/BurgFormants.md) · [Tests](https://github.com/plx/hdxl-voice-processing/blob/main/Tests/HDXLVoiceProcessingTests/BurgFormantTests.swift) · [Evidence](https://github.com/plx/hdxl-voice-processing/blob/main/Tools/Formants/README.md) · [`BurgFormants.Analyze`](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Evidence/voice-algorithm-catalog.json)

## Raw H1−H2

Use ``PreparedHarmonicFit`` with unfiltered mono PCM and an eligible raw
F0 observation for the same source window. Fit a constant and sine and
cosine terms at F0 and 2F0 together under symmetric Hann weights.
The raw difference is 20 log₁₀(A₁/A₂) dB. Equal resolved nonzero
amplitudes yield zero.

Require the configured three or five periods within 250 ms and 2F0
strictly below the usable bandwidth and Nyquist. Missing, uncertain
or misaligned pitch can prevent a result. Retain individually resolved
amplitudes when their ratio is unavailable. Raw amplitudes include
vocal-tract filtering.

**Recorded scalars** `h1MinusH2` (`decibelsRatio`).

**Registered recipes** `fit`.

[Profiles](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Profiles/README.md#harmonics) · [Source](https://github.com/plx/hdxl-voice-processing/blob/main/Sources/HDXLVoiceProcessing/Harmonics/PreparedHarmonicFit.swift) · [Method](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/HarmonicDifference.md) · [Tests](https://github.com/plx/hdxl-voice-processing/blob/main/Tests/HDXLVoiceProcessingTests/HarmonicDifferenceTests.swift) · [Evidence](https://github.com/plx/hdxl-voice-processing/blob/main/Tools/Harmonics/README.md) · [`HarmonicDifference.RawFit`](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Evidence/voice-algorithm-catalog.json)

## Measured-formant H1\*−H2\*

Use ``PreparedHarmonicDifference`` to combine a raw fit with measured F1 and F2.
Subtract the modeled pole-pair gains at each harmonic before differencing.
[Iseli, Shue and Alwan](https://www.seas.ucla.edu/spapl/paper/Iseli_JASA_07.pdf)
describe the role of resonance frequencies and bandwidths in this
correction. Keep the raw and corrected results under different identities.

Match the pitch-bound Burg profile, source, F0 and conditioning support.
The registered example uses matching 800-sample windows at 16 kHz.
Missing or unreliable ranks, F0 at or above 300 Hz and excessive modeled
gain can exclude correction. Keep warnings near a pole. Neither result
establishes a physiological state.

**Recorded scalars** `correctedH1MinusH2` (`decibelsRatio`).

**Registered recipes** `f1-f2`.

[Profiles](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Profiles/README.md#correction) · [Source](https://github.com/plx/hdxl-voice-processing/blob/main/Sources/HDXLVoiceProcessing/Harmonics/PreparedHarmonicDifference.swift) · [Method](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/HarmonicDifference.md) · [Tests](https://github.com/plx/hdxl-voice-processing/blob/main/Tests/HDXLVoiceProcessingTests/HarmonicDifferenceTests.swift) · [Evidence](https://github.com/plx/hdxl-voice-processing/blob/main/Tools/Harmonics/README.md) · [`HarmonicDifference.SuppliedCorrection`](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Evidence/voice-algorithm-catalog.json)
