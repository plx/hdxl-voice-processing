"""Synthetic receipts only. No permission request, input route or Instruments services."""
import argparse
import copy
from contextlib import redirect_stderr, redirect_stdout
import io
import json
from pathlib import Path
import sys
from types import SimpleNamespace
import tempfile
import unittest
from unittest.mock import patch
import uuid

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from Capture import host
from Performance import budgets, sustained, sustained_budget, sustained_trial as trial


def replay(seconds=1):
    n = seconds * 100
    start = 1000
    readings = []
    for i in range(seconds+1):
        readings.append(dict(elapsedNS=start+i*trial.SECOND, cpuSeconds=i*0.5, residentBytes=100000+i*32,
                             thermal="nominal", lowPower=False, chunks=i*100, depth=0, drops=0,
                             processingCount=i*100, ageCount=max(i*100-9, 0)))
    return dict(schemaVersion=1, trialID=str(uuid.uuid4()),
                plan=dict(source="replay", tier="cpps", seconds=seconds, rate=48000, diagnostics="disabled"),
                host=dict(revision="a"*40, sourceState="clean", system="Version 27.0", osBuild="A",
                          deviceModel="mac", architecture="arm64", platform="macOS", configuration="release"),
                startedUTC="2026-10-25T10:00:00Z", startUptimeNS=1123, activeStartNS=start,
                activeEndNS=readings[-1]["elapsedNS"], interrupted=False, preparedBytes=32768,
                profileID=trial.REPLAY[48000]["cpps"],
                queue=dict(channels=1, layout="interleaved", slots=16, maximumFrames=480, storageBytes=16*480*4,
                           admitted=n, accepted=n, overflow=0, oversized=0, invalid=0, droppedFrames=0, highWater=1),
                series=dict(readings=readings, processingNS=list(range(1,101))*seconds, sizes=[480]*n,
                            lanes=dict(cpps=dict(emitted=n-8, available=n-9, firstValidNS=105000000)),
                            frames=n*480, blocks=n, cppsAgeNS=[30000000]*(n-9), missingAges=0, omittedAges=0,
                            knownGapFrames=0, unknownGaps=0, resets=0, readyNS=2000,
                            finishedNS=readings[-1]["elapsedNS"], peakRSS=200000))


def observed(raw, digest):
    c = sustained_budget.template(raw, digest)
    build = sustained_budget.BUILD
    c.update(repetition=1, xcodeBuild=build["xcodeBuild"], sdk=build["sdkVersions"]["macOS"],
             swiftCompilerBuild=build["swiftCompilerVersion"], debuggerAttached=False, profiler="none",
             ambientConditions="room", cooldownSeconds=600, otherLoad="none", powerSource="AC")
    return c


def approval(raw, context, directory):
    limits = {k: dict(unit=v, bound="minimum" if k == "throughput" else "maximum",
                      value=0.9 if k == "throughput" else 10**8) for k,v in budgets.UNITS.items()}
    (directory / "baseline").write_bytes(b"benchmark")
    return dict(schemaVersion=1, status="approved", **sustained_budget.scope(raw, context),
                schedulingRationale="test", dropoutPolicy="test", backlogPolicy="test", approvedBy="test",
                reviewURL="https://example.org/receipt", commit="a"*40, approvedAtUTC="2026-10-25T10:00:00Z",
                change="initial", evidence=[dict(file="baseline", sha256=trial.sha(b"benchmark"))], limits=limits)


class SustainedTrialTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.folder = Path(self.directory.name)
        self.raw = self.folder / "trial.json"
        self.context = self.folder / "context.json"

    def test_whole_and_warm_windows_use_unbatched_ranks_and_wall_intervals(self):
        r = trial.evaluate(replay(90))
        self.assertEqual(r["processingNS"], dict(count=9000, max=100, p50=50, p95=95, p99=99))
        self.assertEqual(r["warm"]["processingNS"]["count"], 6000)
        self.assertEqual(r["warm"]["cppsAgeNS"]["count"], 6000)
        self.assertEqual(r["warm"]["rssMedianDeltaBytes"], 31*32)
        self.assertEqual(r["warm"]["cpuSecondsPerWallSecond"], 0.5)
        self.assertEqual(r["backlogFrameUpperBound"], 480)
        self.assertEqual(r["gaps"], ["short observation"])

    def test_missing_samples_do_not_turn_into_zero_latency(self):
        raw = replay()
        s = raw["series"]
        s["cppsAgeNS"].clear()
        s["missingAges"] = 91
        s["readings"][-1]["ageCount"] = 0
        del s["readings"][0]["cpuSeconds"]
        result = trial.evaluate(raw)
        self.assertIsNone(result["cppsAgeNS"])
        self.assertIsNone(result["cpuPerAudioSecond"])
        self.assertIn("unobservable result ages", result["gaps"])
        self.assertIn("partial CPU or RSS history", result["gaps"])

    def test_failed_acquisition_retains_drops_and_invalidates_group(self):
        raw = replay()
        raw["queue"].update(accepted=99, overflow=1, droppedFrames=480, highWater=16)
        s = raw["series"]
        s["processingNS"].pop()
        s["sizes"].pop()
        s.update(blocks=99, frames=99*480, knownGapFrames=480)
        s["lanes"]["cpps"].update(emitted=91, available=90)
        s["cppsAgeNS"].pop()
        s["readings"][-1].update(chunks=99, drops=480, processingCount=99, ageCount=90)
        raw["interrupted"] = True
        result = trial.evaluate(raw)
        self.assertEqual(result["softwareStatus"], "failed")
        self.assertEqual(result["failures"], ["interrupted trial", "discontinuous input", "replay queue loss"])
        idle = dict(result, plan={"tier": "none"}, softwareStatus="observed")
        self.assertEqual(sustained.variance([idle, result, trial.evaluate(replay())])["cpps"],
                         dict(status="incomplete", repetitions=2))

    def test_receipt_rejects_wrong_shape_identity_and_population(self):
        for path, key, value in [
                ("", "interrupted", 0), ("", "profileID", "b"*64), ("", "activeEndNS", 12345),
                ("host", "revision", "dirty"), ("plan", "source", "idle"), ("queue", "highWater", 17),
                ("queue", "storageBytes", 1), ("queue", "admitted", 99), ("queue", "overflow", 1),
                ("series", "processingNS", [1]), ("series", "frames", 4), ("series", "peakRSS", 10),
                ("series", "sizes", [479]*100), ("series", "cppsAgeNS", [10**14]*91),
                ("series", "audio", []), ("series", "omittedAges", 1), ("series", "readyNS", 1),
                ("series.lanes.cpps", "emitted", 94), ("series.lanes.cpps", "firstValidNS", None)]:
            with self.subTest(field=key):
                raw = replay()
                where = raw
                for name in path.split(".") if path else ():
                    where = where[name]
                where[key] = value
                with self.assertRaises(ValueError):
                    trial.evaluate(raw)

    def test_history_boundaries_go_forward_and_reconcile(self):
        for key, value in (("depth", 2), ("ageCount", 0), ("thermal", "freezing"), ("chunks", 1),
                           ("elapsedNS", 1000), ("cpuSeconds", float("nan")), ("lowPower", 0)):
            with self.subTest(field=key):
                raw = replay()
                raw["series"]["readings"][-1][key] = value
                with self.assertRaises(ValueError):
                    trial.evaluate(raw)
        raw = replay(5)
        del raw["series"]["readings"][1:5]
        self.assertIn("resource observation interval exceeds three seconds", trial.evaluate(raw)["gaps"])
        raw = replay(2)
        raw["series"]["readings"][0]["cpuSeconds"] = 2
        del raw["series"]["readings"][1]["cpuSeconds"]
        with self.assertRaisesRegex(ValueError, "CPU history"):
            trial.evaluate(raw)

    def test_each_deterministic_lane_must_have_complete_coverage(self):
        for rate in (44100, 48000):
            raw = replay()
            raw["plan"].update(tier="full", rate=rate)
            raw["queue"].update(maximumFrames=rate//100, storageBytes=rate//100*16*4)
            raw["profileID"] = trial.REPLAY[rate]["full"]
            raw["series"].update(frames=rate, sizes=[rate//100]*100)
            lanes = raw["series"]["lanes"]
            for name, emitted in [("levels",100), ("yin",97), ("hnr",90), ("swipePrime",83 if rate==44100 else 84)]:
                lanes[name] = dict(emitted=emitted, available=20, firstValidNS=200000000)
            self.assertEqual(trial.evaluate(raw)["softwareStatus"], "observed")
            for name in lanes:
                broken = copy.deepcopy(raw)
                broken["series"]["lanes"][name]["emitted"] += 1
                with self.assertRaisesRegex(ValueError, "population"):
                    trial.evaluate(broken)
                del broken["series"]["lanes"][name]
                with self.assertRaises(ValueError):
                    trial.evaluate(broken)

    def test_progress_between_endpoints_must_fit_the_queue(self):
        for count in (2900, 3002):
            raw = replay(90)
            raw["series"]["readings"][30]["processingCount"] = count
            with self.assertRaisesRegex(ValueError, "progress"):
                trial.evaluate(raw)
        raw["series"]["readings"][30].update(chunks=2999, processingCount=3000)
        self.assertEqual(trial.evaluate(raw)["warm"]["processingNS"]["count"], 6000)

    def test_replay_progress_cannot_precede_the_clock_or_support(self):
        raw = replay(900)
        raw["series"]["readings"][1].update(chunks=90000, processingCount=90000, ageCount=89991)
        with self.assertRaisesRegex(ValueError, "source clock"):
            trial.evaluate(raw)
        raw = replay(2)
        raw["series"]["readings"][1]["ageCount"] = 92
        with self.assertRaisesRegex(ValueError, "acquired support"):
            trial.evaluate(raw)
        raw = replay()
        raw["series"]["cppsAgeNS"][0] = 500000000
        with self.assertRaisesRegex(ValueError, "predates replay origin"):
            trial.evaluate(raw)

    def test_stalled_processing_clock_and_missing_active_queue_observations(self):
        raw = replay(900)
        for sample in raw["series"]["readings"][:-1]:
            del sample["depth"]
        raw["series"]["processingNS"][1] = 0
        gaps = trial.evaluate(raw)["gaps"]
        self.assertIn("no active queue depth observations", gaps)
        self.assertIn("some drains below clock resolution", gaps)
        raw["series"]["processingNS"] = [0]*90000
        with self.assertRaisesRegex(ValueError, "never advanced"):
            trial.evaluate(raw)

    def test_cpu_denominator_matches_the_actual_sampling_interval(self):
        raw = replay()
        raw.update(activeStartNS=100000000, activeEndNS=1100000000)
        s = raw["series"]
        s.update(readyNS=100000000, finishedNS=1100000000)
        s["readings"][0]["elapsedNS"] = raw["activeStartNS"]
        s["readings"][-1]["elapsedNS"] = raw["activeEndNS"]
        s["lanes"]["cpps"]["firstValidNS"] += raw["activeStartNS"]
        self.assertEqual(trial.evaluate(raw)["cpuPerWallSecond"], 0.5)

    def test_live_population_includes_one_unavailable_short_tail(self):
        for rate in (44100, 48000):
            hop = rate//100
            for key, support in (("levels", 2*hop), ("yin", 4*hop+1), ("cpps", 10*hop),
                                 ("hnr", 12*hop), ("swipePrime", 8192)):
                for delta, complete in ((-1, 0), (0, 1), (hop-1, 1), (hop, 2)):
                    self.assertEqual(trial.populations("full", rate, support+delta)[key], (complete, 1))
        raw = replay()
        raw["plan"]["source"] = "live"
        raw["queue"].update(maximumFrames=32768, storageBytes=32768*16*4)
        series = raw["series"]
        series["lanes"]["cpps"].update(emitted=1, available=1)
        series["cppsAgeNS"] = [300]
        series["readings"][-1]["ageCount"] = 1
        with self.assertRaisesRegex(ValueError, "population"):
            trial.evaluate(raw)
        series["lanes"]["cpps"]["emitted"] = 92
        self.assertEqual(trial.evaluate(raw)["softwareStatus"], "observed")
        series["sizes"][-1] -= 1
        series["frames"] -= 1
        with self.assertRaisesRegex(ValueError, "population"):
            trial.evaluate(raw)
        series["lanes"]["cpps"]["emitted"] = 91
        self.assertEqual(trial.evaluate(raw)["softwareStatus"], "observed")
        raw["profileID"] = trial.REPLAY[48000]["full"]
        with self.assertRaisesRegex(ValueError, "mono live"):
            trial.evaluate(raw)

    def test_other_live_geometries_must_prove_the_same_known_recipe(self):
        raw = replay()
        raw["plan"]["source"] = "live"
        raw["queue"].update(maximumFrames=32768, channels=2, layout="planar", storageBytes=32768*16*8)
        with self.assertRaisesRegex(ValueError, "live profile"):
            trial.evaluate(raw)
        mono = '{"inputFormat":{"channelCount":1,"encoding":"float32","layout":"interleaved","sampleRate":48000}}'
        stereo = mono.replace("Count\":1", "Count\":2").replace("interleaved", "planar")
        raw["series"]["liveProfileJSON"] = stereo
        raw["profileID"] = trial.sha(stereo.encode())
        with self.assertRaisesRegex(ValueError, "recipe"):
            trial.evaluate(raw)
        with patch.dict(trial.REPLAY[48000], cpps=trial.sha(mono.encode())):
            self.assertEqual(trial.evaluate(raw)["softwareStatus"], "observed")
            raw["queue"]["layout"] = "interleaved"
            with self.assertRaisesRegex(ValueError, "geometry"):
                trial.evaluate(raw)

    def test_interrupted_replay_preserves_partial_acquisition(self):
        raw = replay()
        raw["plan"]["seconds"] = 5
        raw["interrupted"] = True
        self.assertEqual(trial.evaluate(raw)["failures"], ["interrupted trial"])
        raw["interrupted"] = False
        with self.assertRaises(ValueError):
            trial.evaluate(raw)

    def test_mobile_battery_observation_required_even_on_ac(self):
        raw = replay()
        raw["host"]["platform"] = "iOS"
        context = observed(raw, "a"*64)
        sustained.write(self.context, context)
        with self.assertRaisesRegex(ValueError, "battery"):
            sustained_budget.observations(raw, "a"*64, self.context)
        context.update(batteryStartPercent=100, batteryEndPercent=98)
        self.context.write_text(json.dumps(context))
        sustained_budget.observations(raw, "a"*64, self.context)

    def test_traces_must_be_nonempty_portable_files(self):
        bundle = self.folder / "original"
        bundle.mkdir()
        (bundle / "empty").write_bytes(b"")
        (bundle / "data").write_bytes(b"trace")
        (bundle / "alias").symlink_to(bundle / "data")
        (self.folder / "link").symlink_to(bundle, target_is_directory=True)
        for name in ("original/empty", "original/../original/data", "original/alias", "link/data",
                     str(bundle / "data")):
            item = dict(file=name, sha256=trial.sha((self.folder / name).read_bytes()))
            with self.assertRaises(ValueError):
                sustained_budget.artifact(self.folder, item)

    def test_unmeasured_context_deferred_budget_and_private_file_binding(self):
        raw = replay()
        sustained.write(self.raw, raw)
        digest = trial.sha(self.raw.read_bytes())
        r = sustained.inspect(self.raw)
        self.assertEqual(r["budget"]["status"], "gap")
        self.assertEqual(set(r["budget"]["metrics"]), set(budgets.UNITS))
        self.assertIn("limits deferred", r["budget"]["exclusions"])
        self.assertEqual(r["rawSHA256"], digest)
        with self.assertRaises(FileExistsError):
            sustained.write(self.raw, raw)
        for edit in (dict(rawSHA256="0"*64), dict(repetition=False), dict(powerSource="battery"),
                     dict(captureRecord={}), dict(missedAudioDeadlines=0), dict(traces=[dict(file="a", sha256="b")]),
                     dict(energy=dict(value=2, unit="W", method="meter", limitation="device-wide"))):
            c = observed(raw, digest)
            self.context.write_text(json.dumps(dict(c, **edit)))
            with self.assertRaises((ValueError, OSError)):
                sustained.inspect(self.raw, operator=self.context)
        self.context.write_text(json.dumps(observed(raw, digest)))
        self.assertEqual(sustained.inspect(self.raw, operator=self.context)["contextSHA256"],
                         trial.sha(self.context.read_bytes()))

    def test_instrumented_metrics_require_matching_artifacts_and_stay_separate(self):
        raw = replay()
        sustained.write(self.raw, raw)
        c = observed(raw, trial.sha(self.raw.read_bytes()))
        (self.folder / "trace").write_bytes(b"private")
        c.update(profiler="energy", traces=[dict(file="trace", sha256=trial.sha(b"private"))],
                 energy=dict(unit="W", value=2.3, method="meter", limitation="includes display"))
        sustained.write(self.context, c)
        r = sustained.inspect(self.raw, operator=self.context)
        self.assertIn("instrumented, competing load or unknown power", r["budget"]["exclusions"])
        (self.folder / "trace").write_bytes(b"other")
        with self.assertRaisesRegex(ValueError, "artifact"):
            sustained.inspect(self.raw, operator=self.context)

    def test_synthetic_limits_pass_fail_and_scope_gap_never_qualify_hardware(self):
        raw = replay(900)
        sustained.write(self.raw, raw)
        c = observed(raw, trial.sha(self.raw.read_bytes()))
        sustained.write(self.context, c)
        record = approval(raw, c, self.folder)
        path = self.folder / "approved.json"
        sustained.write(path, record)
        r = sustained.inspect(self.raw, path, self.context)
        self.assertEqual(r["budget"]["status"], "pass")
        self.assertIn("pending", r["physicalStatus"])
        for key, value in (("thermal", "fair"), ("lowPower", True)):
            sample = raw["series"]["readings"][30]
            saved, sample[key] = sample[key], value
            measured = dict(trial.evaluate(raw), runnerToolchain=None)
            decision = sustained_budget.evaluate(raw, measured, c, path)
            self.assertEqual(decision["status"], "gap")
            self.assertIn("power transition or non-nominal thermal history", decision["exclusions"])
            sample[key] = saved
        for section, field, value in [("host","configuration","debug"), ("host","sourceState","dirty"),
                                      ("host","platform","iOS Simulator"), ("plan","diagnostics","sampled"),
                                      ("plan","diagnostics","detailed")]:
            modified = dict(raw, **{section:dict(raw[section], **{field:value})})
            comparison = sustained_budget.evaluate(modified, r, c, path)
            self.assertEqual(comparison["status"], "gap")
            self.assertIn("control, traced, simulated or unverified build", comparison["exclusions"])
        record["limits"]["processingP50"]["value"] = 49
        record["limits"]["throughput"]["value"] = 1.1
        path.write_text(json.dumps(record))
        failed = sustained.inspect(self.raw, path, self.context)["budget"]
        self.assertEqual(failed["status"], "fail")
        self.assertEqual({k for k,v in failed["metrics"].items() if v["status"] == "fail"},
                         {"processingP50", "throughput"})
        for k in budgets.SCOPE:
            path.write_text(json.dumps(dict(record, **{k: "different"})))
            self.assertEqual(sustained_budget.evaluate(raw, r, c, path)["status"], "gap")
        path.write_text(json.dumps(record))
        for k, value in (("debuggerAttached", True), ("profiler", "cpu"), ("otherLoad", "compile")):
            self.assertEqual(sustained_budget.evaluate(raw, r, dict(c, **{k: value}), path)["status"], "gap")
        for key in ("xcodeBuild", "swiftCompilerBuild", "sdk"):
            decision = sustained_budget.evaluate(raw, r, dict(c, **{key: "other"}), path)
            self.assertEqual(decision["status"], "gap")
            self.assertIn("unverified toolchain", decision["exclusions"])
        (self.folder / "baseline").write_bytes(b"different")
        with self.assertRaises(ValueError):
            sustained.inspect(self.raw, path, self.context)

    def test_development_runner_is_still_excluded_with_pinned_operator_strings(self):
        raw = replay(900)
        path = self.folder / "environment.json"
        data = dict(lane="sustained-replay", commit="a"*40, architecture="arm64", configuration="release",
                    workingTreeDirty=False, hostOSBuild="A", pinnedToolchain=False)
        sustained.write(path, data)
        raw["host"]["runnerEnvironmentSHA256"] = trial.sha(path.read_bytes())
        sustained.write(self.raw, raw)
        c = observed(raw, trial.sha(self.raw.read_bytes()))
        sustained.write(self.context, c)
        approval_path = self.folder / "approval.json"
        sustained.write(approval_path, approval(raw, c, self.folder))
        decision = sustained.inspect(self.raw, approval_path, self.context)["budget"]
        self.assertIn("unpinned runner environment", decision["exclusions"])
        self.assertEqual(decision["status"], "gap")
        path.write_text(json.dumps(dict(data, pinnedToolchain=True)))
        with self.assertRaisesRegex(ValueError, "Mismatched runner"):
            sustained.inspect(self.raw, approval_path, self.context)
        path.unlink()
        with self.assertRaises(FileNotFoundError):
            sustained.inspect(self.raw, approval_path, self.context)

    def test_native_geometry_keeps_frame_backlog_and_input_evidence_separate(self):
        raw = replay()
        raw["plan"].update(source="live")
        raw["queue"].update(maximumFrames=32768, storageBytes=32768*16*4)
        sustained.write(self.raw, raw)
        c = observed(raw, trial.sha(self.raw.read_bytes()))
        c.update(route="built-in", ioBufferSeconds=0.01, stimulus="test")
        sustained.write(self.context, c)
        r = sustained.inspect(self.raw, operator=self.context)
        self.assertIn("missing functional capture evidence", r["budget"]["exclusions"])
        self.assertIsNone(r["budget"]["metrics"]["backlog"]["observed"])
        self.assertEqual(r["backlogFrameUpperBound"], 32768)
        fake = dict(file="functional", sha256=trial.sha(b"{}"))
        (self.folder / "functional").write_bytes(b"{}")
        self.context.write_text(json.dumps(dict(c, captureRecord=fake)))
        with patch.object(sustained_budget.device_trial, "evaluate",
                          return_value={"functionalStatus": "deferred"}):
            with self.assertRaisesRegex(ValueError, "successful"):
                sustained.inspect(self.raw, operator=self.context)
        receipt = dict(functionalStatus="passed", scenario="first-grant", route="built-in",
                       run=dict(commit="a"*40, osBuild="A", architecture="arm64", deviceModel="mac"),
                       epochs=[dict(sampleRate=48000, encoding="float32", layout="interleaved", channels=1)])
        with patch.object(sustained_budget.device_trial, "evaluate", return_value=receipt):
            match = sustained.inspect(self.raw, operator=self.context)
            self.assertNotIn("missing functional capture evidence", match["budget"]["exclusions"])
        for key, value in (("route", "USB"), ("scenario", "permission-denied"), ("commit", "b"*40),
                           ("deviceModel", "device"), ("osBuild", "B"), ("architecture", "other"),
                           ("sampleRate", 44100), ("encoding", "float64"), ("layout", "planar"), ("channels", 2)):
            altered = copy.deepcopy(receipt)
            target = next(row for row in [altered, altered["run"], altered["epochs"][-1]] if key in row)
            target[key] = value
            with patch.object(sustained_budget.device_trial, "evaluate", return_value=altered):
                with self.assertRaises(ValueError):
                    sustained.inspect(self.raw, operator=self.context)
        raw["activeEndNS"] += trial.SECOND
        raw["series"]["finishedNS"] = raw["series"]["readings"][-1]["elapsedNS"] = raw["activeEndNS"]
        self.assertEqual(trial.evaluate(raw)["softwareStatus"], "failed")

    def test_duplicate_keys_and_oversized_inputs(self):
        self.raw.write_text('{"a":0, "a":1}')
        for limit in (5, 30):
            with self.assertRaises(ValueError):
                trial.load(self.raw, limit)

    def test_runner_uses_fresh_idle_then_replay_no_microphone_or_stale_trial(self):
        args = argparse.Namespace(output=Path(".build/out"), through="cpps", seconds=1, rate=48000,
                                  repeats=2, cooldown=0, diagnostics="disabled", development_toolchain=False)
        executable = self.folder / "fixture"
        executable.write_bytes(b"fixture only")
        environment = dict(commit="a"*40, workingTreeDirty=False, hostOSBuild="A", architecture="arm64",
                           configuration="release")
        calls = []
        variant = None
        duplicate = str(uuid.uuid4())

        def launch(argv, **kwargs):
            self.assertEqual(argv[:2], [str(executable), "--sustained"])
            calls.append(argv[2])
            raw = replay()
            raw["host"]["runnerEnvironmentSHA256"] = kwargs["env"]["HDXL_SUSTAINED_ENVIRONMENT_SHA256"]
            if argv[2] == "idle":
                raw["plan"].update(source="idle", tier="none")
                del raw["queue"], raw["profileID"]
                raw["preparedBytes"] = 0
                raw["series"].update(lanes={}, blocks=0, frames=0, sizes=[], processingNS=[], cppsAgeNS=[])
                for row in raw["series"]["readings"]:
                    del row["depth"]
                    row.update(ageCount=0, processingCount=0, chunks=0)
            if variant == "revision":
                raw["host"]["revision"] = "b"*40
            if variant == "duplicate":
                raw["trialID"] = duplicate
            sustained.write(Path(argv[-1]), raw)
            return SimpleNamespace(returncode=int(variant == "exit"))

        with (patch.object(sustained, "HOST", executable), patch.object(sustained, "ROOT", self.folder.resolve()),
              patch.object(sustained.ci, "environment", return_value=environment),
              patch.object(sustained.ci, "validate_environment") as validate,
              patch.object(sustained.command, "run", side_effect=launch),
              redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO())):
            validate.side_effect = RuntimeError("wrong compiler")
            with self.assertRaises(RuntimeError):
                sustained.run(args)
            validate.side_effect = None
            self.assertEqual(sustained.run(args), 0)
            self.assertEqual(calls, ["idle", "idle", "replay", "replay"])
            output = json.loads((self.folder / args.output / "summary.json").read_text())
            self.assertEqual(output["variation"]["cpps"]["processingP95NS"]["sampleSD"], 0)
            with self.assertRaises(FileExistsError):
                sustained.run(args)
            for variant, message in [("revision", "Mismatched runner"), ("duplicate", "Mismatched executable"),
                                     ("exit", "Unexpected exit status")]:
                args.output = Path(".build") / variant
                with self.assertRaisesRegex(ValueError, message):
                    sustained.run(args)
                self.assertFalse((self.folder / args.output / "summary.json").exists())

    def test_runner_rejects_wrong_output_before_writing(self):
        (self.folder / ".build").mkdir()
        (self.folder / ".build/link").symlink_to(self.folder, target_is_directory=True)
        with patch.object(sustained, "ROOT", self.folder.resolve()):
            for path in ("out", "Sources/out", ".build/../out", ".build/link/out", str(self.folder / ".build/out")):
                with self.assertRaises(ValueError):
                    sustained.require_output(Path(path))
        self.assertFalse((self.folder / "out").exists())

    def test_signed_host_demands_every_xctest(self):
        log = "".join(f"Test Case '-[MacOSCaptureHostTests.SustainedProbeTests {name}]' {status}\n"
                      for name in ("testPacedReplayAndCancellationWithoutMicrophone", "testSustainedMetricRegion",
                                   "testSustainedProfilesAndOverflow")
                      for status in ("started.", "passed (0.2 seconds)."))
        self.assertEqual(len(host.sustained_tests(log)), 3)
        extra = "Test Case '-[MacOSCaptureHostTests.SustainedProbeTests other]' skipped (0.01 seconds).\n"
        for bad in ("", log+log, log.replace("passed", "skipped", 1), log+extra, log+extra.replace("skipped","failed")):
            with self.assertRaises(ValueError):
                host.sustained_tests(bad)

    def test_prepare_cannot_place_context_in_a_source_tree(self):
        sustained.write(self.raw, replay())
        (self.folder / ".build").mkdir()
        with (patch.object(sustained, "ROOT", self.folder.resolve()),
              patch.object(sys, "argv", ["sustained", "prepare", str(self.raw), "Sources/injected.json"])):
            with self.assertRaisesRegex(ValueError, ".build"):
                sustained.main()
            sys.argv[-1] = ".build/context.json"
            self.assertEqual(sustained.main(), 0)
        self.assertTrue((self.folder / ".build/context.json").is_file())


if __name__ == "__main__":
    unittest.main()
