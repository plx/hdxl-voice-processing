# Change log

Versions here are proposals until the owner authorizes distribution.
The first candidate has no predecessor tag.

## 0.1.0-rc.1

### Available for review

- Core provides profiled PCM measurements, prepared analysis schedules,
  explicit availability and coverage, calibration and session interchange.
- Audio adds file analysis, capture adapters and bounded delivery for
  macOS 27 and iOS 27. The host controls permission and capture intent.
- Visualization adds plots, inspection and replay. The optional personal
  target workflow requires compatible evidence and can abstain.
- Six DocC tutorials and separate Swift clients exercise the public APIs.

### Compatibility and limits

- Source distribution uses Swift 6.4. The session archive format is 1.0.
  Preserve full numerical profile identities when comparing values,
  reusing cached analyses or applying a fitted target.
- Direct external pitch estimates must match their declared frame length
  before harmonic analysis. Recompute older results when the observation
  and recipe disagree about source support.
- Spectral replay accepts only `resolved-spectral-selection` version 1
  for a selection fingerprint. Recreate incorrectly labeled rows from
  the original source and mask.
- A long-term spectrum with upstream conditioning now rejects a selection
  fingerprint at initialization, just as it rejects the original mask.
- iOS capture now recognizes a delayed category change from a route without
  input during startup. An actual configuration change still ends the epoch.
- The Watch experiment covers only a short recorded segment and a level
  result. Physical capture, route changes and sustained device budgets
  remain pending under [#74](https://github.com/plx/hdxl-voice-processing/issues/74).
- Project licensing remains an owner decision under
  [#78](https://github.com/plx/hdxl-voice-processing/issues/78).
  No publication is authorized.
