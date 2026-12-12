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
from Performance import native_report
from Performance.records import sha
from Streaming.build import validate_build
from Streaming.catalog import group_index

CASES = {"paced": ("cpps", "paced"), "burst": ("cpps", "burst"), "full": ("full", "throughput")}
HOST = ("commit", "model", "architecture", "hostOS", "hostOSBuild", "runnerImage", "xcode", "swift", "sdks")


def recovery(row):
    """Rebuild the two 24,000-frame regions and their split final callbacks from the declared schedule."""
    fields = ("consumedFrames", "droppedFrames", "offeredFrames", "drainedBlocks", "offeredCallbacks",
              "overflowChunks", "gapCount", "resetCount", "explicitGapFrames", "admittedRegionCount",
              "sourceDomainFrames", "unknownGaps", "missingFramesWithoutPublishedGapAtStop", "knownMissingFrames")
    if any(type(row[field]) is not int or row[field] < 0 for field in fields):
        raise ValueError("Expected nonnegative integer frame and callback counts")
    callbacks = [(start, min(start + 512, origin + 24000))
                 for origin in (0, 24960) for start in range(origin, origin + 24000, 512)]
    regions = row["admittedRegions"]
    if (not regions or row["explicitGapFrames"] != 960 or row["offeredCallbacks"] != len(callbacks)
            or row["drainedBlocks"] + row["overflowChunks"] != len(callbacks)
            or row["gapCount"] != len(regions) - 1 or row["resetCount"] != row["gapCount"]):
        raise ValueError("Unexpected callback schedule or gap accounting")
    if (row["admittedRegionCount"] != len(regions) or row["sourceDomainFrames"] != callbacks[-1][1]
            or regions[0][0] != callbacks[0][0] or regions[-1][1] != callbacks[-1][1]
            or row["unknownGaps"] != 0 or row["missingFramesWithoutPublishedGapAtStop"] != 0
            or row["knownMissingFrames"] != row["droppedFrames"] + row["explicitGapFrames"]):
        raise ValueError("Inconsistent source or missing-frame coverage")
    lane = row["lanes"]["cpps"]
    frames = drained = emitted = 0
    previous = -1
    markers = []
    for (start, end), interval in zip(regions, lane["recovery"], strict=True):
        if type(start) is not int or type(end) is not int or start <= previous or start >= end:
            raise ValueError("Invalid or overlapping admitted regions")
        accepted = [(a, b) for a, b in callbacks if start <= a and b <= end]
        if (not accepted or accepted[0][0] != start or accepted[-1][1] != end
                or sum(b - a for a, b in accepted) != end - start):
            raise ValueError("Admitted regions do not match callback boundaries")
        frames += end - start
        drained += len(accepted)
        previous = end
        first = interval["firstValid"]["cpps"]
        if (interval["start"] != start or interval["end"] != end or type(interval["emitted"]) is not int
                or interval["emitted"] <= 0 or not first
                or type(first["sourceFramesUntilFirstValidWindowEnd"]) is not int
                or not 0 < first["sourceFramesUntilFirstValidWindowEnd"] <= end - start
                or type(first["observedAfterFirstCallbackNS"]) is not int or first["observedAfterFirstCallbackNS"] <= 0):
            raise ValueError("Missing valid CPPS publication in a recovered region")
        markers.append(dict(start=start, end=end, firstValid=first))
        emitted += interval["emitted"]
    outcomes = lane["outcomes"]["cpps"]
    if (type(lane["frames"]) is not int or any(type(value) is not int or value < 0 for value in outcomes.values())
            or sum(outcomes.values()) != emitted
            or frames != row["consumedFrames"] or frames + row["droppedFrames"] != row["offeredFrames"]
            or drained != row["drainedBlocks"] or emitted != lane["frames"]
            or outcomes["available"] < len(markers)):
        raise ValueError("Inconsistent frame, drain or recovery totals")
    return markers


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
                or not re.fullmatch("[0-9a-f]{64}", rec["referenceSHA256"])
                or rec["referenceSHA256"] != row["scienceSHA256"]
                or not re.fullmatch("[0-9a-f]{64}", rec["xmlSHA256"])
                or rec["unmatchedIntervals"] != 0 or rec["approvedNumericMetadataOnly"] is not True):
            raise ValueError("Trace output or acquisition schedule differs from the recorded reference")
        markers = recovery(row)
        expected = rec["expectedCounts"]
        events = {"CaptureHandoff", "Dequeue", "Overrun"}
        stages = {"ResultPublication", "CPPSSmoothing", "CPPSFitting"}
        if (not events <= rec["events"].keys() or not stages <= rec["stagesNS"].keys()
                or rec["events"].keys() & rec["stagesNS"].keys()):
            raise ValueError("Missing or misclassified events or timed intervals")
        counts = {k: rec["events"][k] for k in events}
        counts.update({k: rec["stagesNS"][k]["count"] for k in stages})
        counts["ResultDelivery"] = rec["deliveryMarkerCount"]
        subscribers = [row[name] for name in ("fast", "slow", "paused")]
        if any(type(s[k]) is not int or s[k] < 0 for s in subscribers for k in ("accepted", "delivered")):
            raise ValueError("Invalid publication counts")
        if (expected.keys() != counts.keys()
                or any(type(count) is not int or type(counts[k]) is not int or count <= 0 or counts[k] != count
                       for k, count in expected.items())
                or expected["Overrun"] != row["gapCount"]
                or expected["CPPSFitting"] != row["lanes"]["cpps"]["outcomes"]["cpps"]["available"]
                or expected["CPPSSmoothing"] != expected["CPPSFitting"]
                or expected["ResultPublication"] != row["fast"]["accepted"]
                or expected["ResultDelivery"] != sum(s["delivered"] for s in subscribers)
                or any(s["delivered"] > s["accepted"] for s in subscribers)
                or expected["Dequeue"] != row["drainedBlocks"] or expected["CaptureHandoff"] != row["drainedBlocks"]
                or (key == "burst" and (row["droppedFrames"] <= 0 or row["gapCount"] < 2))):
            raise ValueError("Incomplete CPPS, overrun or recovery evidence")
        recordings[key] = dict(schedule, xmlSHA256=rec["xmlSHA256"], disabledScienceSHA256=rec["referenceSHA256"],
                               stages=expected, recovery=markers, consumedFrames=row["consumedFrames"], droppedFrames=row["droppedFrames"])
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
    output = native_report.output_path(args.output, ROOT)
    group, overhead = group_index(args.overhead)
    if group != "overhead":
        raise ValueError("Expected the overhead group")
    report = join(json.loads(args.trace.read_bytes(), object_pairs_hook=native_report.unique,
                             parse_constant=native_report.finite, parse_float=native_report.finite), overhead)
    report["traceReceiptSHA256"] = sha(args.trace)
    with output.open("x") as stream:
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
