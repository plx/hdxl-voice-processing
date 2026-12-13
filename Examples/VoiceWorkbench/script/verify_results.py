"""Check the named Voice Workbench cases in a fresh Xcode 27 result bundle."""

import argparse
import json
from pathlib import Path
import subprocess

JOURNEY = {"DeniedInputJourney/testDeniedThenSaveAndReopenDemo()"}
NATIVE = {
    "BoundaryTests/cancelledWorkOccupiesCapacityUntilItReturns()",
    "BoundaryTests/livePreparationUsesCurrentFormat()",
    "BoundaryTests/nonzeroReadingsRetainMagnitude()",
    "BoundaryTests/selectionLimitsAndMissingPitch()",
    "BoundaryTests/shutdownDrainsEvenRetiredFileOperations()",
    "BoundaryTests/shutdownRetiresPendingWorkAndReleasesOriginals()",
    "MonitorAndTargetTests/permissionAndRestart()",
    "MonitorAndTargetTests/stopInvalidatesPendingPermission()",
    "MonitorAndTargetTests/syntheticLivePreviewAndClear()",
    "MonitorAndTargetTests/targetLessonAndArchive()",
    "WorkflowTests/changeProfilesCancelAndReplace()",
    "WorkflowTests/inspectAllFamilies()",
    "WorkflowTests/isolatedLaneFailuresPreserveTheOtherTake()",
    "WorkflowTests/licensedVowelsAndEveryMetric()",
    "WorkflowTests/sessionPreservesMeasurementsAndConsent()",
}


def verify(summary, tree, suite, simulator=None):
    expected = JOURNEY if suite == "journey" else NATIVE
    bundle = "VoiceWorkbenchJourney" if suite == "journey" else "VoiceWorkbenchTests"
    bundle_type = "UI test bundle" if suite == "journey" else "Unit test bundle"
    runs = summary.get("devicesAndConfigurations")
    if not isinstance(runs, list) or len(runs) != 1:
        raise ValueError("Expected one test configuration")
    device = runs[0].get("device")
    if not isinstance(device, dict) or tree.get("devices") != [device]:
        raise ValueError("Missing or inconsistent test destination")
    if suite == "mac":
        if (device.get("platform") != "macOS" or device.get("architecture") != "arm64"
                or simulator is not None):
            raise ValueError("Expected a native arm64 Mac test run")
    elif (suite not in ("journey", "simulator") or not simulator
          or device.get("deviceId") != simulator or device.get("platform") != "iOS Simulator"
          or device.get("osVersion") != "27.0"):
        raise ValueError("Expected the new iOS 27.0 simulator")

    if (summary.get("result") != "Passed" or summary.get("testFailures") != []
            or summary.get("runtimeWarnings") != []):
        raise ValueError("Expected a passing result without warnings or failures")
    counts = {"passedTests": len(expected), "skippedTests": 0, "failedTests": 0, "expectedFailures": 0}
    for record, required in ((runs[0], counts), (summary, dict(counts, totalTestCount=len(expected)))):
        if any(type(record.get(key)) is not int or record[key] != n for key, n in required.items()):
            raise ValueError(f"Expected exactly {len(expected)} successful tests, no skips")

    def children(node):
        nodes = node.get("children")
        if not isinstance(nodes, list) or not nodes:
            raise ValueError("Missing test results")
        return nodes

    def cases(node):
        if not isinstance(node, dict) or node.get("result") != "Passed":
            raise ValueError("Missing or failed test result")
        if node.get("nodeType") == "Test Case":
            if node.get("children", []) != [] or node.get("nodeIdentifier") not in expected:
                raise ValueError("Unexpected test case or repetition")
            yield node["nodeIdentifier"]
        elif node.get("nodeType") == "Test Suite":
            for child in children(node):
                yield from cases(child)
        else:
            raise ValueError("Unexpected test result node")

    plan, = tree["testNodes"]
    test_bundle, = children(plan)
    if (plan.get("nodeType") != "Test Plan" or plan.get("result") != "Passed"
            or test_bundle.get("name") != bundle or test_bundle.get("nodeType") != bundle_type
            or test_bundle.get("result") != "Passed"):
        raise ValueError("Expected a successful test plan containing the requested bundle")
    found = [case for child in children(test_bundle) for case in cases(child)]
    if sorted(found) != sorted(expected):
        raise ValueError("Missing, duplicate or unexpected workbench tests")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("bundle", type=Path)
    parser.add_argument("suite", choices=("mac", "simulator", "journey"))
    parser.add_argument("--simulator")
    args = parser.parse_args()

    def report(kind):
        command = ["xcrun", "xcresulttool", "get", "test-results", kind,
                   "--path", str(args.bundle), "--compact"]
        return json.loads(subprocess.check_output(command, timeout=120))

    verify(report("summary"), report("tests"), args.suite, args.simulator)
    print(f"Verified every named Voice Workbench test ({args.suite}).")


if __name__ == "__main__":
    main()
