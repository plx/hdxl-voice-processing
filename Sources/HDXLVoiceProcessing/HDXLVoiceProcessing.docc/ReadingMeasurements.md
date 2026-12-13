# Read a measurement in context

Find out what changed in a recording before you choose a response for a person.

## Start with a controlled comparison

In <doc:CompareTakes> the second take is a copy scaled by 0.5. The RMS
amplitude halves, so 20 log₁₀(0.5) gives a drop of about 6.02 dB. Nobody had
to speak again. dBFS measures level relative to digital full scale. Reporting
dB SPL requires a calibrated relationship between the recorded samples and
sound pressure at the microphone. Neither number establishes physiological
vocal effort.

Keep the device, distance, gain, processing, room, task and elicited intensity
with the recording. For example, [Awan and colleagues](https://pubmed.ncbi.nlm.nih.gov/22480754/)
found effects of vowel and loudness on smoothed prominence. If one condition
changes, try repeating the original task first.

## Choose the question before the trace

- **Is a periodic pattern more prominent?** CPP describes the height of
  a cepstral peak above a fitted background in one frame. CPPS measures
  prominence after smoothing over time and quefrency. Averaging a list of
  CPP values does not reproduce those operations. Compare the peak and
  background separately in <doc:InspectStages>.
- **How steady are these cycles?** Jitter describes variation in periods
  and shimmer in cycle amplitudes. Try a stable sustained vowel first. In
  conversation, pitch movement, changing vowels and voiceless intervals
  can change the set of eligible cycles. Show the pulse track and the
  accepted counts. Break continuity at exclusions and dropouts.
- **Which harmonics differ?** A raw H1−H2 includes the effect of vocal-tract
  resonances. A corrected difference uses a model of those resonances and
  depends on the formants and bandwidths supplied. Keep the corrected result
  unavailable if its inputs fail. See <doc:ResonancesAndHarmonics>.

An educational trace can reveal a pitch tracker jumping an octave or a
formant moving near a harmonic. Its direction may be ambiguous, its support
sparse, or its apparent association with a preference specific to one task.
[The study by Murton, Hillman and Mehta](https://pubmed.ncbi.nlm.nih.gov/32658592/)
examined clinical discrimination with different tasks and software.
It supplies no target for personal aesthetics. Keep feedback off by default.
Ask for the person's own labels, evaluate on held-out takes and later
sessions, and show uncertainty. See <doc:PersonalFeedback>.

## Migrate an existing readout

1. Replace a bare number or zero sentinel with a ``MeasurementResult``.
   Retain its descriptor, profile, timing and outcome together. Show the
   reason for a missing value and the warnings on an available one.
   Try the 320-sample case in <doc:OfflinePCM>.
2. Move analysis and curve copying out of the audio input callback.
   Publish bounded updates to the view. Draw by source time and leave
   breaks for missing input. A skipped repaint alone says nothing about
   lost samples.
3. On a settings change, cancel superseded work, reject stale results and
   start a fresh series. Check the profile identity and recording conditions
   before reusing a target. After a source discontinuity, reset dependent
   state and preserve the boundary in the display.
4. Keep historical numbers with unknown settings separate. Recompute from
   original PCM when permitted. If PCM or essential metadata is missing,
   identify the limitation instead of assigning today's profile to old data.

## Check the evidence

Each catalog entry links to the registered settings, implementation, method,
tests, evidence and a named benchmark. A kernel comparison can use supplied
periods or known peaks. Check the upstream detector separately before making
a claim about a recording. For exact reproduction commands, see the
[developer guide](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/DeveloperGuide.md)
and the [versioned register](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/Profiles/README.md).
