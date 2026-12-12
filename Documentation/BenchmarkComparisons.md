# Reproducing a benchmark decision

Start in a clean checkout at the controller revision with the [pinned host](ContinuousIntegration.md).
The [measurement protocol](BenchmarkProtocol.md) defines the denominators and device budget
process. These jobs measure release builds on the host. Physical qualification remains with
[#74](https://github.com/plx/hdxl-voice-processing/issues/74).

## Which evidence to use

| Question | Workflow and artifact | Decision |
| --- | --- | --- |
| Did a PR change outputs, work or prepared allocations? | Correctness on every PR, `benchmark-smoke` | Exact output, case, iteration, linkage, histogram, export and control checks |
| Did an implementation change the cost on one host? | Paired release benchmarks, Tuesday or manual, `paired-benchmarks` | Counterbalanced comparisons, informational timing on hosted runners |
| How do production workloads behave? | Scheduled or manual [scheduler](../.github/workflows/scheduling-benchmarks.yml), [voice suite](../.github/workflows/voice-suite-benchmarks.yml) and [streaming replay](../.github/workflows/streaming-replay.yml) | Independent output and resource checks, separate phase and instrumentation evidence |
| Did instrumentation change the science or miss a stage? | Streaming replay, Friday, manual and relevant PRs, `streaming-replay-trace` and `streaming-replay-overhead` | Same executable, scientific hashes, CPPS stages, overrun recovery and six paired repetitions per profile |

The jobs publish summaries and retain artifacts for 14 days with a run-attempt suffix. Preserve
the first attempt and its archive digest before that window closes, including any failed receipt.
A retry is another observation. These jobs use GitHub-hosted Xcode runners, read-only checkout,
no persisted credentials and no private runner. Manual paired runs take an optional full base SHA
from the selected branch history. The scheduled default compares HEAD's first parent with HEAD.
Pin the controller and both source commits when reproducing. Run only trusted revisions locally.

### Fast PR subset

```sh
python3 Tools/benchmark.py timing
python3 Tools/benchmark.py allocation
python3 Tools/Performance/regression.py smoke
python3 Tools/instrumentation.py
python3 Tools/instrumentation.py --compiled-out
```

Read `Benchmarks/.build/artifacts/timing/run/comparison.json` alongside the two `*/run/` directories.
Each capture records the unscaled histogram, rounded p99 export, dependency resolution,
optimized case, manifest digests, release module settings and diagnostics. Recompute all
percentiles from the histogram. Three warmups precede up to 100 outer iterations per process.
The gain kernel must produce checksum `b60cf45de1595748` and energy `86.15017700195312`
for the [specified input](../Benchmarks/README.md). A batch contains 1,000 frames of 1,024
Float64 samples. Its p99 describes batches. It cannot establish a single-frame service limit.

For the isolated prepared loop, the [policy](../Configuration/benchmark-comparisons-v1.json)
requires a zero maximum for every heap and ARC counter. Every sample of the positive control
must observe each requested diagnostic. Allocation-mode elapsed times stay separate. A maximum
above zero fails the invariant and retains the histogram. The report distinguishes an isolated
observation from a nonzero minimum. These counters cover the process. Concurrent workloads
need separate attribution before assigning a cost to an operation. For example, the
[first transport observation](https://github.com/plx/hdxl-voice-processing/actions/runs/45776896485/artifacts/15097138244)
had one nonzero sample in three histograms. Its
[same-commit retry](https://github.com/plx/hdxl-voice-processing/actions/runs/45776896485/artifacts/15098548643)
had zero maxima. Neither identifies an allocating stack. HNR, jitter and transport receipts
distinguish unavailable acquisition from a rejected capture, preserve raw digests where present
and keep the failed command's nonzero outcome.

### Same-host comparison and replay

```sh
base=$(git rev-parse HEAD^1)
head=$(git rev-parse HEAD)
python3 Tools/Performance/paired.py "$base" "$head" --output .build/paired
python3 Tools/Performance/regression.py replay .build/paired
python3 Tools/Performance/paired.py "$base" "$head" --suite voice --output .build/paired-voice
python3 Tools/Performance/regression.py replay .build/paired-voice
```

For a repeatability control use the same commit twice. For an unpinned local observation
add `--development-toolchain` to the acquisition command. This option records actual versions,
is unavailable in CI and cannot enforce timing. Use a fresh output directory for each run.
The controller creates two detached worktrees, checks both before and after measurement,
and uses the same driver, release arguments and locked dependencies. Each mode has a separate
scratch directory. Every pair runs base then head or head then base, alternating across
repetitions. The default is two pairs per mode. Choose an even `--repeats` from 2 through 20.

The optional `voice` suite measures the governed filtered-harmonics PCM through CPPS, core,
full, separate spectra, two concurrent workers, and six CPPS phases. It compares every
scientific result and recipe across both modes and revisions. Changes to those records require
an explicit new series. One warmup precedes ten measurements per case, so p95 and p99 describe
short-run extremes and cannot gate timing. Each prepared phase must have zero heap activity.
ARC counts, cold setup, whole utterance and concurrent process counters are descriptive.
The scheduled and manual workflow runs both suites in independent jobs. Each job compares
its own pair on one host.

The controller stages only the two already captured distributions under fresh framework names
for each `baseline compare` and `baseline check`. The check uses Benchmark 1.38.0's default
5% relative tolerance at p25, p50 and p75 as a diagnostic. Its own exit and printed verdict
must agree. The project uses unrounded values and independent per-metric rules. An unrelated
plugin error cannot count as a threshold verdict. The two framework inputs stay inside the
disposable checkouts and are removed when the comparison exits. The workflow publishes
only an allowlist of files. The portable `histograms.json` retains original bins and counts,
units, iteration settings, the result digest and a host summary. It omits the hostname and
framework baseline storage. Manual local baseline operations keep their own private inputs.
`session.json` records the controller, source commits, order and policy digest. Each sample
includes the workload, profile catalog and binary settings, host model, OS build, SDKs, compiler,
allocator, power, thermal state and load averages. The comparison rejects differing identities.
Per-pair command receipts and logs refer to the captured names. Replay checks the original
digests, rebuilds the histogram summaries and requires an exact match to the saved
`comparison.json` decision without rebuilding Swift.

To reproduce a CI failure download that attempt's artifact into a new directory, check out the
controller revision in `session.json` and run the replay command against the extracted root.
The exit codes are 0 for satisfied enforced checks, 1 for a violated invariant or an enforced
regression, and 2 for unavailable evidence. A failure before a complete capture leaves
`comparison.json` and the available logs for diagnosis. No missing measurement is a zero.
Look at `timing`, `timingSignals` and `timingExclusions` even on a passing hosted run.

### Noise and approvals

Each gain and production case has relative review signals at 10%, 15% and 20% for p50, p95 and p99 respectively,
for both wall and total CPU time. These are provisional investigation thresholds. No approved
controlled baseline exists. [Absolute service budgets](../Configuration/performance-budget-v1.json)
remain deferred. Never compare timing under an attached debugger, profiler or diagnostic backend
to clean timing. The controller uses the median of paired percentage changes. For each metric
and percentile the larger within-side run range divided by that side's median must be at most
half the tolerance. Keep every observation, including outliers. Any noisy metric makes controlled
timing unavailable. This conservative screen requires at least ten pairs of 100 samples per
side, giving 1,000 observations and ten independent process percentiles per side. It does not
turn p99 into a confidence bound. Review longer studies and the observed dispersion before
approving any comparison.

An operator may request `--controlled --repeats 10` only on an approved dedicated, quiescent
host with no debugger or profiler. The flag attests those facts. Each before/after sample must
record mains power, nominal thermal state, low-power mode off and all three load averages at
most 0.5 per logical processor. A snapshot cannot establish sustained device behavior. The
command returns unavailable when eligibility is missing. There is no automatic promotion.

Local `baseline-update` names are disposable observations. A reviewer must examine the raw
base and candidate, calibration repetitions, environment, flagged regressions and proposed
change in a separate PR. The reviewed policy records `controlledApproval` with `baseCommit`,
the comparison's `identitySHA256` and `rulesSHA256`, `noiseStudySHA256`, `approvedBy`, `approvedAtUTC`,
`reviewURL` and `changeReason`. Keep the referenced study and preceding record in the
review history. A workload, numeric profile, framework, compiler, allocator or machine change
starts a separate series. Recalibrate and review the change before replacing any approval.
Device budget replacements separately follow the evidence chain in the measurement protocol.

#### Observed dispersion on unchanged worker code

A local `--suite voice --development-toolchain` run on 2026-12-12 used
Mac13,1 (arm64), macOS 27.0.1 (26A434), Xcode 27.2 (27B52) and Swift 6.4.2.
The [base](https://github.com/plx/hdxl-voice-processing/commit/670b1af93f6b847c811d2f70784372fcb0d9afb7) and
[head and controller](https://github.com/plx/hdxl-voice-processing/commit/08fb0dbd4b77fa964ea1ef887b5b4ea7aa370b8c)
used identical worker and benchmark sources. Each row below is one process, one warmup
and ten measured iterations on `filtered-harmonics`, shown in execution order.

| Capture | Full worker wall p50 (ns) | Warm aggregation CPU p95 (ns) | Warm aggregation CPU p99 (ns) |
| --- | ---: | ---: | ---: |
| timing-00-base | 250,740,735 | 3,292 | 3,292 |
| timing-00-head | 250,871,807 | 4,083 | 4,083 |
| timing-01-head | 250,609,663 | 13,916 | 13,916 |
| timing-01-base | 250,871,807 | 7,625 | 7,625 |

The median paired change in full-worker wall p50 was -0.03%. Both aggregation tail
estimates selected the maximum in each run. They triggered review signals at +53.27%,
with a within-side range of 109.26% of the median. Seven of the 66 comparisons exceeded
the noise allowance. This example illustrates sampling variability. It carries no timing
approval or physical qualification. The original comparison records the checksum inventory
digest `149e3118c48beb2f95b5392037d03ce8b22a25225919956c271ae9817d8cc087`.

### Deliberate regressions

The [control patch](../Tools/Performance/slow-gain.patch) changes only the benchmark
implementation. It allocates a new buffer for each frame and repeats the computation five
times while preserving the output. Use a disposable worktree, never push the control commit.

```sh
good=$(git rev-parse HEAD)
git worktree add --detach .build/gain-control "$good"
git -C .build/gain-control apply Tools/Performance/slow-gain.patch
git -C .build/gain-control commit -am 'Local benchmark regression control'
slow=$(git -C .build/gain-control rev-parse HEAD)
git worktree remove .build/gain-control
python3 Tools/Performance/paired.py "$good" "$slow" --output .build/control
python3 Tools/Performance/regression.py replay .build/control
```

Expect both commands to exit 1, with timing signals and nonzero prepared allocation counts.
The unit tests also exercise a stable controlled slowdown, a noisy series, insufficient
samples, incompatible identities and missing acquisition. The fixture's role is to test
the gate. It cannot approve a baseline.

### Full suites and production traces

Use the [voice suite commands](../Tools/AlgorithmSuite/README.md) for each fixture in the
[release matrix](../.github/workflows/voice-suite-benchmarks.yml). Each timing and allocation
invocation prints its own directory for the comparison. Run the scheduler and streaming groups
below from a clean checkout.

```sh
python3 Tools/Scheduling/benchmark.py timing
python3 Tools/Scheduling/benchmark.py allocation
python3 Tools/Streaming/build.py .build/streaming
for group in cpps core full stress capacity soak overhead
do
  python3 Tools/Streaming/benchmark.py .build/streaming/build.json "$group" ".build/replay-$group"
done
python3 Tools/Streaming/trace.py .build/streaming/build.json .build/replay-signposts.json
python3 Tools/Streaming/verification.py .build/replay-signposts.json .build/replay-overhead/results.json .build/verification.json
python3 Tools/Streaming/catalog.py .build/catalog.json .build/replay-*/results.json
```

The [streaming protocol](Evidence/streaming-replay.md) describes the production stages,
gap accounting and raw denominators. Each job keeps the observed environment and receipt
digests. Recompute the paired overhead from all 54 checksummed trials. Match the detailed
traces to their disabled reference, CPPS and full profile identities, delivery, reset and
post-overrun publications. The numeric stage summary can be retained. Raw Instruments
recordings stay local.

The [pinned #56 run](https://github.com/plx/hdxl-voice-processing/actions/runs/45411477153)
measured `60ce39bb3edfb358aad66b36396699ff84cc1cc3` on VirtualMac2,1, macOS build 26A434,
Xcode 27.0 (27A266a). The seven-group catalog SHA-256 is
`dc772bee62a379f1efe84013152d56853f72a63d9e9be7fa00d01cfe2f09abad`.
Running the join on the archived `trace/signposts.json` and `overhead/results.json`
produced [this numeric verification record](Evidence/streaming-verification.json).
The CPPS burst accepted 45,952 of 48,000 frames with two gap/reset events. The full and
CPPS records include both profile digests and the three instrumentation modes.
