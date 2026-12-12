#!/usr/bin/env python3
"""Run synthetic B08 controls or inspect a private development-host trial."""
import argparse
import json
import os
from pathlib import Path
import statistics
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "Tools"))
import ci
from Performance import command, sustained_budget, sustained_trial as trial

BUDGET = ROOT / "Configuration/performance-budget-v1.json"
HOST = ROOT / ".build/macos-capture-host/MacOSCaptureHost.app/Contents/MacOS/MacOSCaptureHost"
TIERS = ("cpps", "core", "full")


def write(path, data):
    with path.open("x") as output:
        json.dump(data, output, indent=2, sort_keys=True, allow_nan=False)
        output.write("\n")


def runner_toolchain(raw, directory):
    host = raw["host"]
    digest = host.get("runnerEnvironmentSHA256")
    if not digest:
        return None
    evidence = directory / "environment.json"
    trial.require(not evidence.is_symlink(), "Expected adjacent runner environment")
    environment, actual = trial.load(evidence, 1 << 20)
    trial.require(actual == digest and host["platform"] == "macOS" and environment["lane"] == "sustained-replay"
                  and host["revision"] == environment["commit"] and environment["workingTreeDirty"] is False
                  and host["sourceState"] == "clean" and host["osBuild"] == environment["hostOSBuild"]
                  and host["architecture"] == environment["architecture"]
                  and environment["configuration"] == host["configuration"] == "release"
                  and type(environment["pinnedToolchain"]) is bool, "Mismatched runner environment")
    if not environment["pinnedToolchain"]:
        return "development"
    ci.validate_environment(environment, sustained_budget.BUILD)
    return "pinned"


def inspect(path, budget=BUDGET, operator=None):
    raw, digest = trial.load(path)
    result = trial.evaluate(raw)
    result.update(rawSHA256=digest, host=raw["host"], startedUTC=raw["startedUTC"],
                  startUptimeNS=raw["startUptimeNS"], runnerToolchain=runner_toolchain(raw, path.parent))
    context = None
    if operator:
        context, result["contextSHA256"] = sustained_budget.observations(raw, digest, operator)
    result["budget"] = sustained_budget.evaluate(raw, result, context, budget)
    return result


def spread(values):
    values = [x for x in values if x is not None]
    if not values:
        return None
    return dict(count=len(values), minimum=min(values), median=statistics.median(values),
                maximum=max(values), sampleSD=statistics.stdev(values) if len(values) > 1 else None)


def variance(rows):
    """Separate tiers. Never quietly drop a failed repetition or normalize by a shorter signal."""
    summaries = {}
    for tier in ("none", *TIERS):
        group = [x for x in rows if x["plan"]["tier"] == tier]
        if not group:
            continue
        if any(x["softwareStatus"] == "failed" for x in group):
            summaries[tier] = dict(status="incomplete", repetitions=len(group))
            continue
        summaries[tier] = dict(repetitions=len(group), status="descriptive",
                               cpuPerWallSecond=spread(x["cpuPerWallSecond"] for x in group),
                               processingP95NS=spread((x["processingNS"] or {}).get("p95") for x in group),
                               peakRSS=spread(x["peakRSS"] for x in group))
    idle = summaries["none"].get("cpuPerWallSecond")
    if idle:
        for name, row in summaries.items():
            measurement = row.get("cpuPerWallSecond")
            if name != "none" and measurement and measurement["count"] == idle["count"] == row["repetitions"]:
                row["medianCPUPerWallSecondMinusIdle"] = measurement["median"]-idle["median"]
    return summaries


def run(args):
    require_output(args.output)
    environment = ci.environment("release")
    environment["pinnedToolchain"] = False
    try:
        ci.validate_environment(environment, sustained_budget.BUILD)
        environment["pinnedToolchain"] = True
    except RuntimeError:
        if not args.development_toolchain:
            raise
    if environment["workingTreeDirty"] or not HOST.is_file():
        raise ValueError("Build the signed host from a clean checkout first")
    environment.update(lane="sustained-replay", execution="synthetic PCM and idle only")
    folder = ROOT / args.output
    folder.mkdir(mode=0o700, parents=True, exist_ok=False)
    write(folder / "environment.json", environment)
    _, binding = trial.load(folder / "environment.json")
    env = dict(os.environ, HDXL_SUSTAINED_ENVIRONMENT_SHA256=binding)
    executable = trial.sha(HOST.read_bytes())
    results, records = [], []
    seen = set()
    for tier in ("none", *TIERS[:TIERS.index(args.through)+1]):
        idle = tier == "none"
        source = "idle" if idle else "replay"
        mode = "disabled" if idle else args.diagnostics
        for repetition in range(1, args.repeats+1):
            if results and args.cooldown:
                time.sleep(args.cooldown)
            path = folder / f"{tier}-{repetition}.json"
            print(f"{source} {tier} {repetition}/{args.repeats}", file=sys.stderr, flush=True)
            process = command.run([str(HOST), "--sustained", source, tier, str(args.seconds), str(args.rate),
                                   mode, str(path)], check=False, cwd=ROOT, timeout=args.seconds+90,
                                  budget=1 << 20, records=records, env=env)
            result = inspect(path)
            trial.require(process.returncode == int(result["softwareStatus"] == "failed"),
                          "Unexpected exit status for the retained trial")
            host = result["host"]
            trial.require(result["plan"] == dict(source=source, tier=tier, seconds=args.seconds, rate=args.rate,
                                                 diagnostics=mode) and result["trialID"] not in seen
                          and host["configuration"] == "release" and host["platform"] == "macOS"
                          and host["revision"] == environment["commit"] and host["sourceState"] == "clean"
                          and host.get("runnerEnvironmentSHA256") == binding
                          and host["osBuild"] == environment["hostOSBuild"]
                          and host["architecture"] == environment["architecture"]
                          and (not results or results[0]["host"] == host) and trial.sha(HOST.read_bytes()) == executable,
                          "Mismatched executable, source, trial, host or configuration")
            seen.add(result["trialID"])
            results.append(dict(result, file=path.name, repetition=repetition))
    failed = any(x["softwareStatus"] == "failed" for x in results)
    manifest = dict(schemaVersion=1, status="failed" if failed else "observed", executableSHA256=executable,
                    configuredCooldownSeconds=args.cooldown, trials=results, variation=variance(results),
                    commands=records, physicalStatus="pending physical validation (#74)")
    write(folder / "summary.json", manifest)
    print(json.dumps(dict(status=manifest["status"], trials=len(results), variation=manifest["variation"]), indent=2))
    return int(failed)


def require_output(path):
    trial.require(len(path.parts) >= 2 and path.parts[0] == ".build" and ".." not in path.parts,
                  "Use a fresh relative directory under .build")
    current = ROOT
    for part in path.parts:
        current /= part
        trial.require(not current.is_symlink(), "Symlink in trial output")
    trial.require(current.resolve().is_relative_to(ROOT / ".build"), "Output must stay under .build")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="action", required=True)
    batch = sub.add_parser("run", help="only idle and deterministic replay, never microphone input")
    batch.add_argument("output", type=Path)
    batch.add_argument("--seconds", type=int, required=True)
    batch.add_argument("--rate", type=int, default=48000, choices=trial.REPLAY)
    batch.add_argument("--through", default="full", choices=TIERS)
    batch.add_argument("--repeats", type=int, default=1)
    batch.add_argument("--cooldown", type=int, default=0, help="requested seconds between runs")
    batch.add_argument("--diagnostics", default="disabled", choices=("disabled", "sampled", "detailed"))
    batch.add_argument("--development-toolchain", action="store_true", help="allow an unpinned descriptive run")
    prepare = sub.add_parser("prepare", help="create a private operator context template")
    prepare.add_argument("raw", type=Path)
    prepare.add_argument("output", type=Path)
    check = sub.add_parser("inspect", help="recompute a receipt and compare any matching limits")
    check.add_argument("raw", type=Path)
    check.add_argument("--context", type=Path)
    check.add_argument("--budget", type=Path, default=BUDGET)
    args = parser.parse_args()
    if args.action == "run":
        if not (1 <= args.seconds <= 1800 and 1 <= args.repeats <= 10 and 0 <= args.cooldown <= 3600):
            parser.error("Use 1–1800 seconds, 1–10 repetitions and 0–3600 cooldown seconds")
        return run(args)
    if args.action == "prepare":
        raw, digest = trial.load(args.raw)
        trial.evaluate(raw)
        require_output(args.output)
        write(ROOT / args.output, sustained_budget.template(raw, digest))
        return 0
    result = inspect(args.raw, args.budget, args.context)
    print(json.dumps(result, indent=2, sort_keys=True, allow_nan=False))
    return int(result["softwareStatus"] == "failed" or result["budget"]["status"] == "fail")


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (ValueError, TypeError, KeyError, IndexError, OSError, OverflowError, AttributeError, RuntimeError,
            subprocess.SubprocessError, RecursionError) as error:
        sys.exit(f"Sustained trial unavailable: {ci.redact(str(error))}")
