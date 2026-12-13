import json
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from Visualization import plots
from Visualization.plots import EXPECTED, SIZES, summarize


def report():
    return {**EXPECTED, "waveAndHeatDrawsIncludingWarmups": [[1, 1] for _ in range(52)],
            "durations": {key: list(range(n, 0, -1)) for key, n in SIZES.items()}}


class PlotEvidenceTests(unittest.TestCase):
    def test_separate_resize_and_delivery_distributions(self):
        phases = summarize(report())
        self.assertEqual(phases["twoPlots350"], {"count": 24, "medianNs": 12.5, "p95Ns": 23, "maximumNs": 24})
        self.assertEqual(phases["coalescedDelivery"], {"count": 48, "medianNs": 24.5, "p95Ns": 46, "maximumNs": 48})

    def test_phase_counts_scope_and_consumption_are_mandatory(self):
        for mutate in (
            lambda r: r.update(scope="hardware"), lambda r: r.update(schemaVersion=True),
            lambda r: r.update(bufferHighWater=2), lambda r: r.update(matrixColumns=1024),
            lambda r: r.update(coalescedIncludingWarmups=0), lambda r: r.update(inputCallsIncludingWarmups=0),
            lambda r: r.update(unavailableWindowsIncludingWarmups=1), lambda r: r.update(replayHitsIncludingWarmups=0),
            lambda r: r["waveAndHeatDrawsIncludingWarmups"].pop(),
            lambda r: r["waveAndHeatDrawsIncludingWarmups"].__setitem__(1, [2, 0]),
            lambda r: r["waveAndHeatDrawsIncludingWarmups"].__setitem__(1, [False, 2]),
            lambda r: r["durations"].pop("hitAndSeek"), lambda r: r["durations"]["twoPlots800"].pop(),
            lambda r: r["durations"].update(unknown=[]), lambda r: r["durations"].update(hitAndSeek=[0] * 48),
            lambda r: r["durations"].update(levelAnalysis=[True] * 48),
        ):
            record = report()
            mutate(record)
            with self.assertRaises(ValueError):
                summarize(record)


class PlotAcquisitionTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve() / 'Ö "fixture"'
        (self.root / "Configuration").mkdir(parents=True)
        (self.root / "Configuration/build.json").write_text("{}")
        self.output = Path(".build/trials")
        self.result = self.root / self.output / "result.json"
        self.destinations = []
        self.patch(plots, "ROOT", self.root)
        self.patch(plots.ci, "ROOT", self.root)
        metadata = {"commit": "tested", "nested": [{"location": str(self.root / "example")}]}
        self.patch(plots.ci, "environment", return_value=metadata)
        self.patch(plots.ci, "validate_environment")
        self.capture = self.patch(plots, "capture", side_effect=["fixture", "tested"])
        self.hashes = self.patch(plots, "hashes", return_value={"input": "hash"})
        self.invocation = self.patch(plots.process, "run", side_effect=self.write_report)

    def patch(self, target, attribute, *args, **kwargs):
        change = mock.patch.object(target, attribute, *args, **kwargs)
        self.addCleanup(change.stop)
        return change.start()

    def write_report(self, command, **kwargs):
        path = Path(kwargs["env"]["HDXL_PLOT_REPORT"])
        self.assertFalse(path.exists())
        self.destinations.append(path)
        path.write_text(json.dumps(report()))
        return path

    def rejected(self, exception=ValueError):
        with self.assertRaises(exception):
            plots.run(self.output)
        self.assertFalse(self.result.exists())

    def test_independent_bounded_runs_and_structured_redaction(self):
        plots.run(self.output)
        self.assertEqual(len(set(self.destinations)), 3)
        for call in self.invocation.call_args_list:
            self.assertEqual(call.kwargs["timeout"], 900)
            self.assertEqual(call.kwargs["budget"], 8 << 20)
        environment = json.loads(self.result.with_name("environment.json").read_bytes())
        self.assertEqual(environment["nested"], [{"location": "<checkout>/example"}])
        evidence = json.loads(self.result.read_bytes())
        self.assertEqual(evidence["status"], "passed")
        self.assertEqual([item["raw"] for item in evidence["records"]], [report()] * 3)

    def test_missing_native_file(self):
        self.invocation.side_effect = None
        self.invocation.return_value.stdout = json.dumps(report())
        self.rejected()

    def test_multiple_native_files(self):
        def extra(*args, **kwargs):
            self.write_report(*args, **kwargs).with_name("extra.json").write_text(json.dumps(report()))
        self.invocation.side_effect = extra
        self.rejected()

    def test_changed_inputs(self):
        self.hashes.side_effect = [{"input": "old"}, {"input": "new"}]
        self.rejected()

    def test_changed_commit(self):
        self.capture.side_effect = ["fixture", "changed"]
        self.rejected()

    def test_timeout(self):
        self.invocation.side_effect = TimeoutError()
        self.rejected(TimeoutError)

    def test_rejects_stale_or_out_of_scope_destinations_before_launch(self):
        self.result.parent.mkdir(parents=True)
        self.rejected(FileExistsError)
        (self.root / ".build/link").symlink_to(self.root / "Configuration", target_is_directory=True)
        for path in (Path("Fixtures/plots"), self.root / ".build/absolute",
                     Path(".build/../outside"), Path(".build/link/plots")):
            with self.assertRaises(ValueError):
                plots.run(path)
        self.invocation.assert_not_called()
