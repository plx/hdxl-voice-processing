"""Mutation checks for the PCM evidence reader, independent of a Swift toolchain."""
import base64
from copy import deepcopy
import json
from pathlib import Path
import struct
import subprocess
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

TOOLS = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(TOOLS))
from Equivalence import compare, inputs, platforms, receipts, regressions
from Equivalence.worker import Worker
from AlgorithmSuite.replay import lane_digest


class AlgorithmEquivalenceTests(unittest.TestCase):
    @staticmethod
    def inventory(state="Booted", *, device="owned", runtime="iOS-27", model="test-phone", available=True):
        entry = dict(udid=device, state=state, deviceTypeIdentifier=model, isAvailable=available)
        return json.dumps(dict(devices={runtime: [entry]}))

    def test_simulator_can_reboot_once_before_launch_on_the_original_device(self):
        info = dict(identifier="iOS-27")
        booted, idle = self.inventory(), self.inventory("Shutdown")
        with TemporaryDirectory() as d, patch("Equivalence.worker.subprocess") as process:
            report = Path(d) / "result.json"
            process.check_output.side_effect = [booted, booted, idle, booted, idle]

            def finish(timeout):
                self.assertFalse(report.exists())
                report.write_text('{"observed":true}')
                return 0

            process.Popen.return_value.__enter__.return_value.wait.side_effect = finish
            worker = Worker("native", device="owned", simulator=info)
            report.write_text('{"stale":true}')
            self.assertEqual(worker.run(["tone"], report), {"observed": True})
            process.run.assert_not_called()
            self.assertNotIn("reboot", info)
            self.assertEqual(worker.run(["speech"], report), {"observed": True})
            self.assertEqual(info["reboot"], dict(completedLaunches=1, status="booted"))
            self.assertEqual(process.Popen.call_args.args[0],
                             ["xcrun", "simctl", "spawn", "owned", "native", "speech", report])
            with self.assertRaisesRegex(ValueError, "repeatedly"):
                worker.run(["gap"], report)
            process.run.assert_called_once_with(["xcrun", "simctl", "bootstatus", "owned", "-b"],
                                                timeout=300, check=True)
            self.assertEqual(process.Popen.call_count, 2)

    def test_inventory_timeout_can_recover_once_before_first_launch_including_initial_shutdown(self):
        info = dict(identifier="iOS-27")
        timeout = subprocess.TimeoutExpired("simctl", 60)
        with (patch("subprocess.check_output") as inventory, patch("subprocess.run") as boot,
              patch("subprocess.Popen") as launch, TemporaryDirectory() as folder):
            inventory.side_effect = [timeout, self.inventory("Shutdown"), self.inventory(), timeout]
            worker = Worker("native", device="owned", simulator=info)
            self.assertEqual(info["inventoryRetry"], dict(completedLaunches=0, status="located", timeoutSeconds=360))
            self.assertEqual([c.kwargs["timeout"] for c in inventory.call_args_list], [60, 360, 60])
            self.assertEqual(info["reboot"], dict(completedLaunches=0, status="booted"))
            boot.assert_called_once()
            with self.assertRaisesRegex(ValueError, "Repeated simulator inventory timeout"):
                worker.run(["speech"], Path(folder) / "result.json")
            self.assertEqual(inventory.call_count, 4)
            launch.assert_not_called()

    def test_inventory_recovery_fails_on_second_timeout_wrong_device_or_invalid_output(self):
        timeout = subprocess.TimeoutExpired("simctl", 60)
        for result, error in ((timeout, subprocess.TimeoutExpired), (self.inventory(device="other"), ValueError),
                              (b"truncated", ValueError)):
            with patch("subprocess.check_output", side_effect=[timeout, result]) as inventory:
                info = dict(identifier="iOS-27")
                with self.assertRaises(error):
                    Worker("native", device="owned", simulator=info)
                self.assertEqual(info["inventoryRetry"]["status"], "requested")
                self.assertEqual(inventory.call_count, 2)

    def test_simulator_cannot_substitute_a_device_or_launch_on_an_unconfirmed_destination(self):
        booted, idle = self.inventory(), self.inventory("Shutdown")
        invalid = [self.inventory(device="other"), self.inventory(runtime="other"),
                   self.inventory(available=False), self.inventory(model="other"), self.inventory("Booting")]
        cases = [[booted, state] for state in invalid] + [[booted, idle, state] for state in [*invalid, idle]]
        for states in cases:
            with TemporaryDirectory() as d, patch("Equivalence.worker.subprocess") as process:
                process.check_output.side_effect = states
                worker = Worker("native", device="owned", simulator=dict(identifier="iOS-27"))
                with self.assertRaises(ValueError):
                    worker.run(["tone"], Path(d) / "result.json")
                process.Popen.assert_not_called()

    def test_launched_failure_and_missing_evidence_are_never_retried(self):
        for code in (1, 149, 0):
            with TemporaryDirectory() as d, patch("Equivalence.worker.subprocess") as process:
                process.check_output.return_value = self.inventory()
                process.Popen.return_value.__enter__.return_value.wait.return_value = code
                info = dict(identifier="iOS-27")
                worker = Worker("native", device="owned", simulator=info)
                with self.assertRaisesRegex(ValueError, "exited" if code else "Missing"):
                    worker.run(["tone"], Path(d) / "result.json")
                self.assertNotIn("reboot", info)
                process.Popen.assert_called_once()
                process.run.assert_not_called()

    def test_governed_inputs_have_explicit_outcomes_and_exact_common_pcm(self):
        with TemporaryDirectory() as folder:
            dest = Path(folder) / "pcm"
            manifest = inputs.prepare(dest)
            by_name = {}
            for item in manifest["cases"]:
                by_name.setdefault(item["pair"], {})[item["representation"]] = item
            excluded = {r["name"]: r["reason"] for r in manifest["unavailable"]}
            catalog = json.loads((inputs.FIXTURES / "Synthetic/catalog.json").read_bytes())
            corpus = json.loads((inputs.FIXTURES / "Corpus/manifest.json").read_bytes())
            for row in [*catalog["cases"], *corpus["fixtures"]]:
                name = row["id"]
                self.assertNotEqual(name in excluded, name in by_name, name)
            self.assertEqual(excluded["empty"], "insufficientData")
            self.assertIn("missingAcquisition", excluded.values())
            self.assertEqual(by_name["short-120ms"]["float32"]["sampleCount"], 1920)
            for seed in ("noise-seed-seven", "noise-seed-zero"):
                self.assertEqual(by_name[seed]["float32"]["condition"], "aperiodic")
            self.assertEqual(by_name["inharmonic"]["float64"]["condition"], "inharmonic")
            pair = by_name["off-bin-tone"]
            def pcm(label):
                return (dest / (pair[label]["pcmSHA256"] + ".pcm")).read_bytes()
            self.assertEqual(b"".join(struct.pack("<d", x) for x, in struct.iter_unpack("<f", pcm("float32"))), pcm("widened"))
            self.assertNotEqual(pcm("widened"), pcm("float64"))

    def test_source_position_reason_and_zero_are_independent(self):
        reference = dict(values={"rms": [dict(sample=5, value=0), dict(sample=10, reason="insufficientData")]})
        self.assertEqual(compare.distribution(reference, reference, 16000)["rms"]["available"]["count"], 1)
        for change in (dict(sample=6, value=0), dict(sample=5, reason="insufficientData"), dict(sample=5, value=1e-15)):
            edited = deepcopy(reference)
            edited["values"]["rms"][0] = change
            with self.assertRaises(ValueError):
                compare.distribution(reference, edited, 16000)

    def test_rounding_preserves_fixed_positions_but_can_move_speech_and_harmonic_windows(self):
        def compare_rows(key, left, right):
            return compare.distribution(dict(values={key:left}), dict(values={key:right}),
                                        16000, different_input=True)[key]
        fixed = [dict(sample=5, value=0), dict(sample=10, reason="insufficientData")]
        shifted = [dict(sample=6, value=3), fixed[1]]
        for key in ("rms", "frame.centroid", "formant1", "ltsf", "pulses"):
            for changed in (shifted, fixed[::-1], fixed[:1]):
                with self.assertRaisesRegex(ValueError, "source index|Count differs"):
                    compare_rows(key, fixed, changed)
            changed = [dict(sample=5, reason="silence"), fixed[1]]
            self.assertIn("available -> unavailable.silence", compare_rows(key, fixed, changed))
        delta = compare_rows("speechInterval", fixed, shifted[:1])
        self.assertEqual(delta["absent -> available"]["count"], 1)
        self.assertEqual(delta["available -> absent"]["count"], 1)
        for key in ("h1h2", "correctedH1H2"):
            self.assertIn("available -> absent", compare_rows(key, fixed, shifted))
            with self.assertRaisesRegex(ValueError, "frame count"):
                compare_rows(key, fixed, shifted[:1])

    def test_spectral_receipts_reject_joint_omissions_bad_rows_and_wrong_widths(self):
        sequence = dict(rows=[dict(start=0, count=2, status="measured"),
                              dict(start=8, count=0, status="unavailable.insufficientData")],
                        values=base64.b64encode(struct.pack("<2d", 1, 0.5)).decode())
        readings = [dict(sample=0, value=1, status="measured"), dict(sample=8, reason="insufficientData")]
        digest = receipts.spectral_digest(sequence)
        report = dict(spectralRows=2, spectralVerification=dict(
            spectrogram=digest, accumulationInput=digest, longTermSpectrum=digest),
            conformance=dict(completions=[dict(sourceOffset=0),dict(sourceOffset=8)],
                             values={"spectrogram": readings, "ltas": readings},
                             spectra={"spectrogram": sequence, "ltas": deepcopy(sequence)}))
        receipts.validate_spectra(report, 2, False)
        receipts.validate_spectra(dict(report, spectralRows=4), 2, True)
        for key in ("spectrogram", "ltas"):
            for replacement in (dict(rows=[], values=""),
                                dict(sequence, rows=[dict(sequence["rows"][0], start=1), *sequence["rows"][1:]]),
                                dict(sequence, rows=[dict(sequence["rows"][0], status="noEnergy"), *sequence["rows"][1:]]),
                                dict(sequence, values=base64.b64encode(struct.pack("<2d", 1, 0.6)).decode())):
                bad = deepcopy(report)
                bad["conformance"]["spectra"][key] = replacement
                with self.assertRaises(ValueError):
                    receipts.validate_spectra(bad, 2, False)
        empty = dict(rows=[], values="")
        with self.assertRaisesRegex(ValueError, "spectral frame count"):
            compare.spectral_difference(empty, deepcopy(empty), transform_length=2)
        with self.assertRaisesRegex(ValueError, "width"):
            receipts.validate_spectra(report, 4, False)
        for field in ("rows", "bins"):
            bad = deepcopy(report)
            bad["spectralVerification"]["longTermSpectrum"] = dict(digest, **{field: 0})
            with self.assertRaisesRegex(ValueError, "digest"):
                receipts.validate_spectra(bad, 2, False)

    def test_quality_is_retained_even_when_a_scalar_does_not_move(self):
        original = dict(sample=20, value=430, quality=dict(warnings=[], confidence=0.75))
        def observed(row):
            return dict(values={"formant1":[row]}, support={}, descriptors={}, nativeUnits={},
                        candidates={}, landmarks=[], spectra={}, cycleAmplitudes=[], completions=[])
        def report(row):
            return dict(reference=dict(conformance=observed(row), perturbationCoverage=[]),
                        fixture=dict(sampleRate=16000))
        receipts.validate_quality("formant1", original)
        for quality in (dict(warnings=["lowConfidence"],confidence=0.75), dict(warnings=[]),
                        dict(warnings=[],confidence=0.7500000000000001)):
            altered = dict(original, quality=quality)
            with self.assertRaisesRegex(ValueError, "quality differs"):
                compare.precision(report(original), report(altered))
            group = compare.distribution(observed(original), observed(altered), 16000,
                                         different_input=True)["formant1"]["available"]
            self.assertEqual(group["maxAbsoluteError"], 0)
            self.assertEqual(group["qualityChanges"], [dict(sample=20,native=original["quality"],rounded=quality)])
        for invalid in (dict(value=1), dict(value=1, quality=dict(warnings=[], confidence=True)),
                        dict(value=1, quality=dict(warnings=[], confidence=1.01)),
                        dict(value=1, quality=dict(warnings=["unknown"])), dict(reason="silence", quality=dict(warnings=[]))):
            with self.assertRaises(ValueError):
                receipts.validate_quality("correctedH1H2", invalid)

    def test_rounding_retains_cycle_coverage_by_region_even_when_it_does_not_change(self):
        def report(accepted):
            def counts(stage, names):
                rejections = receipts.COMMON_REJECTIONS | receipts.REJECTION_FIELDS[stage]
                return dict({name+"Count": 0 for name in names}, rejections=dict.fromkeys(rejections, 0))

            jitter = counts("jitter", ["inputPeriod", "selectedPeriod", "acceptedPeriod", "meanPeriod",
                                        "acceptedPair", "candidatePair", "acceptedRAPNeighborhood",
                                        "candidateRAPNeighborhood", "acceptedPPQ5Neighborhood", "candidatePPQ5Neighborhood"])
            shimmer = counts("shimmer", ["inputAmplitude", "selectedAmplitude", "acceptedAmplitude",
                                         "positiveAmplitude", "zeroAmplitude", "normalizationAmplitude",
                                         "acceptedPair", "candidatePair", "acceptedAPQ3Neighborhood",
                                         "candidateAPQ3Neighborhood", "acceptedAPQ5Neighborhood", "candidateAPQ5Neighborhood",
                                         "acceptedAPQ11Neighborhood", "candidateAPQ11Neighborhood"])
            jitter.update(inputPeriodCount=21, selectedPeriodCount=21, candidatePairCount=20,
                          acceptedPeriodCount=accepted, acceptedPairCount=max(0, accepted-1))
            rows = [dict(sourceOffset=start, source={}, framing=dict(yin=dict(completeFrames=count)))
                    for start, count in ((0, 1), (2222, 0))]
            observed = dict(completions=rows, values={}, support={}, spectra={}, candidates={},
                            landmarks=[], cycleAmplitudes=[])
            coverage = [dict(startSample=0, jitter=jitter, shimmer=shimmer)]
            return dict(reference=dict(conformance=observed, perturbationCoverage=coverage, omittedPulseRegions=1),
                        fixture=dict(sampleRate=16000, pcmSHA256=str(accepted)),
                        recipe=dict(extensions=dict(pulses=dict(maximumPeriodSeconds=0.02))))

        original, rounded = report(0), report(19)
        for other in (deepcopy(original), rounded):
            assigned, omitted = compare.quantization(original, other)["perturbationCoverage"]
            self.assertEqual(assigned, dict(epoch=0, sourceStart=0,
                                            native=original["reference"]["perturbationCoverage"][0],
                                            rounded=other["reference"]["perturbationCoverage"][0]))
            self.assertEqual(omitted, dict(epoch=1, sourceStart=2222, native=None, rounded=None))
        record, = rounded["reference"]["perturbationCoverage"]
        for replacement in ([], [record, record], [dict(record, startSample=2222)]):
            bad = deepcopy(rounded)
            bad["reference"]["perturbationCoverage"] = replacement
            with self.assertRaisesRegex(ValueError, "cycle coverage"):
                compare.quantization(original, bad)
        for stage, field in (("jitter","acceptedPairCount"), ("shimmer","acceptedAPQ11NeighborhoodCount"),
                             ("shimmer","positiveAmplitudeCount"), ("jitter","rejections")):
            bad = deepcopy(rounded)
            del bad["reference"]["perturbationCoverage"][0][stage][field]
            with self.assertRaisesRegex(ValueError, "Incomplete"):
                compare.quantization(original, bad)

    def test_emitted_frames_count_once_per_algorithm_and_epoch_including_partial_tails(self):
        def row(epoch, status):
            outcome = dict(status=status, estimate=dict(value=0)) if status == "available" else dict(status=status)
            return dict(epoch=epoch, dependencyStart=0, outcome=outcome)
        measured, tail = row(0,"available"), row(0,"unavailable")
        value, unavailable = dict(sample=0, value=0), dict(sample=0)
        frames = [measured, tail, row(1,"unavailable")]
        records = [dict(emittedFrames=n, cpps=dict(frames=n, available=n-1), framing={}) for n in (2,1)]
        observations = dict(support={"cpps.cpp": frames, "cpps.cpps": frames}, completions=records,
                            values=dict(cpps=[value, unavailable, unavailable]))
        receipts.validate_completions(observations, "cpps")
        with self.assertRaisesRegex(ValueError, "CPPS scalar"):
            receipts.validate_completions(dict(observations, values=dict(cpps=[unavailable]*3)), "cpps")
        for updates in (dict(emittedFrames=1), dict(emittedFrames=True), dict(framing={"yin": {}}),
                        dict(cpps=dict(frames=1, available=1)), dict(cpps=dict(frames=2, available=2))):
            changed = deepcopy(observations)
            changed["completions"][0].update(updates)
            with self.assertRaises(ValueError):
                receipts.validate_completions(changed, "cpps")
        counts = {"levels.rms":11, "yin.fundamentalFrequency":9, "swipePrime.fundamentalFrequency":1,
                  "hnr.harmonicToNoiseRatio":2, "cpps.cpps":4}
        support = {key:[measured]*(n-1)+[tail] for key,n in counts.items()}
        framing = {k.split(".")[0]:dict(source={},completeFrames=n-1,disposition="unavailablePartial",cancelled=False)
                   for k,n in counts.items() if not k.startswith("cpps.")}
        record = dict(source={}, framing=framing, emittedFrames=27, cpps=dict(frames=4, available=3),
                      hnrAvailableFrames=1, hnrUnavailableFrames=1)
        values = dict(cpps=[value]*3+[unavailable])
        receipts.validate_completions(dict(support=support, values=values, completions=[record]), "full")
        for updates in (dict(emittedFrames=1), dict(hnrUnavailableFrames=0)):
            with self.assertRaises(ValueError):
                receipts.validate_completions(dict(support=support, values=values, completions=[dict(record, **updates)]), "full")
        framing["swipePrime"]["disposition"] = "discardedPartial"
        with self.assertRaisesRegex(ValueError, "Framing completion"):
            receipts.validate_completions(dict(support=support, values=values, completions=[record]), "full")

    def test_continuity_cannot_reuse_a_gap_epoch_for_the_new_acquisition(self):
        prior = [dict(streamID="stream",sequence=i) for i in range(3)]
        source = dict(epoch=prior[1], startSample=0, sampleCount=0, sampleRate=44100)
        origin = dict(source=source, continuityEpoch=dict(streamID="stream",sequence=3))
        report = dict(gaps=[1,1600], priorContinuityEpochs=prior, routeOrigin=origin, routeSampleRate=44100)
        receipts.validate_route(report)
        for epoch in prior:
            with self.assertRaisesRegex(ValueError, "continuity epoch"):
                receipts.validate_route(dict(report, routeOrigin=dict(origin, continuityEpoch=epoch)))
        with self.assertRaisesRegex(ValueError, "acquisition origin"):
            receipts.validate_route(dict(report, routeOrigin=dict(origin, source=dict(source,epoch=prior[2]))))

    def test_platform_fft_roundoff_retains_native_summaries_and_exact_grid(self):
        # Swift's one-sample fixture emits an unavailable final row with no bins.
        empty = dict(rows=[dict(start=0, count=0, status="unavailable.insufficientData")], values="")
        self.assertEqual(platforms.spectral_digest(empty), dict(rows=1, bins=0, fingerprint=12264696042095112929))

        def report(power):
            bins = dict(rows=[dict(start=16, count=2, status="measured")],
                        values=base64.b64encode(struct.pack("<2d", power, 0.25)).decode())
            reading = dict(sample=16, status="measured", value=power)
            digest = platforms.spectral_digest(bins)
            summary = lane_digest([dict(reading, sourceStart=16)])
            reference = dict(lanes={"spectrogram": summary}, epochs=1,
                             spectralVerification=dict(spectrogram=digest, accumulationInput=digest, longTermSpectrum=digest),
                             conformance=dict(values={"spectrogram": [reading]}, spectra=dict(spectrogram=bins, ltas=bins),
                                              support={"yin": [dict(windowStart=16, selectedCandidate=1)]}))
            return dict(fixture=dict(name="control", precision="float32", sampleRate=16000), reference=reference,
                        recipe=dict(composition="full", extensions=dict(layout=dict(spectrum=dict(transform=dict(length=2))))))

        mac, ios = report(0.01), report(0.010000001)
        result = platforms.compare_platforms(mac, ios)
        self.assertEqual(result["agreement"], "bounded-float32-spectrum")
        self.assertEqual(result["spectra"]["spectrogram"]["worstBin"], 0)
        self.assertEqual(result["scalars"]["spectrogram"]["measured"]["worstSourceSample"], 16)
        self.assertEqual(platforms.compare_platforms(mac, mac), {"agreement": "exact"})
        for path, update in (
            (("lanes", "spectrogram"), {"sum": 0.01}),
            (("lanes", "spectrogram"), {"fingerprint": 0}),
            (("spectralVerification", "accumulationInput"), {"fingerprint": 0}),
            (("conformance", "support", "yin", 0), {"selectedCandidate": 2}),
            (("conformance", "values", "spectrogram", 0), {"sample": 17}),
        ):
            altered = deepcopy(ios)
            target = altered["reference"]
            for key in path:
                target = target[key]
            target.update(update)
            with self.assertRaisesRegex(ValueError, "Platform mismatch"):
                platforms.compare_platforms(mac, altered)
        with self.assertRaisesRegex(ValueError, "budget exceeded"):
            platforms.compare_platforms(mac, report(0.011))
        for r in (mac, ios):
            r["fixture"]["precision"] = "float64"
        with self.assertRaisesRegex(ValueError, "Platform mismatch"):
            platforms.compare_platforms(mac, ios)

    def test_precision_fails_if_candidate_or_support_changes_at_fixed_scalar(self):
        obs = dict(values={}, support={"yin": [dict(selectedCandidate=2)]}, descriptors={}, nativeUnits={},
                   candidates={"yin": [dict(count=3)]}, landmarks=[], spectra={}, cycleAmplitudes=[], completions=[])
        report = dict(reference=dict(conformance=obs, perturbationCoverage=[]), fixture=dict(sampleRate=16000))
        compare.precision(report, report)
        for key in ("support", "candidates", "landmarks", "cycleAmplitudes", "completions"):
            altered = deepcopy(report)
            altered["reference"]["conformance"][key] = ["changed"]
            with self.assertRaisesRegex(ValueError, key):
                compare.precision(report, altered)

    def test_every_spectral_bin_is_finite_and_checked_in_its_own_row(self):
        def bins(a, b):
            return dict(rows=[dict(start=0, count=2, status="measured"), dict(start=8, count=2, status="measured")],
                        values=base64.b64encode(struct.pack("<4d", 10, 1, a, b)).decode())
        original = bins(1e-20, 2e-20)
        self.assertEqual(compare.spectral_difference(original, original, transform_length=64)["bins"], 4)
        for values in ((2e-20, 1e-20), (1e-20, float("nan")), (-1e-20, 2e-20)):
            with self.assertRaises(ValueError):
                compare.spectral_difference(original, bins(*values), transform_length=64)
        measured = compare.spectral_difference(original, bins(1e-20, 1e-10))
        self.assertEqual((measured["worstSourceSample"], measured["worstBin"], measured["bins"]), (8, 1, 4))
        self.assertAlmostEqual(measured["maxAbsoluteError"], 1e-10-2e-20, delta=1e-25)
        missing = deepcopy(original)
        missing["rows"][0]["start"] = 1
        with self.assertRaisesRegex(ValueError, "source index"):
            compare.spectral_difference(original, missing, transform_length=64)

    def test_only_rolling_end_cursor_can_use_first_missing_sample(self):
        spans = [(0, 1536), (1537, 2559)]
        self.assertFalse(compare.sample_is_acquired("rms", 1536, spans))
        self.assertTrue(compare.sample_is_acquired("rms", 1537, spans))
        self.assertTrue(compare.sample_is_acquired("rollingCPPS", 1536, spans))

    def test_tracked_selection_must_index_the_current_borrowed_candidates(self):
        frame = dict(epoch=0, selectedCandidate=0, trackedCandidate=1)
        frames = {"yin.fundamentalFrequency": [frame]}
        candidates = {"yin": [dict(epoch=0, frame=0, count=2)]}
        compare.validate_candidates(candidates, frames, "core", False)
        frame["trackedCandidate"] = 2
        with self.assertRaisesRegex(ValueError, "candidate index"):
            compare.validate_candidates(candidates, frames, "core", False)

    def test_rounding_can_change_voicing_history_and_export_confidence_on_same_window(self):
        a = dict(epoch=0, windowStart=160, windowCount=800, dependencyStart=160, dependencyCount=800,
                 eligible=800, effectiveDelaySeconds=0.025, outcome=dict(status="unavailable", reason="unvoiced"))
        b = dict(a, dependencyStart=0, dependencyCount=960, eligible=960, effectiveDelaySeconds=0.035,
                 outcome=dict(status="available", estimate=dict(value=250, confidence=0.94)))
        left, right = (dict(support={"yin.trackedFundamentalFrequency": [row]}) for row in (a,b))
        differences = compare.quantized_support(left, right)["yin.trackedFundamentalFrequency"][0]["changes"]
        self.assertEqual(differences["dependencyCount"], {"native":800, "rounded":960})
        self.assertEqual(differences["outcome"]["rounded"]["estimate"]["confidence"], 0.94)
        b["windowStart"] += 1
        with self.assertRaisesRegex(ValueError, "observation window"):
            compare.quantized_support(left, right)

    def test_pulse_alignment_reports_insertions_amplitudes_and_shifted_support(self):
        def sequence(times, levels):
            return dict(landmarks=[dict(epoch=0, sourceStart=0, index=i, timeSeconds=t) for i,t in enumerate(times)],
                        cycleAmplitudes=[dict(pulse=i, rms=v) for i,v in enumerate(levels)])
        original = sequence([0.01, 0.03, 0.04], [0.1, 0.2, 0.3])
        rounded = sequence([0.01, 0.02, 0.030001, 0.04], [0.1, 0.4, 0.25, 0.3])
        diff = compare.pulse_changes(original, rounded, 16000, 0.02)
        self.assertEqual((diff["matched"], len(diff["nativeOnly"]), len(diff["roundedOnly"])), (3, 0, 1))
        self.assertEqual(diff["roundedOnly"][0]["landmark"]["timeSeconds"], 0.02)
        self.assertAlmostEqual(diff["changed"][0]["rmsDelta"], 0.05)
        self.assertAlmostEqual(diff["changed"][0]["timeDeltaSeconds"], 1e-6)

    def test_independent_transforms_and_shared_compositions_retain_exact_observations(self):
        full = dict(values={"cpp": "a", "rms": "b"}, support={}, candidates={}, completions={"cpps":"same"}, spectralRows=3, outputSHA256="abc")
        bundles = dict(cpps=dict(full, values={"cpp":"a"}, spectralRows=0), core=dict(full, spectralRows=0),
                       full=full, separateSpectra=dict(full, spectralRows=6))
        compare.check_compositions(bundles)
        for label, update in (("cpps", dict(values={"cpp":"changed"})), ("core", dict(spectralRows=1)),
                              ("cpps", dict(completions={"cpps":"different"})),
                              ("separateSpectra", dict(outputSHA256="def")), ("separateSpectra", dict(spectralRows=3))):
            altered = deepcopy(bundles)
            altered[label].update(update)
            with self.assertRaises(ValueError):
                compare.check_compositions(altered)

    def test_report_from_another_target_or_input_is_rejected(self):
        fixture = dict(name="source", pcmSHA256="a" * 64)
        execution = dict(platform="macOS", architecture="arm64", operatingSystem="27.0")
        report = dict(fixture=fixture, execution=execution)
        with self.assertRaisesRegex(ValueError, "identity"):
            compare.validate(report, dict(fixture, pcmSHA256="b" * 64), "full", "macOS", "arm64")
        for target in (("macOS", "x86_64"), ("iOS Simulator", "arm64")):
            with self.assertRaisesRegex(ValueError, "platform or architecture"):
                compare.validate(report, fixture, "full", *target)

    def test_missing_skipped_and_duplicated_native_regressions_fail(self):
        names = [n for group in regressions.CASES.values() for n in group]
        rows = [f'<testcase name="{n}()" classname="HDXLVoiceProcessingTests.Profile"/>' for n in names]
        def xml(cases):
            return "<testsuite>" + "".join(cases) + "</testsuite>"
        self.assertEqual(sum(map(len, regressions.index([xml(rows)]).values())), len(names))
        for altered in (rows[:-1], rows + rows[:1], [rows[0].replace("/>", "><skipped/></testcase>"), *rows[1:]]):
            with self.assertRaisesRegex(ValueError, "unsuccessful conformance regression"):
                regressions.index([xml(altered)])
