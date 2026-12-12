# Review instructions: HDXLVoiceProcessingVisualization

These checks add to the root `REVIEW.md` for changes under
`Sources/HDXLVoiceProcessingVisualization/`. This optional SwiftUI product
displays immutable Core results. It owns no capture, audio session,
permission or long-lived tasks. The contracts are in
`Documentation/Visualization.md` and `Documentation/AlgorithmInspector.md`.

## What Important means here

- A displayed value whose meaning differs from the Core result, for example:
  - an absent estimate drawn as 0;
  - a unit silently converted, or dropped;
  - curves joined across a profile, epoch or origin boundary;
  - a selection mapped to the wrong source samples.
- A dependency on `HDXLVoiceProcessingAudio`, AVFAudio or AVFoundation, or
  capture, permission or session code in this target.
- A data race or isolation violation, for example a main-actor store mutated
  off the main actor.
- Unbounded retention or rendering work, for example whole-history work in
  `body` or `Canvas`, or a limit replaced by silent truncation.

## Always check

- **Dependency boundary.** Allowed imports are SwiftUI, CoreGraphics,
  Observation, Foundation and Core. `Tools/verify-package-graph.py` enforces
  the package graph. Still flag a new import or a capture-related type that
  the graph check cannot see, such as code copied in from Audio.
- **Isolation.** `VisualizationMetricStore` is `@MainActor @Observable` and
  owns no tasks. Snapshots and plot data are immutable `Sendable` values,
  built on a worker or control path. They are not built in a view `body`.
- **No invented values.**
  - An unavailable outcome stays unavailable, with its reason.
  - Unsupported unit conversions and nonfinite values throw. They are not
    hidden.
  - The original outcome and unit are retained alongside any formatted text.
- **Source time.**
  - Subtract integer sample positions before converting to `Double`.
  - Intervals are half-open. A zero-length interval is a cursor.
  - A source matches only when its epoch and sample rate are equal.
  - Separate profiles, epochs or origins are separate series.
- **Selection.**
  - `select` rejects a foreign source.
  - A series change clears selection and inspection.
  - A stale ID is refused.
  - A segmentation selection returns the original segments, not clipped ones.
- **Bounds.**
  - `VisualizationLimits` caps measurements, scalars, segments and metadata
    bytes. Adapters throw `capacityExceeded` rather than truncate.
  - Text is charged to the metadata budget before it is retained.
  - Raster and intensity data are built once at construction.
  - Waveform envelopes are bucketed to at most `min(4096, width)` buckets.
- **Inspector.** `InspectionHistory` defaults to `.disabled`. Unsampled frames
  must never invoke the projection.
- **Previews.** Preview fixtures use synthetic data and the
  `synthetic-preview-only` profile name. They never start capture and never
  read user files.

## Intentional: do not flag

- `AcousticPlotData` sorts metric columns by center, while
  `VisualizationMetricSnapshot` rejects unordered input. These are different
  contracts.
- `InspectionHistory` evicts its oldest entries rather than throwing; this is
  documented.
- `FrozenInspectionExperimentView` runs Core DSP off the main actor after an
  explicit button press. Plot and inspector preview fixtures run Core DSP on
  synthetic signals.
- `try!` inside `#Preview` blocks.
- `value == 0 ? 0 : value`. This normalizes negative zero for display.
