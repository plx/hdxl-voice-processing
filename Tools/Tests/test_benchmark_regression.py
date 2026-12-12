"""Exercise fail-closed decisions independently of SwiftPM process execution."""
import copy
import gzip
import json
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from Performance import availability, command, histograms, regression as gate


def distributions(raw, *args):
    return gate.distributions(histograms.series(raw["results"]), *args)


def fixture(mode, *, allocation=0, probe=2):
    rows, exported = [], []
    cases = [gate.benchmark.SMOKE] + ([gate.benchmark.PROBE] if mode == "allocation" else [])
    metrics = {"wallClock", "cpuTotal"} if mode == "timing" else {"wallClock", *gate.COUNTERS}
    for name in cases:
        measurements = []
        for metric in metrics:
            value = 12 if metric not in gate.COUNTERS else probe if name == gate.benchmark.PROBE else allocation
            counts = [0] * 16
            counts[value] = 100
            histogram = dict(_totalCount=100, minNonZeroValue=value, maxValue=value, counts=counts,
                             subBucketHalfCountMagnitude=4, unitMagnitude=0)
            measurements.append(dict(warmupIterations=3, scalingFactor=1, metric={metric: {}},
                                     timeUnits="nanoseconds", statistics=dict(histogram=histogram)))
            exported.append(dict(name=f"{name} - {gate.METRICS[metric]}", value=value,
                                 unit="#" if metric in gate.COUNTERS else "ns"))
        rows.extend([dict(name=name, target="VoiceDSPBenchmarks"), measurements])
    return dict(results=rows), exported


def sequence(pairs, execution="informational"):
    state = dict(thermalState="nominal", lowPowerMode=False, powerSource="AC Power",
                 logicalProcessors=10, loadAverage=[1, 1, 1])
    commits = dict(base="a" * 40, head="b" * 40)
    session = dict(commits=commits, execution=execution, repeats=pairs, order=gate.plan(pairs))
    samples = {}
    for row in session["order"]:
        mode = row["mode"]
        identity = dict(instrumentation=mode, host={"swift": "6.4"}, machine={}, framework={}, catalog={},
                        flags=["release"], allocator="disabled" if mode == "timing" else "diagnostic")
        data = distributions(*fixture(mode), mode)
        samples[row["name"]] = dict(identity=identity, distributions=data, capture=row["name"],
                                    commit=commits[row["revision"]], states=[state.copy(), state.copy()])
    return session, samples


def release_module(name):
    library = name == "HDXLVoiceProcessing"
    target = dict(SWIFT_VERSION="6")
    if not library:
        target["OTHER_SWIFT_FLAGS"] = ["$(inherited)", "-Xfrontend", name + "_main"]
    return dict(module=name, targetGUID="PACKAGE-TARGET:" + name,
                project=name if library else "VoiceBenchmarks", targetSettings=target,
                projectSettings=dict(SWIFT_OPTIMIZATION_LEVEL="-Owholemodule", OTHER_SWIFT_FLAGS=["$(inherited)"]))


def science_rows():
    rows = []
    value = dict(available=1, unavailable=0, fingerprint=42, statusCounts={"available": 1}, sum=3.5)
    for case in sorted(gate.voice.CASES):
        name = case.removeprefix("VoiceSuite.Run.")
        kind, op, _ = name.split(".")
        profile = "cpps" if kind == "phase" else op
        recipe = dict(composition=profile, schedule={"cpps": {"rate": 16000}},
                      scheduleIdentity=dict(sha256="a" * 64), rollingCPPS=dict(measurement={"window": 1}))
        row = dict(name=name, recipe=recipe, results=[], fixture=dict(
            name=gate.voice.FIXTURE, pcmSHA256="f" * 64, sampleRate=16000, sampleCount=8000))
        if kind == "phase":
            row.update(measurementBoundary="one operation", phase=dict(phase=op, measuredOutputs=value.copy()))
        else:
            if profile in ("full", "separateSpectra"):
                recipe["extensions"] = {"harmonics": {"order": 10}}
            for _ in range(2 if kind == "pair" else 1):
                row["results"].append(dict(analyzedSamples=8000, epochs=1,
                                           lanes={k: value.copy() for k in gate.voice.LANES[profile]}))
        rows.append(row)
    return rows


class RegressionTests(unittest.TestCase):
    def setUp(self):
        self.policy = gate.limits(gate.read(gate.POLICY))

    def test_replay_requires_an_identical_prior_decision(self):
        decision = dict(status="passed", timing="informational")
        with tempfile.TemporaryDirectory() as directory, patch.object(gate, "compute", return_value=decision):
            folder = Path(directory)
            with self.assertRaisesRegex(ValueError, "original"):
                gate.replay(folder)
            original = folder / "comparison.json"
            gate.write(original, dict(status="passed"))
            with self.assertRaisesRegex(ValueError, "original"):
                gate.replay(folder)
            original.unlink()
            gate.write(original, decision)
            self.assertEqual(gate.replay(folder), decision)

    def test_tolerance_is_inclusive_even_at_a_decimal_boundary(self):
        for value, pct in ((1100, 10), (1150, 15), (1200, 20), (1101, 10.1)):
            at_limit = gate.estimate([1000] * 2, [value] * 2, pct, self.policy)
            self.assertEqual(at_limit["medianChangePercent"], pct)
            self.assertFalse(at_limit["exceedsTolerance"])
            self.assertTrue(gate.estimate([1000] * 2, [value, value + 1], pct, self.policy)["exceedsTolerance"])

    def test_portable_capture_contains_only_observations_and_host_summary(self):
        raw, exported = fixture("timing")
        name = "timing-capture-" + "a" * 32
        raw.update(baselineName=name, machine=dict(processorType="arm64", memory=16, processors=8,
                                                  hostname="private", kernelVersion="private"))
        observation = raw["results"][1][0]
        observation["statistics"]["histogram"]["unrelated"] = "private"
        observation["unrelated"] = "private"
        with tempfile.TemporaryDirectory() as directory:
            tree = Path(directory)
            public = tree / "evidence"
            public.mkdir()
            checksum = histograms.publish(raw, public, tree=tree)
            path, = public.iterdir()
            self.assertEqual((path.name, gate.sha(path)), ("histograms.json", checksum))
            evidence = gate.read(path)
            self.assertEqual(set(evidence), {"schemaVersion", "capture", "host", "series", "sourceResultsSHA256"})
            self.assertNotIn("private", path.read_text())
            self.assertEqual(gate.distributions(evidence["series"], exported, "timing"),
                             distributions(raw, exported, "timing"))
            local = gate.read(histograms.private_path(tree, name))
            self.assertEqual(local["machine"]["hostname"], "<host>")
            self.assertEqual(gate.digest(local["results"]), evidence["sourceResultsSHA256"])

    def test_smoke_schema_requires_the_toolchain_policy(self):
        schema = gate.read(gate.ROOT / "Configuration/benchmark-environment-v1.schema.json")
        self.assertEqual(schema["if"], {"required": ["framesPerSmokeIteration"]})
        self.assertIn("toolchainPolicy", schema["then"]["required"])
        self.assertEqual(set(schema["properties"]["toolchainPolicy"]["enum"]), {"development", "pinned"})

    def test_every_single_positive_counter_in_the_prepared_batch_fails(self):
        session, samples = sequence(2)
        self.assertEqual(gate.decision(session, samples, self.policy)["status"], "passed")
        for metric in gate.COUNTERS:
            changed = copy.deepcopy(samples)
            changed["allocation-00-head"]["distributions"][gate.benchmark.SMOKE][metric]["maximum"] = 1
            result = gate.decision(session, changed, self.policy)
            self.assertEqual(result["status"], "failed")
            self.assertFalse(result["invariantViolations"][0]["repeated"])

    def test_raw_histogram_bounds_counts_warmup_and_active_controls(self):
        raw, exported = fixture("allocation")
        with self.assertRaises(ValueError):
            distributions(*fixture("allocation", probe=0), "allocation")
        for change in (dict(warmupIterations=2), dict(scalingFactor=2), dict(metric={"other": {}})):
            changed = copy.deepcopy(raw)
            changed["results"][1][0].update(change)
            with self.subTest(change=change), self.assertRaises(ValueError):
                distributions(changed, exported, "allocation")
        wrong = copy.deepcopy(exported)
        wrong[0]["value"] += 1
        with self.assertRaises(ValueError):
            distributions(raw, wrong, "allocation")
        histogram = raw["results"][3][0]["statistics"]["histogram"]
        histogram["counts"][0] += 1
        with self.assertRaises(ValueError):
            distributions(raw, exported, "allocation")

    def test_count_export_units_do_not_change_raw_allocation_bounds(self):
        raw, exported = fixture("allocation")
        measurement = next(m for m in raw["results"][1] if "mallocBytesCount" in m["metric"])
        # A histogram bucket containing exactly 8,224,000 bytes, exported as 8,224 K.
        count = 8224000
        index = count >> 7
        measurement["statistics"]["histogram"].update(
            minNonZeroValue=count, maxValue=count, unitMagnitude=7,
            subBucketHalfCountMagnitude=16, counts=[0] * index + [100])
        measurement["timeUnits"] = "microseconds"
        row = next(r for r in exported if r["name"] == "Smoke.GainEnergy - Malloc (bytes total)")
        row.update(value=8224, unit="K")
        data = distributions(raw, exported, "allocation")
        self.assertEqual(data[gate.benchmark.SMOKE]["mallocBytesCount"]["maximum"], count)
        row["unit"] = "#"
        with self.assertRaisesRegex(ValueError, "disagrees"):
            distributions(raw, exported, "allocation")

    def test_stale_or_overlapping_captures_are_unavailable(self):
        start = gate.datetime.datetime.fromisoformat("2026-12-01T00:00:00Z")
        sample = dict(recordedAtUTC="2026-12-01T00:00:01Z",
                      states=[{"atUTC": f"2026-12-01T00:00:0{n}Z"} for n in (2, 3)])
        end = gate.check_order(start, sample)
        with self.assertRaisesRegex(ValueError, "UTC"):
            gate.check_order(start.replace(tzinfo=None), sample)
        with self.assertRaisesRegex(ValueError, "Stale"):
            gate.check_order(end, sample)
        sample["states"].reverse()
        with self.assertRaisesRegex(ValueError, "reordered"):
            gate.check_order(start, sample)

    def test_incompatible_environments_and_repeated_captures_are_errors(self):
        session, samples = sequence(2)
        for key in ("machine", "host", "allocator", "framework", "catalog", "flags", "instrumentation"):
            changed = copy.deepcopy(samples)
            changed["timing-00-head"]["identity"][key] = "different"
            with self.subTest(key=key), self.assertRaisesRegex(ValueError, "Incompatible"):
                gate.decision(session, changed, self.policy)
        samples["timing-01-head"]["capture"] = samples["timing-00-head"]["capture"]
        with self.assertRaisesRegex(ValueError, "duplicated"):
            gate.decision(session, samples, self.policy)

    def test_controlled_slowdown_fails_only_with_approval_and_stable_repeats(self):
        session, samples = sequence(10)
        for key, sample in samples.items():
            if key.startswith("timing") and key.endswith("head"):
                for metric in sample["distributions"][gate.benchmark.SMOKE].values():
                    metric.update(p50=30, p95=30, p99=30, maximum=30)
        report = gate.decision(session, samples, self.policy)
        self.assertEqual((report["status"], report["timing"]), ("passed", "informational"))
        self.assertEqual(len(report["timingSignals"]), 6)
        session["execution"] = "controlled"
        self.assertEqual(gate.decision(session, samples, self.policy)["status"], "unavailable")
        self.policy["controlledApproval"] = dict(
            baseCommit=session["commits"]["base"], identitySHA256=report["identitySHA256"], approvedBy="fixture",
            rulesSHA256=report["rulesSHA256"],
            reviewURL="https://github.com/plx/hdxl-voice-processing/pull/123", changeReason="test fixture",
            approvedAtUTC="2026-12-01T10:00:00Z", noiseStudySHA256="3" * 64)
        report = gate.decision(session, samples, self.policy)
        self.assertEqual((report["status"], report["timing"]), ("failed", "enforced"))
        for change in (dict(lowPowerMode=True), dict(thermalState="unavailable"), dict(powerSource="Battery Power"),
                       dict(loadAverage=[8, 7, 6])):
            for name in ("timing-01-base", "allocation-09-head"):
                changed = copy.deepcopy(samples)
                changed[name]["states"][1].update(change)
                with self.subTest(change=change, name=name):
                    self.assertEqual(gate.decision(session, changed, self.policy)["status"], "unavailable")
        for change in (dict(samples=99), dict(p99=60)):
            changed = copy.deepcopy(samples)
            changed["timing-04-head"]["distributions"][gate.benchmark.SMOKE]["wallClock"].update(change)
            with self.subTest(change=change):
                self.assertEqual(gate.decision(session, changed, self.policy)["status"], "unavailable")
        self.assertEqual(gate.decision(*sequence(2, "controlled"), self.policy)["status"], "unavailable")
        self.policy["controlledApproval"]["baseCommit"] = "c" * 40
        self.assertEqual(gate.decision(session, samples, self.policy)["status"], "unavailable")

    def test_counterbalance_and_no_vacuous_comparisons(self):
        self.assertEqual([r["revision"] for r in gate.plan(2)], ["base", "head", "head", "base"] * 2)
        for value in (0, 1, 3, True, 42):
            with self.assertRaises(ValueError):
                gate.plan(value)
        for field in ("maximumPerBatch", "relativeIncreasePercent"):
            with self.assertRaises(ValueError):
                gate.limits({**self.policy, field: {}})

    def test_bad_policy_shapes_return_an_unavailable_receipt(self):
        malformed = [[], {**self.policy, "relativeIncreasePercent": dict(wallClock=[], cpuTotal={})}]
        malformed.extend({**self.policy, key: []} for key in
                         ("maximumPerBatch", "relativeIncreasePercent", "preparedVoicePhases", "controlledApproval"))
        for policy in malformed:
            with (self.subTest(policy=policy), tempfile.TemporaryDirectory() as directory, patch("builtins.print"),
                  patch.dict(os.environ, GITHUB_STEP_SUMMARY="")):
                root = Path(directory)
                self.assertEqual(gate.report(root, lambda: gate.limits(policy)), 2)
                self.assertEqual(gate.read(root / "comparison.json")["status"], "unavailable")

    def test_comparison_requires_real_tables_for_both_captures_and_each_case(self):
        def table(*values):
            return "│" + "│".join(values) + "│"

        def row(label, samples):
            return table(label, *(["5"] * 7), str(samples))

        message = "\n".join(["Comparing results between 'base' and 'head'", "Smoke.GainEnergy metrics",
                             table("Time (wall clock) (ns) *", "p0", "p25", "p50", "p75", "p90", "p99", "p100", "Samples"),
                             row("base", 100), row("head", 100), row("Δ", 0), row("Improvement %", 0)])
        names = ["base", "head"]
        samples = [{gate.benchmark.SMOKE: {"wallClock": {"samples": 100}}}] * 2
        gate.verify_comparison(message, names, samples)
        for bad in ("Build complete!", message.replace("'head'", "'previous'"), message.replace("GainEnergy", "other"),
                    message.replace(row("head", 100), row("head", 50)), message.replace(row("base", 100), ""),
                    message.replace("Time (wall clock)", "Retains"), message + "\n" + message):
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                gate.verify_comparison(bad, names, samples)

    def test_release_settings_reject_missing_or_duplicate_modules_and_inconsistent_dynamic_variants(self):
        name = "VoiceDSPBenchmarks"
        lib, target = release_module("HDXLVoiceProcessing"), release_module(name)
        dynamic = dict(lib, targetGUID=lib["targetGUID"] + "-ABCD-dynamic")
        settings = dict(status="recorded", source="SwiftPM Release PIF settings", modules=[lib, target])
        canonical = gate.release_settings(settings, name)
        self.assertEqual(len(canonical), 2)
        self.assertEqual(gate.release_settings(dict(settings, modules=[lib, dynamic, target]), name), canonical)
        for rows in ([lib], [lib, target, lib], [lib, target, target], [dict(module=lib["module"]), target],
                     [lib, dict(target, projectSettings={})], [dict(lib, targetSettings={}), target],
                     [lib, target, dynamic, dynamic], [lib, target, dict(dynamic, targetSettings={"SWIFT_VERSION": "6.0"})],
                     [lib, dict(target, projectSettings=dict(target["projectSettings"], SWIFT_OPTIMIZATION_LEVEL="-Onone"))]):
            with self.subTest(rows=rows), self.assertRaises(ValueError):
                gate.release_settings(dict(settings, modules=rows), name)

    def test_framework_threshold_exit_and_log_must_agree(self):
        for verdict, code in (("BETTER than", 4), ("WORSE than", 2), ("WITHIN", 0)):
            message = f"New baseline 'new' is {verdict} the 'old' baseline thresholds."
            self.assertEqual(gate.check_result(message, ["old", "new"], code), verdict.split()[0])
            with self.assertRaises(ValueError):
                gate.check_result(message, ["new", "old"], code)
            with self.assertRaises(ValueError):
                gate.check_result(message, ["old", "new"], 0 if code else 1)
        for code in (0, 1, 2, 4):
            with self.assertRaises(ValueError):
                gate.check_result("Build failed before measurement", ["old", "new"], code)

    def test_unavailable_build_and_changed_receipt_cannot_pass(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory)
            gate.write(path / "result.json", dict(status="failed"))
            with self.assertRaisesRegex(ValueError, "No complete"):
                gate.sample(path, "timing", "a" * 40, "development")
            gate.write(path / "session.json", {})
            gate.write(path / "checksums.json", gate.checksums(path))
            (path / "result.json").write_text("{}")
            with self.assertRaisesRegex(ValueError, "Changed evidence"):
                gate.replay(path)


class SavedReceiptTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = Path(folder.name)

    def save(self, name, document):
        path = self.folder / name
        path.write_text(json.dumps(document))
        return gate.sha(path)

    def bind(self, result, files):
        manifest = dict(schemaVersion=1, mode="timing", operations=[{"id": gate.benchmark.SMOKE}])
        for field, name in files.items():
            manifest[field] = name
            manifest[field + "SHA256"] = gate.sha(self.folder / name)
        result["workloadManifestSHA256"] = self.save("workload-manifest.json", manifest)
        self.save("result.json", result)

    def test_smoke_receipt_requires_true_linkage_and_the_optimized_result(self):
        commit = "a" * 40
        catalog = gate.benchmark.catalog()
        resolved = gate.ROOT / "Benchmarks/Package.resolved"
        (self.folder / "resolution.json").write_bytes(resolved.read_bytes())
        name = "timing-capture-" + "a" * 32
        raw, export = fixture("timing")
        raw.update(baselineName=name, machine=dict(processorType="arm64", memory=16, processors=8,
                                                  hostname="private", kernelVersion="example"))
        histograms.publish(raw, self.folder)
        self.save("Current_run.json", export)
        self.save("environment.json", dict(
            commit=commit, workingTreeDirty=False, mode="timing", configuration="release",
            execution="host benchmark", measurementMode="timing", frameworkScalingFactor=1,
            toolchainPolicy="development", assessment=dict(state="unscreened"), externalProfiler="unobserved",
            swiftPMArguments=["--package-path", "<checkout>/Benchmarks", "--scratch-path", "<checkout>/.build/timing",
                              "--force-resolved-versions", "-c", "release"], framesPerSmokeIteration=1000,
            samplesPerFrame=1024, architecture="arm64", hardwareModel="fixture", hostOS="27.0", hostOSBuild="A",
            xcode="fixture", swift="fixture", python="3.14.8", sdks={}, runnerImage={}, allocatorBackend="disabled",
            packageResolvedSHA256=gate.sha(resolved), recordedAtUTC="2026-12-01T01:00:00Z"))
        probe = dict(schemaVersion=1, mode="timing", encoding="float64", layout="interleaved", channelCount=1,
                     sampleRate=48000, framesPerBatch=1000, samplesPerFrame=1024, outputChanged=True,
                     outputChecksum="b60cf45de1595748", energy=86.15017700195312,
                     workload="benchmark-only gain 0.5 and energy / 1024 Float64 samples")
        self.save("workload.json", probe)
        files = dict(caseFile="workload.json", environmentFile="environment.json", exportFile="Current_run.json")
        state = dict(logicalProcessors=8, loadAverage=[1, 1, 1], thermalState="nominal",
                     lowPowerMode=False, powerSource="AC Power")
        modules = [release_module(target) for target in ("HDXLVoiceProcessing", "VoiceDSPBenchmarks")]
        binary = dict(allocatorLinkVerified=True, compilation=dict(
            status="recorded", source="SwiftPM Release PIF settings", modules=modules))
        result = dict(status="passed", mode="timing", operation="run", export="Current_run.json", binary=binary,
                      before=dict(state, atUTC="2026-12-01T01:00:01Z"), after=dict(state, atUTC="2026-12-01T01:00:02Z"),
                      catalog=catalog, capturedBaseline=name, capturedResultSHA256=gate.digest(raw["results"]),
                      histogramsSHA256=gate.sha(self.folder / "histograms.json"),
                      frameworkManifest=gate.read(gate.ROOT / "Configuration/benchmark.json")["framework"])
        self.bind(result, files)
        self.assertEqual(gate.sample(self.folder, "timing", commit, "development")["capture"], name)
        for value in (False, "false", "true", 1):
            self.save("result.json", dict(result, binary=dict(binary, allocatorLinkVerified=value)))
            with self.subTest(value=value), self.assertRaisesRegex(ValueError, "Unconfirmed"):
                gate.sample(self.folder, "timing", commit, "development")
        self.save("workload.json", dict(probe, outputChecksum="0" * 16))
        self.bind(result, files)
        with self.assertRaisesRegex(ValueError, "checksum"):
            gate.sample(self.folder, "timing", commit, "development")

    def test_voice_digest_and_utc_order_are_checked_on_disk(self):
        capture = "spectral-" + "1" * 32
        self.save("histograms.json", dict(capture=capture))
        self.save("workloads.json", science_rows())
        self.save("p99.json", {})
        self.save("distributions.json", {})
        result = dict(status="passed", rawBaselineSHA256="a" * 64)
        files = dict(caseFile="workloads.json", environmentFile="environment.json", exportFile="p99.json",
                     distributionFile="distributions.json")
        acquisition = dict(capture=capture, archiveSHA256="a" * 64,
                           before=dict(atUTC="2026-12-01T01:00:00.500000+00:00"),
                           after=dict(atUTC="2026-12-01T01:00:02Z"))
        env = dict(recordedAtUTC="2026-12-01T01:00:01Z")
        self.save("acquisition.json", acquisition)
        self.save("environment.json", env)
        self.bind(result, files)
        raw, _, _ = gate.voice.evidence(self.folder, result, env, "timing", gate.read, gate.digest)
        self.assertEqual(raw["capture"], capture)
        for key in ("recipe", "results", "phase", "measurementBoundary"):
            records = science_rows()
            next(row for row in records if key in row).pop(key)
            self.save("workloads.json", records)
            self.bind(result, files)
            with self.subTest(key=key), self.assertRaisesRegex(ValueError, "scientific|phase"):
                gate.voice.evidence(self.folder, result, env, "timing", gate.read, gate.digest)
        self.save("workloads.json", science_rows())
        for stamp, digest in (("2026-12-01T01:00:00Z", "a"), ("2026-12-01T01:00:01+01:00", "a"),
                              ("2026-12-01T01:00:01", "a"), ("2026-12-01T01:00:01Z", "b")):
            self.save("acquisition.json", dict(acquisition, archiveSHA256=digest * 64))
            self.save("environment.json", dict(recordedAtUTC=stamp))
            self.bind(result, files)
            with self.subTest(stamp=stamp, digest=digest), self.assertRaisesRegex(ValueError, "Unbound voice"):
                gate.sample(self.folder, "timing", "a" * 40, "development", "voice")

    def test_smoke_rejects_a_stale_allocation_capture_on_the_same_revision_and_host(self):
        session, samples = sequence(2)
        timing, allocation = (samples[m + "-00-base"] for m in gate.MODES)

        def stamp(sample, second):
            sample["recordedAtUTC"] = f"2026-12-01T00:00:{second:02d}Z"
            for i, state in enumerate(sample["states"], start=1):
                state["atUTC"] = f"2026-12-01T00:00:{second+i:02d}Z"

        stamp(timing, 0)
        stamp(allocation, 3)
        with (patch.object(gate.ci, "capture", return_value=session["commits"]["base"]),
              patch.object(gate, "sample", side_effect=[timing, allocation, timing, allocation])):
            self.assertEqual(gate.smoke(self.folder)["status"], "passed")
            stamp(timing, 6)
            with self.assertRaisesRegex(ValueError, "Stale"):
                gate.smoke(self.folder)


class AcquisitionFailureTests(unittest.TestCase):
    def test_missing_empty_truncated_or_changed_gzip_cannot_be_labeled_validated(self):
        with (tempfile.TemporaryDirectory() as directory,
              patch.dict(os.environ, GITHUB_STEP_SUMMARY=str(Path(directory) / "summary"))):
            folder = Path(directory)
            path = folder / "raw-baseline.json.gz"
            raw = dict(baselineName="sample", machine=dict(hostname="<host>"), **fixture("timing")[0])
            valid = gzip.compress(json.dumps(raw).encode())
            for data in (b"", valid[:-4], gzip.compress(b""), gzip.compress(b"{}"),
                         gzip.compress(json.dumps(dict(raw, results=[])).encode())):
                path.write_bytes(data)
                result = dict(mode="timing", status="passed")
                with self.assertRaises(ValueError):
                    availability.observations(folder, result, "sample")
                availability.annotate(folder, result, "HNR")
                self.assertEqual((result["status"], result["measurementAvailability"]), ("failed", "unavailable"))
            path.write_bytes(valid)
            result = dict(mode="timing", status="passed")
            self.assertEqual(availability.observations(folder, result, "sample"), raw)
            original = result["rawBaselineSHA256"]
            availability.annotate(folder, result, "HNR")
            self.assertEqual(result["measurementAvailability"], "validated")
            path.write_bytes(valid[:-4])
            availability.annotate(folder, result, "HNR")
            self.assertEqual((result["status"], result["measurementAvailability"]), ("failed", "unavailable"))
            self.assertEqual(result["rawBaselineSHA256"], original)
            self.assertNotEqual(result["unverifiedArchiveSHA256"], original)

    def test_process_diagnostics_are_bounded_and_redacted(self):
        with tempfile.TemporaryDirectory() as directory:
            folder = Path(directory)
            log = folder / "output.log"
            result = command.run([sys.executable, "-c", "import sys; print(sys.argv[1]); sys.exit(2)", str(gate.ROOT)],
                                 cwd=folder, timeout=10, log=log, check=False)
            self.assertEqual(result.returncode, 2)
            self.assertEqual(log.read_text().strip(), "<checkout>")
            with self.assertRaisesRegex(ValueError, "16 bytes"):
                command.run([sys.executable, "-c", "print('a'*100)"], cwd=folder, timeout=10,
                            budget=16, log=folder / "limited.log")
            self.assertEqual((folder / "limited.log").read_text(), "a" * 16)
            with patch.object(command.os, "killpg", wraps=command.os.killpg) as terminate:
                with self.assertRaises(TimeoutError):
                    command.run([sys.executable, "-c", "import time; time.sleep(5)"], cwd=folder, timeout=0.1)
                terminate.assert_called_once()

    def test_limit_failure_survives_a_group_cleanup_error_after_producer_exit(self):
        with tempfile.TemporaryDirectory() as directory:
            folder = Path(directory)
            original = command.subprocess.Popen.wait

            def after_exit(process, *args, **kwargs):
                original(process, timeout=10)
                return original(process, *args, **kwargs)

            with (patch.object(command.os, "killpg", side_effect=PermissionError("already exited")),
                  patch.object(command.subprocess.Popen, "wait", after_exit)):
                with self.assertRaisesRegex(ValueError, "16 bytes") as error:
                    command.run([sys.executable, "-c", "print('a'*100)"], cwd=folder, timeout=10,
                                budget=16, log=folder / "limited.log")
            self.assertIn("already exited", error.exception.__notes__[0])
            self.assertEqual((folder / "limited.log").read_text(), "a" * 16)

    def test_unfinished_command_keeps_cleanup_failure_visible(self):
        with tempfile.TemporaryDirectory() as directory:
            with patch.object(command.os, "killpg", side_effect=PermissionError("still running")):
                with self.assertRaisesRegex(PermissionError, "still running"):
                    command.run([sys.executable, "-c", "import time; time.sleep(10)"],
                                cwd=directory, timeout=0.1)

    def test_unmeasured_build_cannot_masquerade_as_a_zero_or_a_regression(self):
        from Performance.availability import annotate

        with tempfile.TemporaryDirectory() as directory:
            folder = Path(directory)
            log = folder / "summary"
            with patch.dict(os.environ, GITHUB_STEP_SUMMARY=str(log)):
                build = dict(mode="timing", status="failed", error="No workload executable")
                annotate(folder, build, "HNR")
                self.assertEqual(build["measurementAvailability"], "unavailable")
                self.assertNotIn("rawBaselineSHA256", build)
                empty = dict(mode="timing", status="passed")
                annotate(folder, empty, "Jitter")
                self.assertEqual(empty["status"], "failed")
                raw = dict(baselineName="test", machine=dict(hostname="<host>"), **fixture("allocation", allocation=1)[0])
                (folder / "raw-baseline.json.gz").write_bytes(gzip.compress(json.dumps(raw).encode()))
                observed = dict(mode="allocation", status="failed", error="Nonzero maximum")
                availability.observations(folder, observed, "test")
                annotate(folder, observed, "Transport")
                self.assertEqual(observed["measurementAvailability"], "rejected")
                self.assertEqual(len(observed["rawBaselineSHA256"]), 64)
                self.assertIn("unavailable", log.read_text())
                self.assertIn("rejected", log.read_text())


class VoicePairTests(unittest.TestCase):
    def test_each_worker_and_phase_requires_a_complete_measurement(self):
        for name, action in (("single.core", lambda r: r["results"][0]["lanes"].pop("yin")),
                             ("single.full", lambda r: r["recipe"].pop("extensions")),
                             ("pair.full", lambda r: r["results"].pop()),
                             ("single.cpps", lambda r: r["recipe"].pop("scheduleIdentity")),
                             ("phase.warmHop", lambda r: r["phase"].pop("measuredOutputs")),
                             ("phase.coldSetup", lambda r: r["phase"]["measuredOutputs"].update(available=0))):
            record = next(r for r in science_rows() if r["name"].startswith(name + "."))
            action(record)
            with self.subTest(name=name), self.assertRaises(ValueError):
                gate.voice.validate_science(record)

    def test_real_worker_case_set_and_prepared_counts(self):
        session, samples = sequence(2)
        session["suite"] = "voice"
        policy = gate.limits(gate.read(gate.POLICY))
        for sample in samples.values():
            sample["identity"]["workload"] = "shared typed results"
            mode = sample["identity"]["instrumentation"]
            raw, export = fixture(mode)
            production, p99 = [], {}
            cases = sorted(gate.voice.CASES)
            if mode == "allocation":
                cases.append(gate.voice.CONTROL)
            for case in cases:
                original = raw["results"][3 if case == gate.voice.CONTROL else 1]
                metrics = copy.deepcopy(original)
                for m in metrics:
                    m["warmupIterations"] = 1
                    histogram = m["statistics"]["histogram"]
                    histogram["_totalCount"] = 10
                    value = histogram["maxValue"]
                    histogram["counts"][value] = 10
                    metric, = m["metric"]
                    p99[f"{case} - {gate.METRICS[metric]}"] = value
                production.extend([dict(name=case, target=gate.voice.TARGET), metrics])
            raw = dict(results=production)
            data = distributions(raw, p99, mode, "voice")
            sample["distributions"] = data
            with self.assertRaises(ValueError):
                distributions(dict(results=production[:-2]), p99, mode, "voice")
        table = samples["allocation-00-head"]["distributions"]
        table["VoiceSuite.Run.pair.full.filtered-harmonics"]["mallocCountTotal"]["maximum"] = 5000
        table["VoiceSuite.Run.phase.warmHop.filtered-harmonics"]["retainCount"]["maximum"] = 38
        report = gate.decision(session, samples, policy)
        self.assertEqual((report["status"], len(report["timingComparisons"])), ("passed", 66))
        self.assertEqual(len(report["processCounters"]), 66)
        table["VoiceSuite.Run.phase.warmHop.filtered-harmonics"]["mallocCountTotal"]["maximum"] = 1
        report = gate.decision(session, samples, policy)
        self.assertEqual(report["status"], "failed")
        self.assertEqual(report["invariantViolations"][0]["case"], "VoiceSuite.Run.phase.warmHop.filtered-harmonics")
        for name, sample in samples.items():
            if name.startswith("timing"):
                sample["identity"]["workload"] = "different"
        with self.assertRaisesRegex(ValueError, "scientific results"):
            gate.decision(session, samples, policy)
