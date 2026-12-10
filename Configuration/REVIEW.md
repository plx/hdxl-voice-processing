# Review instructions: configuration and provenance records

These checks add to the root `REVIEW.md` for changes under `Configuration/`.
These files are machine-readable records of the toolchain, benchmark
framework, provenance, workloads and budgets. Their value comes from staying
consistent with the code, workflows and notices that they describe.

`provenance.json` is very large. Do not review it record by record. Check
that the records a PR touches correspond to the files it changes, and check
the policy fields.

## What Important means here

A record changes without its coupled files, or a coupled file changes
without its record:

- **Toolchain** (`build.json`): the Xcode version and build, SDK versions,
  Swift compiler version, and Python version must agree with:
  - every workflow's `DEVELOPER_DIR` and `python-version`;
  - the hard-coded toolchain checks in `Tools/ci.py`,
    `Tools/sanitizer-capability.py` and `Tools/Reference/setup.py`;
  - the provenance toolchain components;
  - `THIRD_PARTY_NOTICES.md`;
  - `Documentation/ContinuousIntegration.md`.
- **Python version** also appears in `benchmark.json` and
  `Tools/Reference/toolchain.json`. The latter is an identity input to every
  reference golden.
- **Dependencies, actions and tools** (`provenance.json`): any change to a
  workflow action SHA, the actionlint version, the benchmark framework, Praat,
  or `Package.resolved` needs the matching provenance component and
  `THIRD_PARTY_NOTICES.md` entry in the same PR.
- **Fixtures and generators**: each fixture record holds its SHA-256 and its
  generator path and hash. Editing a generator script changes the generator
  hash for every fixture it produced. The PR must update those records and
  justify each fixture change. Never regenerate a fixture just to make a
  failing test pass.
- **Benchmark framework** (`benchmark.json`): the `framework` revision and
  `manifestSHA256` must match `Benchmarks/Package.swift` (pinned with
  `exact:`) and `Benchmarks/Package.resolved`.
- **Policy fields that must not move without an explicit owner decision**:
  - `runtimeExternalDependencies` stays empty, and no models are allowed.
  - `projectLicense.status` stays pending until issue #78 is decided, so the
    publication check fails on purpose.
  - `performance-budget-v1.json` stays `"deferred"` with `limits: null`
    until an approval record passes `Tools/Performance/budgets.py`.
  - Human-voice fixtures require recorded consent. Third-party fixtures
    require granted redistribution terms.
- **Benchmark environment schema**: no tool validates
  `benchmark-environment-v1.schema.json`. When `Tools/benchmark.py` adds or
  renames an environment field, check the schema's `required` list and enum
  values by hand.

## Do not report

- Version values that look unfamiliar or future-dated (Xcode 27.0 27A266a,
  macOS/iOS 27, Swift 6.4, Python 3.14.8). They are the pinned current
  toolchain.
- The deliberately failing publication and license check, and the deferred
  budget.
- Formatting or key order in the JSON records.
