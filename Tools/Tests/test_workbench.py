"""Synthetic Xcode result trees for the Voice Workbench gate."""

import copy
import importlib.util
from pathlib import Path
import unittest

SCRIPT = Path(__file__).parents[2] / "Examples/VoiceWorkbench/script/verify_results.py"
SPEC = importlib.util.spec_from_file_location("workbench_results", SCRIPT)
results = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(results)


class WorkbenchResultsTests(unittest.TestCase):
    def setUp(self):
        device = {"deviceId": "fresh", "platform": "iOS Simulator", "osVersion": "27.0"}
        counts = dict(passedTests=1, skippedTests=0, failedTests=0, expectedFailures=0)
        self.summary = dict(counts, totalTestCount=1, result="Passed", testFailures=[],
                            runtimeWarnings=[], devicesAndConfigurations=[dict(counts, device=device)])
        self.case = dict(nodeType="Test Case", result="Passed",
                         nodeIdentifier="DeniedInputJourney/testDeniedThenSaveAndReopenDemo()")
        self.bundle = dict(name="VoiceWorkbenchJourney", nodeType="UI test bundle",
                           result="Passed", children=[self.case])
        self.tree = dict(devices=[device], testNodes=[dict(nodeType="Test Plan", result="Passed",
                                                         children=[self.bundle])])

    def verify(self):
        results.verify(self.summary, self.tree, "journey", "fresh")

    def test_requires_the_exact_successful_journey(self):
        self.verify()
        for changes in ({"result": "Skipped"}, {"result": "Failed"},
                        {"nodeIdentifier": "DeniedInputJourney/somethingElse()"},
                        {"children": [self.case]}):
            with self.subTest(changes=changes), self.assertRaises(ValueError):
                self.bundle["children"] = [dict(self.case, **changes)]
                self.verify()
        for missing_or_duplicate in ([], [self.case, self.case]):
            with self.assertRaises(ValueError):
                self.bundle["children"] = missing_or_duplicate
                self.verify()

    def test_requires_a_ui_bundle(self):
        for wrong in (None, "Test Suite", "Unit test bundle"):
            with self.subTest(kind=wrong), self.assertRaises(ValueError):
                if wrong is None:
                    del self.bundle["nodeType"]
                else:
                    self.bundle["nodeType"] = wrong
                self.verify()

    def test_native_destination_and_suite(self):
        device = self.tree["devices"][0]
        self.assertEqual(len(results.NATIVE), 15)
        self.bundle.update(name="VoiceWorkbenchTests", nodeType="Unit test bundle",
                           children=[dict(self.case, nodeIdentifier=name) for name in results.NATIVE])
        self.summary.update(totalTestCount=15, passedTests=15)
        self.summary["devicesAndConfigurations"][0]["passedTests"] = 15
        results.verify(self.summary, self.tree, "simulator", "fresh")

        device.update(platform="macOS")
        with self.assertRaises(ValueError):
            results.verify(self.summary, self.tree, "mac")
        device.update(architecture="x86_64")
        with self.assertRaises(ValueError):
            results.verify(self.summary, self.tree, "mac")
        device.update(architecture="arm64")
        results.verify(self.summary, self.tree, "mac")
        self.bundle.update(nodeType="UI test bundle")
        with self.assertRaises(ValueError):
            results.verify(self.summary, self.tree, "mac")

    def test_requires_a_complete_consistent_summary(self):
        for field in self.summary:
            with self.subTest(field=field), self.assertRaises(ValueError):
                summary = self.summary.copy()
                del summary[field]
                results.verify(summary, self.tree, "journey", "fresh")
        for changes in (dict(passedTests=0, skippedTests=1), dict(totalTestCount=0),
                        dict(totalTestCount=True), dict(expectedFailures=1),
                        dict(runtimeWarnings=["reported"])):
            with self.subTest(changes=changes), self.assertRaises(ValueError):
                results.verify(dict(self.summary, **changes), self.tree, "journey", "fresh")
        self.summary["devicesAndConfigurations"][0]["failedTests"] = 1
        with self.assertRaises(ValueError):
            self.verify()

    def test_requires_that_simulator_and_suite(self):
        for suite, device in (("mac", None), ("simulator", "fresh"), ("journey", "stale")):
            with self.assertRaises(ValueError):
                results.verify(self.summary, self.tree, suite, device)
        stale = copy.deepcopy(self.tree)
        stale["devices"][0]["deviceId"] = "old"
        with self.assertRaises(ValueError):
            results.verify(self.summary, stale, "journey", "fresh")
        self.tree["devices"][0]["osVersion"] = "26.0"
        with self.assertRaises(ValueError):
            self.verify()
