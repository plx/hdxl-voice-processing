import copy
from pathlib import Path
import sys
import unittest
from unittest.mock import patch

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
            regions = [[0, 16384], [18432, 24000], [24960, 48960]]
            recovery = [dict(start=a, end=b, emitted=count, firstValid={"cpps": dict(
                sourceFramesUntilFirstValidWindowEnd=4800, observedAfterFirstCallbackNS=10000000)})
                for (a, b), count in zip(regions, (26, 3, 39), strict=True)]
            trial.update(admittedRegions=regions, admittedRegionCount=3, offeredCallbacks=94, overflowChunks=4,
                         explicitGapFrames=960, knownMissingFrames=3008, sourceDomainFrames=48960, unknownGaps=0,
                         missingFramesWithoutPublishedGapAtStop=0, fast=dict(accepted=82, delivered=82),
                         slow=dict(accepted=82, delivered=3), paused=dict(accepted=4, delivered=4),
                         lanes={"cpps": dict(recovery=recovery, frames=68,
                                             outcomes={"cpps": {"available": 52, "silence": 16}})})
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

    def test_sum_alone_does_not_establish_valid_frame_accounting(self):
        for consumed in (47999, -1, 45952.0, True):
            trace = copy.deepcopy(self.trace)
            row = trace["recordings"]["burst"]["workload"]
            row.update(consumedFrames=consumed, droppedFrames=48000-consumed)
            with self.subTest(consumed=consumed), self.assertRaises(ValueError):
                verification.join(trace, self.overhead)
        trace = copy.deepcopy(self.trace)
        trace["recordings"]["burst"]["workload"]["admittedRegions"][1][0] += 1
        with self.assertRaises(ValueError):
            verification.join(trace, self.overhead)

    def test_missing_publication_after_the_last_overrun_invalidates_an_otherwise_complete_trace(self):
        for change in (dict(firstValid={"cpps": None}), dict(start=0), dict(emitted=0)):
            trace = copy.deepcopy(self.trace)
            trace["recordings"]["burst"]["workload"]["lanes"]["cpps"]["recovery"][-1].update(change)
            with self.subTest(change=change), self.assertRaises(ValueError):
                verification.join(trace, self.overhead)

    def test_loss_of_the_last_partial_callback_cannot_claim_complete_recovery(self):
        rec = self.trace["recordings"]["burst"]
        row = rec["workload"]
        row.update(consumedFrames=45504, droppedFrames=2496, knownMissingFrames=3456,
                   drainedBlocks=89, overflowChunks=5)
        row["admittedRegions"][-1][1] = 48512
        row["lanes"]["cpps"]["recovery"][-1]["end"] = 48512
        for key in ("CaptureHandoff", "Dequeue"):
            rec["events"][key] = rec["expectedCounts"][key] = 89
        with self.assertRaisesRegex(ValueError, "missing-frame coverage"):
            verification.join(self.trace, self.overhead)

    def test_recorded_stages_must_agree_with_the_measured_work(self):
        for key in ("ResultPublication", "ResultDelivery", "CPPSSmoothing"):
            rec = copy.deepcopy(self.trace)
            row = rec["recordings"]["burst"]
            row["expectedCounts"][key] += 1
            if key == "ResultDelivery":
                row["deliveryMarkerCount"] += 1
            else:
                row["stagesNS"][key]["count"] += 1
            with self.subTest(key=key), self.assertRaises(ValueError):
                verification.join(rec, self.overhead)
        for change in (dict(knownMissingFrames=960), dict(unknownGaps=1), dict(admittedRegionCount=1)):
            rec = copy.deepcopy(self.trace)
            rec["recordings"]["burst"]["workload"].update(change)
            with self.subTest(change=change), self.assertRaises(ValueError):
                verification.join(rec, self.overhead)

    def test_timed_intervals_cannot_be_supplied_as_event_markers_or_vice_versa(self):
        for key in ("CPPSFitting", "CPPSSmoothing", "ResultPublication", "CaptureHandoff", "Dequeue", "Overrun"):
            trace = copy.deepcopy(self.trace)
            rec = trace["recordings"]["burst"]
            if key in rec["events"]:
                rec["stagesNS"][key] = dict(count=rec["events"].pop(key))
            else:
                rec["events"][key] = rec["stagesNS"].pop(key)["count"]
            with self.subTest(key=key), self.assertRaisesRegex(ValueError, "misclassified"):
                verification.join(trace, self.overhead)

    def test_each_cpp_smoothing_outcome_requires_an_emitted_frame(self):
        lane = self.trace["recordings"]["burst"]["workload"]["lanes"]["cpps"]
        lane["frames"] = len(lane["recovery"])
        for region in lane["recovery"]:
            region["emitted"] = 1
        with self.assertRaisesRegex(ValueError, "recovery totals"):
            verification.join(self.trace, self.overhead)

    def test_trace_output_must_stay_in_build(self):
        with (patch.object(sys, "argv", ["verification.py", "trace", "overhead", "Tests/Fixtures/evidence.json"]),
              patch.object(verification, "group_index") as read_group, self.assertRaisesRegex(ValueError, "below .build")):
            verification.main()
        read_group.assert_not_called()

    def test_profile_drift_between_instrumentation_modes_is_rejected(self):
        self.overhead["runs"].append(dict(trials=[dict(profile="cpps", profileSHA256="c" * 64)]))
        with self.assertRaisesRegex(ValueError, "profile identity"):
            verification.join(self.trace, self.overhead)
