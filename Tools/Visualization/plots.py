#!/usr/bin/env python3
"""Run three fresh Release processes and retain separate synthetic plot phase evidence."""
import argparse
import hashlib
import json
import math
import os
from pathlib import Path
import statistics
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "Tools"))
import ci
from Performance import command as process, native_report

SIZES = {"levelAnalysis": 48, "coalescedDelivery": 48, "hitAndSeek": 48,
         "twoPlots350": 24, "twoPlots800": 24}
EXPECTED = {
    "schemaVersion": 1, "scope": "synthetic-offscreen-plot-phases",
    "timing": "DispatchTime uptime nanoseconds", "warmups": 4, "iterations": 48,
    "diagnostics": "sampled drawing per width and plot, sampled input", "waveSamples": 262_144,
    "matrixColumns": 1019, "matrixBins": 257, "dspSamplesPerIteration": 4800,
    "measurementWindowsIncludingWarmups": (52 * 4800 - 400) // 160 + 1,
    "offersPerIteration": 4096, "coalescedIncludingWarmups": 4095 * 52,
    "bufferHighWater": 1, "replayHitsIncludingWarmups": 52,
    "inputCallsIncludingWarmups": 52, "unavailableWindowsIncludingWarmups": 0,
}


def summarize(record):
    if (not isinstance(record, dict) or set(record) != {*EXPECTED, "waveAndHeatDrawsIncludingWarmups", "durations"}
            or any(type(record[k]) is not type(v) or record[k] != v for k, v in EXPECTED.items())):
        raise ValueError("Wrong scope or workload")
    paints = record["waveAndHeatDrawsIncludingWarmups"]
    if (not isinstance(paints, list) or len(paints) != 52
            or any(not isinstance(row, list) or len(row) != 2
                   or any(type(count) is not int or not 0 < count < 2**64 for count in row)
                   for row in paints)):
        raise ValueError("Each iteration must paint waveform and heatmap data")
    phases = record["durations"]
    if not isinstance(phases, dict) or phases.keys() != SIZES.keys():
        raise ValueError("Missing or unexpected phase")
    output = {}
    for key, n in SIZES.items():
        values = phases[key]
        if (not isinstance(values, list) or len(values) != n
                or any(type(t) is not int or not 0 < t < 2**64 for t in values)):
            raise ValueError(f"Invalid timing samples for {key}")
        times = sorted(values)
        output[key] = {"count": n, "medianNs": statistics.median(times),
                       "p95Ns": times[math.ceil(0.95 * n) - 1], "maximumNs": max(times)}
    return output


def hashes():
    files = [ROOT / name for name in (
        "Package.swift", "Configuration/build.json", ".github/workflows/visualization-evidence.yml",
        "Tools/ci.py", "Tools/Performance/command.py", "Tools/Performance/native_report.py",
        "Tools/Visualization/plots.py", "Tools/Tests/test_visualization_plots.py")]
    for folder in ("Sources", "Tests/HDXLVoiceProcessingVisualizationTests"):
        files.extend(sorted((ROOT / folder).rglob("*.swift")))
    return {str(path.relative_to(ROOT)): hashlib.sha256(path.read_bytes()).hexdigest() for path in files}


def redacted(value):
    if isinstance(value, dict):
        return {key: redacted(v) for key, v in value.items()}
    if isinstance(value, list):
        return [redacted(v) for v in value]
    return ci.redact(value) if isinstance(value, str) else value


def capture(*args):
    return process.run(list(args), cwd=ROOT, timeout=30, budget=64 << 10).stdout.strip()


def run(requested):
    output = native_report.output_path(requested, ROOT)
    output.mkdir(parents=True, exist_ok=False)
    before = hashes()
    env = ci.environment("release")
    ci.validate_environment(env, json.loads((ROOT / "Configuration/build.json").read_bytes()))
    env.update(hardwareModel=capture("sysctl", "-n", "hw.model"),
               scope="Synthetic level analysis, coalesced delivery, hit testing and offscreen rasterization",
               setup="Inputs, display indexes and renderer construction excluded. Four warmups per process.")
    (output / "environment.json").write_text(json.dumps(redacted(env), indent=2, allow_nan=False) + "\n")
    records = []
    command = ["swift", "test", "-c", "release", "--disable-index-store",
               "-debug-info-format", "none", "--filter", "plotPhaseMeasurements"]
    for trial in range(3):
        scratch = output / f"trial-{trial}"
        scratch.mkdir()
        report = native_report.destination(scratch)
        process.run(command, cwd=ROOT, env={**os.environ, "HDXL_PLOT_REPORT": str(report)},
                    timeout=900, budget=8 << 20, log=output / f"process-{trial}.log")
        raw = native_report.read(report)
        summary = summarize(raw)
        records.append({"trial": trial, "raw": raw, "summary": summary})
    if hashes() != before or capture("git", "rev-parse", "HEAD") != env["commit"]:
        raise ValueError("Source changed during trials")
    result = {"schemaVersion": 1, "status": "passed", "physicalEvidence": False,
              "sourceSHA256": before, "command": command, "records": records}
    (output / "result.json").write_text(json.dumps(result, indent=2, allow_nan=False) + "\n")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", required=True, type=Path)
    run(parser.parse_args().output)
