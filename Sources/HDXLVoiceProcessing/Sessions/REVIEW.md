# Review instructions: session archives

These checks add to the root and core `REVIEW.md` files for changes under
`Sources/HDXLVoiceProcessing/Sessions/`. This is a versioned binary
interchange format. Files written today must decode identically later, and
untrusted files must never cause unbounded allocation. The specification is
in `Documentation/SessionArchiveFormat.md` and
`Documentation/SessionInterchange.md`. Atomic file storage and media replay
are in the Audio product. See `Sources/HDXLVoiceProcessingAudio/REVIEW.md`.

## What Important means here

- **Renumbered wire values.**
  - The scalar wire tables in `SessionArchiveScalarWire.swift` are explicit
    and immutable. Never derive them from `CaseIterable` order. Never insert
    a case mid-table; append it.
  - `SessionArchiveRecordKind` uses implicit raw values after `header = 1`,
    so inserting a case anywhere except the end renumbers the format.
  - A new mask tag changes the fixed coverage block and needs a wire-version
    decision.
- **Allocation before a limit check.** Lengths, counts and nesting must be
  checked against the archive limits before any buffer, array or string is
  allocated. The hard maxima are validated in `SessionArchiveContracts.swift`.
- **A relaxed decoder.**
  - There is no forward compatibility.
  - Unknown records, kinds or fields are errors.
  - Reals reject negative-zero bit patterns and nonfinite values.
  - Fields that must be explicit `null` (series mask, replay-plan mask, and
    gap `missingSource`) must stay explicit.
  - Metadata must re-encode byte-identically.
- **Activation from an unverified archive.** A target or replay may activate
  only from a `.completed` seal plus a matching fresh evaluation. An archive
  recovered from a prefix is for inspection only and never activates.
- **Sink failure that does not end the writer.** A writer sink failure is
  terminal. Writing never continues after a failed append.
- **Private data in a public error.** `SessionArchiveError` carries only
  stable codes, never paths, labels or payload bytes.

## Always check

- Archiving a new algorithm profile requires a new `SessionArchiveProfile`
  kind and an update to `Documentation/SessionArchiveFormat.md`. Profiles
  without a kind must be rejected explicitly, never coerced.
- The byte-for-byte fixtures in
  `Tests/HDXLVoiceProcessingTests/Fixtures/Sessions/` pin the wire format. A
  wire change must update them deliberately, explain the regeneration in the
  PR, and keep the deliberately malformed fixtures (`interrupted-v1.hvps`,
  `partial-v1.hvps`) failing in the documented way.
