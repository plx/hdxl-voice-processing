# Review instructions: development tools

These checks add to the root `REVIEW.md` for changes under `Tools/`. That
covers the CPython 3.14.8 standard-library scripts, the shell entry points,
the Swift probe executables, and the Python unit tests in `Tools/Tests/`.
These tools are the project's gates and evidence producers. A gate that
passes vacuously is worse than no gate, because it certifies something
nobody checked.

## What Important means here

- **A fail-open gate.** A missing, empty, skipped or unparseable input that
  is treated as success. Examples: an optional record that silently skips its
  integrity check; a test report that is absent but not rejected; a count
  that is loosened from `==` to `>=`; a positive control that accepts zero.
  This class of bug has been found in review before.
- **Leaked private data in an artifact.** Unredacted checkout or home paths,
  hostnames, environment dumps, raw Instruments traces, audio, or exception
  payloads, in anything that CI uploads or a PR commits.
- **Redaction or rewriting that corrupts a structured artifact.** For
  example, string replacement inside serialized XML or JSON. Redact parsed
  values, then re-serialize.
- **An unverified external download.** Any download must have an exact
  version or revision, a bounded byte count, and a SHA-256 check before use,
  and must be acquired by an explicit setup step. A cached binary may be
  reused only after its hash is verified again.
- **An overwritten golden.** A generator or "update" path that writes over
  committed goldens, fixtures or provenance. Candidates go to a fresh
  directory under `.build`, and a human reviews any replacement.
- **A non-independent oracle.** An oracle that ports the Swift
  implementation, reads native output to form expected values, or otherwise
  stops being independent. `Tools/Reference/ROUTES.md` assigns an independent
  route to each algorithm.
- **An evidence label upgraded beyond what ran.** Simulator, compile-only or
  synthetic results labeled as device, physical, real-time or energy
  evidence. Physical evidence is deferred to issue #74, and "deferred" keeps
  its own exit status.
- **Dependence on prior state.** A tool or test that works only because of
  leftover runner or `.build` state. Clean-checkout runs must create their
  own directories and acquire their own tools.

## Always check

- **Fresh outputs.** A tool either replaces a directory it owns entirely, or
  refuses a path that already exists. It never merges into a stale evidence
  directory, and never writes into `Tests/**/Fixtures`.
- **Subprocess bounds.** External tools, probes and collectors need a
  timeout, and their output needs a budget. On timeout, kill the process
  group. Full-suite commands inside `ci.py` deliberately rely on the job
  timeout instead.
- **Process ordering in trace acquisition** (`trace_acquisition.py`,
  `Streaming/trace.py`): start the target, attach the recorder, wait for the
  ready signal, validate, stop the recorder, release the target, and wait for
  it to exit. Before accepting a recording, check the PID, the trial count
  and the requested workload. Flag reordering, or the loss of any of those
  checks.
- **Toolchain validation.** New tools that produce evidence call
  `ci.validate_environment`, or the reference toolchain check, against
  `Configuration/build.json`. Hard-coded versions (macOS 27, Xcode 27, Python
  3.14.8) must change together with `Configuration/build.json`. See
  `Configuration/REVIEW.md`.
- **Path safety.** Reject absolute paths, `..`, symlinked components and
  escapes from the repository. Outputs that must live under `.build` must
  resolve there.
- **Offline and standard library only.** Verification tools run without
  network access. Python tooling imports nothing outside the standard library
  (`Tools/Reference/toolchain.json` lists no Python packages).
- **New gate logic must `raise`.** A bare `assert` is stripped under `-O`.
  Leave existing asserts alone.
- **Swift probes** (`StreamingReplayProbe`, `PulseStageProbe`,
  `HNRStageProbe`, `InstrumentationProbe`) are root executable targets, not
  products. Flag a probe that is added to `products` or that adds a package
  dependency. `Tools/SanitizerProbe/*.swift` contains memory and thread bugs
  on purpose and is compiled separately.

## Python tests in `Tools/Tests`

- Only files named `test_*.py` are discovered. A new test file with any other
  name never runs.
- Some workflows and tools select tests by name or substring. Before
  renaming a test, search `.github/workflows/` and `Tools/` for the old name.
  The same applies to Swift test names that tools filter on.
- A test must stub `xcrun`, `simctl`, Instruments and network calls. It must
  never contact a server.
- Each new or tightened gate needs a negative test proving that it rejects
  the bad input. Without one, report a missing test as Important when the
  gate guards evidence or provenance, and as a Nit otherwise.
- Tests create their own scratch parents (for example, under `.build`)
  rather than assuming that a previous build made them.

## Do not report

- Python style or lint issues. No linter is configured, and the existing
  style is terse on purpose.
- The absence of a per-command timeout on full-suite commands that `ci.py`
  runs.
- Toolchain pins that look unfamiliar (Xcode 27A266a, Swift 6.4, Python
  3.14.8, Praat 7.0.02). They are current and deliberate.
- `Tools/check-workflows.sh` requiring network access and Darwin arm64.
- Device-trial tools exiting with a distinct "deferred" status.
- The project-identifying User-Agent used on pinned corpus downloads.
- Test-only helpers that duplicate production logic. Independence is the
  point.
