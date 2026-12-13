"""Exercise the shipped dossier, including failures which can hide lost coverage."""
from contextlib import redirect_stderr
from copy import deepcopy
from io import StringIO
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from ProfileDossier import report


class MeasurementDossierTests(unittest.TestCase):
    def setUp(self):
        self.registry = report.read(report.REGISTRY)
        self.native = report.read(report.NATIVE)

    def test_committed_report_matches_recipes_fixtures_and_links(self):
        report.check()
        text = report.OUTPUT.read_text()
        for key in self.native["recipes"]:
            self.assertIn(f"[{key}](recipes-v1.json#L", text)
        self.assertIn("`available` | 0.03125", text)
        self.assertIn("`available` | 0\n", text)
        self.assertIn("`unavailable` | silence", text)

    def test_reports_stale_markdown(self):
        with patch.object(report, "render", return_value="changed"):
            with self.assertRaisesRegex(ValueError, "stale profile report"):
                report.check()

    def test_rejects_missing_and_non_repository_evidence(self):
        for bad in ("Documentation/NoSuchTest.md", "../README.md", "/README.md", "Documentation"):
            self.registry["families"]["levels"]["evidence"] = bad
            with self.subTest(path=bad), self.assertRaises(ValueError):
                report.validate(self.registry, self.native)
        for target in ("#lost", "recipes-v1.json#L90000", "../missing.md", "../../../README.md"):
            with self.subTest(target=target), self.assertRaises(ValueError):
                report.verify_links(report.OUTPUT, f"[broken]({target})")

    def test_absolute_link_to_existing_checkout_file_is_invalid(self):
        with self.assertRaisesRegex(ValueError, "absolute link"):
            report.verify_links(report.OUTPUT, f"[guide]({report.ROOT / report.INTERPRETATION})")

    def test_rejects_empty_fixture_and_duplicate_fields(self):
        row = self.registry["families"]["levels"]
        with patch.object(report, "read", return_value={row["tally"]: []}):
            with self.assertRaises(ValueError):
                report.fixture(row)
        with self.assertRaises(ValueError):
            report.unique([("a", 1), ("a", 2)])

    def test_cannot_drop_a_profile_or_one_variant(self):
        for name in ("cpps.pretrend", "swipe.prime", "framing.hann-periodic"):
            native = deepcopy(self.native)
            del native["recipes"][name]
            with self.subTest(name=name), self.assertRaises(ValueError):
                report.validate(self.registry, native)
        del self.registry["families"]["cpp"]
        with self.assertRaises(ValueError):
            report.validate(self.registry, self.native)

    def test_cannot_silently_promote_a_reserved_quantity(self):
        self.registry["contractOnly"].remove("calibratedSPL")
        self.native["recipes"]["levels.example"]["outputs"]["calibratedSPL"] = ["decibelsSPL"]
        with self.assertRaises(ValueError):
            report.validate(self.registry, self.native)

    def test_generated_units_versions_and_identity_are_checked(self):
        for change in (lambda r: r["settings"].update(schemaVersion=2),
                       lambda r: r["settings"]["settings"].update(schemaVersion=True),
                       lambda r: r["identity"]["identifier"].update(version=2),
                       lambda r: r["identity"]["identifier"].update(name="other"),
                       lambda r: r["identity"].update(sha256=""),
                       lambda r: r["outputs"].update(cpps=["hertz"])):
            native = deepcopy(self.native)
            change(native["recipes"]["cpps.preview"])
            with self.subTest(change=change), self.assertRaises(ValueError):
                report.validate(self.registry, native)

    def test_example_outcomes_are_checked_independently(self):
        for name in ("impulse", "zero", "missing"):
            native = deepcopy(self.native)
            native["results"][name]["outcome"] = {"status": "available",
                                                  "estimate": {"value": -1, "warnings": []}}
            with self.subTest(example=name), self.assertRaises(ValueError):
                report.examples(native)
        self.native["results"]["missing"]["outcome"] = self.native["results"]["zero"]["outcome"]
        with self.assertRaises(ValueError):
            report.examples(self.native)

    def test_rejects_unregistered_claims_workloads_stages_and_scalar_kinds(self):
        for field, value in (("claim", "Validated"), ("benchmark", "Imaginary.Run"),
                             ("signposts", ["Imaginary"]), ("kinds", []), ("definition", "")):
            metadata = deepcopy(self.registry)
            metadata["families"]["levels"][field] = value
            with self.subTest(field=field), self.assertRaises(ValueError):
                report.validate(metadata, self.native)
        self.native["acceptedUnits"]["unregistered"] = ["fraction"]
        with self.assertRaises(ValueError):
            report.validate(self.registry, self.native)

    def test_source_inventory_includes_attributed_and_modified_declarations(self):
        with tempfile.TemporaryDirectory() as folder:
            source = Path(folder) / "Example.swift"
            source.write_text("""@frozen public struct AddedConfiguration {}
                @available(macOS 27, *) public final class AddedProfile {}
                nonisolated public enum OtherConfiguration {}
                open class OpenProfile {}
                public indirect enum IndirectProfile {}
                private struct HiddenProfile {}
                // public struct ExampleProfile {}
            """)
            with patch.object(report, "SOURCES", source.parent):
                self.assertEqual(report.source_inventory(), {
                    "AddedConfiguration", "AddedProfile", "OtherConfiguration", "OpenProfile", "IndirectProfile"})
        with patch.object(report, "source_inventory",
                          return_value=report.source_inventory() | {"AnotherConfiguration"}):
            with self.assertRaisesRegex(ValueError, "AnotherConfiguration"):
                report.exported(self.native)

    def test_explicit_invalid_graph_cannot_skip_compiled_check(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "symbols.json"
            linked = report.file

            def lookup(name):
                return path if name == path.name else linked(name)

            with patch.object(sys, "argv", ["report.py", "--symbols", path.name]), patch.object(
                    report, "file", side_effect=lookup):
                path.write_text(json.dumps(self.example_graph()))
                report.main()  # The same CLI and complete evidence must pass first.
                for payload in ("null", "[]", "{}", "false", '"not a graph"'):
                    path.write_text(payload)
                    with self.subTest(payload=payload), redirect_stderr(StringIO()):
                        with self.assertRaises(SystemExit) as rejected:
                            report.main()
                        self.assertEqual(rejected.exception.code, 2)

    def test_graph_paths_are_repository_relative_and_unaliased(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder).resolve()
            graphs = root / "graphs"
            graphs.mkdir()
            path = graphs / "symbols.json"
            graph = self.example_graph()
            path.write_text(json.dumps(graph))
            (root / "alias").symlink_to(path)
            (root / "directory").symlink_to(graphs, target_is_directory=True)
            with patch.object(report, "ROOT", root), patch.object(report, "check") as check:
                with patch.object(sys, "argv", ["report.py", "--symbols", "graphs/symbols.json"]):
                    report.main()
                check.assert_called_once_with(graph)
                check.reset_mock()
                for target in (str(path), "graphs/../graphs/symbols.json", "alias", "directory/symbols.json"):
                    with self.subTest(target=target), patch.object(
                            sys, "argv", ["report.py", "--symbols", target]), redirect_stderr(StringIO()):
                        with self.assertRaises(SystemExit) as rejected:
                            report.main()
                        self.assertEqual(rejected.exception.code, 2)
                check.assert_not_called()

    def test_sibling_cannot_supply_another_variants_settings(self):
        for name, other in (("cpps.pretrend", "cpps.interval"), ("yin.fft", "yin.scalar"),
                            ("levels.direct", "levels.weighted"), ("spectra.duration", "spectra.frames")):
            for only_settings in (False, True):
                native = deepcopy(self.native)
                recipes = native["recipes"]
                if only_settings:
                    recipes[name]["settings"] = recipes[other]["settings"]
                else:
                    recipes[name] = recipes[other]
                with self.subTest(name=name, only_settings=only_settings), self.assertRaises(ValueError):
                    report.validate(self.registry, native)

    def test_nonfinite_values_are_invalid_evidence(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "cases.json"
            for number in ("NaN", "Infinity", "-Infinity", "1e500"):
                path.write_text('{"schemaVersion":1,"cases":[' + number + ']}')
                with self.subTest(number=number), self.assertRaisesRegex(ValueError, "nonfinite"):
                    report.read(path)

    def test_examples_use_separate_acquisitions(self):
        records = self.native["results"]
        for name in ("impulse", "zero", "missing"):
            other = "impulse" if name != "impulse" else "zero"
            native = deepcopy(self.native)
            native["results"][name]["timing"]["source"] = records[other]["timing"]["source"]
            with self.subTest(name=name), self.assertRaisesRegex(ValueError, "epochs"):
                report.examples(native)

    def test_incomplete_or_reused_stream_ids_are_invalid(self):
        records = self.native["results"]
        impulse = records["impulse"]["timing"]["source"]
        silent = records["zero"]["timing"]["source"]["epoch"]
        for epoch in (None, {}, {"sequence": 0}, {"sequence": 0, "streamID": "invalid"},
                      dict(impulse["epoch"], sequence=False), dict(silent, sequence=1)):
            records["impulse"]["timing"]["source"]["epoch"] = epoch
            with self.subTest(epoch=epoch), self.assertRaises(ValueError):
                report.examples(self.native)

    def test_numeric_zeros_do_not_admit_boolean_fields(self):
        for field in ("startSample", "value"):
            native = deepcopy(self.native)
            record = native["results"]["zero"]
            target = record["timing"]["source"] if field == "startSample" else record["outcome"]["estimate"]
            target[field] = False
            with self.subTest(field=field), self.assertRaises(ValueError):
                report.examples(native)

    def test_all_reserved_kinds_must_exist_in_native_contract(self):
        for kind in report.RESERVED:
            native = deepcopy(self.native)
            del native["acceptedUnits"][kind]
            with self.subTest(kind=kind), self.assertRaisesRegex(ValueError, "reserved"):
                report.validate(self.registry, native)

    def test_variant_descriptors_are_required_even_with_a_sibling(self):
        for name, scalar in (("cpps.preview", "cpps"), ("levels.direct", "rms"),
                             ("shape.frame", "spectralSpread"), ("yin.tracked", "fundamentalFrequency")):
            native = deepcopy(self.native)
            del native["recipes"][name]["outputs"][scalar]
            with self.subTest(name=name), self.assertRaisesRegex(ValueError, "descriptors"):
                report.validate(self.registry, native)

    def test_shape_profiles_bind_to_their_specific_spectral_source(self):
        for name, other in (("shape.frame", "spectra.duration"),
                            ("shape.longTermSpectrum", "spectra.frames")):
            for source in (other, "levels.example", None):
                native = deepcopy(self.native)
                shape = native["recipes"][name]
                if source is None:
                    del shape["upstream"]
                else:
                    shape["upstream"] = source
                with self.subTest(name=name, source=source), self.assertRaisesRegex(ValueError, "grid"):
                    report.validate(self.registry, native)
        self.native["recipes"]["spectra.frames"]["settings"]["weighting"] = "newlyCoveredSamples"
        with self.assertRaisesRegex(ValueError, "grid"):
            report.validate(self.registry, self.native)

    def test_schedule_requires_observed_cases_and_unchanged_registration(self):
        record = self.registry["scheduleRegistration"]
        report.schedule_workloads(record)
        for ids in ([], record["runIDs"][:-1], record["runIDs"][1:] + [record["runIDs"][-1]]):
            with self.assertRaisesRegex(ValueError, "inventory"):
                report.schedule_workloads(dict(record, runIDs=ids))
        with patch.object(report, "expected_cases", return_value={}):
            with self.assertRaisesRegex(ValueError, "inventory"):
                report.schedule_workloads(record)
        for name, declaration in [(report.OPERATIONS, 'case run = "Run"'),
                                  (report.BENCHMARKS, 'Benchmark("Schedule.')]:
            linked = report.file
            with tempfile.TemporaryDirectory() as folder:
                source = Path(folder) / "changed.swift"
                source.write_text(linked(name).read_text().replace(declaration, "// " + declaration))
                with patch.object(report, "file", side_effect=lambda key: source if key == name else linked(key)):
                    with self.assertRaisesRegex(ValueError, "sources differ"):
                        report.schedule_workloads(record)
                    revised = deepcopy(record)
                    revised["sourceSHA256"][name] = report.fingerprint(source)
                    with self.assertRaisesRegex(ValueError, "missing Schedule.Run"):
                        report.schedule_workloads(revised)

    def example_graph(self):
        # A minimal valid graph exercises the exact compiled checks on hosts
        # without Xcode. The release command reads the actual compiler output.
        symbols = []

        def add(kind, *path):
            entry = {"kind": {"identifier": "swift." + kind}, "accessLevel": "public",
                     "pathComponents": list(path)}
            symbols.append(entry)
            return entry

        for owner, cases in [
                ("MeasurementKind", self.native["acceptedUnits"]),
                ("MeasurementWarning", self.native["warnings"]),
                ("MeasurementUnit", self.native["units"]),
                ("MeasurementOutcome", ["available(_:)", "unavailable(_:)"]),
                ("UnavailabilityReason", self.native["unavailable"])]:
            add("enum", owner)
            for case in cases:
                add("enum.case", owner, case)
        add("struct", "ProfileIdentity")["identifier"] = {"precise": "test-profile-identity"}
        types = report.source_inventory() | {
            "WindowSpecification", "SpectrogramLayout", "MaskProvenance", "PulseF0Contour"}
        for name in types:
            declaration = add("struct", name)
            if name == "SpectrogramLayout":
                declaration["identifier"] = {"precise": "test-layout"}
            if name not in {"CPPConfiguration", "CPPSConfiguration", "PersonalTargetFeedbackConfiguration",
                            "EnergyEligibilityConfiguration", "SpectralProductConfiguration", "SpectrogramLayout"}:
                signature = {"returns": [{"kind": "typeIdentifier", "spelling": "ProfileIdentity",
                                          "preciseIdentifier": "test-profile-identity"}]}
                function = "identity()"
                if name == "SpectralShapeProfile":
                    function = "identity(for:selectionProfile:)"
                    signature["parameters"] = [
                        {"name": "for", "declarationFragments": [
                            {"kind": "identifier", "spelling": "layout: "},
                            {"kind": "typeIdentifier", "spelling": "SpectrogramLayout",
                             "preciseIdentifier": "test-layout"}]},
                        {"name": "selectionProfile", "declarationFragments": [
                            {"kind": "identifier", "spelling": "selectionProfile: "},
                            {"kind": "typeIdentifier", "spelling": "ProfileIdentity",
                             "preciseIdentifier": "test-profile-identity"},
                            {"kind": "text", "spelling": "?"}]},
                    ]
                add("method", name, function)["functionSignature"] = signature
        return {"module": {"name": report.MODULE}, "symbols": symbols}

    def test_incompatible_identity_methods_do_not_count(self):
        for mode in ("ownerOnly", "parameterLabel", "parameterType", "resultType", "anotherModule",
                     "foreignGrid", "foreignSelection"):
            graph = self.example_graph()
            method = next(item for item in graph["symbols"] if item["pathComponents"] ==
                          ["SpectralShapeProfile", "identity(for:selectionProfile:)"])
            signature = method["functionSignature"]
            if mode == "ownerOnly":
                method["pathComponents"][1] = "identity()"
                del signature["parameters"]
            elif mode == "parameterLabel":
                signature["parameters"][0]["name"] = "using"
            elif mode == "parameterType":
                signature["parameters"][0]["declarationFragments"][1]["spelling"] = "Int"
            elif mode in ("foreignGrid", "foreignSelection"):
                parameter = signature["parameters"][0 if mode == "foreignGrid" else 1]
                parameter["declarationFragments"][1]["preciseIdentifier"] = "unrelated-type"
            elif mode == "resultType":
                signature["returns"][0]["spelling"] = "Int"
            else:
                signature["returns"][0]["preciseIdentifier"] = "foreign-profile-identity"
            with self.subTest(mode=mode), self.assertRaisesRegex(ValueError, "identity methods"):
                report.exported(self.native, graph)

    def test_nested_cases_cannot_substitute_for_direct_cases(self):
        graph = self.example_graph()
        case = next(item for item in graph["symbols"] if item["pathComponents"] ==
                    ["MeasurementKind", "levelDBFS"])
        case["pathComponents"].insert(1, "Nested")
        with self.assertRaisesRegex(ValueError, "MeasurementKind"):
            report.exported(self.native, graph)

    def test_compiled_inventory_rejects_missing_types_methods_and_cases(self):
        graph = self.example_graph()
        report.exported(self.native, graph)
        for path, diagnostic in [
                (["MeasurementKind"], "MeasurementKind"),
                (["MeasurementKind", "levelDBFS"], "MeasurementKind"),
                (["UnavailabilityReason", "silence"], "UnavailabilityReason"),
                (["MeasurementWarning", "lowConfidence"], "MeasurementWarning"),
                (["MeasurementUnit", "hertz"], "MeasurementUnit"),
                (["MeasurementOutcome", "available(_:)"], "MeasurementOutcome"),
                (["CPPConfiguration"], "compiled profiles"),
                (["WindowSpecification"], "unexported recipe"),
                (["CPPProfile", "identity()"], "identity methods")]:
            changed = deepcopy(graph)
            changed["symbols"] = [s for s in graph["symbols"] if s["pathComponents"] != path]
            with self.subTest(path=path), self.assertRaisesRegex(ValueError, diagnostic):
                report.exported(self.native, changed)
        graph["symbols"].append({"pathComponents": ["MeasurementKind", "unexpected"],
                                 "accessLevel": "public", "kind": {"identifier": "swift.enum.case"}})
        with self.assertRaisesRegex(ValueError, "unexpected"):
            report.exported(self.native, graph)
