# Review instructions: documentation and evidence

These checks add to the root `REVIEW.md` for changes under `Documentation/`.
That covers the per-algorithm guides, the ADRs in `Architecture/`, and the
point-in-time evidence records in `Evidence/`. The guides are the
specification that users and tests rely on. The evidence records support the
project's scientific claims. The DocC gate checks the tutorial listings
against compiled examples and follows local archive and repository links.
Review other snippets, external links and claims in prose independently,
including quoted hashes and counts.

## What Important means here

- **A prohibited or over-reaching claim.**
  - Any wording that presents a measurement as a health, clinical,
    diagnostic, attractiveness, pleasantness or universal voice-quality
    score. The project states explicitly that it is none of these.
  - Unqualified "matches Praat" or historical-parity wording. Parity is
    qualified as "Praat 7.0.02 with the recipe", not as historical binary
    parity.
- **An evidence scope that is overstated.**
  - A simulator, compile-only, desktop or synthetic result described as
    device, physical, real-time, energy or iPhone/Watch evidence.
  - A physical-device claim with no evidence from issue #74.
  - Green CI is not physical evidence.
- **A guide that contradicts the code.** Defaults, limits, ranges, preset
  values, tolerances, units and normalizations, equations, availability
  rules, or profile and recipe identities that differ from the Swift
  implementation or tests. When a numerical value is involved, this is
  Important.
- **An edited historical evidence record.**
  - Changed numbers, hashes or conclusions in an existing `Evidence/` record
    without a new run and artifacts.
  - Records are point-in-time: when scope grows, the old record stays, gains
    a scope note, and points to a new record.
- **A stale hash.** A quoted SHA-256 for a manifest, generator, CSV or JSON
  that a PR changes must be updated in the same PR.
- **A doc-only PR that claims a new capability, measurement, or device scope
  without tests or artifacts backing it.**

## Always check

- Evidence records state:
  - the base commit (a full SHA) and the UTC date;
  - the hardware, OS build, Xcode build, and Swift and Python versions;
  - the exact commands;
  - links to CI runs and artifacts, or a note that the hosted artifacts are
    linked from the PR;
  - the fraction of each frozen budget consumed.

  Failures are retained as characterization. They are not counted as
  parity.
- Statistics are qualified. For example, a P99 over ten samples is the
  observed maximum. The run status vocabulary is
  unsupported/unmeasured/contaminated/noisy/clean, as defined in
  `BenchmarkProtocol.md`.
- Tolerances agree in all three places: the guide or tool README, the test
  literal, and the fixture manifest's comparison policy.
- Swift snippets in guides use current API names and argument labels. Treat
  a snippet that would not compile as a Nit, or as Important if it shows a
  wrong unit or a wrong ownership pattern.
- Known limitations point to tracking issues, not TODO text.
- Do not add links in a `REVIEW.md` to files under review. Name paths in
  backticks instead.

## Do not report

- Dense, terse prose and long single-line paragraphs. Mixed bare `#N` and
  linked issue references. Raw numbers at high precision.
- Pinned toolchain versions and dates (Xcode 27, macOS/iOS 27, Swift 6.4,
  Python 3.14.8, late 2026). Point-in-time counts in older evidence records
  that differ from today's totals.
- Status lines that lag behind merged work. Report one as a Nit only when
  the PR touches that guide.
