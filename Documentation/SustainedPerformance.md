# Sustained foreground performance

Use this protocol to separate the cost of a running host, audio acquisition, deterministic analysis and integrated microphone analysis. **Every physical Mac and iPhone tier is pending physical validation under [#74](https://github.com/plx/hdxl-voice-processing/issues/74)**. That includes devices capable of running the software checks. There are no approved device limits or energy claims. The [Watch feasibility decision](WatchFeasibility.md) admits only a short, post-recording developer fixture. Its recorder lacks the source timestamps and drop counters needed here. Leave live Watch analysis unsupported, follow the short-segment handoff there and check metric availability on the chosen Watch before expanding scope.

## Workloads

Use a clean Release build of the development hosts. Follow the [build configuration](../Configuration/build.json) for comparable runs. Use the explicit `run` option `--development-toolchain` for local experiments on a different toolchain. Preserve the recorded mismatch and exclude those trials from budgets. The [Benchmark comparison workflow](BenchmarkComparisons.md) remains on macOS. The probes here use the production package directly.

| Source and tier | Action | Comparison |
| --- | --- | --- |
| `idle none` | Wait in the foreground and sample resources. | Estimate host overhead including the observer. |
| `replay cpps`, then `core`, then `full` | A separate producer offers one mono Float32 block at each 10 ms deadline. No input session. | Compare with idle under equivalent conditions. |
| `capture none` | Run the native input adapter, its transfer and a counting drain. Discard every block. | Compare with idle on the same device. |
| `live cpps`, then `core`, then `full` | Drain native blocks through the same worker and schedules as replay. | Compare with capture on the same route, signal, geometry, session settings and load. |

Replay repeats a one-second 125 Hz tone with two harmonics and a quiet quarter from 500 to 750 ms. Waking late leaves the original source clock intact. The three [streaming recipes](../Tools/StreamingReplayProbe/ReplayConfiguration.swift) run at their production cadences. CPPS uses the 10 ms streaming preview and least-squares prominence. Core adds compensated sliding levels with K weighting and YIN with tracking. Full adds causal autocorrelation HNR and SWIPE′. The receipt binds the actual profile and format. Mono interleaved replay checks all six profile and rate identities. Native input uses the arithmetic channel mean and must already be Float32 at exactly the requested rate. A mismatched route fails the run.

## Reproducible software checks

From the checkout root, use new output directories under `.build`. None of these commands requests microphone access.

```sh
python3 -m unittest Tools.Tests.test_sustained
python3 Tools/Capture/host.py
python3 Tools/Capture/ios_host.py
bash Tools/build-macos-capture-host.sh
python3 Tools/Performance/sustained.py run .build/b08-short --seconds 40 --rate 44100 --repeats 3 --cooldown 15
python3 Tools/Performance/sustained.py run .build/b08-long --seconds 900 --rate 48000
python3 Tools/Performance/sustained.py inspect .build/b08-long/full-1.json
```

`run` launches a fresh signed development process per trial. It checks the checkout revision against the embedded identity. Each automated receipt binds its adjacent `environment.json` by SHA-256. Keep it with the raw files. Independent inspection rechecks that binding and preserves the exclusion for an unpinned environment even if operator observations differ. The runner records executable identity, hashes raw receipts and writes `summary.json` only after the series finishes. It runs idle first and includes all tiers through `--through cpps|core|full`. Choose 1–1,800 seconds, 1–10 repetitions and 0–3,600 seconds of minimum cooldown. Repeat at both 44,100 and 48,000 Hz. A short run verifies the path. The minimum 900-second observation for a sustained comparison may end before the device reaches thermal equilibrium. Extend to 1,800 seconds and repeat if conditions keep changing. The runner reports range, median, sample deviation across independent processes and the difference in median CPU per wall second from idle. A group containing a loss remains incomplete. A timed wait cannot certify cooldown.

Use one [XCTest metric](https://developer.apple.com/documentation/xctest/performance-tests) per invocation. Run with `metric` set separately to `clock`, `cpu`, `memory` or `signpost`.

```sh
metric=clock
HDXL_XCT_METRIC="$metric" swift test --package-path Examples/MacOSCaptureHost \
  --configuration release --filter SustainedProbeTests.testSustainedMetricRegion
```

For iOS, set the same environment variable in the test action of the `IOSCaptureHost` scheme. The shared test uses five measured iterations of one unpaced second, including preparation, transfer, 100 block drains, observation and checks. The [signposted metric](https://developer.apple.com/documentation/xctest/xctossignpostmetric) selects `ReplaySecond`. Save actual values, units, build settings and metric availability from XCTest on each destination. Treat an absent reading or unsupported metric as a gap even when the test passes. With the variable absent the test exercises the operation only. No timing from this test qualifies microphone latency.

## Device sessions for #74

First complete [native capture acceptance](NativeCaptureAcceptance.md) on the intended route and archive its private, successful record. Use an authorized foreground device, an agreed stimulus with voiced and quiet intervals and a stable placement. Do not record bystanders. Keep input permission prompts and route discovery outside the timed trial. The performance host never requests permission. The Mac command preserves the report and exits nonzero for interruption, capture loss or grossly incomplete delivery. The iOS panel reports these failures beside the export control. A cold trial starts with a fresh process. Also run consecutive sessions without relaunching on iOS to inspect teardown and reuse. Independently repeat at least three cold trials after returning to the same thermal and power conditions. Keep the display active, brightness fixed, debugger detached and other work quiescent. Stop on an interruption, background transition or route change. Save any partial record as interrupted. Revalidate the new configuration under #59 and start a fresh epoch explicitly.

On a qualified Mac, the signed executable accepts one explicit plan and a fresh absolute JSON path. The following two commands **use the microphone**. Replace the paths with private destinations.

```sh
host=.build/macos-capture-host/MacOSCaptureHost.app/Contents/MacOS/MacOSCaptureHost
"$host" --sustained capture none 900 48000 disabled "$PWD/.build/b08-capture.json"
"$host" --sustained live cpps 900 48000 disabled "$PWD/.build/b08-live.json"
```

On iPhone, open the [development project](../Examples/IOSCaptureHost/README.md). Use private signing settings and an unmodified, clean checkout. Supply `HDXL_CAPTURE_REVISION` with the full measured Git SHA and `HDXL_CAPTURE_SOURCE_STATE=clean` as **build settings** in a local configuration. Verify both expanded values in the built Info.plist. Missing provenance excludes budget decisions. Select Release in a private copy of the Run scheme, turn off Debug executable and add six separate launch arguments, for example `--sustained replay cpps 900 48000 disabled`. Omit the output path. The performance screen replaces the regular host for that launch. Review the plan and tap **Start trial**, or explicitly **Start capture** for `capture` and `live`. The adapter has exclusive delegated activation and deactivation of an initially inactive session. **Stop** cancels the trial. A background transition closes admission, drains accepted work and marks an active trial interrupted. Export the partial record on return if the OS allowed cleanup to finish. Startup failure before any session, termination or cleanup failure can leave no receipt. Record the failed attempt explicitly. After completion, export the temporary JSON to private storage before the next run. Relaunch if cleanup fails. No background mode, automatic restart or audio export is involved.

## Observation and trace record

```sh
python3 Tools/Performance/sustained.py prepare .build/b08-long/full-1.json .build/b08-long/context.json
# Supply observed values in context.json, then recompute.
python3 Tools/Performance/sustained.py inspect .build/b08-long/full-1.json --context .build/b08-long/context.json
```

Create each context under a fresh repository-relative path in `.build` without symlinks or parent components. Use a separate context per raw receipt. The template binds the UUID and exact SHA-256. Supply repetition, cooldown in seconds, Xcode build identifier, Swift compiler build and SDK version (the exact `xcodeBuild`, `swiftCompilerVersion` and platform `sdkVersions` strings in the build declaration for a comparable trial), debugger state, profiler, ambient conditions, competing workload and power source (`AC`, `charging`, `full`, `battery` or `unavailable`). Include initial and final battery percentage on mobile or battery power. Use `none` for absent profiler and other load. For native trials supply the #59 route class, observed hardware I/O buffer period in seconds, a stable stimulus identifier and `captureRecord`. This last value identifies the original #59 input JSON and its adjacent evidence. Re-evaluation checks the measured revision, model, architecture, OS build, route and final PCM geometry. Leave missing evidence null and preserve the gap.

Reference nonempty files directly. Paths cannot include symlinks or parent traversal. Each artifact reference uses `{"file":"relative/path","sha256":"…"}` beneath the context directory. Hash individual files with `shasum -a 256`. Archive a trace bundle privately into one file before hashing. Use `traces` for these references. Store each attributed allocation or energy observation as a number, unit, method and limitation. For an unavailable reading keep the first three fields null and describe the reason in `limitation`. Never publish raw traces, route names, device identifiers, private paths, recordings or unreviewed logs.

Run separate instrumented repetitions. Select `sampled` or `detailed` in place of `disabled` on an analysis workload. Match the numeric span field `start_ns` to the receipt’s `startUptimeNS`. Match the duration, trial UUID in the private index and the `SustainedTrial` interval under `org.hdxl.voice-processing.performance` category `Sustained`. Inspect overlapping [worker signposts](Instrumentation.md) in `org.hdxl.voice-processing`. The wrapper emits no audio or trial identifiers in the signpost payload. Do not merge traced timing with uninstrumented timing.

- Use [Time Profiler and Allocations](https://developer.apple.com/documentation/xcode/improving-your-app-s-performance) in separate passes. Record the sampling period, preparation interval and persistent and transient bytes in the same warm window. Filter by worker stack, compare with the matching control and distinguish observer storage from scheduled analysis.
- In [Audio Client](https://developer.apple.com/documentation/audiotoolbox/analyzing-audio-performance-with-instruments), inspect at least one native trace. Align render cycles, expected buffer period, late callbacks, discontinuities, worker stalls and queue counters. Enter the observed count in `missedAudioDeadlines`. Zero requires an inspected trace. Missing instrumentation stays null.
- Record available [power and thermal observations](https://developer.apple.com/documentation/xcode/responding-to-power-notifications), screen state and charging transitions. Report units and attribution limits for the available energy instrument or external meter. A relative indicator cannot establish battery lifetime.

### Verifying the intended trace target

A successful Instruments recording can belong to a different local copy with the same app or executable name. For a synthetic macOS trace, use the standalone SwiftPM executable under a fresh name. Save the checkout SHA, original and copy digests and exported target path separately. The copy has no embedded bundle identity, so `inspect` leaves provenance unavailable and the run cannot set a budget. Run only generated input this way.

```sh
set -e
package=Examples/MacOSCaptureHost
swift build --package-path "$package" --configuration release
bin=$(swift build --package-path "$package" --configuration release --show-bin-path)
out=$(mktemp -d "$PWD/.build/b08-trace.XXXXXXXX")
target="$out/B08-$(git rev-parse --short HEAD)"
cp "$bin/MacOSCaptureHost" "$target"
git rev-parse HEAD > "$out/revision"
shasum -a 256 "$bin/MacOSCaptureHost" "$target" > "$out/binaries.sha256"
xcrun xctrace record --template Logging --no-prompt --time-limit 25s \
  --output "$out/replay.trace" --launch -- "$target" \
  --sustained replay cpps 4 48000 detailed "$out/trial.json"
xcrun xctrace export --input "$out/replay.trace" --toc > "$out/contents.xml"
grep -F "$target" "$out/contents.xml"
python3 Tools/Performance/sustained.py inspect "$out/trial.json"
```

Confirm identical binary digests, the exact target path, a new receipt, 400 admitted blocks and one complete outer interval with matching uptime. Inspect only the recorded target's worker rows inside that interval. Missing or unmatched endpoints invalidate stage counts. For a signed device session, verify the installed revision and use the Profile action on that destination. Keep private traces and the exported table of contents out of published artifacts.

## Interpreting the receipt

The timestamp origin is monotonic uptime immediately before observation and preparation. In a continuous whole-second replay, let N equal 100 times the duration in seconds. Expect N level outputs, N − 3 YIN, N − 8 CPPS and N − 10 HNR when enabled. SWIPE′ emits N − 17 at 44.1 kHz or N − 16 at 48 kHz. For native input, count complete windows on the actual consumed length. Levels, YIN and HNR require two hops, four hops plus one sample and twelve hops respectively. SWIPE′ needs 8,192 samples. CPPS first converts the length to 10 kHz, rounding down, then uses a 1,000-sample window and a 100-sample hop. Each lane emits at most one additional unavailable, nonempty partial window. Eligible estimates are a subset. For live analysis the receipt includes the canonical profile so that the verifier can check the input geometry and independently match the recipe to the mono digest. `readyNS` includes session startup, stimulus construction where applicable, and schedule preparation. Lanes count emissions, eligible estimates and elapsed time to the first eligible result. First validity includes the required source support and lookahead. No estimate leaves the field absent. CPPS age projects the acoustic window's exclusive end from the region's first source anchor at nominal rate to the worker observation after export. It includes queueing, lookahead and scheduling. It excludes downstream presentation. A missing anchor or a future projection counts as missing. This clock does not compensate hardware drift.

One processing observation times a single nonempty block drain including synchronous DSP, frame export and observation work. Empty polls, gap-only turns and finalization have no block time. Use nearest ranks for p50/p95/p99. Keep the full duration, actual sizes and denominators. The 16-slot queue reports its admission high-water mark, drops and reasons. Replay uses fixed 10 ms blocks. Native requests 4,096 frames and allows up to 32,768 per chunk. Variable-size backlog has only an upper bound in sample frames. The raw arrays stop at 262,144 observations each and report omissions. History has at most 4,096 samples. To separate measurement storage from analysis, the probe fills and empties the numeric buffers before readiness and keeps their capacity. This cost counts toward cold start. Resource readings and process activity can still affect resident size.

The warm slice starts at the first resource sample at least 30 seconds after activation and ends at the last sample inside acquisition. Compare process user plus system CPU per wall second, RSS medians for the first and last up to 30 nonoverlapping warm observations, peak process RSS, block times, CPPS age, thermal changes and queue depth over time. Inspect the raw series for trends even with a small median delta. The peak includes pre-trial process activity through worker completion and excludes later JSON encoding. CPU per wall second uses the exact interval between resource readings. Process CPU per audio second and throughput in audio seconds per wall second use consumed audio. Wall duration includes preparation and drain. A thermal transition, no active depth readings, missing counters, timing below clock resolution or a sampling hole over three seconds warrants a separate run. A stopped processing clock invalidates the measurement. Check control differences and per-repetition dispersion before attributing a change.

## Decisions

`inspect` recomputes the measurements from the raw receipt. Supply `--budget RECORD.json` to test a [reviewed approval](BenchmarkProtocol.md#budgets-and-baseline-changes) with its adjacent evidence. Use the exact printed scope. Every current limit is **gap** because the [repository record](../Configuration/performance-budget-v1.json) defers approval. A complete, matching, clean trial compares all unbatched processing ranks, maximum CPPS age, peak RSS, CPU, throughput, backlog and dropped buffers against their declared units. Missing native backlog remains a gap. Fail takes precedence over gap for evaluated limits. An observed software run exits zero even when limits are deferred. Malformed evidence, a failed software run or a failed limit exits nonzero. Always inspect both statuses. A numerical pass alone grants no platform support.

Treat replay or capture loss, a discontinuity, interruption, empty source or native delivery duration discrepancy over 250 ms as a failed trial. The last check detects gross coverage discrepancies. Assess audio deadlines separately. Resolve failures in capture-only first. For rising processing cost or backlog confined to analysis, isolate the responsible lane with the [streaming probes](Evidence/streaming-replay.md), measure the change under #65 and repeat the same trials. For missing age, memory drift, throttling or unavailable energy, retain the gap and investigate with the corresponding trace. Keep the affected tier unqualified until reviewed evidence resolves it. Never relax a threshold to fit a run.
