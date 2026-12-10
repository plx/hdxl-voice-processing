# Review instructions: Contracts

These checks add to the root and core `REVIEW.md` files for changes under
`Sources/HDXLVoiceProcessing/Contracts/`. The shared contracts
(`MeasurementOutcome`, `ScalarEstimate`, `MeasurementResult`,
`AnalysisProfile`, `SourceInterval`, `SourceDiscontinuity`,
`ProcessorContract`, and the canonical contract coding) affect every result
identity, every golden fixture, and the session archive wire format.
`Documentation/Architecture/0002-measurement-contracts.md` is the
specification.

## What Important means here

- **A change to the canonical bytes of an existing value.** Golden contract
  bytes (`profile-v1.json`, `result-v1.json`, `ContractTests`) are pinned. A
  change to encoding, key naming, normalization or hashing needs an explicit
  schema or canonicalization migration and a version bump. Regenerating the
  goldens does not count.
- **A relaxed validator.**
  - `ScalarEstimate` rejects nonfinite values and any confidence outside
    `0...1`.
  - An available result with zero included samples is invalid coverage.
  - `SourceInterval` is half-open, nonnegative and overflow-checked.
  - Structural profile validation rejects invalid sizes, rates, channels,
    identifiers and nonfinite settings.
- **A new enum case with no wire decision.** Adding a case to
  `UnavailabilityReason`, `MeasurementUnit`, `MeasurementWarning` or a mask
  tag affects the explicit tables in
  `Sessions/SessionArchiveScalarWire.swift`, as well as the documentation in
  `Documentation/SessionArchiveFormat.md`. The PR must append to the wire
  tables deliberately, or must state why the archive rejects the new case.
- **Unit erasure.** A convenience that converts between units implicitly or
  drops the unit, for example percent versus fraction, or dB versus dBFS
  versus SPL. An SPL descriptor is not evidence of calibration.

## Always check

- Documentation drift. ADR 0002's table of unavailability reasons predates
  some cases that the code now has. When a PR adds or renames a reason,
  update `Documentation/SessionArchiveFormat.md`, and preferably the ADR
  table too.
