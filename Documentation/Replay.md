# Replay a recording and compare measurements

[Issue #63](https://github.com/plx/hdxl-voice-processing/issues/63) connects
[session interchange](SessionInterchange.md), the finite analysis scheduler and
[SwiftUI visualization](Visualization.md). Core owns source coordinates. Audio
decodes files, runs the scheduler and provides output on macOS and iOS.
Visualization observes immutable data and sends commands back to the host.
Neither importing nor inspecting a recording starts a microphone.

## Open an explicit source

Call the file APIs on a worker. Supply a private, writable scratch directory.
Keep the asset while its player or analysis needs the original audio. Releasing
the last owner removes its temporary copy. Each analysis and player has an
independent file reader. Never modify or delete the private copy during use.
A recording snapshot retains source metadata and a channel-one peak envelope.
**Treat snapshots and results as private audio.** When there is one sample
per bucket, the exact decoded first-channel PCM can be recovered from the
extrema, even after the asset is released. Discard all dependent snapshots
and results as part of deletion. Hosts own file selection, access to external
documents, storage, retention and deletion.

```swift
import Foundation
import HDXLVoiceProcessing
import HDXLVoiceProcessingAudio
import HDXLVoiceProcessingVisualization

@concurrent
func load(_ url: URL, scratch: URL) async throws -> (ReplayAudioAsset, ReplayOverview) {
    let asset = try ReplayAudioAsset.importFile(
        at: url, scratchDirectory: scratch, limits: SessionArchiveReplayLimits(),
        waveformBuckets: 1024, shouldContinue: { !Task.isCancelled })
    return try (asset, ReplayOverview(asset.recording))
}
```

Import snapshots a regular file in 64 KiB chunks, hashes the actual bytes,
opens the snapshot through [AVAudioFile](https://developer.apple.com/documentation/avfaudio/avaudiofile)
and reads bounded Float32 PCM chunks. A host can supply an acquisition
origin, recording ID, trim and conditions. Without an origin, the file frame
number is the source coordinate. Preserve the same `originalRecordingID`
when reopening a trim. For multiple profiles on one recording, reuse one asset.

For a stored take, first inspect the archive and let the user choose an
embedded plan. `ReplayAudioAsset.openSession(at:planIndex:scratchDirectory:archiveLimits:replayLimits:)`
uses the same two-pass verified extraction as `SessionArchiveAudioReplay`.
It verifies the decoder receipt and copies the chosen original into its own
private lifetime, checking size and digest again. Allow scratch for both
temporary copies during this operation. `recording.archive` preserves the
archive ID, completion status, plan, series, original decoder and exact recipe.
The overview reports its own decoder and each completed analysis reports
the decoder used for that profile. Opening an archive never activates a target
or implicitly starts a computation. Omitted audio throws `missingMedia`.
The stored results remain available through `SessionArchiveFiles.inspect`.

## One clock from waveform to cursor

A `ReplayClip` covers one continuous verified mapping. Its source is a
half-open interval of sample frames in an acquisition epoch. For a frame `s`
in that interval, let `i = s - source.startSample`. Then

- The original file frame is `mapping.fileStartSample + i`.
- The elapsed time from the trim is `Double(i) / source.sampleRate`.
- A cursor at `source.endSample` is a terminal boundary with no sample.
- The segmentation lookup returns the original mask segment containing `s`.

Subtract the integer positions before conversion. A window at a source
position beyond 2⁵³ still has exact sample boundaries. Acquisition wall time
is retained for chronology. Changing the system clock cannot move a cursor.
A file mask must admit the entire clip in one continuous region for its
declared scope. Open the next verified mapping explicitly after a gap.
Playback stops at the boundary, without inserted silence or concatenation.

`ReplayRenderClock` anchors a schedule to its starting source cursor and
its first player sample. A subsequent rendered sample `p` advances by
`round(Double(p - firstPlayerSample) * sourceRate / playerRate)` source frames.
`playerRate` here is the **clock's sample rate**. The downstream varispeed
effect already changes how many source frames the player consumes per second.
Applying the speed twice would misalign the cursor. Half, normal and double
speed use varispeed, which also changes the audible pitch. Measurements
always describe the original media.

The adapter converts `lastRenderTime` to player time using
[AVAudioPlayerNode](https://developer.apple.com/documentation/avfaudio/avaudioplayernode).
It accepts valid [AVAudioTime](https://developer.apple.com/documentation/avfaudio/avaudiotime)
sample observations and uses available monotonic host ticks to reject stale
pairs. A refresh without new frames holds position. The readout follows the
render clock. Downstream filter, route and speaker latency can separate it
from acoustic presentation. No fixed hardware correction is assumed.
A committed seek gets a fresh render graph and generation so old timestamps,
filter history and completion callbacks cannot move the new cursor.

## Analyze without coupling analysis to playback

A `ReplayRecipe` names an exact `AnalysisScheduleProfile`, metric and producer.
Choose `.yin` or `.swipePrime` explicitly if both produce fundamental frequency.
Files are decoded at native rate and the requested precision through
`PreparedAudioFileSchedule`. Internal resampling retains the scheduler's
original frame placement, dependency support, mask and profile identity.

```swift
@concurrent
func compute(_ request: ReplayRequest, asset: ReplayAudioAsset,
             overview: ReplayOverview) async throws -> ReplayTrack {
    let analysis = try asset.analyze(
        request, maximumMeasurements: min(65_536, overview.limits.maximumMeasurements),
        shouldContinue: { !Task.isCancelled })
    return try ReplayTrack(analysis, overview: overview)
}

@MainActor
func refresh(_ lane: ReplayLane, recipe: ReplayRecipe, asset: ReplayAudioAsset) async throws {
    let request = try lane.begin(recipe)
    defer { lane.cancel(request) }
    let result = try await compute(request, asset: asset, overview: lane.overview)
    try Task.checkCancellation()
    try lane.publish(result)
}
```

Keep a host task handle per lane. Cancel that task on replacement or
teardown. `begin` clears the previous series and aggregates immediately.
Every accepted request has a fresh ID, including same-profile retries.
`publish` ignores a stale request. `cancel` only invalidates its own pending
request. A failed, cancelled or over-capacity analysis cannot publish a
partial series. Neither cancelling analysis nor pausing output cancels the
other operation.

## Host control and comparison

Construct `ReplayWorkspace(primary:)` for one overview. For two lanes use
`init(primary:secondary:alignment:)`. Create a `ReplayPlayer(asset:owner:)`
for each independently playable source. Provide a separate host-owned
`ReplaySessionOwner` to arbitrate playback and capture. It must reject
`acquireReplay` while capture is reserved, starting or running, and block
capture until `releaseReplay`. The host also owns iOS category, route and
activation. A throwing acquisition must leave no reservation. Pause or stop
on interruption, device change, backgrounding and teardown. Release occurs
after output stops, including failure, completion and destruction. Avoid an
ownership cycle between the player and the session owner.

```swift
import SwiftUI

@MainActor
struct ReviewTakes: View {
    let workspace: ReplayWorkspace
    let a: ReplayPlayer
    let b: ReplayPlayer

    var body: some View {
        ScrollView {
            ReplayComparisonView(workspace: workspace) { side, command in
                try (side == .primary ? a : b).send(command)
            }
        }
    }

    // Call from the host's display refresh and stop refreshes when hidden.
    func samplePlayback(visible: Bool) {
        workspace.refreshPlayback(visible: visible) { side in
            (side == .primary ? a : b).observe()
        }
    }
}
```

The workspace asks for the current playing take at most 20 times per second
through `refreshPlayback`. Inactive panels and stopped playback skip the read.
Use `observe(_:on:)` for immediate command results and lifecycle changes. The
[plot guide](PlotRendering.md) explains the separate controls for live feeds.

The view has a scrubber, previous/next frame buttons, rate and transport
controls, and two marks for selection. Scrubbing previews a frame offset
and commits a seek on release. Option-Space toggles playback and Option-Left
or Option-Right steps one frame. Pause before switching the active take.
The other cursor is a projection. A missing projection is shown explicitly.
The switch control labels a jump to the other trim start when there is no
aligned cursor. The host may set `lane.annotation` to `.preferred` or
`.ordinary`. These personal labels have no effect on analysis or comparison.

| Choice | Meaning |
| --- | --- |
| Shared source | Same original ID, bytes, acquisition epoch, rate and file-to-source mapping, with overlapping support. The exact source samples coincide even across different trims. |
| Elapsed | Different takes begin together at their trim starts. This implies no matching content. |
| User anchors | Mark a cursor in A and a cursor in B, then align them. Both cursors represent the same display time. Return to trim starts to undo. |

The plots use the union of the aligned domains. Waveforms share a labeled
symmetric amplitude scale of at least ±1 full scale, expanded together for
over-range signals. Each metric range has its own unit. Blank space outside a
clip carries no samples. Projection rounds each boundary to the nearest
destination sample. An out-of-range or collapsed interval has no comparison.
Changing the alignment reprojects the original selection, never an already
rounded copy. Different sample rates can map several cursors to one sample.

## Read the selection

A frame participates if its center lies in the half-open selection.
Midpoint-based estimators use the integer observation window. Other
estimators use `frameCenterSecondsFromOrigin`, including whole-interval CPPS
whose frames can share one long dependency. A selection never shortens
the dependency or re-runs the estimator. The readout inspects the nearest
frame within its observation window. Crosses mark unavailable output and
triangles indicate warnings. Disconnected dots retain each bin's extreme
measurements at their original times. The accessible waveform describes
extrema at bin midpoints. Each lane's time axis starts at its own trim.

The arithmetic mean is over available frame values in the stated unit.
This includes warning-bearing estimates, whose warnings remain countable.
An unavailable frame contributes its reason and no number. An available
zero contributes a real zero. A frame mean in dB is descriptive, with no
conversion to an energy average. Exact eligible and mask-selected sample
counts are separate, computed once over the source interval without summing
overlapping windows. `.allEligible` preserves acquired diagnostics even
where a mask excludes samples from selection. Inspect the recipe, identity,
scope, units and warnings alongside each result.

A numerical B-minus-A difference requires matching metric, producer, unit,
profile, segmentation evidence, compatible capture reports, complete sessions,
full coverage and unqualified estimates in both selections. Unreported
conditions on separate takes withhold the difference. The surface still
shows both results and the reasons. A difference carries no diagnosis,
preference ranking or indication that the two recordings have identical content.

## Bounds and checks

Imports default to 256 MiB, with an explicit ceiling of 4 GiB.
`SessionArchiveReplayLimits` defaults to one hour and 172,800,000 frames,
2,048-frame decoder chunks and 256-frame source tiles. Both duration and
sample caps apply, as do individual whole-interval algorithm limits.
Output currently accepts mono or stereo. File inspection accepts up to
32 channels. The first-channel min/max envelope is independent of the
analysis channel selection. It retains at most 4,096 buckets. Precomputed
coarser levels bound drawing to the display width. Lookup is logarithmic.
An explicit selection scans just the matching frames. Per-track analysis
defaults to 4,096 measurements with a hard maximum of 65,536. Choose compatible
`VisualizationLimits` on the worker. Long sessions can be opened a region
at a time. Exceeding a budget throws instead of truncating the history.

Run `swift test --filter '[Rr]eplay'`. The native output test uses offline
manual rendering, trimmed impulses and a 16 to 48 kHz conversion at three
speeds. It checks impulse spacing separately from processing delay.
`Tools/Capture/ios_host.py` explicitly revokes microphone permission on its
disposable test app before the stored-replay probe. Neither test claims
physical audio-route qualification, which remains [#74](https://github.com/plx/hdxl-voice-processing/issues/74).

For a longer local run use
`HDXL_REPLAY_MEASURE=1 swift test -c release --filter replayScrubCostAndRetainedPayload`.
It reports 10,000 paused seeks and frame lookups after 100 warmups on ten
minutes of generated PCM, inline array payloads and peak process resident
bytes. The latter includes fixture creation, framework and test-runner costs.
The measurement excludes UI drawing, audible output and graph startup.
