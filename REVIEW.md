# Review instructions

HDXLVoiceProcessing is a Swift 6.4 package for reproducible acoustic voice
measurements on macOS 27 and iOS 27. Its output is scientific data: every
number must be traceable to a profile identity, its source samples, and
independent reference evidence. This repository has no `CLAUDE.md`. Treat
`CONTRIBUTING.md`, the pull request template, and the ADRs in
`Documentation/Architecture/` as project rules, along with this file.

Subdirectories add their own `REVIEW.md` files. They are listed under "Area
instructions" at the end of this file.

## What Important means here

Report as Important a change that would produce wrong or misleading results,
weaken a safety or evidence guarantee, or break a contract other code relies
on. In this repository that includes the following.

- **Invented or lost values.**
  - Silence, insufficient support, failure, cancellation or unknown loss
    becomes 0, NaN, infinity, a floor value or a stale value. It must stay
    an explicit unavailable outcome, or `nil` for unknown loss.
  - Positive source support disappears without a result.
  - PCM is concatenated across a gap, reset or epoch change.
- **Identity drift.** Numbers change without a change to the profile
  identity, the convention or implementation version, or the pinned golden.
  Or an identity omits an input that affects results.
- **Numerical change without evidence.** An algorithm's output changes, a
  tolerance widens, or a golden is regenerated, without independent
  reference or oracle evidence, a stated reason, and a numerical diff. Never
  regenerating a baseline only to turn a failing test green is a written
  project rule.
- **Real-time and concurrency safety.**
  - Allocation, locks, logging, task creation or resilient-type access on
    the capture callback path.
  - Weakened atomic ordering.
  - A data race, or an escaping borrowed buffer.
  - New `@unchecked Sendable` without a written synchronization audit.
  - An unbounded queue, stream or history.
- **Product boundaries.**
  - Core imports SwiftUI, AVFAudio, AVFoundation, UIKit, AppKit,
    AudioToolbox or Combine.
  - Visualization depends on Audio or on capture.
  - A runtime external dependency is added.
  - Library code requests microphone permission, or configures or activates
    an audio session it was not delegated. Host apps own permissions,
    sessions, entitlements and lifecycle.
- **Overstated evidence.** Simulator, compile-only, desktop or synthetic
  results are labeled as device, physical, real-time or energy evidence.
  Physical-device evidence is deferred to issue #74, and green CI does not
  close it.
- **Prohibited claims.** Code, names, UI text or docs that present a
  measurement as a health, clinical, diagnostic, attractiveness or universal
  voice-quality score, or that claim historical Praat parity without
  qualification.
- **Privacy.** Private or human recordings without recorded consent,
  credentials, signing assets, machine-specific paths, personal labels or
  calibration values in commits, artifacts, logs, diagnostics or error
  payloads.
- **Fail-open gates.** A verification gate, test report or provenance check
  treats missing, empty, skipped or unparseable input as success, or loosens
  an exact assertion.

## Nits and pre-existing issues

- Style, naming, doc wording, and refactoring suggestions are Nit at most.
  Report at most five Nits per review.
- Report Pre-existing findings only when they are in code that the PR
  touches, or when they are severe enough to rate Important on their own.
- Every behavior claim needs a `file:line` citation in the source, not an
  inference from a name. A numerical claim needs the concrete input and the
  expected versus actual value or bound. A concurrency claim needs the
  specific interleaving.

## Always check

- **Coupled changes land together.** Each of these needs its counterpart in
  the same PR:
  - A change to a profile or an algorithm needs independent fixtures,
    provenance, the guide in `Documentation/` and the relevant benchmark.
  - A dependency, action, tool or fixture change needs
    `Configuration/provenance.json` and `THIRD_PARTY_NOTICES.md`.
  - A toolchain change needs `Configuration/build.json` and every workflow.
  - Renaming a Swift or Python test needs every `--filter` or name
    reference in `Tools/` and `.github/workflows/`.
  - A new source, tool or fixture path needs the `paths` filter of the
    workflow that gates it.
- **The guide matches the code.** Defaults, limits, ranges, tolerances,
  units, equations, availability rules and snippet APIs in `Documentation/`
  agree with the Swift implementation and tests. Report a mismatch in
  either direction.
- **Bug fixes carry a regression test** that fails before the fix. Without
  one, report a Nit; make it Important for capture, concurrency or numerical
  fixes.
- **Bounded resources.** Limits are checked before allocation, counters
  saturate, and overflow policies are explicit.

## Tests (`Tests/`)

These rules live here because `REVIEW.md` files under directories named
`Tests` or `Fixtures` are not read.

- **Swift Testing only.** Use `@Test`, `#expect` and `#require`. Report
  XCTest in the root test targets. XCTest is fine in example app packages.
  Error-path tests should name the specific error type where one exists.
- **No skip mechanisms.** Report a new `.disabled`, `.enabled(if:)`,
  `withKnownIssue`, `.timeLimit`, or a sanitizer or `DEBUG` conditional that
  hides a test. Environment-gated tests that guard on an `HDXL_*`
  variable are opt-in performance and evidence probes, and they are
  deliberate.
- **Tolerances trace to an independent source.** A tolerance must agree with
  the guide or tool README and with the fixture manifest's comparison
  policy. Counts, indices, identities and status compare exactly.
  - Report as Important:
    - a widened tolerance;
    - an expected value derived from native output;
    - an oracle that ports the Swift implementation.
  - These are deliberate, so do not report them:
    - exact `==` on values that are exact by construction or promised to be
      invariant across chunk sizes;
    - large compound tolerances such as `1e-10 + 1e-11 * abs(expected)`.
- **Fixture changes need provenance and updated counts.** A new or changed
  fixture needs a provenance record with its hash and its generator path
  and hash. Update the exact fixture-count assertions in the tests and in
  the docs.
- **Determinism and repeatability.** The whole suite also runs in Release,
  under Address Sanitizer and Thread Sanitizer, and repeated up to ten times
  weekly.
  - Report:
    - elapsed-time thresholds;
    - unseeded randomness;
    - wall-clock dependence (inject a clock instead);
    - locale or appearance dependence in render tests;
    - a fixed sleep that gates a positive assertion (use continuation gates,
      or a poll bounded by a deadline).
  - Deliberate sanitizer faults belong only in the separate
    `Tools/SanitizerProbe` subprocesses.
- **Isolation.** Tests never touch the network, the microphone, permissions
  or real audio sessions; they use protocol doubles. Concurrent tests use
  their own temporary storage (for example, named with a `UUID`) and
  independent PCM buffers. Memory allocated with
  `AudioBufferList.allocate` is released with `free()`.
- **Coverage where the code makes a claim.** Expect both Float32 and
  Float64 input, irregular chunk sizes, sample positions beyond 2^53, and
  empty, one-sample, truncated and nonfinite inputs wherever the code under
  test promises to handle them.
- **Do not review fixture JSON line by line.** Goldens are large and often
  on one line. Review the manifest, the provenance and the test instead.
  Corpus and session fixtures that are truncated, NaN, empty, stereo or
  interrupted are malformed on purpose.

## Examples (`Examples/`)

These rules live here because `REVIEW.md` files under directories named
`Examples` are not read.

- **Consumer packages stay independent.** They depend on the root package
  only through `path: "../.."`, and they import only public products.
  CoreConsumer must not link AVFAudio or AVFoundation. Example test targets
  may use `@testable`.
- **Host apps own permission, the audio session and lifecycle.**
  - The macOS host requests permission only behind an explicit flag.
  - The iOS host prepares capture before requesting permission, and
    activates and deactivates its own session.
  - The entitlements are only `com.apple.security.device.audio-input`.
    `Info.plist` carries `NSMicrophoneUsageDescription`.
- **Success comes only after reconciliation.** A host awaits the capture
  owner's `finish()` and checks for unexpected stops and gaps before it
  writes a "completed" receipt. Review has caught a premature success
  receipt before.
- **No signing assets.** No `DEVELOPMENT_TEAM`, provisioning profiles, audio
  recordings or personal data.
- **Shared source files.** The iOS host project compiles some source files
  from `MacOSCaptureHost` and `SessionWorkflow`, so edits to those files
  must still build for iOS.
- **Allowed in Examples but not in `Sources/`:** `print`, `exit()`,
  `Task.detached`, polling sleeps, permission requests, and direct
  `AVAudioSession` configuration.

## Do not report

- Formatting. `Tools/format.sh --check` runs swift-format in strict mode in
  CI.
- What CI already enforces:
  - actionlint syntax;
  - provenance hashes and inventory (`Tools/verify-provenance.py`);
  - package-graph and link checks (`Tools/verify-package-graph.py`);
  - golden contract bytes;
  - the network-denied consumer run.
- Pinned toolchain versions treated as nonexistent or future: Xcode 27.0
  (27A266a), macOS, iOS and watchOS 27, Swift 6.4, Python 3.14.8, Praat
  7.0.02, and the `xcode-27` runner label.
- Missing physical-device evidence (issue #74), the missing license file and
  the failing publication check (issue #78), and the absence of
  `@available` or back-deployment.
- Dense, terse prose in documentation and comments.
- Large generated files read line by line: JSON goldens under
  `Tests/**/Fixtures/`, `Configuration/provenance.json`,
  `Benchmarks/Package.resolved`, and the raw CSV and JSON files in
  `Documentation/Evidence/`.
- The intentional memory and thread bugs in `Tools/SanitizerProbe/`.

## Area instructions

Each of these files adds checks for changes under its directory. Name paths
in backticks rather than linking to repository files. A link to a file that
a PR modifies can cause the review instructions to be skipped. A `REVIEW.md`
inside a SwiftPM target directory must be listed in that target's
`exclude:` in `Package.swift`. Otherwise SwiftPM warns about an unhandled
file on every build.

- `Sources/HDXLVoiceProcessing/REVIEW.md`: core DSP, contracts and identity
  rules, and pinned-reference quirks.
  - `Sources/HDXLVoiceProcessing/Contracts/REVIEW.md`: canonical bytes,
    validators and wire impact.
  - `Sources/HDXLVoiceProcessing/Sessions/REVIEW.md`: archive wire format
    and bounded decoding.
  - `Sources/HDXLVoiceProcessing/Scheduling/REVIEW.md`: schedule hashes,
    chunk invariance and region resets.
  - `Sources/HDXLVoiceProcessing/PersonalTargets/REVIEW.md`: holdout
    integrity, metric definitions and activation.
  - `Sources/HDXLVoiceProcessing/Calibration/REVIEW.md`: deterministic
    splits and cache keys.
  - `Sources/HDXLVoiceProcessing/Masks/REVIEW.md`: selection algebra and
    independence from periodicity.
- `Sources/HDXLVoiceProcessingAudio/REVIEW.md`: real-time capture path,
  atomics, loss, host ownership, lifecycle and archive I/O.
- `Sources/HDXLVoiceProcessingVisualization/REVIEW.md`: display meaning,
  isolation and bounds.
- `Tools/REVIEW.md`: fail-closed gates, pinned downloads, artifact privacy,
  and Python tests.
  - `Tools/Reference/REVIEW.md`: pinned Praat recipes, reference identity
    and strict parsers.
- `.github/REVIEW.md`: workflow security, path filters and artifacts.
- `Configuration/REVIEW.md`: toolchain and provenance coupling, and policy
  fields.
- `Benchmarks/REVIEW.md`: package isolation, measurement modes and controls.
- `Documentation/REVIEW.md`: claims, evidence scope, and the match between
  guides and code.
