#!/usr/bin/env python3
"""Recompute smoke decisions from raw, host-redacted Benchmark samples."""
import argparse
import datetime
from fractions import Fraction
import hashlib
import json
import os
from pathlib import Path
import re
import statistics
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "Tools"))
import benchmark
import ci
from Performance import denominators, native_report, voice_captures as voice
from Performance.records import sha
from SpectralProducts.benchmark import METRICS, histogram_percentiles

POLICY = ROOT / "Configuration/benchmark-comparisons-v1.json"
MODES = ("timing", "allocation")
COUNTERS = set(METRICS) - {"wallClock", "cpuTotal"}
TIMES = {"nanoseconds": "ns", "microseconds": "μs", "milliseconds": "ms", "seconds": "s"}
COUNT_UNITS = {"ns": "#", "μs": "K", "ms": "M", "s": "G"}


def write(path, value):
    with path.open("x") as f:
        json.dump(value, f, sort_keys=True, indent=2, allow_nan=False)
        f.write("\n")


def read(path):
    return json.loads(path.read_bytes(), object_pairs_hook=native_report.unique,
                      parse_constant=native_report.finite, parse_float=native_report.finite)


def digest(value):
    return hashlib.sha256(json.dumps(value, sort_keys=True).encode()).hexdigest()


def driver_identity():
    return {path: sha(ROOT / "Tools" / path) for path in (
        "benchmark.py", "ci.py", "Performance/command.py", "Performance/histograms.py", "Performance/records.py", "Performance/denominators.py",
        "Performance/native_report.py", "Performance/voice_captures.py", "Performance/paired.py", "Performance/regression.py",
        "SpectralProducts/benchmark.py")}


def plan(repeats):
    if type(repeats) is not int or not 2 <= repeats <= 20 or repeats % 2:
        raise ValueError("Expected 2 to 20 counterbalanced pairs, even count only")
    result = []
    for mode in MODES:
        for index in range(repeats):
            pair = f"{mode}-{index:02d}"
            for role in (("base", "head") if index % 2 == 0 else ("head", "base")):
                result.append(dict(pair=pair, mode=mode, revision=role, name=f"{pair}-{role}"))
    return result


def checksums(directory):
    return {str(p.relative_to(directory)): sha(p) for p in directory.rglob("*")
            if p.is_file() and p not in (directory / "checksums.json", directory / "comparison.json")}


def check_result(log, names, code):
    if len(names) != 2 or len(set(names)) != 2:
        raise ValueError("Expected distinct original captures")
    pattern = (rf"New baseline '{re.escape(names[1])}' is (WITHIN|WORSE than|BETTER than) "
               rf"the '{re.escape(names[0])}' baseline thresholds\.")
    matches = re.findall(pattern, log)
    allowed = {"WITHIN": {0}, "WORSE than": {1, 2}, "BETTER than": {1, 4}}
    if len(matches) != 1 or code not in allowed[matches[0]]:
        raise ValueError("No unambiguous threshold verdict from Benchmark")
    return matches[0].split()[0]


def verify_comparison(log, names, distributions):
    """Benchmark 1.38 prints full names in the heading and may elide them in the tables."""
    headings = re.findall(r"^Comparing results between '([^']+)' and '([^']+)'$", log, re.MULTILINE)
    if headings != [tuple(names)] or len(set(names)) != 2:
        raise ValueError("Missing or mismatched framework comparison heading")
    base, head = distributions
    parts = re.split(r"^([\w.-]+) metrics$", log, flags=re.MULTILINE)
    if (not base or base.keys() != head.keys() or len(parts[1::2]) != len(base)
            or set(parts[1::2]) != base.keys()):
        raise ValueError("Missing or duplicated framework comparison cases")
    for name, section in zip(parts[1::2], parts[2::2], strict=True):
        rows = [[v.strip() for v in line.split("│")[1:-1]]
                for line in section.splitlines() if line.startswith("│")]
        remaining = {METRICS[key]: key for key in base[name]}
        if not remaining or len(rows) != 5 * len(remaining) or any(len(row) != 9 for row in rows):
            raise ValueError("Missing framework comparison tables")
        for offset in range(0, len(rows), 5):
            header, left, right, delta, improvement = rows[offset:offset + 5]
            metric = next((key for key in remaining if header[0].startswith(key + " ")), None)
            if (not metric or header[-1] != "Samples" or delta[0] != "Δ" or improvement[0] != "Improvement %"):
                raise ValueError("Unexpected framework comparison metric")
            key = remaining.pop(metric)
            for row, capture, sample in zip((left, right), names, distributions, strict=True):
                if (row[0] not in (capture, capture[:39] + "…") or row[-1] != str(sample[name][key]["samples"])
                        or any(not re.fullmatch(r"\d+(?:\.\d+)?(?:e[+-]?\d+)?", field) for field in row[1:-1])):
                    raise ValueError("Wrong capture or missing observations in comparison table")


def release_settings(settings, target):
    """Normalize SwiftPM's optional dynamic product variant after checking identical effective settings."""
    if (not isinstance(settings, dict) or settings.get("status") != "recorded"
            or settings.get("source") != "SwiftPM Release PIF settings" or not isinstance(settings.get("modules"), list)):
        raise ValueError("Missing release settings")
    expected = {"HDXLVoiceProcessing": "HDXLVoiceProcessing", target: "VoiceBenchmarks"}
    modules, dynamic = {}, None
    for entry in settings["modules"]:
        name = entry["module"]
        project, local = entry.get("projectSettings"), entry.get("targetSettings")
        guid = entry.get("targetGUID")
        if (name not in expected or entry.get("project") != expected[name] or not isinstance(guid, str)
                or not guid.startswith("PACKAGE-TARGET:" + name) or not isinstance(project, dict)
                or not isinstance(local, dict) or local.get("SWIFT_VERSION") not in ("6", "6.0")
                or local.get("SWIFT_OPTIMIZATION_LEVEL", project.get("SWIFT_OPTIMIZATION_LEVEL"))
                not in ("-O", "-Owholemodule")
                or not isinstance(project.get("OTHER_SWIFT_FLAGS"), list) or not project["OTHER_SWIFT_FLAGS"]
                or (name == target and not local.get("OTHER_SWIFT_FLAGS"))):
            raise ValueError("Incomplete release module settings")
        for record in (project, local):
            flags = record.get("OTHER_SWIFT_FLAGS", [])
            if not isinstance(flags, list) or any(not isinstance(flag, str) or not flag for flag in flags):
                raise ValueError("Malformed Swift compiler flags")
        normalized = {k: v for k, v in entry.items() if k != "targetGUID"}
        if name == "HDXLVoiceProcessing" and guid.endswith("-dynamic"):
            if dynamic is not None:
                raise ValueError("Duplicate dynamic library settings")
            dynamic = normalized
        elif name in modules:
            raise ValueError("Duplicate release module settings")
        else:
            modules[name] = normalized
    if modules.keys() != expected.keys() or (dynamic is not None and dynamic != modules["HDXLVoiceProcessing"]):
        raise ValueError("Missing or inconsistent release settings")
    return [modules[name] for name in sorted(modules)]


def distributions(rows, exported, mode, suite="smoke"):
    """Rebuild percentiles in unscaled units and reconcile the framework's rounded export."""
    production = suite == "voice"
    if production:
        target, control, warmups = voice.TARGET, voice.CONTROL, 1
        cases = voice.CASES.copy()
    else:
        target, control, warmups = "VoiceDSPBenchmarks", benchmark.PROBE, 3
        cases = {benchmark.SMOKE}
        benchmark.validate_results(exported, mode)
        exported = {r["name"]: (r["unit"], r["value"]) for r in exported}
    if mode == "allocation":
        cases.add(control)
    metrics = {"wallClock", "cpuTotal"} if mode == "timing" else {"wallClock", *COUNTERS}
    if len(rows) != len(cases) or len(exported) != len(cases) * len(metrics):
        raise ValueError("Missing or extra raw cases")
    results = {}
    for identity in rows:
        name = identity["case"]
        if name not in cases or name in results or identity["target"] != target:
            raise ValueError("Unknown or duplicate raw case")
        data = results[name] = {}
        for measurement in identity["metrics"]:
            metric = measurement["metric"]
            histogram = measurement["bins"]
            count = histogram["_totalCount"]
            if (metric not in metrics or metric in data or measurement["warmups"] != warmups
                    or measurement["scale"] != 1 or type(count) is not int or not 10 <= count <= 100
                    or production and (count != 10 or measurement["units"] != "nanoseconds")):
                raise ValueError("Incorrect raw metrics, warmup, scale or iteration count")
            points = histogram_percentiles(histogram)
            if (metric == "wallClock" or name == control) and points[0] <= 0:
                raise ValueError(f"Nonpositive duration or missing positive control for {metric}")
            # The pinned JSON exporter uses the same decimal divisor for time and
            # counts. A large allocation can be shown in K, M or G units.
            scale = TIMES[measurement["units"]]
            unit = COUNT_UNITS[scale] if metric in COUNTERS else scale
            value = round(points[99] / denominators.TIME_TO_NS[scale])
            expected = value if production else (unit, value)
            if exported[f"{name} - {METRICS[metric]}"] != expected:
                raise ValueError(f"Raw histogram disagrees with {name}/{metric} export")
            data[metric] = dict(samples=count, minimum=points[0], p50=points[50], p95=points[95],
                                p99=points[99], maximum=points[100])
        if data.keys() != metrics or len({m["samples"] for m in data.values()}) != 1:
            raise ValueError("Incomplete raw metric coverage")
    return results


def smoke_evidence(directory, result, env, mode):
    case = read(directory / "workload.json")
    expected = dict(schemaVersion=1, mode=mode, encoding="float64", layout="interleaved", channelCount=1,
                    sampleRate=48000, framesPerBatch=1000, samplesPerFrame=1024, outputChanged=True,
                    outputChecksum="b60cf45de1595748", energy=86.15017700195312,
                    workload="benchmark-only gain 0.5 and energy / 1024 Float64 samples")
    if digest(case) != digest(expected):
        raise ValueError("Unexpected optimized input, bounded work or checksum")
    export = "Current_run.json"
    denominators.verify_manifest(directory, result, mode, dict(exportFile=export, caseFile="workload.json",
                                                               environmentFile="environment.json"))
    raw = read(directory / "histograms.json")
    name = raw["capture"]
    if (not re.fullmatch(mode + "-capture-[0-9a-f]{32}", name) or name != result["capturedBaseline"]
            or raw["sourceResultsSHA256"] != result["capturedResultSHA256"] or result["operation"] != "run"
            or result["export"] != export or env["mode"] != mode or env["framesPerSmokeIteration"] != 1000
            or env["samplesPerFrame"] != 1024):
        raise ValueError("Unbound raw capture or wrong host metadata")
    return raw, case, result


def sample(directory, mode, commit, execution, suite="smoke"):
    result = read(directory / "result.json")
    if result["status"] != "passed":
        raise ValueError(f"No complete {mode} measurement. Inspect result.json and commands.log.")
    env = read(directory / "environment.json")
    production = suite == "voice"
    if production:
        raw, case, acquisition = voice.evidence(directory, result, env, mode, read, digest)
        target, export = voice.TARGET, "p99.json"
    else:
        raw, case, acquisition = smoke_evidence(directory, result, env, mode)
        target, export = "VoiceDSPBenchmarks", "Current_run.json"
    if (raw["schemaVersion"] != 1 or raw["host"]["processorType"] != env["architecture"]
            or acquisition["histogramsSHA256"] != sha(directory / "histograms.json")):
        raise ValueError("Wrong host metadata")
    distributions_by_case = distributions(raw["series"], read(directory / export), mode, suite)
    if production:
        voice.verify_export(directory, distributions_by_case, read)
    flags = ["--package-path", "<checkout>/Benchmarks", "--scratch-path", f"<checkout>/.build/{mode}",
             "--force-resolved-versions", "-c", "release"]
    if mode == "allocation":
        flags += ["--traits", "AllocationDiagnostics"]
    policy = "development" if execution == "development" else "pinned"
    if (not re.fullmatch("[0-9a-f]{40}", commit) or env["commit"] != commit or env["workingTreeDirty"] is not False
            or env["configuration"] != "release" or env["execution"] != "host benchmark"
            or env["toolchainPolicy"] != policy or env["swiftPMArguments"] != flags
            or result["mode"] != mode or env["measurementMode"] != mode or env["frameworkScalingFactor"] != 1
            or env["allocatorBackend"] != ("disabled" if mode == "timing" else "malloc-interposer")
            or env["externalProfiler"] != "unobserved" or env["assessment"]["state"] != "unscreened"
            or result["binary"]["allocatorLinkVerified"] is not True
            or env["packageResolvedSHA256"] != sha(directory / "resolution.json")
            or acquisition["catalog"]["Benchmarks/Package.resolved"] != env["packageResolvedSHA256"]
            or set(acquisition["catalog"]) != set(voice.catalog(ROOT) if production else benchmark.catalog())
            or any(not re.fullmatch("[0-9a-f]{64}", v) for v in acquisition["catalog"].values())):
        raise ValueError("Unconfirmed revision, settings, inputs, or contaminated execution")
    if policy == "pinned":
        ci.validate_environment(env, read(ROOT / "Configuration/build.json"))
    if acquisition["frameworkManifest"] != read(ROOT / "Configuration/benchmark.json")["framework"]:
        raise ValueError("Incompatible framework")
    modules = release_settings(result["binary"]["compilation"], target)
    host = {key: env[key] for key in ("architecture", "hardwareModel", "hostOS", "hostOSBuild", "runnerImage",
                                     "xcode", "swift", "python", "sdks", "configuration", "toolchainPolicy")}
    identity = dict(host=host, machine=raw["host"], catalog=acquisition["catalog"], workload=case,
                    framework=acquisition["frameworkManifest"], flags=flags, settings=modules,
                    allocator=env["allocatorBackend"], instrumentation=env["measurementMode"],
                    operations=read(directory / "workload-manifest.json")["operations"])
    states = [acquisition["before"], acquisition["after"]]
    for state in states:
        if (type(state["logicalProcessors"]) is not int or state["logicalProcessors"] <= 0
                or len(state["loadAverage"]) != 3 or any(type(x) not in (float, int) or x < 0
                                                          for x in state["loadAverage"])):
            raise ValueError("Missing background observations")
    return dict(identity=identity, capture=raw["capture"], sourceResultsSHA256=raw["sourceResultsSHA256"],
                commit=commit, states=states,
                recordedAtUTC=acquisition.get("startedAtUTC", env["recordedAtUTC"]), distributions=distributions_by_case)


def match(base, head):
    if digest(base["identity"]) != digest(head["identity"]):
        raise ValueError("Incompatible host, toolchain, flags, backend, instrumentation, workload or profile")
    if base["capture"] == head["capture"]:
        raise ValueError("Reused benchmark capture")


def limits(policy):
    if (not isinstance(policy, dict) or not isinstance(policy.get("preparedVoicePhases"), list)
            or not all(isinstance(name, str) for name in policy["preparedVoicePhases"])
            or not isinstance(policy.get("maximumPerBatch"), dict)
            or not isinstance(policy.get("relativeIncreasePercent"), dict)
            or not all(isinstance(row, dict) for row in policy["relativeIncreasePercent"].values())
            or "controlledApproval" not in policy
            or (policy["controlledApproval"] is not None and not isinstance(policy["controlledApproval"], dict))
            or type(policy.get("minimumControlledPairs")) is not int
            or any(type(policy.get(k)) not in (int, float) for k in
                   ("maximumNoiseFractionOfTolerance", "maximumLoadPerProcessor"))
            or type(policy.get("schemaVersion")) is not int or policy["schemaVersion"] != 1
            or policy.get("case") != benchmark.SMOKE
            or policy.get("voiceFixture") != voice.FIXTURE or sorted(policy["preparedVoicePhases"]) != sorted(voice.PREPARED)
            or policy["maximumPerBatch"].keys() != COUNTERS
            or any(type(x) is not int or x != 0 for x in policy["maximumPerBatch"].values())
            or policy["relativeIncreasePercent"].keys() != {"wallClock", "cpuTotal"}
            or any(row.keys() != {"p50", "p95", "p99"} or any(type(v) not in (int, float) or v <= 0
                       for v in row.values()) for row in policy["relativeIncreasePercent"].values())
            or policy.get("minimumSamplesPerRun") != 100 or not 10 <= policy["minimumControlledPairs"] <= 20
            or not 0 < policy["maximumNoiseFractionOfTolerance"] <= 0.5
            or not 0 < policy["maximumLoadPerProcessor"] <= 0.5):
        raise ValueError("Incomplete or invalid comparison policy")
    return policy


def stability(states, policy):
    for state in states:
        if (state["powerSource"] != "AC Power" or state["thermalState"] != "nominal"
                or state["lowPowerMode"] is not False
                or max(state["loadAverage"]) / state["logicalProcessors"] > policy["maximumLoadPerProcessor"]):
            return False
    return True


def estimate(before, after, tolerance, policy):
    if any(v <= 0 for v in before + after):
        raise ValueError("Missing positive timing samples")
    paired = [Fraction(100 * (b - a), a) for a, b in zip(before, after, strict=True)]
    spread = max(100 * (max(v) - min(v)) / statistics.median(v) for v in (before, after))
    delta = statistics.median(paired)
    return dict(baseMedianNS=statistics.median(before), headMedianNS=statistics.median(after),
                pairedChangesPercent=list(map(float, paired)), medianChangePercent=float(delta), tolerancePercent=tolerance,
                observedRangePercent=spread, noisy=spread > tolerance * policy["maximumNoiseFractionOfTolerance"],
                exceedsTolerance=delta > Fraction(str(tolerance)))


def counters(samples, policy, suite="smoke"):
    problems = []
    for name, sample in samples.items():
        if sample["identity"]["instrumentation"] != "allocation":
            continue
        bounds = ({case: {metric: 0 for metric in voice.HEAP} for case in voice.PREPARED_CASES}
                  if suite == "voice" else {benchmark.SMOKE: policy["maximumPerBatch"]})
        for case, rules in sorted(bounds.items()):
            for metric, bound in sorted(rules.items()):
                values = sample["distributions"][case][metric]
                if values["maximum"] > bound:
                    problems.append(dict(sample=name, case=case, metric=metric, maximum=values["maximum"], limit=bound,
                                         repeated=values["minimum"] > bound))
    return problems


def approved(policy, session, identity):
    """No CLI override. An approval pins one specific source, environment and noise study."""
    approval = policy["controlledApproval"]
    if approval is None:
        return False
    if (approval["baseCommit"] != session["commits"]["base"] or approval["identitySHA256"] != digest(identity)
            or approval["rulesSHA256"] != digest({**policy, "controlledApproval": None})
            or any(not isinstance(approval.get(key), str) or not approval[key].strip()
                   for key in ("approvedBy", "changeReason"))
            or not re.fullmatch(r"https://github.com/plx/hdxl-voice-processing/pull/[1-9][0-9]*", approval["reviewURL"])
            or not re.fullmatch("[0-9a-f]{64}", approval["noiseStudySHA256"])
            or datetime.datetime.fromisoformat(approval["approvedAtUTC"]).utcoffset() != datetime.timedelta(0)):
        return False
    return True


def decision(session, samples, policy):
    rows = session["order"]
    if list(samples) != [r["name"] for r in rows] or len({s["capture"] for s in samples.values()}) != len(rows):
        raise ValueError("Missing, duplicated or reordered samples")
    by_mode = {mode: [samples[r["name"]] for r in rows if r["mode"] == mode] for mode in MODES}
    for group in by_mode.values():
        for other in group[1:]:
            match(group[0], other)
    identity = {mode: by_mode[mode][0]["identity"] for mode in MODES}
    for key in ("host", "machine", "catalog", "framework"):
        if identity["timing"][key] != identity["allocation"][key]:
            raise ValueError("Different environments across the timing and diagnostic runs")
    suite = session.get("suite", "smoke")
    production = suite == "voice"
    if production and identity["timing"]["workload"] != identity["allocation"]["workload"]:
        raise ValueError("Production inputs or scientific results differ between measurement modes")
    results, counts = {}, {}
    adequate = session["repeats"] >= policy["minimumControlledPairs"]
    for case in sorted(voice.CASES if production else {benchmark.SMOKE}):
        def observed(mode, metric, role):
            return [samples[r["name"]]["distributions"][case][metric] for r in rows
                    if r["mode"] == mode and r["revision"] == role]
        for metric, rules in policy["relativeIncreasePercent"].items():
            before, after = (observed("timing", metric, role) for role in ("base", "head"))
            adequate &= all(m["samples"] >= policy["minimumSamplesPerRun"] for m in before + after)
            for q, threshold in rules.items():
                key = (case + "." if production else "") + f"{metric}.{q}"
                results[key] = estimate([m[q] for m in before], [m[q] for m in after], threshold, policy)
        for metric in sorted(COUNTERS):
            before, after = (observed("allocation", metric, role) for role in ("base", "head"))
            counts[f"{case}.{metric}"] = dict(baseMaxima=[r["maximum"] for r in before],
                                               headMaxima=[r["maximum"] for r in after])
    stable = all(stability(s["states"], policy) for s in samples.values())
    controlled = session["execution"] == "controlled"
    reasons = []
    if not controlled:
        reasons.append("No controlled operator attestation")
    if not approved(policy, session, identity):
        reasons.append("No matching reviewed source and environment")
    if not adequate:
        reasons.append("Insufficient independent pairs or samples")
    if not stable:
        reasons.append("Unconfirmed power, thermal state or load")
    if any(v["noisy"] for v in results.values()):
        reasons.append("Observed range exceeds the noise allowance")
    problems = counters(samples, policy, suite)
    signals = [key for key, value in results.items() if value["exceedsTolerance"]]
    if problems or (signals and not reasons):
        status = "failed"
    elif controlled and reasons:
        status = "unavailable"
    else:
        status = "passed"
    return dict(schemaVersion=1, status=status, commits=session["commits"], identitySHA256=digest(identity),
                rulesSHA256=digest({**policy, "controlledApproval": None}),
                timing="enforced" if not reasons else "unavailable" if controlled else "informational",
                timingExclusions=reasons, timingSignals=signals, timingComparisons=results,
                suite=suite, processCounters=counts, invariantViolations=problems, absoluteServiceLimits="deferred #74")


def compute(directory):
    session = read(directory / "session.json")
    if (read(directory / "checksums.json") != checksums(directory)
            or sha(directory / "policy.json") != session["policySHA256"] or sha(POLICY) != session["policySHA256"]
            or session["schemaVersion"] != 1 or not re.fullmatch("[0-9a-f]{32}", session["session"])
            or session["driverSHA256"] != driver_identity() or session["order"] != plan(session["repeats"])
            or session["suite"] not in ("smoke", "voice") or session["execution"] not in ("development", "controlled", "informational")):
        raise ValueError("Changed evidence, policy, controller or run order")
    policy = limits(read(directory / "policy.json"))
    samples, verdicts = {}, {}
    end = datetime.datetime.fromisoformat(session["startedAtUTC"])
    for row in session["order"]:
        role, mode, name, pair = row["revision"], row["mode"], row["name"], row["pair"]
        samples[name] = sample(directory / name, mode, session["commits"][role], session["execution"], session["suite"])
        end = check_order(end, samples[name])
        if len(samples) % 2 == 0:
            names = [samples[pair + "-" + side]["capture"] for side in ("base", "head")]
            compare, check = read(directory / (pair + ".json"))
            for operation, receipt in (("compare", compare), ("check", check)):
                if (receipt["arguments"][-4:] != ["baseline", operation, *names]
                        or receipt["log"] != pair + "." + operation + ".log"
                        or not (directory / receipt["log"]).stat().st_size):
                    raise ValueError("Wrong framework comparison receipt")
            if compare["exitCode"] != 0:
                raise ValueError("Failed framework comparison")
            verify_comparison((directory / compare["log"]).read_text(), names,
                              [samples[pair + "-" + side]["distributions"] for side in ("base", "head")])
            verdicts[pair] = check_result((directory / check["log"]).read_text(), names, check["exitCode"])
    result = decision(session, samples, policy)
    result.update(frameworkThresholds=verdicts, checksumsSHA256=sha(directory / "checksums.json"))
    return result


def replay(directory):
    result = compute(directory)
    original = directory / "comparison.json"
    if not original.is_file() or digest(read(original)) != digest(result):
        raise ValueError("Recomputed decision differs from the original")
    return result


def check_order(previous, observation):
    if previous is not None and previous.utcoffset() != datetime.timedelta(0):
        raise ValueError("Expected UTC benchmark capture timestamps")
    for stamp in (observation["recordedAtUTC"], *(s["atUTC"] for s in observation["states"])):
        current = datetime.datetime.fromisoformat(stamp)
        if current.utcoffset() != datetime.timedelta(0) or (previous is not None and current <= previous):
            raise ValueError("Stale, overlapping or reordered benchmark captures")
        previous = current
    return previous


def smoke(directory):
    policy = limits(read(POLICY))
    commit = ci.capture("git", "rev-parse", "HEAD")
    samples = {mode: sample(directory / mode / "run", mode, commit, "informational") for mode in MODES}
    check_order(check_order(None, samples["timing"]), samples["allocation"])
    for key in ("host", "machine", "catalog", "framework"):
        if samples["timing"]["identity"][key] != samples["allocation"]["identity"][key]:
            raise ValueError("Inconsistent smoke environments")
    violations = counters(samples, policy)
    return dict(schemaVersion=1, status="failed" if violations else "passed", commit=commit,
                invariantViolations=violations, timing="informational", absoluteServiceLimits="deferred #74",
                observations={key: s["distributions"] for key, s in samples.items()})


def report(directory, action):
    try:
        result = action()
    except (OSError, EOFError, KeyError, IndexError, TypeError, ValueError, ArithmeticError, RuntimeError,
            subprocess.SubprocessError) as error:
        result = dict(schemaVersion=1, status="unavailable", error=ci.redact(str(error)))
    if directory is not None:
        directory.mkdir(parents=True, exist_ok=True)
        write(directory / "comparison.json", result)
    print(json.dumps(result, indent=2, allow_nan=False))
    if os.environ.get("GITHUB_STEP_SUMMARY"):
        with Path(os.environ["GITHUB_STEP_SUMMARY"]).open("a") as summary:
            print(f"### Benchmark evidence — {result['status']}", file=summary)
            print(f"\nTiming {result.get('timing', 'unavailable')}. Physical acceptance deferred to #74.\n", file=summary)
            for key, row in result.get("timingComparisons", {}).items():
                print(f"- {key} {row['medianChangePercent']:+.2f}% (review above {row['tolerancePercent']}%)", file=summary)
            for row in result.get("invariantViolations", []):
                print(f"- {row['sample']} {row['case']} {row['metric']} maximum {row['maximum']} exceeds {row['limit']}", file=summary)
            if result["status"] == "unavailable":
                print("Review the acquisition logs and receipts. Missing evidence cannot establish a pass.", file=summary)
    return {"passed": 0, "failed": 1, "unavailable": 2}[result["status"]]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("smoke")
    commands.add_parser("replay").add_argument("directory", type=Path)
    args = parser.parse_args()
    if args.command == "replay":
        return report(None, lambda: replay(args.directory))
    directory = ROOT / "Benchmarks/.build/artifacts"
    return report(directory / "timing/run", lambda: smoke(directory))


if __name__ == "__main__":
    sys.exit(main())
