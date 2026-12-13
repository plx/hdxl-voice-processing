# Rehearse a source release

This procedure builds a review candidate on a Mac. It creates no Git ref,
GitHub release or registry entry. **Keep the candidate local.** Project
licensing awaits the [owner’s decision](https://github.com/plx/hdxl-voice-processing/issues/78).
A successful rehearsal is independent of permission to distribute.

Read the [product support matrix](Support.md) before drafting claims.
Use the [API decisions](../Architecture/0005-public-api.md) to assess
source, numerical and interchange compatibility separately.

## Choose a proposal

1. Fetch all tags and the intended base branch. Start on a review branch.
   Check the remote tags directly too. The offline tool can see only local
   refs. Treat stale local tags as a reason to investigate.
2. Choose a bare [semantic version](https://semver.org/) of at most 80
   characters. Match the proposed tag exactly, including any prerelease
   suffix. No `v` prefix or `+build` suffix is allowed. The tool also
   rejects a collision with an existing prefixed tag or build variant.
   A tag under the proposed name, such as `0.1.0-rc.1/review`, also
   occupies that ref. Check [SwiftPM version-specific tags](https://github.com/swiftlang/swift-package-manager/blob/main/Sources/PackageManagerDocs/Documentation.docc/SwiftVersionSpecificPackaging.md).
   A matching marker such as `@swift-6.4` on an older version can hide
   every bare tag for that toolchain. Review any such tags before proceeding.
   Each of the three numbers must fit in a signed 64-bit Swift integer.
   A [Git ref](https://git-scm.com/docs/git-check-ref-format) cannot
   end in `.lock`.
   The initial `0.1.0-rc.1` is a proposal for review. Before 1.0 record
   breaking changes explicitly and increment the minor version for them.
   After 1.0 use a major increment for breaking changes, minor for
   compatible additions and patch for compatible fixes.
3. Place `## 0.1.0-rc.1` (substituting the proposal) first among the
   second-level headings in the [change log](../../CHANGELOG.md). Include
   bullet points for changes, platform limits, profiles, persisted data
   and migration steps. Use plain `## VERSION` headings, optional `###`
   subheadings and `- ` bullets. Indent wrapped lines by two spaces.
   Keep fenced examples and HTML blocks in the linked guides.
   Keep previous versions. Update the matrix,
   evidence links, notices and any manual workflow defaults in the same PR.
4. Commit and review the inputs. Record the exact SHA. A clean full
   checkout includes the tracked reference material. Ignored, generated
   and untracked files are never inputs to the source ZIP.

## Run twice

Use an arm64 Mac with the [declared environment](../../Configuration/build.json),
including CPython 3.14.8. Select Xcode 27.0 (27A266a) and install its
macOS and iOS SDKs. Run from the repository root with fresh output names.

```sh
git fetch origin main --tags
git ls-remote --tags origin
git status --short
git rev-parse HEAD
export DEVELOPER_DIR=/Applications/Xcode_27.0.app/Contents/Developer
python3 -m unittest discover -s Tools/Tests -p 'test_release*.py'
python3 Tools/Release/dry_run.py --version 0.1.0-rc.1 --tag 0.1.0-rc.1 --output .build/Rehearsal
(cd .build/Rehearsal/bundle && shasum -a 256 -c SHA256SUMS)
python3 Tools/Release/dry_run.py --version 0.1.0-rc.1 --tag 0.1.0-rc.1 --output .build/Repeat
diff -r .build/Rehearsal/bundle .build/Repeat/bundle
cmp .build/Rehearsal/result.json .build/Repeat/result.json
```

For a local [development run](https://github.com/plx/hdxl-voice-processing/issues/163)
select Xcode 27.2 (27B52) and append `--development-27-2` to both dry-run
commands. The receipt labels this scope. Qualification still requires the
pinned environment. The flag is unavailable in GitHub Actions.

Test a rejection in another fresh directory. This must exit with a
version error, produce a failed `result.json` and leave no bundle.

```sh
python3 Tools/Release/dry_run.py --version 0.1.0-rc.1 --tag 0.1.0 --output .build/RejectTag
```

For the hosted check use [manual dispatch](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/manually-run-a-workflow)
with a reviewed ref. Confirm that the run’s head SHA matches the candidate.
The [workflow](../../.github/workflows/release-dry-run.yml) uses the existing
Xcode runner, read-only repository permissions and the pinned environment.
It retains only `result.json` for 14 days. Save its digest and run URL
with the review. A missing receipt or queued run supplies no pass.

```sh
gh workflow run release-dry-run.yml --ref main -f version=0.1.0-rc.1 -f tag=0.1.0-rc.1
```

## Inspect the result

The portable review bundle is reproducible for one commit, proposal and
recorded environment. To check independence of the checkout path, rerun
in a second clean checkout at the same SHA and compare the two bundles.
The raw DocC viewer stays alongside the bundle for local inspection.
Viewer indexes and JSON key order can vary between builds. The receipt
identifies normalized render pages with array order preserved.

| Output | How to review it |
| --- | --- |
| `result.json` | Confirm a successful dry run, scope, revision, tree, checksums digest, clients, publication and physical status. |
| `bundle/SHA256SUMS` | Verify every sibling file and compare this file’s SHA-256 to the receipt. |
| `bundle/hdxl-voice-processing-*.zip` | Inspect the sorted source list, fixed timestamps and permissions. Check the three library targets and their DocC inputs. |
| `bundle/public-api.json` | Review the full ordinary-client declarations, platforms, references, owners and conformances. Optimized clients must expose the same declarations per platform. Source locations come from the ordinary builds. |
| `bundle/evidence.json` | Trace Git-pinned links and SHA-256 values to reference manifests, fixture hashes and terms, registered example identities, performance policy, physical protocol and migration decisions. |
| `bundle/CHECKLIST.md` | Review the proposed notes, completed checks and outstanding owner decisions. |
| `VoiceProcessing.doccarchive` | Open in Xcode and inspect the guide and tutorials. Keep local paths, build logs and compiled documentation out of the consumer package. |

Only the ZIP is a consumer package. It contains the
[distribution manifest](../../Tools/Release/Package.swift), Swift sources,
text catalogs, notices, a short README and the project license when
selected. The limits are 512 KiB per member and 8 MiB of source in total.
The tool checks the Git blobs, file types, local paths, membership and
extracted contents. It compares both dumped package graphs and disallows
external dependencies, development targets and benchmark traits in the ZIP.
No examples, probes, tests, fixtures, corpus payloads or recordings ship.
A checkout of the development repo or an automatic GitHub source archive
contains a different set of files.

## Try the package independently

Unzip into a new directory. For a manual repeat, copy each of
[CoreConsumer](../../Examples/CoreConsumer/Package.swift) and
[VoiceGuide](../../Examples/VoiceGuide/Package.swift) to separate sibling
directories. In each copy replace only `path: "../.."` with the relative
path to the extracted package, such as `path: "../hdxl-voice-processing-0.1.0-rc.1"`.
Keep the explicit package name and declared [SwiftPM products](https://docs.swift.org/package-manager/PackageDescription/PackageDescription.html).
Run these commands inside each fresh example directory.

```sh
name=$(basename "$PWD")
swift package describe --type json
swift run -c release --explicit-target-dependency-import-check error \
  -Xswiftc -strict-concurrency=complete -Xswiftc -warnings-as-errors "$name"
xcodebuild -scheme "$name" -configuration Release -destination 'generic/platform=iOS' \
  -derivedDataPath .build/Device CODE_SIGNING_ALLOWED=NO \
  SWIFT_STRICT_CONCURRENCY=complete SWIFT_TREAT_WARNINGS_AS_ERRORS=YES build
```

Check that the single dependency resolves to the extraction. The rehearsal
does this automatically in isolated scratch directories. It runs both Mac
executables, checks Core linkage and requires exact agreement on the
sample measurement. VoiceGuide adds presentation. Both unsigned iOS builds
must produce executables and the expected modules. Device execution and
microphone qualification require separate evidence.

## Change a dependency or measurement

1. **Freeze the comparison.** Record old and proposed revisions, reason,
   toolchain and affected products. Preserve the old lockfile, fixture
   manifests, output fingerprints, accepted budgets and baseline receipts
   in version control or the review record. Keep the old implementation
   runnable for a paired comparison.
2. **Review the inputs.** Pin exact development revisions and checksums,
   verify upstream origin and redistribution terms, review the lockfile
   diff and update [provenance](../ProvenancePolicy.md) and notices.
   Keep the runtime graph dependency-free. A change to that policy needs
   a separate architecture decision and changes to the release checks.
3. **Preserve measurement meaning.** For a numerical change, issue a new
   profile identity, update the [register](../Profiles/README.md), recipes,
   units, availability and documented tolerances. Regenerate reference
   candidates separately with the [independent routes](../../Tools/Reference/ROUTES.md).
   Review differences against the previous results, including adverse
   inputs, precision, chunk boundaries, gaps, stage values and coverage.
   Rerun the affected [equivalence comparisons](../Evidence/algorithm-equivalence.md)
   and corpus cases. Preserve old readers or document refusal and migration
   under the [archive contract](../SessionArchiveFormat.md). Check
   cached analyses, calibration compatibility and fitted targets explicitly.
4. **Recheck clients.** Run the [contributor checks](../../CONTRIBUTING.md)
   for ordinary debug and release, iOS builds, replay and affected hosts.
   Run `python3 Tools/Documentation/build.py` and
   `swift package diagnose-api-breaking-changes origin/main` before merge
   against the recorded base. Review the inventory diff and migrated
   clients, then repeat against the last shipped tag when available.
5. **Measure costs.** Run smoke, the affected production workloads,
   allocation checks, lifecycle, delivery and the
   [paired comparison](../BenchmarkComparisons.md) on matched hardware.
   Separate compilation, instrumentation and timing costs. Investigate
   changed fingerprints, losses or regressions. A changed baseline needs
   a separate reviewed proposal with old and new hashes, distributions,
   uncertainty, workload and approval. Never update a golden or retune
   a threshold to make this run pass. Controlled approval is absent.
   Physical route, thermal and energy evidence remains pending under
   [#74](https://github.com/plx/hdxl-voice-processing/issues/74).
6. **Repeat the rehearsal.** Attach both revisions, results, exceptions
   and the draft checklist to the review. Explicitly identify omissions.
   Fuzzing, sanitizers and related checks are prospectively useful and
   deliberately skipped for this work.

## Publication boundary

Run `python3 Tools/verify-provenance.py --for-publication` separately.
The dry run recognizes only the recorded pending license decision as an
expected block. Every other provenance error fails the rehearsal.
After the owner decides, update the license record, file, notices and
notes and rerun all checks. Check the exact remote tree and tag again.
Obtain explicit owner approval for the artifacts, distribution terms and
release action. This workflow ends at review.
