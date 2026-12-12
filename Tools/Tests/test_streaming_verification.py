import copy
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from Streaming import build, verification


class StreamingVerificationTests(unittest.TestCase):
    def setUp(self):
        host = dict(commit="a" * 40, model="Mac", architecture="arm64", hostOS="27.0", hostOSBuild="X",
                    runnerImage={}, xcode="27", workingTreeDirty=False, swift="6.4", sdks={"macosx": "27.0"})
        binary = "1" * 64
        record = dict(schemaVersion=1, environment=host, binarySHA256=binary, swiftBuildArguments=build.FLAGS,
                      product=build.PRODUCT, sourceSHA256="2" * 64)
        profiles = dict(cpps="a" * 64, core="b" * 64, full="c" * 64)
        self.overhead = dict(build=copy.deepcopy(record), environment=host.copy(), binarySHA256=binary,
                             pairedOverhead={k: {} for k in profiles}, receiptSHA256="d" * 64,
                             runs=[dict(trials=[dict(profile=k, profileSHA256=v)]) for k, v in profiles.items()])
        self.trace = dict(schemaVersion=1, template="Logging", build=record, toolchain=host.copy(),
                          binarySHA256=binary, recordings={})
        for key, (name, load) in verification.CASES.items():
            trial = dict(profile=name, profileSHA256=profiles[name], load=load, mode="detailed", operation="trace",
                         sampleRate=48000, pattern=[512], queueSlots=32, seconds=1, seed=7, offeredFrames=48000,
                         consumedFrames=45952, droppedFrames=2048, drainedBlocks=90, gapCount=2, resetCount=2,
                         scienceSHA256="e" * 64)
            events = dict(CaptureHandoff=90, Dequeue=90, Overrun=2)
            counts = dict(CPPSSmoothing=52, CPPSFitting=52, ResultPublication=82)
            self.trace["recordings"][key] = dict(
                workload=trial, referenceSHA256="e" * 64, xmlSHA256="f" * 64, unmatchedIntervals=0,
                approvedNumericMetadataOnly=True, events=events, stagesNS={k: {"count": v} for k, v in counts.items()},
                expectedCounts={**events, **counts, "ResultDelivery": 89}, deliveryMarkerCount=89)

    def test_exact_source_environment_modes_and_recovery_required(self):
        report = verification.join(self.trace, self.overhead)
        self.assertEqual(report["profiles"]["cpps"], "a" * 64)
        for key, value in (("commit", "b" * 40), ("model", "other"), ("workingTreeDirty", True)):
            changed = copy.deepcopy(self.trace)
            changed["toolchain"][key] = value
            with self.subTest(key=key), self.assertRaises(ValueError):
                verification.join(changed, self.overhead)
        for key, value in (("profileSHA256", "b" * 64), ("mode", "disabled"), ("load", "paced"), ("resetCount", 1),
                           ("scienceSHA256", "c" * 64), ("droppedFrames", 0), ("offeredFrames", 0)):
            changed = copy.deepcopy(self.trace)
            changed["recordings"]["burst"]["workload"][key] = value
            with self.subTest(key=key), self.assertRaises(ValueError):
                verification.join(changed, self.overhead)
        for key in ("CPPSSmoothing", "CPPSFitting", "ResultPublication"):
            changed = copy.deepcopy(self.trace)
            changed["recordings"]["paced"]["stagesNS"][key]["count"] = 0
            with self.subTest(key=key), self.assertRaises(ValueError):
                verification.join(changed, self.overhead)

    def test_profile_drift_between_instrumentation_modes_is_rejected(self):
        self.overhead["runs"].append(dict(trials=[dict(profile="cpps", profileSHA256="c" * 64)]))
        with self.assertRaisesRegex(ValueError, "profile identity"):
            verification.join(self.trace, self.overhead)
