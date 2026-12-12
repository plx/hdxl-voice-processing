# Review instructions: HDXLVoiceProcessing (core)

These checks add to the root `REVIEW.md` for changes under
`Sources/HDXLVoiceProcessing/`. Core holds the PCM contracts, profiles and
deterministic DSP. Its outputs are scientific measurements, and every result
must be reproducible from its profile identity. The contracts are
`Documentation/Architecture/0002-measurement-contracts.md`,
`Documentation/Architecture/0004-shared-scheduling.md`, and the guide for
each algorithm in `Documentation/<Algorithm>.md`. Several subfolders have
their own `REVIEW.md` with further rules: `Contracts`, `Sessions`,
`Scheduling`, `PersonalTargets`, `Calibration` and `Masks`.

## What Important means here

A wrong number that looks plausible is the worst outcome in this package.
Report each of the following as Important:

- **A missing value that becomes a number.** Silence, insufficient support,
  failure, inapplicability or cancellation that becomes 0, NaN, infinity, a
  dB floor, or a stale value from an earlier frame. These must be
  `.unavailable(reason)`. A valid zero is an explicit `.available` estimate.
- **Positive source support that disappears.** For example, a nonempty
  input interval that emits no result, where the algorithm's guide promises
  an `insufficientData` result. Review has caught this before: a source
  interval that resampled to zero target samples. Check the edge sizes 0, 1,
  and just below one frame or hop. Check what the guide says about empty
  input, because it varies by algorithm.
- **An identity that misses an input.** A change that alters numerical
  output without changing the profile identity, a pinned convention string,
  or an implementation version. Also a downstream identity that does not
  bind its upstream identity. Spectral shape must bind the source spectrum
  and selection; Burg binds pitch and support; CPP binds its cepstrum and
  conditioning. Review has caught an omitted selection identity before.
- **Gap handling.** A gap, reset or epoch change that is bridged or
  concatenated, or old-epoch state that survives a reset. An unknown loss
  (`nil`) that becomes zero.
- **Mutation before validation.** A rejected call must leave the prior state
  intact. Check metadata, epoch, position, rate, sample type and nonfinite
  samples (in unselected channels too) before any state changes.
- **Unchecked arithmetic.** Size, count or position arithmetic that can
  overflow without `addingReportingOverflow` or
  `multipliedReportingOverflow`. Sample positions converted to `Double`
  before subtracting.
- **An escaping borrowed buffer.** A pointer or view stored in a property,
  captured by an escaping closure or `Task`, or returned after the call ends.
- **A lifecycle violation of ADR 0002 rules 4 to 7.** Examples: a reentrant
  call that is not refused; a `finish` that emits twice; a `reconfigure` that
  mutates before validating and allocating; a `cancel` that emits or is not
  idempotent; a kernel error that does not move the worker to its failed
  state.
- **A numerical change without evidence.** A change to an algorithm's
  numbers without independent reference or oracle evidence. A widened
  tolerance or regenerated golden that lacks a stated reason and a numerical
  diff.

## Always check

- **Canonical, deterministic bytes.** New hashed or exported fields must be
  finite, must normalize negative zero with `x == 0 ? 0 : x`, must store
  text NFC-normalized and bounded, and must sort and de-duplicate set-like
  arrays. Output must never depend on `Set` or `Dictionary` iteration order,
  Swift `Hasher`, or a random number generator. Iterate `allCases` or a
  sorted order instead.
- **Fail-closed decoding.** Contract types decode through
  `contractContainer`, which rejects unknown keys. They check
  `schemaVersion`, route through the validating initializer, and compare
  derived fields for equality. Treat a new synthesized `Codable` conformance
  on a contract or wire type as Important.
- **Allocation outside the hot path.** Scratch, plans and buffers are
  allocated in `init`, setup or `reconfigure`. Flag `Array` construction,
  `append`, `map`, `String` building or hashing inside `process`, `finish`
  or per-frame emit paths. Owned exports are explicit, and they check the
  shared intermediate budget before materializing.
- **Precision is part of the profile.** The generic `Sample` type must match
  the declared input precision. Most kernels compute in binary64 even for
  Float32 input. Float execution is allowed only where the guide declares it.
  Changing arithmetic precision changes the identity.
- **Emit safety.** Callbacks may call `cancel()`. Keep the storage alive
  across `emit`, as the existing workers do with `withExtendedLifetime`.
- **Imports.** Core may import Foundation, CryptoKit, Accelerate, Dispatch
  and Synchronization, and may import `os` only behind
  `#if canImport(os) && !HDXL_DISABLE_SIGNPOSTS`. Flag SwiftUI, AVFAudio,
  AVFoundation, AudioToolbox, UIKit, AppKit and Combine. The package-graph
  check does not catch all of these.
- **Concurrency.** Core contains no `@unchecked Sendable`, `Task {}`,
  `AsyncStream` or `DispatchQueue`. Prepared workers are deliberately
  synchronous, single-owner and non-`Sendable`. Flag any of these
  introduced into Core.
- **`KernelBenchmarkAccess`.** Code under `#if KernelBenchmarkAccess` only
  exposes existing stages to benchmarks. Production code must not call those
  symbols, and the trait must not change numerical behavior.
- **Diagnostics and errors.** Diagnostics are `package`-scoped, carry only
  numbers, and use `StaticString` names. Errors carry stable codes. Flag
  PCM values, personal labels, calibration values, paths or hashes placed in
  diagnostics, signposts or error payloads.
- **Delivery** (`Delivery/`). This is the only lock-based code in Core.
  Resume continuations and destroy payloads outside the `Mutex`. Counters
  saturate. Capacities and subscriber counts are bounded, and there is no
  unbounded policy.

## Algorithm families

This rule applies to CPP, CPPS, Cepstrum, Conditioning, Fourier, Framing,
Levels, YIN, SWIPEPrime, HNR, Pulses, Jitter, Shimmer, Formants, Harmonics,
SpectralProducts and SpectralShape.

- The guide `Documentation/<Algorithm>.md` is the specification. When code
  and guide disagree, report the disagreement. Do not assume that the code
  is right.
- Reference-compatible profiles reproduce the pinned Praat 7.0.02 recipe
  exactly, including its quirks. Do not "fix" a quirk that the guide
  documents. A deliberate change needs a new named profile or convention
  version and fresh reference evidence.
- Tolerances are frozen before native code exists. The native output never
  becomes the golden.

## Intentional: do not flag

- Pinned-reference quirks that the guides document:
  - `praat7002Robust` using `count - 1` medians;
  - the additive `1e-30` in CPP;
  - the `1e-300` cepstrum floor except at Nyquist;
  - asymmetric shimmer normalization;
  - DDP = 3 × RAP and DDA = 3 × APQ3;
  - uneven conditioning cutoff and interpolation weights that are not
    renormalized;
  - zero meaning unvoiced in pulse F0 contours;
  - the unused pitch tolerance that CPPS serializes.
- `nil` for unknown loss. Rejection of unknown JSON fields with no forward
  compatibility. Canonical JSON that is not RFC 8785. SHA-256 used as
  identity rather than authentication; do not ask for HMAC or signatures.
- No implicit percent. Percent is only an explicit export unit.
- Binary64 arithmetic for Float32 PCM. Exact floating-point `==` in
  fail-closed decoding and rate checks. `x == 0 ? 0 : x`, which normalizes
  negative zero.
- Identity that deliberately excludes tile size, output block capacity and
  diagnostic mode.
- No `@available` annotations and no back-deployment. The platforms are 27.0
  only.
- `try!` or force unwraps on proven-literal invariants. Wrapping `&+=` on
  internal diagnostic counters. Saturation is required only for published
  and delivery counters.
- Dense, terse prose in doc comments.
