"""Regression for the Swift Testing message at byte 81,920 of a large numeric report."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from Performance import native_report


class NativeReportTests(unittest.TestCase):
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
