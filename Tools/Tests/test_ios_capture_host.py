import copy
import importlib.util
import io
import json
from pathlib import Path
import unittest
from unittest.mock import call, patch

SPEC = importlib.util.spec_from_file_location("ios_host", Path(__file__).parents[1] / "Capture/ios_host.py")
HOST = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(HOST)


class IOSHostEvidenceTests(unittest.TestCase):
    def test_build_and_wait_for_the_same_simulator_before_testing(self):
        common = ["xcodebuild", "-scheme", "IOSCaptureHost"]
        target = common + ["-configuration", "Debug", "-destination", "platform=iOS Simulator,id=fresh",
                           "-parallel-testing-enabled", "NO"]
        log, records = io.StringIO(), []
        with patch.object(HOST.ci, "run_command") as run:
            HOST.run_simulator_tests(common, "fresh", Path("host.xcresult"), log, records)
            self.assertEqual(run.call_args_list, [
                call(target + ["build-for-testing"], log, records),
                call(["xcrun", "simctl", "bootstatus", "fresh", "-b"], log, records),
                call(target + ["-resultBundlePath", "host.xcresult", "test-without-building"], log, records),
            ])

    def test_simulator_boot_failure_stops_before_test_launch(self):
        with patch.object(HOST.ci, "run_command", side_effect=[None, RuntimeError("boot failed")]) as run:
            with self.assertRaisesRegex(RuntimeError, "boot failed"):
                HOST.run_simulator_tests(["xcodebuild"], "fresh", Path("host.xcresult"), io.StringIO(), [])
            self.assertEqual(run.call_count, 2)

    def test_available_runtime_never_invokes_downloader(self):
        runtime = {"isAvailable": True, "version": "27.0",
                   "identifier": "com.apple.CoreSimulator.SimRuntime.iOS-27-0"}
        with patch.object(HOST.ci, "capture", return_value=json.dumps({"runtimes": [runtime]})), \
                patch.object(HOST.ci, "run_command") as run:
            self.assertEqual(HOST.ensure_runtime(True, io.StringIO(), []), runtime)
            run.assert_not_called()

    def test_wrong_platform_version_or_unavailable_runtime_cannot_pass(self):
        runtimes = [{"isAvailable": True, "version": "27.0", "identifier": "com.apple.CoreSimulator.SimRuntime.tvOS-27-0"},
                    {"isAvailable": True, "version": "26.0", "identifier": "com.apple.CoreSimulator.SimRuntime.iOS-26-0"},
                    {"isAvailable": False, "version": "27.0", "identifier": "com.apple.CoreSimulator.SimRuntime.iOS-27-0"}]
        with patch.object(HOST.ci, "capture", return_value=json.dumps({"runtimes": runtimes})), \
                patch.object(HOST.ci, "run_command") as run:
            with self.assertRaises(RuntimeError):
                HOST.ensure_runtime(False, io.StringIO(), [])
            run.assert_not_called()

    def test_install_requires_available_runtime_after_command(self):
        runtime = {"version": "27.0"}
        with patch.object(HOST, "installed_runtime", side_effect=[None, runtime]), \
                patch.object(HOST.ci, "run_command") as run:
            log, commands = io.StringIO(), []
            self.assertEqual(HOST.ensure_runtime(True, log, commands), runtime)
            run.assert_called_once_with(["xcodebuild", "-downloadPlatform", "iOS", "-buildVersion", "27.0",
                                         "-architectureVariant", "arm64"], log, commands)
        with patch.object(HOST, "installed_runtime", return_value=None), \
                patch.object(HOST.ci, "run_command"):
            with self.assertRaises(RuntimeError):
                HOST.ensure_runtime(True, io.StringIO(), [])

    def test_probe_requires_all_checks_and_no_unexpected_private_fields(self):
        valid = {"schemaVersion": 1, "status": "passed", "checks": HOST.CHECKS, "evidence": HOST.EVIDENCE}
        HOST.validate_probe(valid)
        for changed in ({**valid, "checks": []}, {**valid, "checks": HOST.CHECKS[:-1]},
                        {**valid, "status": "failed"}, {**valid, "routeUID": "private"}):
            with self.assertRaises(ValueError):
                HOST.validate_probe(changed)

    def test_denied_replay_requires_app_specific_denial_and_a_new_receipt(self):
        log = io.StringIO()
        commands = []
        bundle = "org.hdxl.voice-processing.capture-host"
        with patch.object(HOST.ci, "run_command") as run:
            HOST.launch_denied_replay("disposable", log, commands)
        self.assertEqual(run.call_args_list, [
            call(["xcrun", "simctl", "privacy", "disposable", "revoke", "microphone", bundle],
                 log, commands),
            call(["xcrun", "simctl", "launch", "disposable", bundle, "--self-test", "--denied-replay"],
                 log, commands),
        ])
        # Freeze the previously valid receipt independently of HOST.CHECKS.
        original = ["late-start-intent-rejected", "late-lifecycle-intent-rejected",
                    "idempotent-lifecycle-finish", "bounded-lifecycle-display-completion",
                    "independent-lifecycle-strict-delivery", "private-error-redacted",
                    "permission-states-distinct", "bounded-pcm-samples-preserved",
                    "closed-transfer-drained", "worker-rejects-gap"]
        previous = {"schemaVersion": 1, "status": "passed", "checks": original, "evidence": HOST.EVIDENCE}
        with self.assertRaisesRegex(ValueError, "synthetic host checks"):
            HOST.validate_probe(previous)
        HOST.validate_probe({**previous, "checks": original + ["stored-replay-with-microphone-denied"]})

    def test_execution_summary_rejects_skips_empty_and_wrong_runtime(self):
        valid = {"result": "Passed", "totalTestCount": 8, "passedTests": 8,
                 "failedTests": 0, "skippedTests": 0, "expectedFailures": 0,
                 "devicesAndConfigurations": [{"device": {"platform": "iOS Simulator", "osVersion": "27.0"}}],
                 "testFailures": [], "runtimeWarnings": []}
        HOST.validate_test_summary(valid)
        bad = []
        for key, value in (("passedTests", 0), ("skippedTests", 1), ("failedTests", 1),
                           ("totalTestCount", 0), ("totalTestCount", 1), ("passedTests", 1), ("totalTestCount", 2), ("passedTests", 2),
                           ("totalTestCount", 4), ("passedTests", 4), ("passedTests", 5), ("totalTestCount", 5),
                           ("passedTests", 7), ("totalTestCount", 7), ("runtimeWarnings", ["warning"]),
                           ("devicesAndConfigurations", [])):
            bad.append({**valid, key: value})
        wrong_runtime = copy.deepcopy(valid)
        wrong_runtime["devicesAndConfigurations"][0]["device"]["osVersion"] = "26.0"
        bad.append(wrong_runtime)
        for changed in bad:
            with self.assertRaises(ValueError):
                HOST.validate_test_summary(changed)

    def test_named_regressions_cannot_be_replaced_by_matching_counts(self):
        cases = [{"nodeType": "Test Case", "nodeIdentifier": name, "result": "Passed"}
                 for name in sorted(HOST.TEST_CASES)]
        valid = {"testNodes": [{"nodeType": "Unit test bundle", "children": cases}]}
        self.assertEqual(HOST.validate_test_tree(valid), sorted(HOST.TEST_CASES))
        for nodes in [cases[:-1], cases + cases, [{**cases[0], "nodeIdentifier": "unrelated/test()"}, *cases[1:]],
                      [{**cases[0], "result": "Skipped"}, *cases[1:]],
                      [{**cases[0], "result": "Failed"}, *cases[1:]], None]:
            with self.assertRaises(ValueError):
                HOST.validate_test_tree({"testNodes": nodes})
