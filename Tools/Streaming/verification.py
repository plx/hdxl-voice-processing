#!/usr/bin/env python3
"""Join validated #56 instrumentation overhead to the matching production trace receipts."""
import argparse
import json
import os
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "Tools"))
from Performance.records import sha
from Streaming.build import validate_build
from Streaming.catalog import group_index

CASES = {"paced": ("cpps", "paced"), "burst": ("cpps", "burst"), "full": ("full", "throughput")}
HOST = ("commit", "model", "architecture", "hostOS", "hostOSBuild", "runnerImage", "xcode", "swift", "sdks")


def join(trace, overhead):
    env = trace["toolchain"]
    validate_build(trace["build"], env, trace["binarySHA256"])
    if (trace["schemaVersion"] != 1 or trace["template"] != "Logging" or trace["recordings"].keys() != CASES.keys()
            or trace["build"] != overhead["build"] or trace["binarySHA256"] != overhead["binarySHA256"]
            or env["workingTreeDirty"] is not False or not re.fullmatch("[0-9a-f]{40}", env["commit"])
            or any(env[key] != overhead["environment"][key] for key in HOST)):
        raise ValueError("Trace and overhead require the same clean source, release binary and environment")
    profiles = {}
    for row in overhead["runs"]:
        trial, = row["trials"]
        label, profile = trial["profile"], trial["profileSHA256"]
        if not re.fullmatch("[0-9a-f]{64}", profile) or profiles.setdefault(label, profile) != profile:
            raise ValueError("Instrumentation changed the profile identity")
    if profiles.keys() != {"cpps", "core", "full"} or profiles.keys() != overhead["pairedOverhead"].keys():
        raise ValueError("Missing paired overhead profiles")
    recordings = {}
    for key, (name, load) in CASES.items():
        rec = trace["recordings"][key]
        row = rec["workload"]
        schedule = dict(profile=name, profileSHA256=profiles[name], load=load, mode="detailed", operation="trace",
                        sampleRate=48000, pattern=[512], queueSlots=32, seconds=1, seed=7, offeredFrames=48000)
        if (any(row[field] != value for field, value in schedule.items())
                or row["consumedFrames"] + row["droppedFrames"] != row["offeredFrames"]
                or not re.fullmatch("[0-9a-f]{64}", rec["referenceSHA256"])
                or rec["referenceSHA256"] != row["scienceSHA256"]
                or not re.fullmatch("[0-9a-f]{64}", rec["xmlSHA256"])
                or rec["unmatchedIntervals"] != 0 or rec["approvedNumericMetadataOnly"] is not True):
            raise ValueError("Trace output or acquisition schedule differs from the recorded reference")
        expected = rec["expectedCounts"]
        counts = {**rec["events"], **{stage: v["count"] for stage, v in rec["stagesNS"].items()},
                  "ResultDelivery": rec["deliveryMarkerCount"]}
        if (expected.keys() != {"CaptureHandoff", "Dequeue", "Overrun", "ResultPublication", "ResultDelivery",
                                "CPPSSmoothing", "CPPSFitting"}
                or any(type(count) is not int or count <= 0 or counts[k] != count for k, count in expected.items())
                or expected["Overrun"] != row["gapCount"] or row["gapCount"] != row["resetCount"]
                or expected["Dequeue"] != row["drainedBlocks"] or expected["CaptureHandoff"] != row["drainedBlocks"]
                or (key == "burst" and (row["droppedFrames"] <= 0 or row["gapCount"] < 2))):
            raise ValueError("Incomplete CPPS, overrun or recovery evidence")
        recordings[key] = dict(schedule, xmlSHA256=rec["xmlSHA256"], disabledScienceSHA256=rec["referenceSHA256"],
                               stages=expected, consumedFrames=row["consumedFrames"], droppedFrames=row["droppedFrames"])
    return dict(schemaVersion=1, environment={k: env[k] for k in HOST}, sourceSHA256=trace["build"]["sourceSHA256"],
                binarySHA256=trace["binarySHA256"], recordings=recordings, profiles=profiles,
                overheadReceiptSHA256=overhead["receiptSHA256"], pairedOverhead=overhead["pairedOverhead"],
                timing="diagnostic only", physicalAcceptance="deferred #74")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("trace", type=Path)
    parser.add_argument("overhead", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    group, overhead = group_index(args.overhead)
    if group != "overhead":
        raise ValueError("Expected the overhead group")
    report = join(json.loads(args.trace.read_bytes()), overhead)
    report["traceReceiptSHA256"] = sha(args.trace)
    with args.output.open("x") as stream:
        json.dump(report, stream, sort_keys=True, indent=2, allow_nan=False)
        stream.write("\n")
    if os.environ.get("GITHUB_STEP_SUMMARY"):
        with Path(os.environ["GITHUB_STEP_SUMMARY"]).open("a") as stream:
            print("### Production CPPS, overrun recovery and instrumentation overhead", file=stream)
            print(f"\nSource `{report['environment']['commit']}`. See `verification.json` in the trace artifact.\n", file=stream)
            for profile, modes in report["pairedOverhead"].items():
                for mode in ("sampled", "detailed"):
                    delta = modes[mode]["medianWallDeltaNS"]
                    print(f"- {profile} {mode} minus disabled, median {delta:+,.0f} ns across six pairs", file=stream)


if __name__ == "__main__":
    main()
