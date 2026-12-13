"""Offline controls for the source release rehearsal. Never invoke a build, Git or the network."""
from contextlib import redirect_stderr, redirect_stdout
from copy import deepcopy
import hashlib
import io
import json
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch
import zipfile

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from API import clients, inventory
from ProfileDossier import report
from Release import consume, dry_run, evidence, source

VERSION = "0.1.0-rc.1"
COMMIT = "a" * 40
TREE = "b" * 40
PENDING = {"status": "pending-owner-decision", "identifier": None, "path": None,
           "decisionURL": source.REPO + "/issues/78"}


def snapshot(inputs):
    blobs = {n: hashlib.sha1(f"blob {len(data)}\0".encode() + data).hexdigest() for n, data in inputs.items()}
    return source.Snapshot(COMMIT, TREE, blobs)


class ReleaseTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)

    def test_version_and_existing_equivalents(self):
        for v in (VERSION, "1.0.0", "0.0.0", "12.0.31-0.A1.pre-alpha"):
            source.proposal(v, v, ["0.1.0-rc.10"])
        for v in ("", "v1.0.0", "0.1", "01.2.3", "1.0.0-01", "1.0.0-rc..1", "0.1.0+one",
                  "1.0.0/rc", "0.1.0\n", "1.0.0-" + "a" * 75):
            with self.subTest(v=v), self.assertRaises(ValueError):
                source.proposal(v, v, [])
        for existing in (VERSION, "v" + VERSION, VERSION + "+old", "v" + VERSION + "+29", VERSION + "/review"):
            with self.assertRaisesRegex(ValueError, "already"):
                source.proposal(VERSION, VERSION, [existing])
        with self.assertRaisesRegex(ValueError, "equal"):
            source.proposal(VERSION, "0.1.0", [])

    def test_changes_only_for_current_proposal(self):
        header = b"## " + VERSION.encode() + b"\n"
        section = header + b"### Features\n\n- New features\n"
        previous = b"## 0.0.1\n- Previous\n"
        self.assertEqual(source.changes(b"# Changes\n" + section + previous, VERSION),
                         b"### Features\n\n- New features\n")
        for data in (previous, previous + section, section * 2, header, b"## ", header + b"-   \n" + previous):
            with self.assertRaises(ValueError):
                source.changes(data, VERSION)
        for boundary in (b"  ## 0.0.1", b"##\t0.0.1", b"##", b"0.0.1\n---", b"## 0.0.1 ##", b"~~~"):
            with self.assertRaises(ValueError):
                source.changes(header + b"\n" + boundary + b"\n\n- Previous change\n", VERSION)
        with self.assertRaises(ValueError):
            source.changes(section + b"  ## " + VERSION.encode() + b"\n- Duplicate\n", VERSION)
        self.assertIn(b"wrapped", source.changes(header + b"- Changes\n  wrapped\n", VERSION))

    def test_swiftpm_markers_do_not_shadow_the_proposal(self):
        source.proposal(VERSION, VERSION, ["0.0.1@swift-5", "0.0.2@swift-6.3", "0.0.3@swift-6.40"])
        for tag in (VERSION + "@swift-6.4", "v" + VERSION + "@swift-5",
                    "1.0.0@swift-6", "v1.0.0@swift-6.4", "0.1.0+build@swift-6.4.2"):
            with self.subTest(tag=tag), self.assertRaises(ValueError):
                source.proposal(VERSION, VERSION, [tag])

    def test_example_headings_do_not_count_as_a_release(self):
        text = f"\n## {VERSION}\n\n- Example only\n\n## 0.0.1\n"
        for start, end in (("```md", "```"), ("  ~~~~", "  ~~~~"), ("<!--", "-->"), ("<pre>", "</pre>")):
            with self.assertRaisesRegex(ValueError, "plain change log"):
                source.changes((start + text + end).encode(), VERSION)

    def test_valid_semver_must_also_be_a_usable_swiftpm_ref(self):
        last = "9223372036854775807.0.0"
        source.proposal(last, last, [])
        for v in ("1.0.0-rc.lock", "9223372036854775808.0.0", "1.9223372036854775808.0", "1.0.9223372036854775808"):
            with self.subTest(v=v), self.assertRaisesRegex(ValueError, "SwiftPM Git tag"):
                source.proposal(v, v, [])

    def test_snapshot_requires_clean_tracked_regular_files(self):
        revision = COMMIT + "\n" + TREE + "\n"
        with patch.object(source, "git", return_value="?? extra.py\n"):
            with self.assertRaisesRegex(ValueError, "clean"):
                source.Snapshot.current()
        item = "100644 blob " + TREE + "\tCHANGELOG.md\0"
        for listing in ("", item * 2, item.replace("100644", "120000")):
            with patch.object(source, "git", side_effect=["", revision, listing]), self.assertRaises(ValueError):
                source.Snapshot.current()
        with patch.object(source, "git", side_effect=["", revision, item]):
            self.assertEqual(source.Snapshot.current().blobs, {"CHANGELOG.md": TREE})

    def test_tracked_blob_identity(self):
        obj = snapshot({"notes.md": b"okay"})
        with patch.object(report, "ROOT", self.root):
            path = self.root / "notes.md"
            path.write_bytes(b"okay")
            self.assertEqual(obj.read("notes.md"), b"okay")
            path.write_bytes(b"Okay")
            with self.assertRaisesRegex(ValueError, "differs"):
                obj.read("notes.md")
            with self.assertRaisesRegex(ValueError, "missing tracked"):
                obj.read("README.md")

    def test_package_selects_library_source_and_documentation_only(self):
        inputs = {source.DISTRIBUTION: b"distribution", "Package.swift": b"development",
                  source.NOTICES: b"notices", "LICENSE": b"reviewed", "Tests/recording.wav": b"\0"}
        for module in clients.MODULES:
            inputs[f"Sources/{module}/Example.swift"] = b"public struct Example {}"
            inputs[f"Sources/{module}/{module}.docc/{module}.md"] = b"# Guide"
            inputs[f"Sources/{module}/REVIEW.md"] = b"private review instructions"
        for name, data in inputs.items():
            path = self.root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(data)
        with patch.object(report, "ROOT", self.root):
            plan = source.members(snapshot(inputs), VERSION, PENDING)
            self.assertEqual(plan["Package.swift"], b"distribution")
            self.assertEqual(len(plan), 9)
            self.assertFalse(any(p.startswith("Tests/") or p.endswith("REVIEW.md") for p in plan))
            self.assertNotIn("LICENSE", plan)
            self.assertIn(COMMIT.encode(), plan["README.md"])
            self.assertIn("LICENSE", source.members(snapshot(inputs), VERSION, {"status": "selected", "path": "LICENSE"}))
            for decision in ({"status": "unknown"}, {"status": "selected", "path": "Tests/recording.wav"}):
                with self.assertRaises(ValueError):
                    source.members(snapshot(inputs), VERSION, decision)
            with patch.object(source, "MAX_SOURCE", sum(map(len, plan.values())) - 1), \
                    self.assertRaisesRegex(ValueError, "consumer size limit"):
                source.members(snapshot(inputs), VERSION, PENDING)
            del inputs[f"Sources/{clients.MODULE}/Example.swift"]
            with self.assertRaisesRegex(ValueError, "incomplete"):
                source.members(snapshot(inputs), VERSION, PENDING)

    def test_size_rejection_happens_before_materializing_the_member(self):
        obj = snapshot({"large.swift": b"1234"})
        (self.root / "large.swift").write_bytes(b"1234")
        with patch.object(report, "ROOT", self.root), patch.object(Path, "open") as opening:
            with self.assertRaisesRegex(ValueError, "consumer size"):
                obj.read("large.swift", limit=3)
            opening.assert_not_called()
            opening.return_value.__enter__.return_value.read.return_value = b"12345"
            with self.assertRaisesRegex(ValueError, "consumer size"):
                obj.read("large.swift", limit=4)
            opening.return_value.__enter__.return_value.read.assert_called_once_with(5)

    def test_unexpected_inputs_and_private_paths(self):
        module = clients.MODULE
        for name in ("Sources/Other/Code.swift", f"Sources/{module}/Audio.wav", f"Sources/{module}/../Main.swift",
                     f"Sources/{module}/{module}.docc/Clip.caf", f"Sources/{module}/Corpus.json"):
            with self.assertRaises(ValueError):
                source.catalog_or_code(name)
        for data in (b"", b"audio\0", b"\xff", b"file:///record.wav", b"/Users/example/voice",
                     b"/private/var/folders/local", b"C:\\Users\\me", b"a" * (source.MAX_MEMBER + 1)):
            with self.assertRaises(ValueError):
                source.text_member("Guide.md", data)

    def test_reproducible_archive_and_exact_extraction(self):
        entries = {"Sources/S.swift": b"swift", "Package.swift": b"package"}
        data = source.archive(entries, "sample")
        self.assertEqual(data, source.archive(dict(reversed(list(entries.items()))), "sample"))
        with zipfile.ZipFile(io.BytesIO(data)) as z:
            self.assertEqual(z.namelist(), ["sample/Package.swift", "sample/Sources/S.swift"])
            for info in z.infolist():
                self.assertEqual(info.date_time, (1980, 1, 1, 0, 0, 0))
                self.assertEqual(info.external_attr >> 16, 0o100644)
        for bad in (data + b"extra", source.archive({"Package.swift": b"package"}, "sample")):
            with self.assertRaisesRegex(ValueError, "archive differs"):
                source.unpack(bad, entries, "sample", self.root)
        with self.assertRaisesRegex(ValueError, "invalid distribution"):
            source.unpack(data, {"../other": b"unexpected"}, "sample", self.root)
        root = source.unpack(data, entries, "sample", self.root)
        consume.check_files(root, entries)
        (root / "Package.swift").write_text("changed")
        with self.assertRaisesRegex(ValueError, "extracted"):
            consume.check_files(root, entries)
        (root / "extra").symlink_to("Package.swift")
        with self.assertRaisesRegex(ValueError, "link"):
            consume.check_files(root, entries)

    def test_complete_graph_and_omitted_development_targets(self):
        modules = clients.MODULES
        products = [dict(name=m, targets=[m], type={"library": ["automatic"]}) for m in modules]
        targets = [dict(name=m, dependencies=[] if m == clients.MODULE else [{"byName": [clients.MODULE, None]}],
                        type="regular", exclude=[], settings=[], resources=[]) for m in modules]
        public = dict(name=clients.MODULE, dependencies=[], products=products, targets=targets, traits=[],
                      packageKind={"root": ["archive"]}, platforms=["macos", "ios", "watchos"])
        trait = {"name": "KernelBenchmarkAccess", "enabledTraits": []}
        original = dict(public, traits=[trait], packageKind={"root": ["checkout"]},
                        targets=[dict(t, exclude=["REVIEW.md"]) for t in targets] + [{"name": "Probe"}])
        consume.graph(original, public)
        for traits in ([], [dict(trait, name="New")], [dict(trait, enabledTraits=["New"])],
                       [trait, dict(name="default", enabledTraits=[trait["name"]])]):
            with self.assertRaisesRegex(ValueError, "opt-in"):
                consume.graph(dict(original, traits=traits), public)
        for key, value in (("dependencies", ["extra"]), ("traits", original["traits"]), ("platforms", []),
                           ("products", products[:2]), ("targets", targets + [{"name": "Test"}])):
            with self.subTest(key=key), self.assertRaises(ValueError):
                consume.graph(original, dict(public, **{key: value}))
        for key, value in (("settings", ["flag"]), ("dependencies", []), ("resources", ["corpus"]),
                           ("path", "../Tools"), ("pluginUsages", ["tool"]), ("sources", [])):
            left, right = deepcopy(original), deepcopy(public)
            for graph in (left, right):
                graph["targets"][1][key] = value
            with self.subTest(key=key), self.assertRaisesRegex(ValueError, "graph"):
                consume.graph(left, right)
        for graph in (original, public):
            graph["products"][0]["targets"] = [modules[1]]
        with self.assertRaisesRegex(ValueError, "products"):
            consume.graph(original, public)

    def test_clients_must_point_to_the_extraction(self):
        package = self.root / "Extracted"
        dep = {"type": "fileSystem", "path": str(package), "identity": "extracted"}
        clients.check_dependency({"dependencies": [dep]}, package)
        for deps in ([], [dep, dep], [dict(dep, path=str(clients.ROOT))], [dict(dep, identity="other")]):
            with self.assertRaises(ValueError):
                clients.check_dependency({"dependencies": deps}, package)
        with patch.object(source.Snapshot, "read", return_value=b'path: "../other"'):
            with self.assertRaisesRegex(ValueError, "checkout dependency"):
                consume.install_examples(snapshot({}), package, self.root)

    def test_ios_requires_executable_and_exact_modules(self):
        (self.root / f"{clients.MODULE}.swiftmodule").mkdir()
        with self.assertRaises(ValueError):
            consume.ios_products(self.root, "CoreConsumer")
        (self.root / "CoreConsumer").write_bytes(b"program")
        module = self.root / f"{clients.MODULE}.swiftmodule"
        binary = module / "arm64-apple-ios.swiftmodule"
        (module / "arm64-apple-ios-simulator.swiftmodule").write_bytes(b"simulator")
        with self.assertRaisesRegex(ValueError, "compiled iOS"):
            consume.ios_products(self.root, "CoreConsumer")
        binary.touch()
        with self.assertRaisesRegex(ValueError, "compiled iOS"):
            consume.ios_products(self.root, "CoreConsumer")
        binary.write_bytes(b"compiled")
        consume.ios_products(self.root, "CoreConsumer")
        (self.root / "VoiceGuide").write_bytes(b"program")
        with self.assertRaises(ValueError):
            consume.ios_products(self.root, "VoiceGuide")
        for name in clients.MODULES[1:]:
            (self.root / f"{name}.swiftmodule").mkdir()
        with self.assertRaisesRegex(ValueError, "compiled iOS"):
            consume.ios_products(self.root, "VoiceGuide")
        for name in clients.MODULES[1:]:
            (self.root / f"{name}.swiftmodule/arm64-apple-ios.swiftmodule").write_bytes(b"module")
        consume.ios_products(self.root, "VoiceGuide")
        with self.assertRaises(ValueError):
            consume.ios_products(self.root, "CoreConsumer")

    def test_optimized_modules_may_omit_source_but_never_public_contracts(self):
        symbol = dict(kind={"identifier": "swift.struct"}, pathComponents=["A"], accessLevel="public",
                      identifier={"precise": "id"}, declarationFragments=[{"spelling": "struct A"}])
        platform = dict(architecture="arm64", operatingSystem={"name": "ios"})
        graph = dict(module=dict(name=clients.MODULE, platform=platform), symbols=[symbol], relationships=[])
        with self.assertRaisesRegex(ValueError, "missing API source"):
            list(inventory.records(graph, clients.MODULE, "iOS"))
        row, = inventory.records(graph, clients.MODULE, "iOS", include_source=False)
        expected = [dict(row, source="A.swift", platforms=["iOS", "macOS"])]
        actual = [dict(row, platforms=[p]) for p in ("macOS", "iOS")]
        self.assertEqual(consume.signatures(actual), consume.signatures(expected))
        for changed in (actual * 2, actual[:1], [actual[0], dict(actual[1], declaration="struct B")],
                        [actual[0], dict(actual[1], references=[[0, "new"]])]):
            self.assertNotEqual(consume.signatures(changed), consume.signatures(expected))


    def test_license_exception_is_narrow(self):
        evidence.check_publication(PENDING, 1, evidence.PENDING + "\n")
        for decision, code, output in (
                (PENDING, 0, ""), (PENDING, 1, "missing fixture"), (PENDING, 2, evidence.PENDING),
                (dict(PENDING, path="LICENSE"), 1, evidence.PENDING),
                (PENDING, 1, evidence.PENDING + "\nsecond error"),
                ({"status": "selected"}, 1, evidence.PENDING), ({"status": "other"}, 0, "Provenance verified:")):
            with self.assertRaises(ValueError):
                evidence.check_publication(decision, code, output)
        evidence.check_publication({"status": "selected"}, 0, "Provenance verified: 10 fixtures.")

    def test_ordinary_provenance_must_pass_before_publication_check(self):
        with patch.object(evidence, "run", side_effect=ValueError("untracked fixture")) as command:
            with self.assertRaisesRegex(ValueError, "untracked fixture"):
                evidence.provenance()
        self.assertEqual(command.call_count, 1)
        self.assertNotIn("--for-publication", command.call_args.args[0])

    def test_device_deferral_and_controlled_approval_require_reassessment(self):
        pending = {"controlledApproval": None}
        budget = dict(status="deferred", limits=None, followupIssue=source.REPO + "/issues/74")
        facts = evidence.policies(pending, budget)
        self.assertEqual(facts["microphoneThermalEnergy"]["status"], "pending physical validation")
        self.assertEqual(facts["controlledBaseline"]["status"], "unapproved")
        for comparison, data in (({}, budget), ({"controlledApproval": {}}, budget),
                                 (pending, dict(budget, status="passed")), (pending, dict(budget, limits={})),
                                 (pending, dict(budget, followupIssue="elsewhere"))):
            with self.assertRaises(ValueError):
                evidence.policies(comparison, data)

    def test_registered_manifests_and_every_permission_are_required(self):
        data = report.read(report.file(evidence.PROVENANCE))
        entries = evidence.fixture_index(data)
        self.assertEqual(len(entries), len(data["fixtures"]))
        self.assertEqual({r["path"] for r in entries if r["path"].startswith(evidence.FIXTURES)
                          and r["path"].endswith("manifest.json")}, evidence.MANIFESTS)
        self.assertTrue(all("license" in e and "permission" in e and len(e["sha256"]) == 64 for e in entries))
        partial = [e for e in data["fixtures"] if e["path"] != sorted(evidence.MANIFESTS)[0]]
        for fixtures in (partial, data["fixtures"] * 2):
            with self.assertRaisesRegex(ValueError, "coverage"):
                evidence.fixture_index({"fixtures": fixtures})
        del data["fixtures"][0]["redistribution"]["permission"]
        with self.assertRaises(KeyError):
            evidence.fixture_index(data)

    def test_exact_revision_links_and_missing_evidence(self):
        families = report.read(report.file(evidence.REGISTRY))["families"]
        paths = evidence.REQUIRED | evidence.MANIFESTS | {
            f[k] for f in families.values() for k in ("guide", "evidence", "check", "fixture")}
        inputs = {p: report.file(p).read_bytes() for p in paths}
        for name in (evidence.SUPPORT, evidence.PROCEDURE):
            report.verify_links(report.file(name), inputs[name].decode())
        refs = evidence.reference_paths(snapshot(inputs), families)
        self.assertEqual(set(refs), paths)
        for name in paths:
            self.assertEqual(refs[name], dict(url=f"{source.REPO}/blob/{COMMIT}/{name}",
                                              sha256=hashlib.sha256(inputs[name]).hexdigest()))
        for name in (evidence.BUDGET, evidence.REGISTRY, sorted(evidence.MANIFESTS)[0]):
            partial = {k: v for k, v in inputs.items() if k != name}
            with self.assertRaisesRegex(ValueError, "missing tracked|manifest set"):
                evidence.reference_paths(snapshot(partial), families)
        inputs[evidence.FIXTURES + "Unexpected/manifest.json"] = b"{}"
        with self.assertRaisesRegex(ValueError, "manifest set"):
            evidence.reference_paths(snapshot(inputs), families)

    def test_environment_is_labeled_and_pins_do_not_change(self):
        config = report.read(report.file(evidence.BUILD))
        expected = deepcopy(config)
        actual = dict(hostOS="27.0", hostOSBuild="test", architecture="arm64", workingTreeDirty=False,
                      xcode="Xcode 27.0\nBuild version 27A266a", swift="swiftlang-6.4.0.34.1",
                      sdks={k: "27.0" for k in ("macosx", "iphoneos", "iphonesimulator")}, python="3.14.8")
        self.assertEqual(dry_run.toolchain(actual, config, False)["scope"], "pinned")
        dev = dict(actual, xcode="Xcode 27.2\nBuild version 27B52", swift="swiftlang-6.4.2.1.9",
                   sdks={k: "27.2" for k in actual["sdks"]})
        for record in (dev, dict(actual, workingTreeDirty=True), dict(actual, architecture="unknown"),
                       dict(actual, python="3.14.7"), dict(actual, sdks={})):
            with self.assertRaises((RuntimeError, ValueError)):
                dry_run.toolchain(record, config, False)
        with patch.dict(os.environ, {}, clear=True):
            self.assertEqual(dry_run.toolchain(dev, config, True)["scope"], "local development #163")
            with self.assertRaises(RuntimeError):
                dry_run.toolchain(dict(dev, xcode=actual["xcode"]), config, True)
        with patch.dict(os.environ, {"GITHUB_ACTIONS": "true"}), self.assertRaisesRegex(ValueError, "hosted"):
            dry_run.toolchain(dev, config, True)
        self.assertEqual(config, expected)

    def test_empty_protocol_is_never_indexed_as_evidence(self):
        protocol = "Documentation/SustainedPerformance.md"
        obj = snapshot(dict.fromkeys(evidence.MANIFESTS, b"fixture"))
        for empty in (b"", b" \n\t", "\u00a0".encode()):
            def read(path):
                return empty if path == protocol else b"present"
            with patch.object(source.Snapshot, "read", side_effect=read), \
                    self.assertRaisesRegex(ValueError, "empty release evidence " + protocol):
                evidence.reference_paths(obj, {})

    def test_measurement_coverage_must_be_exact(self):
        for count in (23, 25):
            self.check_coverage(count, 70)
        for count in (69, 71):
            self.check_coverage(24, count)

    def check_coverage(self, families, recipes):
        values = [{"recipes": dict.fromkeys(range(recipes))}, {"families": dict.fromkeys(range(families))}]
        with patch.object(report, "check"), patch.object(evidence, "read", side_effect=values), \
                self.assertRaisesRegex(ValueError, "measurement coverage"):
            evidence.index(snapshot({}), {})

    def test_fresh_local_destination(self):
        with patch.object(dry_run, "ROOT", self.root):
            dest = dry_run.destination(".build/Rehearsal")
            dest.mkdir(parents=True)
            (dest.parent / "link").symlink_to("missing")
            for path in (".build/Rehearsal", ".build/../out", "out", "/tmp/candidate", ".build/link"):
                with self.assertRaises(ValueError):
                    dry_run.destination(path)
            dest.parent.rename(self.root / "saved")
            (self.root / ".build").symlink_to("saved")
            with self.assertRaises(ValueError):
                dry_run.destination(".build/Unused")

    def test_checksums_and_reread_guard(self):
        dest = self.root / "bundle"
        contents = {"z.md": b"guide", "a.zip": b"package"}
        digest = dry_run.write_bundle(dest, contents)
        expected = b"".join(f"{hashlib.sha256(contents[k]).hexdigest()}  {k}\n".encode() for k in sorted(contents))
        self.assertEqual((dest / "SHA256SUMS").read_bytes(), expected)
        self.assertEqual(digest, hashlib.sha256(expected).hexdigest())
        files = dict(contents, SHA256SUMS=expected)
        dry_run.verify_bundle(dest, files)
        (dest / "a.zip").write_bytes(b"other")
        with self.assertRaisesRegex(ValueError, "file changed"):
            dry_run.verify_bundle(dest, files)
        (dest / "a.zip").unlink()
        with self.assertRaisesRegex(ValueError, "file set"):
            dry_run.verify_bundle(dest, files)
        with self.assertRaises(FileExistsError):
            dry_run.write_bundle(dest, contents)
        with self.assertRaisesRegex(ValueError, "unexpected release"):
            dry_run.write_bundle(self.root / "new", {"../out": b"x"})

    def test_normalized_reader_hash_preserves_content_and_order(self):
        data = self.root / "data"
        (data / "tutorials").mkdir(parents=True)
        (data / "documentation.json").write_text('{"root":true}')
        with self.assertRaisesRegex(ValueError, "incomplete"):
            dry_run.guide(self.root)
        page = data / "tutorials/voiceguide.json"
        page.write_text('{"a":1,"b":[1,2]}')
        first = dry_run.guide(self.root)
        page.write_text('{"b": [1, 2], "a": 1}')
        self.assertEqual(first, dry_run.guide(self.root))
        page.write_text('{"a":1,"b":[2,1]}')
        self.assertNotEqual(first, dry_run.guide(self.root))
        page.write_text('{"a":1,"a":1}')
        with self.assertRaises(ValueError):
            dry_run.guide(self.root)

    def test_failed_proposal_leaves_only_a_minimal_receipt(self):
        args = ["dry_run.py", "--version", VERSION, "--tag", "0.1.0", "--output", ".build/Reject"]
        with patch.object(dry_run, "ROOT", self.root), patch.object(sys, "argv", args), \
                patch.object(source, "git", return_value=""), redirect_stderr(io.StringIO()), \
                self.assertRaises(SystemExit) as error:
            dry_run.main()
        self.assertEqual(error.exception.code, 2)
        output = self.root / ".build/Reject"
        self.assertEqual([p.name for p in output.iterdir()], ["result.json"])
        self.assertEqual(json.loads((output / "result.json").read_bytes()),
                         dict(schemaVersion=1, status="failed", mode="dry-run", published=False))

    def offline_rehearsal(self, *, final=None, tag_list="", optimized="struct A"):
        initial = snapshot({"CHANGELOG.md": b"notes"})
        metadata = dict(projectLicense=PENDING, registeredExamples={}, fixtureCount=1,
                        microphoneThermalEnergy={"status": "pending physical validation"})
        notes = f"## {VERSION}\n\n- Changes\n".encode()

        def generate(archive):
            data = archive / "data"
            (data / "tutorials").mkdir(parents=True)
            for page in (data / "documentation.json", data / "tutorials/voiceguide.json"):
                page.write_text('{"kind":"article"}')
            row = {"platforms": ["iOS"], "declaration": "struct A", "source": "A.swift"}
            archive.with_suffix(".api.json").write_bytes(source.encoded({"schemaVersion": 1, "declarations": [row]}))

        rows = [{"platforms": ["iOS"], "declaration": optimized}]
        with (
            redirect_stdout(io.StringIO()),
            patch.object(source, "git", side_effect=["", tag_list]),
            patch.object(source.Snapshot, "current", side_effect=[initial, final or initial]),
            patch.object(source.Snapshot, "read", return_value=notes),
            patch.object(dry_run.ci, "environment", return_value={"commit": COMMIT}),
            patch.object(dry_run, "toolchain", return_value={"scope": "pinned"}),
            patch.object(evidence, "provenance", return_value={"projectLicense": PENDING}),
            patch.object(evidence, "index", return_value=metadata),
            patch.object(source, "members", return_value={"Package.swift": b"package"}),
            patch.object(consume, "exercise", return_value=rows),
            patch.object(dry_run.build, "generate", side_effect=generate),
        ):
            return dry_run.rehearse(self.root, VERSION, VERSION, False)

    def test_stable_rehearsal_promotes_a_draft_with_the_expected_digest(self):
        result = self.offline_rehearsal()
        bundle = self.root / "bundle"
        self.assertEqual(result["status"], "passed")
        self.assertFalse(result["publicationAuthorized"])
        self.assertEqual(result["checksumsSHA256"], hashlib.sha256((bundle / "SHA256SUMS").read_bytes()).hexdigest())
        self.assertIn("Publication is blocked", (bundle / "CHECKLIST.md").read_text())
        self.assertTrue((self.root / "VoiceProcessing.doccarchive").is_dir())

    def test_no_promotion_after_checkout_or_tag_change(self):
        for options, message in (({"final": source.Snapshot("c" * 40, TREE, {})}, "checkout changed"),
                                 ({"tag_list": VERSION + "\n"}, "already names"),
                                 ({"optimized": "struct B"}, "declarations differ")):
            with self.subTest(message=message), self.assertRaisesRegex(ValueError, message):
                self.offline_rehearsal(**options)
            self.assertEqual(list(self.root.iterdir()), [])
