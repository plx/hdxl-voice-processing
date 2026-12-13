import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from Visualization.plots import EXPECTED, SIZES, summarize


def report():
    return {**EXPECTED, "paintCallsIncludingWarmups": 104,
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
            lambda r: r.update(paintCallsIncludingWarmups=103), lambda r: r.update(replayHitsIncludingWarmups=0),
            lambda r: r["durations"].pop("hitAndSeek"), lambda r: r["durations"]["twoPlots800"].pop(),
            lambda r: r["durations"].update(unknown=[]), lambda r: r["durations"].update(hitAndSeek=[0] * 48),
            lambda r: r["durations"].update(levelAnalysis=[True] * 48),
        ):
            record = report()
            mutate(record)
            with self.assertRaises(ValueError):
                summarize(record)
