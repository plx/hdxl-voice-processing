# Review instructions: shared scheduling

These checks add to the root and core `REVIEW.md` files for changes under
`Sources/HDXLVoiceProcessing/Scheduling/`. One numerical scheduler feeds the
Levels, YIN, CPPS, HNR and SWIPE′ lanes from memory, files, batches and live
transfer. Results must not depend on how the caller chunks its input. The
specification is in
`Documentation/Architecture/0004-shared-scheduling.md` and
`Documentation/SharedScheduling.md`.

## What Important means here

- **A changed schedule hash for an existing configuration.**
  - In `AnalysisScheduleProfile`, the `levels`, `pitch` and `cpps` lanes
    encode an explicit `null`.
  - The later optional lanes (`hnr`, `swipePrime`) use `encodeIfPresent`, to
    preserve every baseline schedule hash.
  - Any new optional lane must follow the `encodeIfPresent` pattern, and the
    decoder must keep requiring the original three keys.
- **Results that depend on chunking.** Fixed source tiles make dispatch order
  deterministic. Tile size is a resource choice. It is not part of the
  numerical identity and must not change numbers.
- **Silent substitution of a recipe.** Continuous mode must reject
  whole-interval recipes. It must never substitute the preview recipe
  silently.
- **Regions joined across a mask boundary.** Every selected region finalizes
  and resets all dependent kernel state. Regions are never stitched, and no
  undocumented cross-region weighting is applied.
- **Wrong source mapping.** Local region coordinates must map back to exact
  original source positions through `AnalysisScheduleOrigin`. Capture epoch
  and analysis-continuity epoch are distinct identities.
- **A lane that runs after a failure.** Each lane runs only while it is in
  the prepared state with no recorded callback error.

## Always check

- Dispatch order is Levels → YIN → CPPS → HNR → SWIPE′. A change to it must
  be deliberate and documented. `SharedScheduling.md` currently lists only
  the first three lanes.
- Bounds: the tile size and the region limit are validated. Prefix counts
  avoid rescanning history or allocating per-frame coverage arrays.
- Declared lookahead is not added to `effectiveDelaySeconds`. Frame center
  and dependency support stay separate concepts.
- Raw eligible and selected analyses keep separate population provenance and
  coverage. Coverage tags overlap and must never be summed.
