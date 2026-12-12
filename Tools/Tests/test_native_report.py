"""Regression for the Swift Testing message at byte 81,920 of a large numeric report."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from Performance import native_report
from Synthetic import native


class NativeReportTests(unittest.TestCase):
    def setUp(self):
        (native.ci.ROOT / ".build").mkdir(exist_ok=True)

    def test_cli_rejects_non_build_and_indirect_destinations_before_collecting_data(self):
        with tempfile.TemporaryDirectory(dir=native.ci.ROOT / ".build") as directory:
            folder = Path(directory)
            link = folder / "link"
            link.symlink_to(folder, target_is_directory=True)
            relative = folder.relative_to(native.ci.ROOT)
            self.assertEqual(native_report.output_path(relative, native.ci.ROOT), folder)
            for invalid in (folder, relative / ".." / "other", relative / "link" / "new", Path(".build"),
                            Path("Tests/HDXLVoiceProcessingTests/Fixtures/Synthetic")):
                with (self.subTest(invalid=invalid), patch.object(native.ci, "environment") as inspect,
                      self.assertRaisesRegex(ValueError, "below .build")):
                    native.measure(invalid)
                inspect.assert_not_called()

    def test_synthetic_environment_is_checked_before_acquisition(self):
        with (tempfile.TemporaryDirectory(dir=native.ci.ROOT / ".build") as directory,
              patch.object(native.ci, "environment", return_value={"toolchain": "other"}),
              patch.object(native.ci, "validate_environment", side_effect=ValueError("wrong toolchain")),
              patch.object(native.command, "run") as invoke):
            with self.assertRaisesRegex(ValueError, "wrong toolchain"):
                native.measure(Path(directory).relative_to(native.ci.ROOT))
            invoke.assert_not_called()
            self.assertEqual(list(Path(directory).iterdir()), [])

    def test_native_synthetic_report_is_bound_to_the_current_catalog(self):
        path = native.ci.ROOT / "Tests/HDXLVoiceProcessingTests/Fixtures/Synthetic/catalog.json"
        catalog = json.loads(path.read_bytes())
        report = dict(schemaVersion=1, workload="synthetic-catalog-decode-contract-hash-validation",
                      algorithmPerformance=False, trialsSeconds=[1.1] * 10,
                      caseCount=len(catalog["cases"]), catalogIdentity=catalog["catalogIdentity"])
        for change in ({}, dict(catalogIdentity="wrong"), dict(caseCount=report["caseCount"] + 1), dict(caseCount=True)):
            def produce(command, **kwargs):
                variable, output = command[1].split("=", 1)
                self.assertEqual(variable, "HDXL_SYNTHETIC_REPORT")
                Path(output).write_text(json.dumps({**report, **change}))

            with (self.subTest(change=change), tempfile.TemporaryDirectory(dir=native.ci.ROOT / ".build") as directory,
                  patch.object(native.ci, "environment", return_value={"toolchain": "fixture"}),
                  patch.object(native.ci, "validate_environment") as validate,
                  patch.object(native.command, "run", side_effect=produce)):
                if change:
                    with self.assertRaisesRegex(ValueError, "synthetic catalog"):
                        native.measure(Path(directory).relative_to(native.ci.ROOT))
                else:
                    native.measure(Path(directory).relative_to(native.ci.ROOT))
                    self.assertEqual(json.loads((Path(directory) / "native-environment.json").read_bytes()),
                                     {"toolchain": "fixture"})
                validate.assert_called_once()

    def test_diagnostics_in_the_middle_of_a_long_write_cannot_split_a_number(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            report = native_report.destination(root)
            producer = """
import json, sys
data = json.dumps([1234567890123456] * 10000)
with open(sys.argv[1], 'x') as f:
    f.write(data[:81920])
    f.flush()
    print('Test passed after 2.08 seconds.', flush=True)
    f.write(data[81920:])
"""
            with (root / "commands.log").open("w") as log:
                subprocess.run([sys.executable, "-c", producer, str(report)], stdout=log, check=True)
            self.assertIn("Test passed", (root / "commands.log").read_text())
            self.assertEqual(native_report.read(report), [1234567890123456] * 10000)

    def test_missing_stale_duplicate_and_malformed_reports_fail(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            path = native_report.destination(root)
            with self.assertRaises(ValueError):
                native_report.read(path)
            for data in ("", "[", "{} {}", '{"a":1,"a":2}', "[Infinity]", "[1e999]", "[NaN]"):
                path.write_text(data)
                with self.subTest(data=data), self.assertRaises(ValueError):
                    native_report.read(path)
            path.write_text("[]")
            with self.assertRaises(FileExistsError):
                native_report.destination(root)
            (path.parent / "extra.json").write_text("[]")
            with self.assertRaises(ValueError):
                native_report.read(path)

    def test_native_validation_identity_and_full_sample_coverage(self):
        report = dict(schemaVersion=1, workload="fixture", algorithmPerformance=False, trialsSeconds=[1.2] * 10)
        self.assertEqual(native_report.validation_trials(report, "fixture"), [1.2] * 10)
        for change in (dict(workload="other"), dict(schemaVersion=True), dict(algorithmPerformance=True),
                       dict(trialsSeconds=[]), dict(trialsSeconds=[True] * 10), dict(trialsSeconds=[0] * 10)):
            with self.subTest(change=change), self.assertRaises(ValueError):
                native_report.validation_trials({**report, **change}, "fixture")

    def test_native_report_size_is_bounded_before_decoding(self):
        with tempfile.TemporaryDirectory() as directory, patch.object(native_report, "MAX_REPORT_BYTES", 32):
            path = native_report.destination(Path(directory))
            path.write_bytes(b"[]" + b" " * 30)
            self.assertEqual(native_report.read(path), [])
            path.write_bytes(b"[]" + b" " * 31)
            with patch.object(native_report.json, "loads") as decode, self.assertRaisesRegex(ValueError, "byte budget"):
                native_report.read(path)
            decode.assert_not_called()
