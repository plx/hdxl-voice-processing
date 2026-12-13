# Read frequency, balance and prominence

Choose the horizontal axis, the power convention and the support before interpreting a peak.

The **Profiles** links give the exact settings behind each named example.
Registered scalars list the units emitted by those examples. Other supported
display or recipe choices are described in the linked methods.

## Fourier transform and one-sided spectrum

Use ``PreparedFourierTransform`` for a power-of-two transform from 2 through
4,194,304 points. Keep the chosen Float or Double precision. The forward
transform is unscaled with a negative exponent. The inverse applies 1/N.
For real signals, combine conjugate pairs once when forming a one-sided
spectrum. Count DC and Nyquist once each.

Frequency spacing in Hz is the sample rate divided by N. Padding changes
that spacing while preserving the observed window. Reject nonfinite input
and unsupported lengths. A zero coefficient is valid.

**Registered recipes** `fft`, `power`.

[Profiles](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Profiles/README.md#fourier) · [Source](https://github.com/plx/hdxl-voice-processing/blob/main/Sources/HDXLVoiceProcessing/Fourier/PreparedFourierTransform.swift) · [Method](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/FourierTransforms.md) · [Tests](https://github.com/plx/hdxl-voice-processing/blob/main/Tests/HDXLVoiceProcessingTests/FourierTests.swift) · [Evidence](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Evidence/fourier.md) · [`Kernel.fftForward`](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Evidence/voice-algorithm-catalog.json)

## Spectrogram, rolling products and long-term spectrum

Use ``PreparedSpectrogram`` for successive windows of a Float or Double signal.
For a long-term average, combine linear bin power before applying a log
display. Equal-frame and newly covered sample weights answer different
questions when windows overlap. Bin power has squared full-scale units.
Dividing it by the bin spacing gives density per Hz.

Keep the selection, bandwidth, grid and weighting with the result.
Empty support cannot yield a spectrum. Distinguish missing columns
from a rolling display evicting history. A reduced display column
is unsuitable as an original measurement.

**Registered recipes** `columns`, `duration`, `frames`.

[Profiles](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Profiles/README.md#spectra) · [Source](https://github.com/plx/hdxl-voice-processing/blob/main/Sources/HDXLVoiceProcessing/SpectralProducts/PreparedSpectrogram.swift) · [Method](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/SpectralProducts.md) · [Tests](https://github.com/plx/hdxl-voice-processing/blob/main/Tests/HDXLVoiceProcessingTests/SpectralProductTests.swift) · [Evidence](https://github.com/plx/hdxl-voice-processing/blob/main/Tools/SpectralProducts/README.md) · [`SpectralProducts.LTAS`](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Evidence/voice-algorithm-catalog.json)

## Spectral shape

Use ``PreparedSpectralShape`` on one complete frame or a nonempty long-term
spectrum. Shape calculations work in Double. Specify whether power or
bin RMS supplies the weights and whether the band includes DC.

Centroid is the weighted mean frequency. Spread is the population
deviation around it. Roll-off marks a chosen fraction of cumulative mass.
Flatness compares geometric with arithmetic mean. A band ratio compares
integrated power with fractional overlap at the edges. Slope fits dB
against Hz or log₂ frequency, giving dB/Hz or dB/octave respectively.

Interpret level balance only inside the supported band. A single spectral
line can have zero spread. Missing mass, zero denominators and degenerate
regressions invalidate individual quantities. The contract names
`spectralSkewness` and `spectralKurtosis` are reserved.

**Recorded scalars** `spectralBandEnergyRatio` (`decibelsRatio`), `spectralCentroid` (`hertz`), `spectralFlatness` (`dimensionless`), `spectralRollOff` (`hertz`), `spectralSlope` (`decibelsPerHertz`, `decibelsPerOctave`), `spectralSpread` (`hertz`).

**Registered recipes** `frame`, `longTermSpectrum`.

[Profiles](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Profiles/README.md#shape) · [Source](https://github.com/plx/hdxl-voice-processing/blob/main/Sources/HDXLVoiceProcessing/SpectralShape/PreparedSpectralShape.swift) · [Method](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/SpectralShape.md) · [Tests](https://github.com/plx/hdxl-voice-processing/blob/main/Tests/HDXLVoiceProcessingTests/SpectralShapeTests.swift) · [Evidence](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Evidence/algorithm-equivalence.md) · [`SpectralShape.SharedFrame`](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Evidence/voice-algorithm-catalog.json)

## Power cepstrum and cepstrogram

Use ``PreparedPowerCepstrum`` with already conditioned Double samples.
The interval and preview pipelines accept Float or Double PCM, then
condition and analyze in Double. A Gaussian window follows removal of
the frame mean. Invert log spectral power and square the rate-scaled
result to get power in s⁻² against quefrency in seconds.

In the registered 60 Hz example each frame needs 1,000 samples at 10 kHz,
a 1,024-point transform and 5 kHz input bandwidth. A cepstrogram stacks
successive columns. Preserve undefined values, including those arising
from zero power, and mark unobserved support.

**Registered recipes** `columns`, `frame`, `interval`, `preview`.

[Profiles](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Profiles/README.md#cepstrum) · [Source](https://github.com/plx/hdxl-voice-processing/blob/main/Sources/HDXLVoiceProcessing/Cepstrum/PreparedPowerCepstrum.swift) · [Method](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Cepstrum.md) · [Tests](https://github.com/plx/hdxl-voice-processing/blob/main/Tests/HDXLVoiceProcessingTests/CepstrumReferenceTests.swift) · [Evidence](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Evidence/cepstrum.md) · [`Cepstrum.Run`](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Evidence/voice-algorithm-catalog.json)

## Cepstral peak prominence

Use ``PreparedCPP`` to compare a peak on one Double power cepstrum
with the fitted background at its quefrency. The log conversion adds
10⁻³⁰ to linear power before taking 10 log₁₀. The residual in dB may be
negative. A peak by itself does not establish voicing.

Choose an interpolation rule and a linear fit. Least squares, Praat
7.0.02 Robust, complete Theil–Sen and Siegel repeated median differ.
The registered interval example searches 60–330 Hz. Require at least
three fit points. Distinguish an unsupported search from inadequate
support. See [peak prominence](https://praat.org/manual/PowerCepstrum__Get_peak_prominence___.html).

**Recorded scalars** `cpp` (`decibelsRatio`).

**Registered recipes** `completeTheilSen-none`, `completeTheilSen-parabolic`, `interval`, `leastSquares-none`, `leastSquares-parabolic`, `praat7002Robust-none`, `praat7002Robust-parabolic`, `preview`, `siegelRepeatedMedian-none`, `siegelRepeatedMedian-parabolic`.

[Profiles](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Profiles/README.md#cpp) · [Source](https://github.com/plx/hdxl-voice-processing/blob/main/Sources/HDXLVoiceProcessing/CPP/PreparedCPP.swift) · [Method](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/CPP.md) · [Tests](https://github.com/plx/hdxl-voice-processing/blob/main/Tests/HDXLVoiceProcessingTests/CPPReferenceTests.swift) · [Evidence](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Evidence/cpp.md) · [`CPP.Run`](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Evidence/voice-algorithm-catalog.json)

## Smoothed cepstral peak prominence

Use ``PreparedCPPS`` on compatible Double columns. CPPS smooths across
time and quefrency in linear power before estimating prominence.
Averaging scalar CPP values skips that operation. Keep the pretrend
option and conditioning path in the profile.

The [Praat CPPS controls](https://praat.org/manual/PowerCepstrogram__Get_CPPS___.html)
include distinct smoothing widths. With the registered 10 ms by 1 ms
recipe and 2 ms hop, the interior calculation needs a frame 6 ms ahead.
Preview adds filter support. Whole-interval conditioning waits for finish.
Mark edges and short tails. One documented dropout case exceeds its
frame tolerance even though its mean passes. See the linked evidence
before making any reference claim.

**Recorded scalars** `cpps` (`decibelsRatio`).

**Registered recipes** `interval`, `pretrend`, `preview`.

[Profiles](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Profiles/README.md#cpps) · [Source](https://github.com/plx/hdxl-voice-processing/blob/main/Sources/HDXLVoiceProcessing/CPPS/PreparedCPPS.swift) · [Method](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/CPPS.md) · [Tests](https://github.com/plx/hdxl-voice-processing/blob/main/Tests/HDXLVoiceProcessingTests/CPPSReferenceTests.swift) · [Evidence](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Evidence/cpps.md) · [`CPPS.Run`](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Evidence/voice-algorithm-catalog.json)

## CPPS region and rolling statistics

Use ``CPPSRegionReport`` for separate selected regions. Count the support
of each complete region once. An equal-frame mean and a mean weighted
by source samples per region have different denominators. Keep the
Double results, selected population, excluded time and missing input.

For a 1–5 s rolling statistic, ``PreparedRollingCPPS`` also needs mask
coverage and completed dependencies. Withhold a stale score or one
without new eligible evidence after re-entry. The strict interval mean
requires every emitted frame to be available.

**Recorded scalars** `cpps` (`decibelsRatio`).

**Registered recipes** `allEligible`, `customSelection`, `silenceExcluded`, `voiceOnly`.

[Profiles](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Profiles/README.md#cpps-summary) · [Source](https://github.com/plx/hdxl-voice-processing/blob/main/Sources/HDXLVoiceProcessing/CPPS/CPPSRegionReport.swift) · [Method](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/CPPS.md) · [Tests](https://github.com/plx/hdxl-voice-processing/blob/main/Tests/HDXLVoiceProcessingTests/CPPSAggregationTests.swift) · [Evidence](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Evidence/cpps.md) · [`CPPS.Run`](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Evidence/voice-algorithm-catalog.json)
