"""Exercise the shipped dossier, including failures which can hide lost coverage."""
from contextlib import redirect_stderr
from copy import deepcopy
from io import StringIO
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
                private struct HiddenProfile {}
                // public struct ExampleProfile {}
            """)
            with patch.object(report, "SOURCES", source.parent):
                self.assertEqual(report.source_inventory(), {
                    "AddedConfiguration", "AddedProfile", "OtherConfiguration", "OpenProfile"})
        with patch.object(report, "source_inventory",
                          return_value=report.source_inventory() | {"AnotherConfiguration"}):
            with self.assertRaisesRegex(ValueError, "AnotherConfiguration"):
                report.exported(self.native)

    def test_explicit_invalid_graph_cannot_skip_compiled_check(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "symbols.json"
            for payload in ("null", "[]", "{}", "false", '"not a graph"'):
                path.write_text(payload)
                with self.subTest(payload=payload), patch.object(
                        sys, "argv", ["report.py", "--symbols", str(path)]), redirect_stderr(StringIO()):
                    with self.assertRaises(SystemExit) as rejected:
                        report.main()
                    self.assertEqual(rejected.exception.code, 2)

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
        types = report.source_inventory() | {
            "WindowSpecification", "SpectrogramLayout", "MaskProvenance", "PulseF0Contour"}
        for name in types:
            add("struct", name)
            if name not in {"CPPConfiguration", "CPPSConfiguration", "PersonalTargetFeedbackConfiguration",
                            "EnergyEligibilityConfiguration", "SpectralProductConfiguration", "SpectrogramLayout"}:
                method = add("method", name, "identity()")
                method["declarationFragments"] = [{"spelling": "ProfileIdentity"}]
        return {"module": {"name": report.MODULE}, "symbols": symbols}

    def test_compiled_inventory_rejects_missing_types_methods_and_cases(self):
        graph = self.example_graph()
        report.exported(self.native, graph)
        for path, diagnostic in [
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
