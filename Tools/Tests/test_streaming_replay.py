import copy
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from Streaming import benchmark, build, callback_audit, report, trace


class StreamingReplayTests(unittest.TestCase):
    def test_nearest_rank_uses_individual_observations_including_outliers(self):
        samples = (value for value in [99, 1, 2, 3, 4])
        self.assertEqual(report.distribution(samples), dict(count=5, min=1, max=99, p50=3, p95=99, p99=99))
        self.assertEqual(report.distribution([]), dict(count=0))

    def test_single_frame_uses_source_end_and_bounds_the_actual_enqueue(self):
        call = dict(sourceStart=0, frames=64, sourceHostNS=100, enteredNS=1_340_100,
                    returnedNS=1_340_160, admitted=True)
        drain = dict(sourceHostNS=100, frames=64, startedNS=1_340_110, dequeuedNS=1_340_125,
                     finishedNS=1_340_200, afterPublicationNS=1_340_230, depthAfter=0)
        frame = dict(lane="cpps", regionStart=0, windowEnd=64, acousticEndNS=1_333_433,
                     dependencyEndNS=1_333_433, effectiveDelaySeconds=.01, publishedNS=1_340_210,
                     observedNS=1_340_240, outcomes={"cpp": "available", "cpps": "insufficientData"})
        windows = dict(noCapacityLossFrames=1, omittedWindowPositions=0,
                       addedWindowPositionsAfterReset=0, withheldAtExplicitStop=1)
        trial = dict(profile="cpps", profileSHA256="stub", sampleRate=48000, pattern=[64], load="paced",
                     mode="disabled", operation="single", seconds=1, seed=7, consumedFrames=64, drainedBlocks=1,
                     emittedFrames=1, gapCount=0, resetCount=0, knownMissingFrames=0, unknownGaps=0, droppedFrames=47936,
                     queueHighWater=1, queueSlots=32, schedulerBytes=512, pcmBytes=1024,
                     fast={"highWater": 1, "capacity": 256}, slow={"highWater": 1}, paused={"highWater": 4},
                     stopReason="explicitStop", requirements=[{"lane": "cpps", "hopSeconds": .01}], resident=[],
                     processingNS=90, finalDrainNS=1_340_230, drains=[drain], ingress=dict(
                         offeredFrames=48000, admittedFrames=64, firstOfferNS=1_340_100, explicitGapFrames=960,
                         retainedCallbacks=[call], admittedRegionCount=1, lastAdmittedRegion=[0,64],
                         admittedRegions=[[0,64]]), science=dict(records=[frame], equivalentNativeFrames=1,
                         sha256="stub", windows={"cpps": windows}))
        calls = trial["ingress"]["retainedCallbacks"]
        for region in (0, 24960):
            for offset in range(0, 24000, 64):
                start = region + offset
                if start == 0:
                    continue  # Only the first callback reached the worker.
                size = min(64, 24000 - offset)
                host = 100 + round(start * 1e9 / 48000)
                due = host + round(size * 1e9 / 48000)
                calls.append(dict(sourceStart=start, frames=size, sourceHostNS=host,
                                  enteredNS=due, returnedNS=due + 60, admitted=False))
        trial["ingress"].update(offered=len(calls), lastReturnNS=calls[-1]["returnedNS"])
        trial["overflowChunks"] = len(calls) - 1
        result = report.summarize(trial)
        self.assertEqual((result["enqueueToDequeueLowerNS"]["p50"], result["enqueueToDequeueUpperNS"]["p50"]), (0,25))
        self.assertEqual(result["lanes"]["cpps"]["acousticEndToObservationNS"]["p99"], 6807)
        self.assertEqual(result["lanes"]["cpps"]["outcomes"], {"cpp": {"available": 1}, "cpps": {"insufficientData": 1}})
        for key, value in (("sourceHostNS", 101), ("frames", 32), ("dequeuedNS", 1_340_099)):
            broken = copy.deepcopy(trial)
            broken["drains"][0][key] = value
            with self.subTest(key=key), self.assertRaises(ValueError):
                report.summarize(broken)
        gap = copy.deepcopy(trial)
        gap["knownMissingFrames"] = 20
        with self.assertRaisesRegex(ValueError, "before the final admitted"):
            report.summarize(gap)
        for field, index in (("sourceStart", len(calls) // 2), ("frames", -1)):
            broken = copy.deepcopy(trial)
            broken["ingress"]["retainedCallbacks"][index][field] += 1
            with self.subTest(field=field), self.assertRaisesRegex(ValueError, "callback geometry"):
                report.summarize(broken)
        for operation in ("single", "overhead"):
            broken = copy.deepcopy(trial) | {"operation": operation}
            del broken["science"]["records"][0]["outcomes"]["cpp"]
            with self.subTest(operation=operation), self.assertRaisesRegex(ValueError, "configured metric"):
                report.summarize(broken)
        with self.assertRaisesRegex(ValueError, "Worker aggregate"):
            report.summarize(dict(trial, processingNS=0))
        soak = copy.deepcopy(trial) | {"operation": "soak", "drains": [], "science": None}
        soak["ingress"] = dict(soak["ingress"], retainedCallbacks=[], admittedRegions=[])
        for states in ({}, {"cpps": {"cpps": {"available": 1}}}):
            with self.subTest(soak=states), self.assertRaisesRegex(ValueError, "configured"):
                report.summarize(dict(soak, soakOutcomes=states))
        windows["omittedWindowPositions"] = 1
        with self.assertRaisesRegex(ValueError, "window positions"):
            report.summarize(trial)

    def test_release_receipt_binds_source_product_and_environment(self):
        env = dict(commit="1" * 40, workingTreeDirty=False, architecture="arm64", hostOSBuild="build",
                   swift="swift", xcode="xcode", sdks={"macosx": "27.0"})
        source = "2" * 64
        with tempfile.TemporaryDirectory() as directory, mock.patch.object(build, "sources", return_value=source):
            path = Path(directory)
            binary = path / "swiftpm" / "release" / build.PRODUCT
            binary.parent.mkdir(parents=True)
            binary.write_bytes(b"release executable")
            receipt = path / "build.json"
            expected = dict(schemaVersion=1, product=build.PRODUCT, swiftBuildArguments=build.FLAGS,
                            sourceSHA256=source, binarySHA256=build.sha(binary), environment=env)
            receipt.write_text(json.dumps(expected))
            self.assertEqual(build.verified_binary(receipt, env), (binary.resolve(), expected))
            for change in (dict(binarySHA256="0" * 64), dict(sourceSHA256="0" * 64),
                           dict(swiftBuildArguments=["-c", "debug", "--product", build.PRODUCT]),
                           dict(environment=dict(env, commit="3" * 40)), dict(environment=dict(env, xcode="other"))):
                receipt.write_text(json.dumps(expected | change))
                with self.subTest(change=change), self.assertRaises(ValueError):
                    build.verified_binary(receipt, env)

    def test_mode_comparison_requires_every_pair_and_identical_validity(self):
        runs = [dict(repeat=rep, trials=[dict(profile=p, mode=m, scienceSHA256=p,
                    elapsedFirstOfferToLastDrainNS=30, totalWorkerNS=10)])
                for p in benchmark.PROFILES for rep in range(6) for m in benchmark.MODES]
        self.assertEqual(benchmark.check_overhead(runs)["full"]["sampled"]["medianWallDeltaNS"], 0)
        with self.assertRaisesRegex(ValueError, "Incomplete"):
            benchmark.check_overhead(runs[1:])
        runs[-1]["trials"][0]["scienceSHA256"] = "different"
        with self.assertRaisesRegex(ValueError, "changed"):
            benchmark.check_overhead(runs)

    def test_matrix_covers_each_arrival_and_chunk_geometry_at_both_rates(self):
        self.assertEqual(set(benchmark.REPLAY_GROUPS), set(report.PROFILE_LANES))
        for p in benchmark.REPLAY_GROUPS:
            cases = list(benchmark.cases(p))
            self.assertEqual(len(cases), 24)
            self.assertEqual({row[0] for row in cases}, {p})
            self.assertEqual({(rate, pattern, load) for _, rate, pattern, load, *_ in cases},
                             {(r, size, load) for r in (44100, 48000)
                              for size in ("64", "128", "256", "512", "1024", "mixed")
                              for load in ("throughput", "paced")})

    def test_attribution_runs_match_core_with_exactly_one_extra_lane(self):
        self.assertEqual(benchmark.PROFILES, ("cpps", "core", "full"))
        for profile, lane in (("coreHNR", "hnr"), ("coreSWIPE", "swipePrime")):
            self.assertEqual(report.PROFILE_LANES[profile], {"cpps", "levels", "yin", lane})

    @staticmethod
    def attribution_runs(profile):
        patterns = ([64], [128], [256], [512], [1024], [64, 128, 256, 512, 1024, 93, 711])
        return [dict(trials=[dict(profile=profile, sampleRate=rate, pattern=pattern, load=load,
                                  mode="disabled", seconds=2, seed=7, operation="single",
                                  queueSlots=32, offeredFrames=rate * 2,
                                  droppedFrames=0, scienceSHA256="a" * 64)])
                for rate in (44100, 48000) for pattern in patterns for load in ("throughput", "paced")]

    def test_attribution_receipts_require_each_geometry_and_one_trial_per_run(self):
        for profile in ("coreHNR", "coreSWIPE"):
            runs = self.attribution_runs(profile)
            benchmark.validate_group(profile, runs)
            with self.assertRaisesRegex(ValueError, "Incomplete"):
                benchmark.validate_group(profile, runs[:-1])
            for count in (0, 2):
                changed = copy.deepcopy(runs)
                changed[0]["trials"] *= count
                with self.subTest(count=count), self.assertRaisesRegex(ValueError, "one trial"):
                    benchmark.validate_group(profile, changed)
            # Change or omit one acquisition setting while preserving the
            # scientific fingerprint. This includes duplicating a 64-sample row.
            for key, value in (("pattern", [64]), ("pattern", None), ("profile", "full"),
                               ("pattern", [64, 128, 256, 512, 1024, 93.0, 711]),
                               ("sampleRate", 48000), ("load", "paced"), ("mode", "detailed"),
                               ("seconds", 3), ("seconds", 2.0), ("seed", 8), ("operation", "soak"),
                               ("queueSlots", 512), ("offeredFrames", 88199)):
                changed = copy.deepcopy(runs)
                changed[10]["trials"][0][key] = value
                with self.subTest(key=key, value=value), self.assertRaisesRegex(ValueError, "mismatched"):
                    benchmark.validate_group(profile, changed)
                del changed[10]["trials"][0][key]
                with self.subTest(missing=key), self.assertRaisesRegex(ValueError, "mismatched"):
                    benchmark.validate_group(profile, changed)
            runs[0], runs[1] = runs[1], runs[0]
            with self.assertRaisesRegex(ValueError, "mismatched"):
                benchmark.validate_group(profile, runs)

    def test_replay_requires_integer_callback_sizes_and_bounded_integer_losses(self):
        profile = "coreSWIPE"
        for i in (0, 1):
            runs = self.attribution_runs(profile)
            trial = runs[i]["trials"][0]
            trial["pattern"] = [64.0]
            with self.subTest(load=trial["load"]), self.assertRaisesRegex(ValueError, "pattern"):
                benchmark.validate_group(profile, runs)
            trial["pattern"] = [64]
            del trial["droppedFrames"]
            with self.assertRaisesRegex(ValueError, "dropped frame count"):
                benchmark.validate_group(profile, runs)
            for loss in (False, True, 0.0, 1.0, -1, trial["offeredFrames"] + 1, None, "0"):
                trial["droppedFrames"] = loss
                with self.subTest(load=trial["load"], loss=loss):
                    with self.assertRaisesRegex(ValueError, "dropped frame count"):
                        benchmark.validate_group(profile, runs)

    def test_attribution_requires_a_lossless_baseline_and_valid_fingerprints(self):
        profile = "coreHNR"
        runs = self.attribution_runs(profile)
        baseline, paced = (row["trials"][0] for row in runs[:2])
        baseline["droppedFrames"] = 1
        with self.assertRaisesRegex(ValueError, "admit every frame"):
            benchmark.validate_group(profile, runs)
        baseline["droppedFrames"] = 0
        paced["scienceSHA256"] = "b" * 64
        with self.assertRaisesRegex(ValueError, "Pacing changed"):
            benchmark.validate_group(profile, runs)
        paced["droppedFrames"] = 1
        benchmark.validate_group(profile, runs)
        for bad in ("", None, "g" * 64):
            paced["scienceSHA256"] = bad
            with self.subTest(bad=bad), self.assertRaisesRegex(ValueError, "fingerprint"):
                benchmark.validate_group(profile, runs)

    def test_native_callback_audit_rejects_indirect_calls_and_blocking_edges(self):
        borrow = next(sym for sym in callback_audit.SDK if "withUnsafe" in sym)
        name = "_PreparedCaptureTapC6acceptCtF"
        closure = "_PreparedCaptureTapC6acceptBufferListVGXEfU_"
        bodies = {name: f"bl {borrow}\nret", closure: "b.eq Lok\nbl _offer\nret"}
        info = callback_audit.inspect_tap(bodies, {"_offer"})
        self.assertEqual(info["handoffTargets"], ["_offer"])
        for op in ("bl _swift_allocObject", "b.eq _semaphore_wait", "blraa x8, x9", "callq *_table",
                   "bl _dispatch_sync", "bl _swift_task_create"):
            with self.subTest(op=op), self.assertRaisesRegex(ValueError, "Unaudited"):
                callback_audit.inspect_tap(bodies | {closure: bodies[closure] + "\n" + op}, {"_offer"})

        getter = 'movq "L_selector(sampleRate)"(%rip), %rsi\nmovq %rax, %rdi\ncallq _objc_msgSend'
        identified = bodies | {name: bodies[name] + "\n" + getter + "\ncallq *_objc_release@GOTPCREL(%rip)"}
        self.assertIn("_objc_msgSend$sampleRate", callback_audit.inspect_tap(identified, {"_offer"})["namedSDKBoundaries"])
        for changed in (getter.replace("sampleRate", "waitUntilDone"), getter.replace("%rsi", "%rax"),
                        "callq *_pthread_mutex_lock@GOTPCREL(%rip)"):
            with self.assertRaises(ValueError):
                callback_audit.inspect_tap(bodies | {closure: bodies[closure] + "\n" + changed}, {"_offer"})

    def test_trace_counts_detect_pairs_missing_at_both_ends(self):
        stages = {"FFT/33": [15, 16], "CPPSSmoothing/37": [19]}
        reference = {"fft/33": 2, "cppsSmoothing/37": 1}
        self.assertEqual(trace.reconcile_kernels(stages, reference)["fft/33"], 2)
        with self.assertRaisesRegex(trace.IncompleteRecording, "invocation counts"):
            trace.reconcile_kernels(dict(stages, **{"FFT/33": [15]}), reference)

    def test_trace_only_trusts_requested_process_and_approved_numeric_payloads(self):
        doc = {"processID": 42, "trials": [dict(drainedBlocks=2, gapCount=1, fast={"accepted": 2, "delivered": 2},
               slow={"delivered": 1}, paused={"delivered": 1}, science={"records": []})]}
        row = dict(process="StreamingReplayProbe (99)", name="CPP", category="worker",
                   identifier="1", time=2, message="unexpected free text")
        row["event-type"] = "Begin"
        with mock.patch.object(trace, "signpost_records", return_value=[row]):
            with self.assertRaises(trace.IncompleteRecording):
                trace.inspect(b"", doc)
            row["process"] = "StreamingReplayProbe (42)"
            with self.assertRaisesRegex(ValueError, "metadata"):
                trace.inspect(b"", doc)
            row.update(message="")
            row["event-type"] = "End"
            with self.assertRaisesRegex(trace.IncompleteRecording, "Unmatched"):
                trace.inspect(b"", doc)
