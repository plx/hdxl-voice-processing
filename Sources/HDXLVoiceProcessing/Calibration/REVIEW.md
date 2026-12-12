# Review instructions: calibration datasets and analysis

These checks add to the root and core `REVIEW.md` files for changes under
`Sources/HDXLVoiceProcessing/Calibration/`. This code holds personal
calibration records, deterministic dataset splits and cached analyses. The
specification is in `Documentation/Calibration.md`.

## What Important means here

- **A non-deterministic or leaky split.**
  - Split grouping by acquisition UUID or content hash is transitive.
    Related takes must never straddle the fitting and holdout partitions.
  - The draw is derived from SHA-256 so that it is independent of the
    randomized `Hasher`, platform byte order and caller array order. Flag
    any change that introduces a random number generator, `hashValue`, or a
    dependency on input order.
- **A stale cache.**
  - The cache key must include every input listed next to the key in
    `CalibrationAnalysis.swift`.
  - Bump the implementation version for any change to decoding, selection,
    metric extraction or summaries. Without a bump, results computed before
    the change would be reused.
- **An unbounded decode.** `decode(Data)` checks the byte bound before any
  JSON parsing. Keep the resource limits documented in
  `Documentation/Calibration.md` in force.
- **Production instructions mixed with listening labels.** These are
  separate concepts, and labels must never feed back into production
  metadata.

## Always check

- Labels and conditions are personal data. They must not appear in
  diagnostics, errors or logs.
