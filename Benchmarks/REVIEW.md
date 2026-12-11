# Review instructions: Benchmarks package

These checks add to the root `REVIEW.md` for changes under `Benchmarks/`.
This is a separate nested SwiftPM package. It depends on the root package by
local path and isolates benchmark dependencies, allocator instrumentation
and the `KernelBenchmarkAccess` trait from runtime consumers. The contracts
are `Benchmarks/README.md` and `Documentation/BenchmarkProtocol.md`.

## What Important means here

- **Leaked isolation.** A benchmark framework, an allocator interposer,
  jemalloc, or any other new dependency becoming reachable from the root
  package or from a consumer. The root package must stay free of external
  dependencies. Code under `#if KernelBenchmarkAccess` in `Sources/` must
  only add access to existing stages. It must not change numerical behavior,
  and the trait must never become a default.
- **Mixed timing and allocation modes.** Each mode has its own scratch
  directory, binary, linkage and traits. Allocation-instrumented timings must
  never be presented or compared as uninstrumented timing.
- **A zero allocation count without a positive control.** A reported "no
  allocations" result counts only alongside a positive control that
  demonstrably allocates under the same backend.
- **A performance claim or threshold drawn from CI or smoke runs.** CI
  benchmark jobs check coverage, controls and checksums, not speed. Flag
  wording that turns these runs into acceptance limits or device claims.
  Per-device budgets stay deferred (issue #74).
- **Unlocked resolution.** Resolution uses `--force-resolved-versions`
  against a hash-checked manifest. The framework stays pinned with `exact:`.
  A change to `Package.swift` or `Package.resolved` needs the matching update
  to `Configuration/benchmark.json` and to provenance in the same PR.
- **A workload that measures something different from its label.** For
  example, a workload whose label names a native algorithm but which measures
  a reference or validation path. Or a workload check whose optimized
  checksum can no longer detect a skipped computation.

## Always check

- Benchmark executables live in `Benchmarks/Benchmarks/<Name>/`, and
  workload and workload-check code lives in `Benchmarks/Sources/`. Wrapper
  discovery depends on this layout.
- Workloads use the public or trait-gated production entry points. They do
  not use copies of the algorithm.
- Exported metric sets match what `Tools/benchmark.py` expects. The checks
  require an exact metric set.

## Do not report

- Network access during first package resolution. The offline rule applies
  to consumers and verification scripts, not to benchmark dependency
  resolution.
- The absence of timing thresholds.
