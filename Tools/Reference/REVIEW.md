# Review instructions: pinned reference tooling

These checks add to the root `REVIEW.md` and to `Tools/REVIEW.md` for
changes under `Tools/Reference/`. This directory acquires and runs a pinned
external Praat executable, as a development-only tool, to produce
independent reference candidates. It also verifies the committed goldens
offline. The Swift package never links, vendors or invokes it.
`Tools/Reference/README.md` and `Tools/Reference/ROUTES.md` are the
contract.

## What Important means here

- **An implicit change to a recipe.** The profile validator accepts only the
  exact pinned recipe. A changed setting needs a new, named and reviewed
  recipe. Flag edits that loosen the validator or silently change parameters
  such as the hop, the floor, smoothing, the peak-search range, tolerance,
  interpolation, fit, or pre-emphasis.
- **An identity that misses an input.** `identityInputs` must cover the
  runner version and source hash, the complete tool lock, the profile hash,
  input artifact and PCM hashes, export mode and selection. Canonical JSON
  uses sorted keys, compact UTF-8, NFC, finite numbers, and normalized
  negative zero. File hashes include the final LF; identity hashes do not.
- **A lenient raw parser.** Line protocols require opening and closing
  markers, declared counts, exact coverage, unique indices and the expected
  units. NaN, infinity, malformed text, process failure, and unexpected
  warnings must fail. Undefined values become `null` or an unavailable
  outcome, never 0.
- **An implicit input conversion.** Inputs are mono 16 kHz PCM16, Float32 or
  Float64 RIFF WAVE. The wrapper must not rescale, average channels, stitch
  gaps, or convert the sample rate. Input bounds must be checked before
  Praat launches.
- **Weakened acquisition.** Acquisition checks the pinned byte count and
  SHA-256, mounts the image read-only, then checks the executable hash and
  the exact version output. The runner disables preferences and plugins, and
  fixes the locale.
- **An overwritten golden or provenance entry.** Candidates are written only
  to fresh directories under `.build`. A replacement needs a reviewed diff of
  old and new identities, and provenance hash updates in the same PR.

## Always check

- Comparison semantics:
  - counts, indices, identifiers, units, status and coverage compare
    exactly;
  - the stated tolerances check reproducibility of the same binary, not
    clinical equivalence.

  Flag a widened tolerance that lacks a reason and a numerical diff.
- A change to `toolchain.json` changes every reference identity, so the
  affected goldens must be regenerated and reviewed in the same PR.
- The tool's version is Praat 7.0.02 applied to the recipe. Flag wording that
  claims historical Praat 6 parity.
