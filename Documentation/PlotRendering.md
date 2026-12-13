# Dense plots, live updates and accessible inspection

A screen column can cover thousands of samples. The display reduces a bounded
snapshot to fit the viewport. Its cursor still selects the original measurement,
frequency bin or sample. Neither the cursor nor the drawing path rewrites an export,
runs an estimator, or adds smoothing. A method's own temporal support, such as
CPPS smoothing, travels with the measurement.

## Connect one live feed

Subscribe once per visible panel, even when it shows several plots. This example
accepts one immutable, complete rolling history per publication. A host can
substitute a bounded, multi-metric snapshot and return several plots together.

```swift
import HDXLVoiceProcessing
import HDXLVoiceProcessingVisualization
import SwiftUI

@MainActor
struct LiveMetricPanel: View {
    let visible: Bool
    let axis: VisualizationTimeAxis
    let subscribe: @MainActor @Sendable (ResultDeliveryPolicy) async throws
        -> ResultSubscription<VisualizationMetricSnapshot>

    var body: some View {
        AcousticLivePlots(visible: visible, subscribe: subscribe) { [axis] snapshot in
            [try AcousticPlotData(metric: snapshot, axis: axis)]
        }
    }
}
```

The host's serialized control path owns the [publisher](ResultDelivery.md).
Forward the requested `.newest(capacity: 1)` policy to its `subscribe` method.
For Audio's `CaptureResultSnapshot`, supply the lifecycle's `subscribeResults`
in the host, and adapt only the already owned results. Keep durable delivery and
acquisition-loss accounting independent. Carry gaps, statuses and any history the
display needs in the snapshots. Reconstructing a history from the last value of
each delivered snapshot loses observations whenever a newer snapshot replaces one.
Never build plots, wait for the UI or publish from the capture callback.

- **Cadence.** One SwiftUI task takes the newest snapshot, runs the projection
  off the main actor, publishes the batch together and waits at least 100 ms before
  taking another. This caps sustained publication at 10 Hz per active feed. A slow
  projection or busy main actor reduces that rate. There is no catch-up burst and
  no timer when idle. SwiftUI may also repaint for gestures, resizes or environment changes.
- **Retention.** The subscriber has one replaceable slot. One input can be in
  preparation while the view shows one completed batch. A batch contains up to four
  plots on one acquisition clock. Across those plots, the combined limits are
  4,096 observations, 262,144 scalars including retained intermediates,
  8,192 boundaries and markers, and 1 MiB of charged UTF-8 metadata.
  A bad policy, failed projection or oversized batch ends that subscription and
  shows an unavailable state. Bound upstream history and temporary allocations too.
- **Visibility.** Set `visible` to false for retained hidden tabs or sheets. Inactive
  scenes, disappearance and cancellation release the panel's data and cancel the
  subscription. A synchronous projection already running can finish, but its result
  cannot replace a new feed. If a subscription request is still in progress,
  its replacement waits for it to return and release the old slot. A host should
  promptly finish or cancel a pending request when the task is cancelled. Only
  the latest replacement waits. Each reappearance needs a fresh subscription.
  The new mailbox coalesces until the previous projection finishes. No second
  projection starts in the meantime. Keep the panel's identity stable and change
  `feedRevision` when replacing the feed or projection, for example when a user
  chooses a different analysis preset. Replacing the panel itself with a new
  SwiftUI identity creates an independent coordinator. A change of series or
  acquisition clock clears the panel's local selection.
- **Replay.** Use [the comparison workspace](Replay.md) for recorded files.
  `refreshPlayback(visible:read:)` samples the playing take at most 20 times a
  second. Commands still update immediately. Stop sampling while hidden.

## What the marks mean

The drawing budget is one group per horizontal point inside the plot, capped at
4,096 groups. Widths below a point use one group. Grouping starts from the visible
original indices. A pair of clipped edge groups cannot import an offscreen peak.
The text readout and the Previous and Next buttons always use original indices.

| Input | Drawing rule | Prepared data |
| --- | --- | --- |
| Waveform | Show the minimum and maximum of each consecutive sample group. Turning off the envelope shows connected individual samples at full resolution and disconnected extrema at lower resolution. | Aligned extrema blocks starting at 16 samples. |
| Metric, spectrum | Place extrema at their original times or frequencies. Irregular measurements are discrete. A full-resolution spectrum can join consecutive valid bins. A cross indicates missing support and a triangle indicates a warning. | Each block keeps original extremum indices and the first missing and warned indices. Totals and individual reasons remain available. |
| Inspector curve | Display a continuous full-resolution curve or one vertical extent per dense group. Inspect any original lag or bin. | The same block structure with a separate immutable axis extent. |
| Spectrogram, power cepstrogram | Combine adjacent bins and consecutive equal-count time groups in linear power. Apply log, density or RMS conversion only to the resulting mean. | At most 128 ordinate rows and fewer than twice the original number of time columns across levels. The finest row groups also retain their unquantized values for accessibility. |
| Replay | A waveform bar spans its bin's min/max. Metric dots preserve the time of each extreme. Crosses and triangles flag unavailable and warned observations. Mask stripes occupy opposite edges. | At most 4,096 initial bins per lane plot and successively halved rows. |

The trace cache uses fewer than one summary for every eight input values.
Missing source intervals are merged for drawing and indexed separately in exact
integer samples for hit testing. The five marker families each keep a representative
per visible group. Zoom or open the overlay list to disambiguate nearby annotations.

Image cells use the original hop and source support. Each time tile has equal
weight per included column, regardless of how much support the windows share.
A missing column or a break between cells makes the mixed tile blank. Inspect it
at a finer scale to see the valid neighbours. A valid zero in a measured frame
participates in a power average. Zero alone has no log value. An entire frame with
unavailable presentation, including a silent log frame, interrupts aggregation.
The colour scale clamps to the finite original display range. A grouped value
outside it remains numeric in the accessible slice. The image pyramid stores
complete pairs only. At a clipped edge it can draw one extra tile per level on
each side. Custom limits still cap an image at 16,384 columns.

## Read or adjust a chart

[Canvas](https://developer.apple.com/documentation/swiftui/canvas) lets dense
rasters, sparse time cells, exact extrema and multiple status lanes share one
coordinate transform. Its individual marks have no automatic accessibility.
Each plot supplies a [chart descriptor](https://developer.apple.com/documentation/swiftui/view/accessibilitychartdescriptor(_:)),
text summary and selection. Audio graphs use disconnected points with up to
64 groups of two extrema. A heatmap exposes the selected time slice across
frequency or quefrency, with power or its labelled presentation on the second axis.
A missing value contributes no numeric point. See Apple's
[chart guidance](https://developer.apple.com/design/human-interface-guidelines/charts)
and [accessibility fundamentals](https://developer.apple.com/documentation/swiftui/accessibility-fundamentals).

1. Focus a plot with the keyboard or VoiceOver. Adjust, or press Left and Right,
   to step through time, waveform samples or spectrum bins. For an image, use Up
   and Down or the labelled bin buttons to change frequency or quefrency.
2. Compare the selected raw value, units, warnings and half-open sample bounds.
   The ≈ prefix indicates a compact rendering. Open **Exact value** or
   **Exact values** to copy full precision. Sample indices never use
   this rounding. Long intervals show the exclusive end on a separate line.
3. Check a gap, missing estimate and empty history. Try narrow and wide layouts
   at large Dynamic Type, Increase Contrast, Differentiate Without Color and
   Reduce Motion. On a phone, verify vertical scrolling over inspector curves.
   Use **Select support**, zoom, clear and switch away during live updates.
4. Leave spoken live announcements off by default. With `announceStatus: true`,
   only a change in the history's availability or warning status can trigger an
   announcement, at most once per three seconds. Individual updates stay silent.
   Changing this preference keeps the existing feed, batch and selection.

[Reproduce the measurements](../Tools/Visualization/README.md#plot-phase-measurements).
Physical-device performance and the full spoken VoiceOver journeys remain
[pending physical validation](https://github.com/plx/hdxl-voice-processing/issues/74).
