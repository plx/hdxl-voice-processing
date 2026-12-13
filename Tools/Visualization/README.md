# Visualization adapter evidence

Run from the root with the pinned toolchain:

```sh
python3 Tools/Visualization/benchmark.py --output .build/visualization-evidence
```

The output directory must be new. The runner builds the independent
`Examples/VisualizationConsumer` in release mode, verifies the configured
Xcode/Swift/SDK/host/Python versions and records source SHA-256 values before/after
measurement. Five fresh processes each run eight workloads. Input construction,
profile preparation and three warmups per workload are excluded from timings.

| Phase | Workload | Timed operations per process |
| --- | --- | --- |
| Metric construction | 128 and 4,096 prebuilt scalar results; one unavailable per 257; large absolute source positions | 100 complete snapshot validations, including ordering/series and metadata bounds |
| Publication with observer | Alternating two prebuilt overlapping histories of the same sizes | 1,000 main-actor replacements, one rearmed Observation subscriber, retained exact inspection and result consumption |
| Owned waveform construction | 4,096 and 262,144 synthetic `Double` samples | 100 frame constructions, including finite-array validation and typed axes; Swift COW sharing is allowed |
| Validated frame adaptation | The same sizes, already validated as Core intermediates | 100 wrappers retaining the original owned buffer, support, profile and axes |

Publication consumes genuinely changed snapshots; publishing the same snapshot
would let Observation suppress notifications and would not measure delivery. Each
update must notify its one subscriber. The observer runs synchronously and does not
render a SwiftUI view. Construction consumes every returned count and checks exact
source/array endpoints. This is a synthetic adapter baseline, not a DSP, plot-frame,
audio-callback, allocator, device-energy or end-to-end latency benchmark.

The native report records DispatchTime uptime durations, minimum/upper median/
nearest-rank p95/maximum, counts, warmups and observed notifications. Python checks
the complete process/workload population, integer finite/nonzero ordered timing,
expected result consumption and exact observer counts. Eleven negative controls
verify rejection of missing/duplicate work, corrupt timing/counts, wrong scope,
profile drift and extra fields. `result.json` includes raw process reports and the
median/minimum/maximum of the five process medians. No shared-runner wall-time
threshold is imposed; timings provide evidence for the later plotting budget.

The `Visualization evidence` workflow also runs the adapter/Observation tests and
retains 36 synthetic macOS SwiftUI state-panel PNGs and 34 acoustic plot PNGs.
The gallery covers 17 fixed-history plots at 350 and 800 points with a selected
observation. The phone-sized layout requests accessibility Dynamic Type.
A separate iOS 27.0 Simulator job executes the same gallery using native iOS
SwiftUI. Its artifact contains the 34 acoustic plot PNGs and eight inspector PNGs, the test summary and the
attachment manifest. Run `python3 Tools/Visualization/ios_plots.py` from the
package root with the pinned Xcode version and a fresh
`.build/visualization-ios-evidence` destination. The runner creates and
removes its own simulator. Physical-device qualification is tracked in #74.
Full correctness and sanitizer lanes run the same tests with the complete suite;
generic iOS device/simulator builds check all three products and both independent
Core/Audio consumers. Artifact output contains synthetic fixtures and tool/source
metadata only, with account paths redacted in captured logs.

## Inspector capture costs

Run `python3 Tools/Visualization/inspector.py --output .build/inspector-evidence`. The public Release consumer runs one process per mode in each of three rotated trials. All modes process the same 16 warmup and 240 measured synthetic YIN frames and verify the same frequency checksum. The reference mode calls the processor alone. Disabled sampling skips projection, selected sampling captures frame 120, and live sampling captures every fourth frame and retains the most recent eight.

The raw reports retain all frame durations and each captured projection’s duration. The summary reports paired trial differences in mean frame latency, exact retained curve payload and UTF-8 metadata, and change in the process peak resident size measured by Darwin getrusage. Allocator rounding, scheduler variation and an earlier high-water mark affect RSS. An eight-frame history also retains fixed-size records and array storage. The tests verify record and byte budgets independently. The visualization CI artifact contains these reports alongside the macOS renders. The iOS 27 Simulator gallery exercises pitch, CPP, unavailable perturbation and frozen comparisons at both widths.

## Plot phase measurements

Run `python3 Tools/Visualization/plots.py --output .build/plot-trials` with
the configured tools. Supply a fresh relative destination below `.build` without
parent traversal or symlinks. Three fresh Release test
processes each run four warmups and 48 measured iterations. Each iteration
performs four separate operations.

| Operation | Timed work |
| --- | --- |
| `levelAnalysis` | Process 4,800 mono samples at 16 kHz through a prepared level analyzer, consuming mean square for each 400-sample window at a 160-sample hop. |
| `coalescedDelivery` | Publish 4,096 alternating references to prebuilt immutable plots into a single latest-only mailbox and await one result. This includes 4,095 intentional replacements. |
| `hitAndSeek` | Resolve a spectral bin and look up a changing replay cursor against a prepared track. |
| `twoPlots350`, `twoPlots800` | Request an offscreen SwiftUI raster of a 262,144-sample waveform and a 1,019 × 257-bin matrix at 350 or 800 points wide, 308 high, scale one. Each width has 24 measured iterations. |

The run keeps raw uptime durations in nanoseconds, medians, nearest-rank
p95 and maxima per process. The receipt includes input sizes, delivered work,
paint and inspection counts, mailbox high water, toolchain and source hashes.
Each trial writes one fresh JSON file at `HDXL_PLOT_REPORT`. The runner limits each
Swift test process group to 900 seconds and 8 MiB of combined diagnostics. The
report also has an 8 MiB limit. The validator checks all 1,558 expected level
windows, requires both plots to draw data on every iteration including warmups,
rejects incomplete phase samples and requires positive integral durations. Each width uses two independent drawing counters, one for each plot. Each starts
its sampling sequence with two warmups. Input signposts use a separate counter.
Fixture and cache creation, renderer construction and post-call assertions lie
outside the timing windows. These measurements describe the synthetic host workload.
They cannot establish display refresh, input-to-photon delay, capture latency or
device battery life. The [interaction checklist](../../Documentation/PlotRendering.md)
and [physical follow-up](https://github.com/plx/hdxl-voice-processing/issues/74)
cover those separate questions.
