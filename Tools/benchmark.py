#!/usr/bin/env python3
"""Run isolated, locked host benchmarks and validate their exported evidence."""
import argparse
from contextlib import contextmanager
import datetime
import hashlib
import json
import math
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import uuid

import ci
from Performance.records import compilation_settings, sha, system_state, write_index as write_workload_manifest

ROOT = Path(__file__).resolve().parent.parent
PACKAGE = ROOT / "Benchmarks"
SMOKE = "Smoke.GainEnergy"
PROBE = "Capability.AllocationARC"
DIAGNOSTICS = (
    "Malloc (total)", "Malloc (bytes total)", "Free (total)",
    "Object allocs", "Retains", "Releases",
)


def validate_results(rows, mode):
    if not isinstance(rows, list) or not rows:
        raise ValueError("Benchmark export is missing or empty")
    values = {}
    for row in rows:
        name, value = row["name"], row["value"]
        if name in values or isinstance(value, bool) or not isinstance(value, (int, float)):
            raise ValueError(f"Duplicate/invalid metric: {name}")
        if not math.isfinite(value) or value < 0 or not isinstance(row.get("unit"), str) or not row["unit"]:
            raise ValueError(f"Nonfinite/negative/untyped metric: {name}")
        if " - Time (" in name and row["unit"] not in ("ns", "μs", "ms", "s"):
            raise ValueError(f"Unexpected time unit: {name}: {row['unit']}")
        values[name] = value
    metrics = ("Time (wall clock)", "Time (total CPU)") if mode == "timing" else (
        "Time (wall clock)", *DIAGNOSTICS)
    benchmarks = (SMOKE,) if mode == "timing" else (SMOKE, PROBE)
    expected = {f"{benchmark} - {metric}" for benchmark in benchmarks for metric in metrics}
    if set(values) != expected:
        raise ValueError(f"Metric coverage mismatch: missing={expected - values.keys()}, extra={values.keys() - expected}")
    if values[f"{SMOKE} - Time (wall clock)"] <= 0:
        raise ValueError("Smoke work has no positive measured duration")
    if mode == "allocation":
        for metric in DIAGNOSTICS:
            if values[f"{PROBE} - {metric}"] <= 0:
                raise ValueError(f"Diagnostic capability probe did not observe {metric}; unavailable is not zero")
    return {
        "allocator": "disabled" if mode == "timing" else "malloc-interposer (revision in resolution.json)",
        "arc": "not requested" if mode == "timing" else "Swift 6.4 native runtime hooks",
        "observedDiagnosticMetrics": [] if mode == "timing" else list(DIAGNOSTICS),
        "unavailableMetrics": {
            "allocatedResidentMemory": "not provided by this backend",
            "memoryLeaked": "legacy jemalloc resident-growth metric; not provided by this backend",
        },
        "metricCount": len(rows),
    }


def swift_arguments(mode):
    args = ["--package-path", str(PACKAGE), "--scratch-path", str(ROOT / ".build" / mode),
            "--force-resolved-versions", "-c", "release"]
    if mode == "allocation":
        args += ["--traits", "AllocationDiagnostics"]
    return args


def conditions():
    state = system_state()
    state.update(observation="single sample", atUTC=datetime.datetime.now(datetime.UTC).isoformat(),
                 loadAverage=list(os.getloadavg()), logicalProcessors=os.cpu_count())
    return state


def catalog():
    paths = ("Benchmarks/Package.swift", "Benchmarks/Package.resolved", "Configuration/benchmark.json",
             "Configuration/portable-workloads-v1.json", "Benchmarks/Sources/WorkloadCheck/main.swift",
             "Benchmarks/Benchmarks/VoiceDSPBenchmarks/VoiceDSPBenchmarks.swift")
    return {name: sha(ROOT / name) for name in paths}


def measurement_environment(mode, *, swift_pm_arguments=None):
    environment = ci.environment("release")
    flags = swift_arguments(mode) if swift_pm_arguments is None else swift_pm_arguments
    state = system_state()
    quality = {"state": "unscreened", "reason": "Operator and sustained conditions have not been assessed"}
    if state["thermalState"] in ("serious", "critical"):
        quality = {"state": "contaminated", "reason": "Elevated preflight thermal state"}
    environment.update(execution="host benchmark", assessment=quality, hardwareModel=ci.capture("sysctl", "-n", "hw.model"),
                       measurementMode=mode, preflightState=state,
                       externalProfiler="unobserved",
                       allocatorBackend="malloc-interposer" if mode == "allocation" else "disabled",
                       swiftPMArguments=[ci.redact(a) for a in flags])
    return environment


def inspect_binary(path, mode):
    links = ci.capture("otool", "-L", str(path))
    symbols = ci.capture("nm", "-g", str(path))
    has_interposer = "MallocInterposer" in links
    if has_interposer != (mode == "allocation"):
        raise ValueError("Benchmark binary allocator linkage disagrees with requested mode")
    if "jemalloc" in links.lower() or "jemalloc" in symbols.lower():
        raise ValueError("Unexpected legacy jemalloc backend in Swift 6.4 build")
    if mode == "timing" and ("interposer" in symbols.lower() or "replacement_malloc" in symbols):
        raise ValueError("Timing binary unexpectedly contains allocator interposition symbols")
    pif = next((p / "manifest.pif" for p in path.resolve().parents if (p / "manifest.pif").is_file()), None)
    return {"linkedLibraries": ci.redact(links), "allocatorLinkVerified": True,
            "compilation": compilation_settings(pif, path.name)}


def baseline_path(name):
    return PACKAGE / ".benchmarkBaselines" / "VoiceDSPBenchmarks" / name / "results.json"


@contextmanager
def capture_baseline(plugin, output, mode, run, *, portable=False, paired=False):
    """Use a never-before-existing name so failed writes cannot reuse old samples."""
    name = f"{mode}-capture-{uuid.uuid4().hex}"
    path = baseline_path(name)
    if path.parent.exists():
        raise ValueError("Fresh baseline name unexpectedly exists")
    try:
        run([*plugin, "baseline", "update", name])
        if not path.is_file():
            raise ValueError("Framework did not write the fresh baseline; refusing stale evidence")
        raw = json.loads(path.read_text())
        if raw.get("baselineName") != name or not raw.get("results"):
            raise ValueError("Fresh baseline has the wrong identity or no results")
        if portable:
            from Performance import histograms
            histograms.publish(raw, output, tree=ROOT if paired else None)
        else:
            # Only explicit local scratch operations keep a framework-readable copy.
            public_raw = {**raw, "machine": {**raw["machine"], "hostname": "<host>"}}
            (output / "captured-baseline.json").write_text(json.dumps(public_raw, indent=2) + "\n")
        run([*plugin, "baseline", "read", name, "--format", "jsonSmallerIsBetter", "--path", str(output)])
        export = output / f"{name}.json"
        capabilities = validate_results(json.loads(export.read_text()), mode)
        yield name, raw, export, capabilities
    finally:
        if path.parent.exists():
            shutil.rmtree(path.parent)


def replace_baseline(raw, name):
    """Promote validated samples atomically; failed writes preserve the old baseline."""
    destination = baseline_path(name)
    destination.parent.mkdir(parents=True, exist_ok=True)
    content = (json.dumps({**raw, "baselineName": name}, sort_keys=True) + "\n").encode()
    temporary = None
    try:
        with tempfile.NamedTemporaryFile(dir=destination.parent, delete=False) as stream:
            temporary = Path(stream.name)
            stream.write(content)
            stream.flush()
            os.fsync(stream.fileno())
        os.replace(temporary, destination)
        if destination.read_bytes() != content:
            raise ValueError("Stored baseline does not match the validated capture")
    finally:
        if temporary is not None:
            temporary.unlink(missing_ok=True)


def main():
    global ROOT, PACKAGE
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=("timing", "allocation"))
    parser.add_argument("operation", nargs="?", default="run",
                        choices=("run", "list", "baseline-update", "baseline-read", "baseline-compare"))
    parser.add_argument("--baseline", default="smoke", help="Local baseline name; mode is prefixed automatically")
    parser.add_argument("--development-toolchain", action="store_true", help="Local observations only (#163)")
    parser.add_argument("--paired-source", action="store_true", help="Measure the controller's detached working directory")
    args = parser.parse_args()
    if args.paired_source:
        # A separate process per sample keeps the driver identical across revisions.
        if args.operation != "run" or not (Path.cwd() / ".git").is_file():
            parser.error("Paired samples require a linked worktree and the run operation")
        ROOT = ci.ROOT = Path.cwd()
        PACKAGE = ROOT / "Benchmarks"
    if args.development_toolchain and ("CI" in os.environ or args.operation != "run"):
        parser.error("Development evidence is local and cannot update baselines")
    if not re.fullmatch(r"[A-Za-z0-9_-]{1,64}", args.baseline):
        parser.error("Baseline name must be 1–64 ASCII letters, digits, underscores or hyphens")
    output = PACKAGE / ".build" / "artifacts" / args.mode / args.operation
    if output.exists():
        if args.paired_source:
            parser.error("Paired samples require fresh output")
        shutil.rmtree(output)
    output.mkdir(parents=True)
    result = {"schemaVersion": 1, "mode": args.mode, "operation": args.operation,
              "status": "failed", "commands": []}
    lock = PACKAGE / "Package.resolved"
    lock_before = lock.read_bytes()
    try:
        overrides = ("MALLOC_INTERPOSER_LOCAL_PATH", "RUNTIME_INTERPOSER_LOCAL_PATH",
                     "BENCHMARK_DISABLE_MALLOC_INTERPOSER", "BENCHMARK_DISABLE_JEMALLOC",
                     "DYLD_INSERT_LIBRARIES", "LD_PRELOAD")
        if any(name in os.environ for name in overrides):
            raise ValueError("Remove allocator/backend environment overrides; modes are selected by explicit traits")
        environment = measurement_environment(args.mode)
        if not args.development_toolchain:
            ci.validate_environment(environment, json.loads((ROOT / "Configuration/build.json").read_text()))
        environment["toolchainPolicy"] = "development" if args.development_toolchain else "pinned"
        environment.update({"purpose": "host benchmark smoke/capability check, not a performance baseline",
                            "mode": args.mode, "operation": args.operation,
                            "packageResolvedSHA256": hashlib.sha256(lock_before).hexdigest(),
                            "exportStatistic": "p99; unscaled outer-iteration values",
                            "framesPerSmokeIteration": 1000, "samplesPerFrame": 1024,
                            "frameworkScalingFactor": 1,
                            "operationsPerCapabilityIteration": 1,
                            "environmentScope": "reader only" if args.operation == "baseline-read" else "current execution"})
        (output / "environment.json").write_text(ci.redact(json.dumps(environment, indent=2)) + "\n")
        (output / "resolution.json").write_bytes(lock_before)
        common = swift_arguments(args.mode)
        plugin = ["swift", "package", *common, "--allow-writing-to-package-directory", "benchmark",
                  "--target", "VoiceDSPBenchmarks"]
        with (output / "commands.log").open("w") as log:
            def run(command):
                ci.run_command(command, log, result["commands"])

            run([sys.executable, "Tools/verify-provenance.py"])
            if args.operation in ("run", "list", "baseline-update", "baseline-compare"):
                run(["swift", "build", *common, "--product", "WorkloadCheck"])
                binary_dir = Path(ci.capture("swift", "build", *common, "--show-bin-path"))
                workload = json.loads(ci.capture(str(binary_dir / "WorkloadCheck")))
                if workload["mode"] != args.mode or not workload["outputChanged"]:
                    raise ValueError("Optimized workload probe or trait selection failed")
                (output / "workload.json").write_text(json.dumps(workload, indent=2) + "\n")
                operations = [{"id": SMOKE, "role": "preparedKernel",
                               "framesPerIteration": workload["framesPerBatch"],
                               "boundary": "gain and energy on a preallocated 1024-sample buffer, repeated 1000 times"}]
                if args.mode == "allocation":
                    operations.append({"id": PROBE, "role": "instrumentationControl", "operationsPerIteration": 1})
                workload_manifest = {
                    "schemaVersion": 1, "mode": args.mode, "caseFile": "workload.json",
                    "caseFileSHA256": sha(output / "workload.json"),
                    "environmentFile": "environment.json", "environmentFileSHA256": sha(output / "environment.json"),
                    "denominator": "one recorded outer iteration", "operations": operations}
                run([*plugin, "list"])
                checkout = ROOT / ".build" / args.mode / "checkouts" / "benchmark"
                selected = json.loads(ci.capture("swift", "package", "--package-path", str(checkout), "dump-package"))
                declared = json.loads((ROOT / "Configuration/benchmark.json").read_text())["framework"]
                manifest_hash = hashlib.sha256((checkout / declared["selectedManifest"]).read_bytes()).hexdigest()
                if selected["toolsVersion"]["_version"] != declared["manifestToolsVersion"] or manifest_hash != declared["manifestSHA256"]:
                    raise ValueError("Selected benchmark manifest differs from the reviewed declaration")
                result["frameworkManifest"] = declared
                listing = (output / "commands.log").read_text()
                if SMOKE not in listing or ((PROBE in listing) != (args.mode == "allocation")):
                    raise ValueError("Plugin discovery does not match the requested mode")
                result["binary"] = inspect_binary(binary_dir / "VoiceDSPBenchmarks", args.mode)
            baseline = f"{args.mode}-{args.baseline}"
            export = ["--format", "jsonSmallerIsBetter", "--path", str(output)]
            if args.operation == "baseline-read":
                run([*plugin, "baseline", "read", baseline, *export])
            elif args.operation in ("run", "baseline-update", "baseline-compare"):
                if args.operation == "baseline-compare" and not baseline_path(baseline).is_file():
                    raise ValueError(f"Missing baseline: {baseline}")
                result.update(catalog=catalog(), before=conditions())
                with capture_baseline(plugin, output, args.mode, run, portable=args.operation == "run",
                                      paired=args.paired_source) as (name, raw, path, capabilities):
                    result["after"] = conditions()
                    result["capturedResultSHA256"] = hashlib.sha256(
                        json.dumps(raw["results"], sort_keys=True).encode()).hexdigest()
                    result["capturedBaseline"] = name
                    if args.operation == "run":
                        result["histogramsSHA256"] = sha(output / "histograms.json")
                        path.rename(output / "Current_run.json")
                    elif args.operation == "baseline-update":
                        replace_baseline(raw, baseline)
                    elif args.operation == "baseline-compare":
                        # Two names compare stored samples: no second measurement run.
                        run([*plugin, "baseline", "compare", baseline, name])
                    result["capabilities"] = capabilities
            if args.operation in ("run", "baseline-update", "baseline-read", "baseline-compare"):
                exports = [p for p in output.glob("*.json") if p.name not in {
                    "environment.json", "resolution.json", "workload.json", "result.json", "captured-baseline.json", "histograms.json"}]
                if len(exports) != 1:
                    raise ValueError(f"Expected one fresh benchmark export; found {len(exports)}")
                result["capabilities"] = validate_results(json.loads(exports[0].read_text()), args.mode)
                result["export"] = exports[0].name
            if args.operation != "baseline-read":
                if "export" in result:
                    workload_manifest.update(exportFile=result["export"], exportFileSHA256=sha(output / result["export"]))
                (output / "workload-manifest.json").write_text(json.dumps(workload_manifest, indent=2) + "\n")
                result["workloadManifestSHA256"] = sha(output / "workload-manifest.json")
            result["status"] = "passed"
    except (OSError, ValueError, KeyError, RuntimeError, subprocess.SubprocessError) as error:
        result["error"] = ci.redact(str(error))
        print(result["error"], file=sys.stderr)
    finally:
        if lock.read_bytes() != lock_before:
            result["status"] = "failed"
            result["error"] = "Package.resolved changed during a locked benchmark operation"
        (output / "result.json").write_text(json.dumps(result, indent=2) + "\n")
    return 0 if result["status"] == "passed" else 1


if __name__ == "__main__":
    sys.exit(main())
