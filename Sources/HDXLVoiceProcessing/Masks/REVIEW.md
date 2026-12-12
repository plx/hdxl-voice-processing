# Review instructions: masks

These checks add to the root and core `REVIEW.md` files for changes under
`Sources/HDXLVoiceProcessing/Masks/`. Masks combine independent annotation,
energy and spectral-flatness sources into inspectable selections on the
original timeline. The specification is in `Documentation/Masks.md`.

## What Important means here

- **Changed selection algebra.**
  - A rejection wins over any selection.
  - An absent vote does not select.
  - Missing acquisition is always ineligible.
- **A hidden periodicity gate.** No mask may depend on F0, CPP, HNR or any
  other downstream measurement. Pitch unavailability must not vote against
  speech.
- **Changed energy semantics.** Hysteresis behavior is specified. Zero
  energy is reported as `zeroEnergy`, without inventing a dB floor.
- **A "fixed" LTSF quirk.** The pinned Praat behavior is reproduced
  deliberately, including the rejected reference-frequency row 1. LTSF labels
  become final only at `finish`.
- **Lost exclusion provenance.** Exclusions stay inspectable with their
  source and reason. Coverage is reported on the original timeline, and
  excluded spans are never stitched together.
