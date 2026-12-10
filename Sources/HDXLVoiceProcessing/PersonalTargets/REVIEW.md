# Review instructions: personal targets and feedback

These checks add to the root and core `REVIEW.md` files for changes under
`Sources/HDXLVoiceProcessing/PersonalTargets/`. This code fits personal
CPPS target intervals from labeled training recordings, validates them on
held-out recordings and sessions, and drives feedback. Its outputs are
statistical associations with a person's own labels. They are not health,
quality or effort judgments. The specification is in
`Documentation/PersonalTargets.md` and
`Documentation/PersonalTargetFeedback.md`.

## What Important means here

- **Holdout leakage.** `fit` must accept only fitting-partition keys.
  Evaluation must never change, refit or select the candidate. Grouping
  rules from `Calibration/` (recording and session holdouts) must hold
  end-to-end.
- **A metric definition that changes silently.**
  - Quantiles use the one-based rank `ceil(q·n)` with the lower median.
  - Recall and balanced accuracy count abstention as a failure.
  - The context-confound gate blocks activation.
- **A decoder for activated models.** `ActivatedPersonalTarget` and the
  validation and evaluation types are deliberately `Encodable`-only, with no
  public initializer. Flag any added `Decodable` conformance or permissive
  initializer.
- **An activation shortcut.** Exact-profile validation, the holdout
  evaluation, and confound checks must all pass before activation. A profile
  mismatch invalidates the target.
- **Feedback timing.** Intervals are non-overlapping and advance in source
  time. A value expires at its maximum age, and the last value is never
  reused. Hysteresis and uncertainty stay explicit, and observers stay
  bounded.
- **A clinical claim.** Any wording, name or default justified as clinical,
  diagnostic, healthy, or better-sounding. Policy defaults are engineering
  choices.

## Always check

- Labels and acquisition conditions are personal data. They must not appear
  in diagnostics, errors or logs.
- Feedback changes run the feedback evidence workflow named in
  `CONTRIBUTING.md`. The PR should report it.
