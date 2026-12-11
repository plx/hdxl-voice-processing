# Review instructions: GitHub workflows and repository automation

These checks add to the root `REVIEW.md` for changes under `.github/`. That
covers `.github/workflows/*.yml`, `.github/actionlint.yaml` and the pull
request template. `Documentation/ContinuousIntegration.md` is the contract.
actionlint runs in the debug lane with shellcheck turned off, so the shell
inside `run:` blocks gets no machine check.

## What Important means here

- **A security posture regression.**
  - `pull_request_target`.
  - Write permissions beyond the top-level `permissions: contents: read`.
  - `persist-credentials` not set to `false`.
  - Any secret, signing asset, or credential.
  - A `uses:` that is not pinned to a full 40-character commit SHA with a
    version comment.
  - `${{ }}` interpolation of untrusted event text (titles, bodies, branch
    names) into `run:`.
- **A gate that can be skipped or can pass vacuously.**
  - `correctness.yml` must never get path filters.
  - A path-filtered workflow's `paths` must cover the gate's whole dependency
    closure: the Swift sources it tests, sibling algorithm directories (for
    example `CPPS/**` alongside `CPP/**`), the tool scripts and the Python
    modules they import, fixtures, the test files, `Package.swift`, and the
    workflow file itself. A missing sibling path has been found in review
    before.
- **Hidden failures.**
  - A pipe to `tee` without `set -o pipefail`.
  - `continue-on-error`, or `|| true`, on a gate.
  - An exact assertion loosened. Exact counts in workflow assertions are
    deliberate.
  - An artifact upload that loses `if: always()` or
    `if-no-files-found: error`.
- **Dependence on prior runner state.** A step that uses a pinned external
  tool (for example under `.build/reference-tool/`) before an explicit
  acquisition step (`python3 Tools/Reference/setup.py`, or a tool that calls
  it) has run on a clean runner.
- **A privacy regression in artifacts.** Upload only redacted JSON, log and
  XML. Never upload build products, xcresult bundles, raw Instruments traces,
  benchmark baselines or audio. When a workflow uploads a whole directory,
  check what tools write into it. Test reports that are not written through
  `Tools/ci.py` skip its path redaction.
- **A restored cache** of build output or numerical results. CI deliberately
  uses no cache. A future dependency cache must key the exact OS, Xcode,
  architecture, configuration, sanitizer and lockfile identities.

## Always check

- Every job:
  - uses `runs-on: xcode-27`;
  - sets the pinned `DEVELOPER_DIR`;
  - sets `python-version: '3.14.8'`;
  - has a `timeout-minutes`.
- Matrix jobs keep `fail-fast: false`.
- Uploads keep `retention-days: 14` and an artifact name that ends in
  `github.run_attempt`.
- A new or renamed Swift or Python test that a workflow selects with
  `--filter` or a pattern still matches.
- When an action is bumped, the SHA and the comment change together, and the
  PR also updates `Configuration/provenance.json` and
  `THIRD_PARTY_NOTICES.md`. Nothing checks this automatically.

## Do not report

- `runs-on: xcode-27`, together with its entry under `self-hosted-runner`
  in `actionlint.yaml`. The label is a GitHub-hosted preview label that the
  pinned actionlint predates.
- Long timeouts (120 to 180 minutes) on correctness and sanitizer lanes, and
  the lack of caching. Both are intentional.
- YAML anchors, and `verify-provenance` running again in several workflows.
- Workflow syntax that actionlint already validates.
