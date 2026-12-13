# ADR 0005 — Public clients, stability and compatibility

Accepted for initial bring-up in [#70](https://github.com/plx/hdxl-voice-processing/issues/70).
This describes the candidate API. Publication and the choice of a first
stable tag remain owner decisions.

## What a client can rely on

Declare each product you import. Core depends on system numerical frameworks.
Audio and Visualization each use Core. Neither optional product depends on
the other. A microphone, a display and the benchmark harness are unnecessary
for the [scalar example](../../Examples/CoreConsumer/Sources/CoreConsumer/ScalarCPPS.swift).
[VoiceGuide](../../Examples/VoiceGuide/README.md) opts into all three products.

The [API inventory](../API/Inventory.md) lists the default exported names,
including platform-specific types and public extensions. The following policy
applies to that entire surface. In particular, a public initializer or a
`Sendable` conformance is part of the client's contract.

| Area | Decision |
| --- | --- |
| Product names, PCM and sample-clock contracts, profiles, units, availability and scalar outcomes | Preserve source and meaning for a stable major version. Require an explicit migration for a breaking change. |
| Prepared processors and schedules, including callbacks, selection, gaps, cancellation and reset | Preserve documented sequencing, lifetimes and status semantics. Workspace sizes, buffer addresses, internal sharing and implementation strategy can change within published bounds. |
| Audio adapters, session APIs, publication, calibration and playback | Preserve declared platform availability, authority, intent, termination and ownership contracts. See [the ownership review](../API/Ownership.md). Hosts own authorization, app lifecycle, signing and session policy. |
| Visualization, replay workspaces, teaching fixtures, diagnostics and optional personal feedback | Preserve the exported source contracts within a stable major version. Exact layout, timing, rendering and instrumentation output are implementation choices. Qualitative interpretations and feedback effectiveness remain experimental. |
| APIs marked exploratory or limited in the [register](../Profiles/README.md) | Experimental measurement or interpretation scope. Preserve recipe identity and explicit availability even for experiments. A new estimator, heuristic or fit requires its own evidence. |
| `KernelBenchmarkAccess`, package-only adapters, test support, probe executables, examples and scripts | Development interfaces outside the default public product guarantee. The [benchmark harness](../../Benchmarks/README.md) explicitly opts in. The [Watch probe](../WatchFeasibility.md) has a separate, limited capability decision. |

Apply the [Swift API design guidelines](https://www.swift.org/documentation/api-design-guidelines/).
At a call site, distinguish sample frames from interleaved scalars, indices
from absolute starts, seconds from sample counts and Hz from inverse seconds.
Preserve the exact unit on the descriptor. For example, a dB ratio cannot
stand in for dBFS or calibrated SPL. Validate declared formats, channels,
finite settings, capacities and supported combinations before starting work.
Configuration and lifecycle errors throw. An unavailable acoustic observation
is a result with a reason. Keep its profile and timing. An available result
can still carry warnings. See [measurement contracts](0002-measurement-contracts.md).

## Make four independent decisions for each change

1. **Swift source.** Follow [Semantic Versioning](https://semver.org/).
   During 0.x development, call out breaks in the next minor release.
   After 1.0, breaking a public contract requires a major release. Add
   compatible API in a minor release and reserve patches for compatible
   fixes. Check overload resolution, protocol requirements, exhaustive
   switches, actor isolation, generic constraints, default arguments,
   result lifetimes and minimum platforms. Deprecate with a replacement
   where possible. Distribute source through SwiftPM. There is no binary
   stability promise across compilers.
2. **Numerical identity.** Compare the implementation and the fully
   materialized settings. A new parameter value changes the fingerprint.
   If the same settings would change units, processing, conditioning,
   window alignment, selection, edge policy, validity, aggregation or
   numerical meaning, version the affected algorithm and every dependent
   identity. Review profile fixtures and the independent reference again.
   A change classed as a source-compatible fix may still need this step.
3. **Wire format.** Version the schema separately. Current profile and
   result contracts use schema 1. [Archive 1.0](../SessionArchiveFormat.md)
   rejects unsupported wire versions, unknown records and unknown fields.
   Adding a field to Swift can break an old decoder. Preserve old fixtures.
   A future explicit importer must retain original provenance, validate
   the complete source data and write a distinct migrated document.
4. **Reuse and activation.** Compare recording identity, profile digest,
   implementation, task, selection and acquisition conditions. See
   [calibration reuse](../Calibration.md) and [session import](../SessionInterchange.md).
   Changing only a listening label may allow numerical cache reuse while
   requiring a new fit. Changing smoothing requires new analysis. Verify
   held-out evaluation and acquisition scope again before activating a
   target. A readable, inspectable target can still be ineligible for use.

The [compatibility test](../../Tests/HDXLVoiceProcessingTests/ProfileCompatibilityTests.swift)
round-trips a cached record, doubles only the CPPS time window and holds
the example scalar summaries constant. The schedule identifier stays the
same, the digest changes, the old record fails validation, and the old
model abstains on the new observation. Validation evidence for that new
profile cannot qualify the old fit.

## Precision and reproducibility

Keep the Float32 or Float64 PCM format, effective bandwidth, operation
precision, toolchain and target with the result. A Double implementation
can consume widened Float input. Widening cannot restore rounded samples.
Consult each registered recipe before converting.

On the [equivalence matrix](../Evidence/algorithm-equivalence.md),
the comparisons require exact status, timing, selection and coverage.
For the tested native Float32 spectral path the power tolerance depends on
FFT length and row peak. Derived centroid and spread allow one millionth of
Nyquist in Hz, while slope allows 0.001 dB per octave. Those tolerances
have a specific input and comparison scope. A different architecture,
compiler, SDK, decoder, precision or reference method requires a new run
under the applicable method limits. Keep failed frames in the report.
A passing mean cannot excuse a frame failure. There is no package-wide
promise of identical floating-point bits.

## Review a proposed change

Use the [pinned build](../../Configuration/build.json) on an arm64 Mac
from a fresh checkout. The public client check needs both SDKs. It
checks the local dependency of every SwiftPM example and every Xcode
example project against this checkout.
SwiftParser from the Xcode toolchain inspects imports and unchecked
conformances, including inactive platform branches. The iOS executable
builds without signing.
For simulator and foreground examples, follow the
[developer guide](../DeveloperGuide.md).

```sh
python3 Tools/Documentation/build.py
swift test -Xswiftc -strict-concurrency=complete --filter changingOnlySmoothing
python3 -m unittest discover -s Tools/Tests -p test_public_api.py
```

The [builder](../../Tools/Documentation/build.py) extracts the public
graphs from the actual Mac and iOS client dependencies. A package-wide
symbol dump can include development traits. The merged archive contains
both platforms. The adjacent `.build/VoiceProcessing.api.json` contains
the individual declarations. Compare it to a previous checkout's inventory
generated with the same toolchain. The digest includes declaration spelling,
referenced type identities, membership, documented availability, generic
requirements, protocol conformances and their conditions, and declaring
files. Documentation wording, line numbers and checkout paths are
excluded. A file move or compiler spelling change may
therefore warrant review even when calls still compile.

If the API index changes, the build leaves the candidate JSON and fails.
Print a candidate for review and use SwiftPM's source comparison with
a known local revision, such as the base of the proposed change.

```sh
python3 Tools/API/candidate.py .build/VoiceProcessing.api.json
swift package diagnose-api-breaking-changes origin/main
```

Inspect changed declarations, defaults, error behavior and lifetime rules.
The fingerprint flags drift. It cannot classify compatibility, detect
changes inside a function body or replace a test against an old client.
Record decisions on each of the four axes above, review any candidate
replacement and run the gate again with a fresh `--output` path. A public
contract regression or unreviewed ownership exception blocks a release.
Device qualification remains [pending physical validation](https://github.com/plx/hdxl-voice-processing/issues/74).
