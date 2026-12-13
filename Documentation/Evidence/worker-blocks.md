# Reproducing the worker timing blocks

The [worker report](worker-performance.md) uses this standalone release
driver in addition to Benchmark. The [measurement receipt](worker-performance.json)
identifies the measured sources and the individual preview observations.
Use a full checkout containing all four commits, the development Mac toolchain
listed in the report and a fresh Bash session. Complete the reference checks
first. Keep profiling and allocator instrumentation off for these blocks.

## Driver

This is the measured source verbatim. The fitting runs predate the addition
of the YIN arm. The build steps remove that arm and verify both source digests.

```swift
import Foundation
import HDXLVoiceProcessing
struct Summary<Record: Encodable>: Encodable {
    let evidence: Record
    let timesNS: [UInt64]
    let checksumBits: String
}
let args = CommandLine.arguments
let kind = args[1], pattern = args[2], count = Int(args[3])!
let encoder = JSONEncoder()
encoder.outputFormatting = [.sortedKeys]
func measure<E: Encodable>(_ record:E, checksum:Double, run:()throws -> Double) throws {
    let expected = checksum.bitPattern
    precondition(checksum.isFinite && checksum != 0 && count > 0)
    var times: [UInt64] = []
    for _ in 0..<count {
        let begin = DispatchTime.now().uptimeNanoseconds
        let result = try run()
        let end = DispatchTime.now().uptimeNanoseconds
        precondition(result.bitPattern == expected)
        times.append(end - begin)
    }
    let report = Summary(evidence: record, timesNS:times, checksumBits: String(expected,radix:16))
    FileHandle.standardOutput.write(try encoder.encode(report))
    FileHandle.standardOutput.write(Data([10]))
}
var matched = 0
@MainActor func choose(_ name: String) -> Bool {
    if name.range(of:pattern,options: .regularExpression) != nil {matched += 1; return true}
    return false
}
switch kind {
case "CPP":
    for row in try CPPCase.matrix() where choose(row.name) {
        let worker = try row.makeWorkload(), record = try worker.verify()
        try measure(record, checksum:record.checksum, run:worker.run)
    }
case "CPPS":
    for row in try CPPSCase.matrix() where choose(row.name) {
        let worker = try row.makeWorkload(), record = try worker.verify()
        try measure(record, checksum:record.checksum, run:worker.run)
    }
case "HNR":
    for row in try HNRCase.matrix() where choose(row.name) {
        let worker = try row.makeWorkload(), record = try worker.verify()
        try measure(record, checksum:record.checksum, run:worker.run)
    }
case "YIN":
    for row in try YINCase.matrix() where choose(row.name) {
        let worker = try row.makeWorkload(), record = try worker.verify()
        try measure(record, checksum:record.checksum, run:worker.run)
    }
default: fatalError()
}
precondition(matched > 0)
```

## Build

Run these Bash blocks in sequence from the repository root. Use a new output
directory for each repeat. Each pair links exactly the same workload code,
from the later revision, against the two release library objects. In
particular, both fitting executables include the additional pretrend cases.
Keep the JSON build records and linkage reports with the raw observations.

```bash
set -euo pipefail
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
test -z "${DYLD_INSERT_LIBRARIES:-}${LD_PRELOAD:-}"
root=$(git rev-parse --show-toplevel)
cd "$root"
mkdir -p .build
out="$root/.build/worker-blocks"
mkdir "$out" "$out/other"
awk '/^```swift$/{copy=1; next} /^```$/{if(copy)exit} copy' \
    Documentation/Evidence/worker-blocks.md > "$out/other/main.swift"
sed '/^case "YIN":/,/^    }$/d' "$out/other/main.swift" > "$out/main.swift"
(cd "$out" && shasum -a 256 -c - <<'DIGESTS'
09f1a28c4954cfb563eb303aaa9cbb0578f392f176790ae583ebd932b6766213  main.swift
08a071c4c4d11e9e12e38cc3b11e5cd87f2cbe4cda9065008da26d0d2c09b33c  other/main.swift
DIGESTS
)

build_core() {
    local label="$1" rev="$2"
    git worktree add --detach "$out/src-$label" "$rev"
    (
        cd "$out/src-$label"
        test "$(git rev-parse HEAD)" = "$rev"
        test -z "$(git status --porcelain)"
        python3 Tools/Streaming/build.py "$out/$label"
        test -z "$(git status --porcelain)"
    )
}
build_core baseline 9bb3047ea979de08bae1a6d4a738680c168b310b
build_core fit 348e5961e7894a6d27489644c42c4fb22f7c38f9
build_core live f02112f68665c990f434af47770e4c62d79cdec7
build_core final 9a00ac8ed6cbf217d4161a71826c7e30bd9450dd

for label in baseline fit live final; do
    bin="$out/$label/swiftpm/release"
    if [[ "$label" == baseline || "$label" == fit ]]; then
        (cd "$out/src-fit"
         swiftc -O -whole-module-optimization -swift-version 6 -warnings-as-errors \
             -target arm64-apple-macosx27.0 -I "$bin" "$bin/HDXLVoiceProcessing.o" \
             Benchmarks/Sources/{CPP,CPPS,HNR}Workload/*.swift "$out/main.swift" \
             -o "$out/$label/run")
    else
        (cd "$out/src-final"
         swiftc -O -whole-module-optimization -swift-version 6 -warnings-as-errors \
             -target arm64-apple-macosx27.0 -I "$bin" "$bin/HDXLVoiceProcessing.o" \
             Benchmarks/Sources/{CPP,CPPS,HNR,YIN}Workload/*.swift "$out/other/main.swift" \
             -o "$out/$label/run")
    fi
    otool -L "$out/$label/run" > "$out/$label/linkage"
    if grep -iE 'interpos|jemalloc' "$out/$label/linkage"; then exit 1; fi
    shasum -a 256 "$out/$label/run" "$bin/StreamingReplayProbe"
done
for label in baseline fit live final; do
    git worktree remove "$out/src-$label"
done
```

## Measure both previews

Each invocation launches a fresh process. The driver verifies each workload
once before measuring it. Each output line has the untimed verification
record, checksum bits and the ordered operation times in nanoseconds. The
separate time log includes whole-process maximum resident set size in bytes.

```bash
worker_blocks() {
    local tag="$1" family="$2" pattern="$3" count="$4" side i=0
    shift 4
    for side in "$@"; do
        local prefix="$out/$tag-$i-$side"
        /usr/bin/time -l "$out/$side/run" "$family" "$pattern" "$count" \
            > "$prefix.jsonl" 2> "$prefix.time"
        i=$((i + 1))
    done
}
for hop in 2 5; do
    worker_blocks "fit-hop$hop" CPPS "^PreviewCPPS.float64.16000Hz.6s.h$hop.t10.q1.w1.pre0$" \
        5 baseline fit fit baseline
done

python3 - "$out" <<'SUMMARY'
import json, math, statistics, struct, sys
from pathlib import Path
root = Path(sys.argv[1])
for hop in (2, 5):
    times = {"baseline": [], "fit": []}
    records = []
    for index, side in enumerate(("baseline", "fit", "fit", "baseline")):
        path = root / f"fit-hop{hop}-{index}-{side}.jsonl"
        row = json.loads(path.read_bytes())
        if row["evidence"]["name"] != f"PreviewCPPS.float64.16000Hz.6s.h{hop}.t10.q1.w1.pre0":
            raise ValueError(f"Unexpected workload in {path}")
        checksum = row["evidence"]["checksum"]
        if (type(checksum) not in (int, float) or not math.isfinite(checksum) or checksum == 0
                or row["checksumBits"] != struct.pack(">d", checksum).hex().lstrip("0")):
            raise ValueError(f"Invalid verification checksum in {path.name}")
        records.append(json.dumps(row["evidence"], sort_keys=True, allow_nan=False))
        samples = row["timesNS"]
        if type(samples) is not list or len(samples) != 5 or any(type(t) is not int or t <= 0 for t in samples):
            raise ValueError(f"Expected five positive integer times in {path}")
        times[side].extend(samples)
    if any(record != records[0] for record in records):
        raise ValueError(f"Verification record or checksum differs at {hop} ms")
    for side, ns in times.items():
        seconds = sorted(t * 1e-9 for t in ns)
        median = statistics.median(seconds)
        p95, p99 = (seconds[math.ceil(q * len(seconds)) - 1] for q in (0.95, 0.99))
        print(hop, side, "p50/p95/p99 (s)", median, p95, p99, "audio s/s", 6 / median)
SUMMARY
```

## Other blocks

Use the same function and binaries. For each tag require identical names,
verification fields and checksum bits for each case across every launch.
Pool operation times by case and revision. The eight 48 kHz harmonic HNR
cases also have four extra blocks per side under a separate tag. The
last two commands isolate the effect of combining pretrend rows on RSS.

```bash
worker_blocks cpp-fit CPP '^FitSearch[.]' 101 baseline fit fit baseline
worker_blocks fit-pretrend CPPS '^PreviewCPPS.float64.16000Hz.6s.h[25].t10.q1.w1.pre1$' 2 baseline fit
worker_blocks fit-extras CPPS '^(OwnedDiagnostics.float64.16000Hz.6s.h10.t10.q1.w3.pre0|IntervalCPPS.float32.48000Hz.6s.h2.t10.q1.w3.pre0|PreviewCPPS.float32.48000Hz.6s.h10.t20.q1.w1.pre0)$' 2 baseline fit
worker_blocks final-wide YIN '^Harmonic[.].*[.]48000Hz[.]n96000[.]f25-2000[.]h5[.]w1920[.]' 5 live final final live
worker_blocks final-normal YIN '^Harmonic[.].*[.]48000Hz[.]n96000[.]f50-700[.]h10[.]w960[.]' 9 live final final live
worker_blocks final-support YIN '^MaximumSupport[.]' 3 live final final live
worker_blocks final-noise YIN '^Noise.*[.]track1$' 2 live final
worker_blocks final-hnr-main HNR '^Harmonic[.](ac|cc)[.].*[.]48000Hz[.]p4[.]5[.]f75[.]h10[.](causal|whole)$' 21 live final final live
worker_blocks final-hnr-repeat HNR '^Harmonic[.](ac|cc)[.].*[.]48000Hz[.]p4[.]5[.]f75[.]h10[.](causal|whole)$' 21 final live live final live final final live
worker_blocks final-hnr-short HNR '^Harmonic[.](ac|cc)[.].*[.]16000Hz[.]p4[.]5[.]f75[.]h10[.]causal$' 21 live final final live
worker_blocks final-hnr-low HNR '^LowFloor[.]' 9 live final final live
worker_blocks final-hnr-noise HNR '^Noise[.]' 1 live final
worker_blocks trend-repeat CPPS '^PreviewCPPS.float64.16000Hz.6s.h[25].t10.q1.w1.pre1$' 1 fit baseline baseline fit
for i in 0 1; do
    if (( i )); then order=(fit baseline); else order=(baseline fit); fi
    for side in "${order[@]}"; do
        for hop in 2 5; do
            worker_blocks "solo-$hop-$i" CPPS "^PreviewCPPS.float64.16000Hz.6s.h$hop.t10.q1.w1.pre1$" 1 "$side"
        done
    done
done
```

To inspect the hot stacks separately, run the following after timing.
Keep the sample files local. The five-second sample includes verification.

```bash
worker_sample() {
    local side="$1" family="$2" pattern="$3" count="$4"
    "$out/$side/run" "$family" "$pattern" "$count" > "$out/$side/$family-sample.jsonl" &
    local target=$!
    /usr/bin/sample "$target" 5 1 -file "$out/$side/$family-sample.txt"
    wait "$target"
}
for side in baseline fit; do
    worker_sample "$side" CPPS '^Preview.*16000Hz.6s.h2.t10.q1.w1.pre0' 1
done
for side in live final; do
    worker_sample "$side" YIN '^Harmonic.float32.48000Hz.n96000.f25-2000.h5.w1920.fft.track1' 6
done
```

## Repeated live case

For each revision use its own full-profile matrix as the reference. Run the
two-second repetitions after that matrix, with the same release probe as the
[streaming steps](worker-performance.md#reproducing-the-comparison). The
command here uses the equivalent probe built above. Discard index zero from
the medians. With [the replay summarizer](../../Tools/Streaming/report.py),
require all 96,000 frames admitted and identical scientific fingerprints
before comparing the age and throughput of these repetitions.

```bash
for side in live final; do
    probe="$out/$side/swiftpm/release/StreamingReplayProbe"
    for i in 0 1 2 3 4 5; do
        if (( i % 2 )); then order=(paced throughput); else order=(throughput paced); fi
        for load in "${order[@]}"; do
            "$probe" full 48000 512 "$load" disabled 2 7 single "$out/$side/$i-$load.json"
        done
    done
done
```
