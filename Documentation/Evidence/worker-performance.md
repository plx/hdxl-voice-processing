# Worker performance and numerical equivalence

On this development Mac, a six-second robust CPPS preview at 2 ms hops
fell from **12.98 to 4.36 seconds**. Live CPPS uses least squares. Its
largest delay on the clipped test signal came from another lane, HNR.
After the worker changes, full-profile CPPS age p99 fell from **285 to
156 ms** with 512-sample callbacks. The median trial still missed 115 of
181 hop deadlines.

These [#65](https://github.com/plx/hdxl-voice-processing/issues/65)
observations were recorded on 2026-12-12 UTC using an Apple M1 Max (Mac13,1), arm64 macOS 27.0.1 (26A434),
Xcode 27.2 (27B52), Swift 6.4.2, Python 3.14.8 and release optimization under [#163](https://github.com/plx/hdxl-voice-processing/issues/163).
The hosted pins, #62 baselines and #64 evidence are unchanged. Route,
thermal and energy qualification is **pending physical validation**
under [#74](https://github.com/plx/hdxl-voice-processing/issues/74).

The [development receipt](worker-performance.json) includes the individual
preview times, driver and probe hashes, replay statistics, reference digests
and budget fractions. `baseline` and `fit` refer to the fitting pair below,
`live` and `final` to the worker pair. The pull request for #65 links the
hosted runs and their available artifacts. Local timing is informational.
These observations carry no controlled timing approval.

In each release build receipt, `sourceSHA256` is the original probe
builder's digest of all files under the input directories. On this Mac
the last three builds included an ignored `Sources/.DS_Store` in that
inventory. Finder metadata does not enter the Swift build. For a fresh
checkout compare `trackedSourceSHA256`. Those four digests were reproduced
from clean detached checkouts and independently from the Git archives.
Adding only the local Finder file to the latter inventories recovered
each original digest. Compiler, SDK, revision and driver source agreed.

## What drove the work

| Target | Evidence before editing | Implementation decision |
| --- | --- | --- |
| [Robust CPP](voice-algorithm-benchmarks.md) | Two six-second previews took 12.875 and 12.878 s. The general selector occupied 3,050 of 3,450 main-thread samples. | Partition a slope row into idle output buffers and form slopes in two contiguous ranges. Retain the original selector for zero pivots and the work-budget fallback. |
| [Live replay](streaming-replay.md) | HNR period search cost 316.65 ms across 61 intervals in one second of full replay. The longest interval took 49.40 ms during a clipped transition. | Refine pairs of retained peaks on a fully defined curve, preserving the bracket and compensated sum for each. |
| [Pitch](yin.md) | Pitch was the largest measured worker stage on a different [sustained input](../SustainedPerformance.md). In a wide harmonic test, the FFT backend recomputed every complete frame directly. | Evaluate four lags at a time, keeping all terms in sample order within each lane. |

All comparisons below ran after a reboot and exclude the exploratory samples.
The measurement definitions, support, cadence, precision, ownership and
concurrency policy stayed fixed.

| Comparison | Base revision | Revised source |
| --- | --- | --- |
| Fitting | `9bb3047ea979de08bae1a6d4a738680c168b310b` | `348e5961e7894a6d27489644c42c4fb22f7c38f9` |
| Pitch, harmonicity and streaming | `f02112f68665c990f434af47770e4c62d79cdec7` | `9a00ac8ed6cbf217d4161a71826c7e30bd9450dd` |

The second base includes the CPP change and two additional attribution
profiles. Its reference tests reused the fitting build with identical
library and test sources. The combined revision passed all seven reference
comparisons.

Matched blocks link identical workload sources against each clean release
Core. Each starts with the workload's built-in verification. Only prepared
`run()` calls are timed, with diagnostics and allocator interposition off.
All verification fields and checksum bits must agree. Unless stated otherwise
block order is base, change, change, base. Medians average the middle pair
for even counts. Higher percentiles use nearest rank. See the
[reproduction steps](#reproducing-the-comparison).

## Robust fitting

In 48 isolated fit/search cases, each block measured 101 operations. Median
speedup ranged from 3.30–3.99× for the 12 pinned robust cases and 3.28–3.97×
for the 12 complete Siegel cases. Median p50 ratios for unchanged Theil–Sen
and least squares were 1.001 and 1.019. Short tails were noisy. Sparse
least-squares p99 rose from 6.8 to 11.2 µs at the same 6.6 µs median.

| 513 bins, dense peaks, parabolic | Base p50 / p95 / p99 (ms) | Revised p50 / p95 / p99 (ms) |
| --- | ---: | ---: |
| Praat 7.0.02 robust | 2.2175 / 2.3108 / 2.3581 | 0.6031 / 0.6417 / 0.6613 |
| Complete Siegel | 2.2274 / 2.3023 / 2.3352 | 0.6064 / 0.6338 / 0.6512 |
| Complete Theil–Sen | 1.1113 / 1.1632 / 1.1965 | 1.1168 / 1.1632 / 1.1958 |
| Least squares | 0.0070 / 0.0074 / 0.0075 | 0.0072 / 0.0074 / 0.0077 |

The [CPPS workload](../../Tools/CPPS/README.md#host-performance-matrix) uses
six seconds of Double mono 16 kHz preview PCM, 10 ms time and 1 ms quefrency
smoothing, a 1 s rolling mean, and pretrend off. Each pinned raw and final
fit evaluates 261,121 slopes. Input SHA-256 is
`0436923454bc86af92326075a12d4553b117e11d3ec780d38eecec5f28f55e68`.
Each block verified 256- and 63-sample chunks before five measured operations
at 256. With ten observations p95 and p99 both select the maximum.
Throughput divides audio duration by p50.

| Hop | Available / unavailable | Base p50 / max (s) | Revised p50 / max (s) | Audio s per elapsed s, base → revised | Prepared scalar bytes |
| --- | ---: | ---: | ---: | ---: | ---: |
| 2 ms | 2,951 / 1 | 12.976 / 13.012 | 4.362 / 4.372 | 0.46 → 1.38 | 219,528 |
| 5 ms | 1,181 / 1 | 5.182 / 5.193 | 1.737 / 1.768 | 1.16 → 3.45 | 186,696 |

At 2 ms the block medians were 12.973 and 12.991 s before, 4.369 and
4.359 s after. Every available frame yielded a rolling query. Maximum
reported delay stayed 72 ms at both hops. Sampling separately for five
seconds at 2 ms found the selector on top in 3,332 of 3,798 main-thread
samples before. Afterward the pointwise partition accounted for 2,907
of 3,791 samples, the outer fit 663 and general selector 62. Robust
fitting still dominates the shorter operation.

The following checks used one block of two operations per revision,
base first. Each row lists changes to the 2 ms preview settings.

| Six-second input | Base mean (s) | Revised mean (s) | Prepared scalar bytes |
| --- | ---: | ---: | ---: |
| Pretrend on, 2 ms preview | 12.883 | 4.395 | 219,528 |
| Pretrend on, 5 ms preview | 5.152 | 1.741 | 186,696 |
| Float 48 kHz interval, 2 ms hop, 3 s rolling | 13.067 | 4.380 | 19,795,264 |
| Float 48 kHz preview, 10 ms hop, 20 ms smoothing | 2.580 | 0.872 | 225,176 |
| Double 16 kHz owned diagnostics, 10 ms hop, 3 s rolling | 2.626 | 0.883 | 170,280 |

With pretrend disabled, peak process RSS ranged from 11,567,104 to
11,714,560 bytes before and 11,550,720 to 11,616,256 after. Running **both
pretrend cases in one process** produced a higher median peak over three
launches (11,747,328 → 12,599,296 bytes, +832 KiB). Running each alone
twice per revision gave overlapping ranges of 11,567,104–11,649,024 and
11,567,104–11,632,640 bytes. The combined-process difference includes
input generation, setup and verification. Prepared scalar counts were
unchanged.

Four reference reports matched byte for byte. CPP covered 216 cases,
1,414 comparisons, 14 upstream unavailabilities, 32 recorded reference
exceptions and 40 speech comparisons (maximum CPP difference 1.968e−7 dB).
Maximum budget use was 0.0182% for isolated CPP and 5.23% for PCM.
CPPS covered 222 isolated and 13,873 PCM frames. All 18 isolated and 17
gated PCM cases met their budgets. Maximum gated PCM metric error consumed
3.12% of its budget. Maximum aggregate use was 0.000902% for isolated
CPPS and 0.332% for gated PCM. The unmasked [speech dropout exception](cpps.md) remains.

## Pitch and harmonicity

The [YIN](yin.md), [HNR and causal HNR](../../Tools/HNR/README.md) reports
also matched byte for byte. The 154 YIN records covered 1,342 frames,
43,520 candidates and 524,192 difference samples. Cumulative mean normalized
difference error used at most 3.09% of budget. HNR covered 180 cases and
4,113 frames, including 643 unavailable and 42 upper-limit outcomes.
Its largest budget fraction was 0.7376.
The six [documented disagreements](../../Tools/HNR/README.md#resolved-peaks-and-a-documented-reference-disagreement)
remain. Twelve causal cases had 312 complete frames, exact agreement between
chunk schedules and maximum budget use below 3.89%.

### Direct YIN sums

Both precisions ran with and without tracking. The table shows tracked
inputs, with 18 operations per nominal case, ten per wide case and six per
maximum-support case. P95 and p99 both select the maximum. The 48 kHz
inputs were two seconds long. At 192 kHz the batch had 31,745 samples.

| Pitch profile | Complete / partial | Base p50 / max (ms) | Revised p50 / max (ms) |
| --- | ---: | ---: | ---: |
| Float 50–700 Hz, 10 ms, direct | 196 / 1 | 244.78 / 246.45 | 103.17 / 103.91 |
| Float 50–700 Hz, 10 ms, FFT | 196 / 1 | 255.30 / 256.89 | 113.98 / 114.65 |
| Float 25–2,000 Hz, 5 ms, direct | 384 / 1 | 1,830.75 / 1,841.11 | 709.95 / 711.66 |
| Float 25–2,000 Hz, 5 ms, FFT | 384 / 1 | 1,864.64 / 1,869.35 | 754.42 / 755.86 |
| Double 192 kHz, 16,384-sample integration, direct | 4 / 1 | 777.21 / 778.99 | 284.09 / 285.49 |
| Double 192 kHz, 16,384-sample integration, FFT | 4 / 1 | 203.96 / 204.58 | 80.63 / 81.09 |

In the wide Float FFT case all 384 complete frames required full fallback,
plus 4,992 individual lag corrections. A five-second CPU sample placed
3,585 of 3,831 main-thread samples in the individual calculation before.
Afterward 2,823 of 3,444 ended in the four-lag loop and 57 in the individual
calculation. Fallback counts stayed fixed.

On 30 s of Double noise at 48 kHz, 25–2,000 Hz, 5 ms hops and tracking
enabled, direct processing went from 28.456 to 11.194 s. FFT took 2.067
and 2.075 s. Only two of 5,984 complete frames needed full fallback.
They all remained uncertain and the partial tail unavailable. Times are
means of two operations, base first.

### Retained HNR peaks

An exploratory test refined lags 2–321 on 1,440 valid correlation cells,
with cell i equal to `0.5 sin(2.35 i) + 0.11 sin(0.125 i)`. In three blocks
of seven operations, median times were 49.18–49.35 ms for scalar search,
42.33–42.57 for four peaks and 28.45–28.52 for pairs. The paired search
matched the scalar result over 636 lags. Both lanes retain all 60 updates
and independent signed sums. Incomplete support and odd tails use individual
refinement.

Sixteen harmonic cases covered AC and CC with both precisions. For 16 kHz
and 20 Hz floor controls (42 and 18 operations per revision), revised/base
p50 ratios were 0.977–1.006 and p99 ratios 0.976–1.023. For the eight
48 kHz cases with 4.5 periods, 75 Hz floor, 10 ms hop and both normalization
scopes, one revised block ran slower. Causal CC Double medians were 31.14
then 27.78 ms. Four additional blocks in both orders gave p50 ratios
0.992–1.006 and p99 ratios 0.961–1.012. Across **all six blocks** of 21
operations per revision, ratios were 0.997–1.007 and 1.011–1.074. The
higher tail did not recur consistently. These data do not establish a
tight timing threshold.

Five seconds of Double noise at 48 kHz, six periods, 60 Hz floor, 5 ms hop
and causal normalization still cost over four times real time. A single
verified AC operation fell from 35.921 to 21.583 s and CC from 36.323 to
21.533 s. AC kept 961 available frames and 1,147,504 prepared bytes.
CC kept 977 and 1,073,071. Both had one unavailable tail.

## Live delivery

The two-second 48 kHz replay uses Float PCM, seed 7, a 20 ms source gap,
512-sample callbacks, 32 slots, three subscribers and disabled diagnostics.
Each row below gives one backpressured and one paced launch per revision,
all 96,000 samples consumed. Backpressure measures throughput. Age runs
from the acoustic end to observation by the fast subscriber.

| Profile | Throughput factor, base → revised | CPPS age p99 (ms), base → revised | Peak paced occupancy, base → revised |
| --- | ---: | ---: | ---: |
| Core | 20.88 → 21.37 | 34.44 → 31.91 | 1 → 1 |
| Core with SWIPE′ | 8.38 → 8.62 | 36.19 → 34.67 | 1 → 1 |
| Core with HNR | 2.23 → 3.15 | 274.45 → 147.89 | 23 → 11 |
| Full | 1.91 → 2.58 | 282.52 → 157.53 | 23 → 11 |

Separate one-second full-profile Logging traces measured 61 HNR period
searches totaling 319.06 then 186.71 ms. P50 was 0.160 then 0.159 ms.
**P99 fell from 49.77 to 28.76 ms.** Totals for HNR correlation were
3.44 → 3.32 ms, YIN 19.01 → 15.78, SWIPE′ 51.57 → 50.61 and CPPS fitting
0.71 → 0.70. Nested intervals overlap. The independent numerical replay
digest and kernel counts matched. All 4,734 and 4,731 intervals paired,
with the difference accounted for by subscriber deliveries (447 and
444). Each count matched its own receipt.

For full-profile repeats, a warmup pair preceded five fresh launches
per load, alternating order. Entries are medians of per-run statistics.

| Quantity | Worker base | Revised |
| --- | ---: | ---: |
| Admitted audio seconds per elapsed second | 1.903 | 2.577 |
| Paced CPPS age p50 / p95 / p99 (ms) | 23.51 / 257.05 / 285.11 | 22.63 / 132.12 / 156.40 |
| Worker drain p50 / p95 / p99 (ms) | 2.51 / 29.01 / 69.57 | 2.52 / 17.67 / 41.76 |
| CPPS hop deadline misses / emitted | 126 / 181 | 115 / 181 |
| High-water slots | 24 | 11 |
| Callback p99 (µs) | 9.50 | 10.75 |
| Maximum sampled process RSS (bytes) | 25,247,744 | 25,346,048 |

Throughput ranged from 1.86–1.91× before and 2.56–2.59× after. CPPS p99
ranged from 283.02–292.33 and 153.31–158.53 ms. Callback p99 varied from
6.92–14.42 and 7.50–17.50 µs. Each trial kept 148 available CPPS results,
32 silence outcomes and one insufficient window.

### Queue pressure and remaining limits

The tightened validator reconstructed 106 runs for each worker revision,
including the declared callback sequence, diagnostics, load, duration, seed,
operation, slots and offered frames. It also verified the 11 additional
stress runs on the revised worker.
Across four profile sweeps, ten extra repeats and eight capacity cases,
99 of 114 pairs admitted identical regions. All 99 matched scientific
digests, lane outcomes, resets, gaps and window accounting. The other
15 had different input loss. There were no callback budget misses.

Full-profile p99 age decreased in all 12 paced rate/pattern combinations.
Both formerly lossy 256-sample cases admitted all input. At 48 kHz with
1,024-sample callbacks, missed hop deadlines rose from 167 to 171 of 181
in one trial even as p99 dropped from 297 to 177 ms.

| Full at 48 kHz | Offered | Slots | Dropped, base → revised | Peak slots | CPPS p99 (ms) |
| --- | ---: | ---: | ---: | ---: | ---: |
| 64 samples | 96,000 | 32 | 10,880 → 4,480 | 32 → 32 | 256.58 → 141.71 |
| 64 samples | 144,000 | 32 | 21,632 → 10,240 | 32 → 32 | 256.95 → 144.93 |
| 64 samples | 144,000 | 512 | 0 → 0 | 195 → 102 | 272.30 → 145.94 |
| Mixed | 144,000 | 512 | 0 → 0 | 33 → 19 | 286.54 → 162.77 |

The first row emitted 160 then 173 CPPS frames. Both trials omitted
93 original windows. Resets added 72 and 85 positions on new grids.
The 512-slot queue reserves 2,097,152 PCM bytes versus 131,072 at 32
slots. The defaults did not change.

Over 120 s at 48 kHz with mixed callbacks and 32 slots, throughput rose
from 1.825× to 2.399×. Both backpressured runs emitted 59,919 lane results.
The paced base dropped 38,272 of 5,760,000 samples, filled the queue and
reported 87 gaps. The revised run dropped none, used at most 20 slots
and reported only the deliberate gap. Its counts matched the lossless
control on all five lanes, including 10,060 available CPPS results,
1,920 silence outcomes and one insufficient window. The soak retains
counts only. Six second-half RSS samples were all 22,724,608 bytes
before and 22,757,376–22,790,144 after.

All 11 revised stress cases passed, including restart, concurrent sessions
and burst recovery in three diagnostic modes. Cancellation with 26 pending
chunks emitted no post-cancel frames and cleared the published snapshot.

## Fifteen-minute replay

The signed Mac development host used generated full-profile foreground
input at 48 kHz with diagnostics off. Both launches processed 90,000
blocks of 480 samples, with zero gaps, no drops, 1/16 peak slot use,
3,431,402 prepared bytes and equal per-lane counts. CPPS emitted 89,992
results, 75,591 available. Thermal state stayed nominal and low power mode
was off. Warm measurement starts at the first resource sample after 30 s.

| Quantity | Worker base | Revised |
| --- | ---: | ---: |
| Process CPU seconds per elapsed second | 0.3322 | 0.2854 |
| Warm drains | 86,996 | 86,994 |
| Drain p50 / p95 / p99 (ms) | 3.63 / 4.85 / 5.06 | 2.97 / 4.27 / 4.40 |
| Warm CPPS age samples | 73,076 | 73,074 |
| CPPS age p50 / p95 / p99 (ms) | 23.71 / 24.80 / 26.52 | 22.61 / 25.50 / 26.06 |
| Peak sampled RSS (bytes) | 22,216,704 | 22,331,392 |
| Warm RSS median change (KiB) | +144 | +176 |

The p95 age increase and RSS variation remain visible. One run per
revision cannot establish a stable device budget. The separate four-second
Logging traces used a uniquely named copy of the standalone build for
synthetic replay. They had identical stage counts and 35,319 records each.
These copies lack the signed bundle's embedded source identity. The trace
receipts bind the recorded target and binary digest to the checkout separately.
The 781 pitch intervals totaled 708.63 then 506.22 ms, while 301 HNR
period searches took 48.78 then 50.50 ms. The dominant stage depends
on the input.

## Independent benchmark runs

Benchmark 1.38.0 ran 107 workloads on the original base and the combined
revision. Each revision measured 214 Prepare and Run operations. The
same workload records, including identities, sizes, result counts and
checksums, matched across revisions. The timing executable measured
wall and CPU time without allocator interposition. Each CPP Run had
three warmups and 30 samples. Other Run cases had one warmup and ten
samples, so p99 there is effectively the observed maximum.

| Run group | Cases | Range of revised/base wall-time p99 ratios |
| --- | ---: | ---: |
| Pinned robust / complete Siegel | 12 each | 0.235–0.329 / 0.258–0.400 |
| Least squares / complete Theil–Sen | 12 each | 0.339–1.029 / 0.851–1.077 |
| Input conversion / owned CPP diagnostics | 4 / 1 | 1.012–1.035 / 0.265 |
| Short-hop CPPS | 6 | 0.335–0.369 |
| YIN at 48 kHz | 16 | 0.386–0.445 |
| AC HNR at 48 kHz | 32 | 0.869–1.013 |

The 2 ms CPPS case with 10 ms time smoothing and 1 ms quefrency smoothing
had p99 of 13.147 then 4.418 s. The unchanged fits illustrate microbenchmark
noise. For example, one dense least-squares p99 dropped from 23.46 to
7.96 µs while the matched blocks above had p99 near 7.5 µs on both sides.

The full workload checks verified 77 CPP, 89 CPPS, 82 YIN and 210 HNR cases.
A separate allocation run covered all 17 revised CPPS variants. The 15
prepared variants without owned exports had zero heap maxima. The new
2 and 5 ms pretrend cases recorded maximum retain/release counts of
163,830/163,830 and 57,052/57,052 respectively. Both owned cases had
13,008 allocations and 35,370,432 allocated bytes per operation at their peak.

Across both revisions the allocation/ARC executable ran separately with
the locked MallocInterposer trait and Swift runtime hooks. Every shard's
positive control registered allocations, frees, retains and releases.
Maxima for all six diagnostic metrics agreed on all 107 matched Run
cases. The 106 prepared cases without owned exports recorded zero
allocations, allocated bytes, object allocations and frees. Family maxima
for retains and releases were 5 each for CPP, 281,530 for CPPS, 5,851
for YIN and 539 for HNR. The owned CPP export allocated 10 objects and
25,704 bytes on each revision. Diagnostics overlapped numerical checks
in other processes. No diagnostic wall times enter the comparison.

### Paired voice diagnostics

The separate [paired voice suite](../BenchmarkComparisons.md) on the
original base and `d57c5d8389b8727a6780c2c7a63ae30a9d0a6fb0` (identical
production and benchmark sources to the combined revision) passed all
enforced checks. It compared 66 resource counters and 66 timing metrics.
The framework's diagnostic verdicts were WORSE on both timing pairs and
BETTER on both allocation pairs. One project timing signal exceeded its
provisional 15% threshold. Warm aggregation CPU p95 changed by +38.42%
and +0.02% in opposite run orders, a median paired change of +19.22%.
The 28.28% within-side range exceeded the noise allowance. This phase
appends an already measured frame and queries the unchanged rolling mean.
The repeat count and operating conditions do not qualify it for a gate.
Retain the signal for controlled follow-up.

## Cross-platform checks

The [equivalence suite](algorithm-equivalence.md) ran on macOS and an
iPhone 18 Pro simulator, iOS 27.0 (24A434), at the combined revision.
The manifest and all 63 per-composition reports matched the [#61](https://github.com/plx/hdxl-voice-processing/pull/290)
revision `3db5c2f2cf5d4a08cd37ba447ff05756d1a12277` byte for byte.
The matrix covered 54 pairs, 134 typed inputs, 158 platform comparisons,
9,906,014 full-composition spectral bins and 208,858 control bins.
All 21 local speech-corpus reports are included. The manifest lists six
unavailable inputs separately. The earlier pinned [hosted corpus retry](https://github.com/plx/hdxl-voice-processing/actions/runs/48943967871/job/150621967138)
timed out before the first comparison report. It provides no numerical
result.

## Debug build follow-up

The tables and receipt describe the revisions above. A later comparison
of debug test durations exposed two costs that the release runs missed.
In isolated checks, iterating over a range in the partition and processing
HNR peaks in pairs both slowed the unoptimized build. On 2026-12-13 UTC
revision `164fa06612c3facf5261fad0b2e2e5aa691c1826` switched the partition
to explicit indexing in both builds. With `DEBUG` defined, HNR now uses
the existing individual search for every retained peak. Release builds
keep the paired search where eligible. The direct numerical tests exercise
the paired implementation in both configurations.

For the follow-up, run the release reference checks below on that revision.
In the [block build](worker-blocks.md#build), replace only the revision
on the `build_core fit` line with that same SHA. Repeat the 48 fit/search
cases and both previews against the original fitting base. The
[pull request](https://github.com/plx/hdxl-voice-processing/pull/308)
records the follow-up results separately.

## Reproducing the comparison

Use separate checkouts for each pair of revisions and the same compiler, host,
power policy and build configuration. Keep the machine free of concurrent
builds, profilers and simulators during clean timing. First run the release
tests, including the [CPP](../../Tools/CPP/README.md),
[CPPS](../../Tools/CPPS/README.md), [YIN](../../Tools/YIN/README.md) and
[HNR](../../Tools/HNR/README.md) reference checks. Retain their JSON reports.
Run the first block in each clean checkout under the toolchain used for
timing. Compare the four CPP and CPPS files across the fitting pair and
against the combined revision. Compare the other three across the worker
pair. Report paths and disposable scratch directory names are local choices.

```bash
where="$PWD/.build/worker-references"
mkdir -p "$where"
export HDXL_CPP_REFERENCE_REPORT="$where/cpp.json"
export HDXL_CPP_PCM_REFERENCE_REPORT="$where/cpp-pcm.json"
export HDXL_CPPS_REFERENCE_REPORT="$where/cpps"
export HDXL_HNR_REFERENCE_REPORT="$where/hnr.json"
export HDXL_HNR_CAUSAL_REPORT="$where/causal.json"
export HDXL_YIN_REFERENCE_REPORT="$where/yin.json"
swift test -c release --disable-index-store -debug-info-format none --scratch-path "$where/swiftpm" \
    --filter '([cC][pP][pP]|[cC]epstr)' --xunit-output "$where/reference.xml"
swift test -c release --disable-index-store -debug-info-format none --scratch-path "$where/swiftpm" \
    --filter '([yY][iI][nN]|[hH][nN][rR])' --xunit-output "$where/other.xml"
shasum -a 256 "$where"/*.json
```

The next commands are for the pinned benchmark environment. On the
development Mac only a disposable checkout's toolchain declaration reflected
the installed Xcode, compiler and SDKs. The replay builds used clean checkouts
and the explicit development option.

```sh
for mode in timing allocation; do
    python3 Tools/CPP/benchmark.py "$mode" --shard kernels
    python3 Tools/HNR/benchmark.py "$mode" --shard ac48000
    python3 Tools/YIN/benchmark.py "$mode" --shard rate48000
    python3 Tools/CPPS/benchmark.py "$mode" --shard h2-w1
done
# Additional allocation coverage on the combined revision
python3 Tools/CPPS/benchmark.py allocation --shard variants
```

To enumerate all four matrices on the combined revision, use the same
release configuration as timing and the family validators.

```sh
python3 - <<'PY'
import importlib.util, json, subprocess, sys
from pathlib import Path
sys.path.insert(0, "Tools")
import benchmark
args = ["swift", "build", *benchmark.swift_arguments("timing")]
for family in ("CPP", "HNR", "YIN", "CPPS"):
    product = family + "WorkloadCheck"
    subprocess.run([*args, "--product", product], check=True)
    folder = subprocess.check_output([*args, "--show-bin-path"], text=True).strip()
    rows = json.loads(subprocess.check_output([str(Path(folder) / product)]))
    spec = importlib.util.spec_from_file_location(family, f"Tools/{family}/benchmark.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    module.validate_matrix(rows)
    print(family, len(rows))
PY
```

For the headline timing comparison use the [exact matched-block driver,
link commands and case filters](worker-blocks.md). The separate paired
voice comparison used this command in a clean checkout of its head.

```sh
python3 Tools/Performance/paired.py 9bb3047ea979de08bae1a6d4a738680c168b310b \
    d57c5d8389b8727a6780c2c7a63ae30a9d0a6fb0 --output .build/paired-65-d57c5d838 \
    --suite voice --development-toolchain
python3 Tools/Performance/regression.py replay .build/paired-65-d57c5d838
```

For the [streaming comparison](streaming-replay.md), use the worker base with
the two attribution groups and the revised worker. Use a fresh output path per
checkout. Repeat the two-second full-profile 512-sample case separately with
the [alternating load order](worker-blocks.md#repeated-live-case). Add
`stress` to the group list on the revised worker.

```sh
out=.build/worker-replay
python3 Tools/Streaming/build.py "$out"
for group in full coreHNR coreSWIPE core capacity soak; do
    python3 Tools/Streaming/benchmark.py "$out/build.json" "$group" \
        "$out/$group" --development-toolchain
done
python3 Tools/Streaming/trace.py "$out/build.json" "$out/trace.json"
```

Run the cross-platform matrix with
`python3 Tools/Equivalence/run.py .build/worker-matrix --development-toolchain`.
Use the [sustained host procedure](../SustainedPerformance.md) for the
separate signed replay. Use fresh outputs in each worker checkout.

```sh
bash Tools/build-macos-capture-host.sh
probe=.build/macos-capture-host/MacOSCaptureHost.app/Contents/MacOS/MacOSCaptureHost
"$probe" --sustained replay full 900 48000 disabled .build/full.json
python3 Tools/Performance/sustained.py inspect .build/full.json
```

For the four-second traces follow the [target checks](../SustainedPerformance.md#verifying-the-intended-trace-target).
Run this in the same Bash session after building the signed host. Use
only generated input and verify the exported process path and digest.
Pair that process's signposts inside the single outer interval and check
its start and duration against the numerical receipt.

```bash
bin=Examples/MacOSCaptureHost/.build/out/Products/Release/MacOSCaptureHost
out=$(mktemp -d "$PWD/.build/worker-trace.XXXXXXXX")
rev=$(git rev-parse HEAD)
target="$out/B08-${rev:0:9}"
cp "$bin" "$target"
cmp "$bin" "$target"
echo "$rev" > "$out/revision"
shasum -a 256 "$bin" "$target" > "$out/binaries.sha256"
xcrun xctrace record --target-stdout - --template Logging --no-prompt --time-limit 25s \
    --output "$out/sustained.trace" --launch -- "$target" \
    --sustained replay full 4 48000 detailed "$out/numeric.json"
xcrun xctrace export --input "$out/sustained.trace" --toc > "$out/contents.xml"
grep -F "$target" "$out/contents.xml"
xcrun xctrace export --input "$out/sustained.trace" \
    --xpath '/trace-toc/run[@number="1"]/data/table[@schema="os-signpost"]' > "$out/signposts.xml"
python3 Tools/Performance/sustained.py inspect "$out/numeric.json"
```

Keep raw traces and machine-specific paths local. Re-run the affected
physical cases under
[#74](https://github.com/plx/hdxl-voice-processing/issues/74) before making
route, energy or thermal claims.
