"""Exercise the shipped dossier, including failures which can hide lost coverage."""
from copy import deepcopy
from pathlib import Path
import sys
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

    def test_public_type_inventory_and_compiled_cases_must_match(self):
        with patch.object(report, "source_inventory",
                          return_value=report.source_inventory() | {"AnotherConfiguration"}):
            with self.assertRaisesRegex(ValueError, "AnotherConfiguration"):
                report.exported(self.native)
        graph = {"module": {"name": report.MODULE}, "symbols": [
            {"pathComponents": ["MeasurementKind", "unexpected"],
             "accessLevel": "public", "kind": {"identifier": "swift.enum.case"}}]}
        with self.assertRaisesRegex(ValueError, "unexpected"):
            report.exported(self.native, graph)
