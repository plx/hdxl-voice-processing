"""Representative production pairs use the existing #55 receipt and validation boundaries."""
import datetime
import gzip
import json
import re
import shutil
import subprocess
import sys

import benchmark
from Performance import denominators
from Performance.records import sha

FIXTURE = "filtered-harmonics"
TARGET = "VoiceSuiteBenchmarks"
CONTROL = "Capability.VoiceSuiteAllocationARC"
PREPARED = {"firstOutput", "warmHop", "warmPowerCepstrogram", "warmFromPower", "warmAggregation"}
HEAP = {"mallocCountTotal", "mallocBytesCount", "freeCountTotal", "objectAllocCount"}
COMPOSITIONS = {"single.cpps", "single.core", "single.full", "single.separateSpectra", "pair.full"}
CASES = {f"VoiceSuite.Run.{name}.{FIXTURE}" for name in
         COMPOSITIONS | {"phase." + phase for phase in PREPARED | {"coldSetup"}}}
PREPARED_CASES = {f"VoiceSuite.Run.phase.{name}.{FIXTURE}" for name in PREPARED}


def catalog(root):
    paths = ["Benchmarks/Package.swift", "Benchmarks/Package.resolved", "Configuration/benchmark.json",
             "Configuration/portable-workloads-v1.json", "Tools/AlgorithmSuite/benchmark.py",
             "Tools/AlgorithmSuite/prepare.py", "Tools/SpectralProducts/benchmark.py"]
    for directory in ("Benchmarks/Portable/Sources/VoiceSuiteWorkload", "Benchmarks/Sources/VoiceSuiteWorkloadCheck",
                      "Benchmarks/Benchmarks/VoiceSuiteBenchmarks"):
        files = sorted((root / directory).rglob("*.swift"))
        if not files:
            raise ValueError("Missing production workload sources")
        paths.extend(str(p.relative_to(root)) for p in files)
    return {name: sha(root / name) for name in paths}


def capture(tree, mode, development, destination):
    source = tree / "Benchmarks/.build/artifacts" / ("voice-suite-" + mode)
    if source.exists() and any(source.iterdir()):
        raise ValueError("Expected a fresh voice capture")
    command = [sys.executable, "Tools/AlgorithmSuite/benchmark.py", mode, FIXTURE]
    if development:
        command.append("--development-toolchain")
    acquisition = dict(catalog=catalog(tree), startedAtUTC=datetime.datetime.now(datetime.UTC).isoformat(),
                       frameworkManifest=json.loads((tree / "Configuration/benchmark.json").read_bytes())["framework"],
                       before=benchmark.conditions())
    try:
        subprocess.run(command, cwd=tree, check=True)
    finally:
        entries = list(source.iterdir()) if source.is_dir() else []
        if len(entries) == 1:
            shutil.move(entries[0], destination)
    if len(entries) != 1:
        raise ValueError("Missing or duplicate voice output")
    acquisition.update(after=benchmark.conditions(), capture=entries[0].name)
    with (destination / "acquisition.json").open("x") as stream:
        json.dump(acquisition, stream, sort_keys=True, indent=2, allow_nan=False)
        stream.write("\n")


def raw_bytes(directory):
    return gzip.decompress((directory / "raw-baseline.json.gz").read_bytes())


def evidence(directory, result, env, mode, read, digest):
    acquisition = read(directory / "acquisition.json")
    denominators.verify_manifest(directory, result, mode, dict(caseFile="workloads.json", exportFile="p99.json",
                                    environmentFile="environment.json", distributionFile="distributions.json"))
    records = read(directory / "workloads.json")
    if (len(records) != len(CASES) or {"VoiceSuite.Run." + r["name"] for r in records} != CASES
            or any(r["fixture"]["name"] != FIXTURE or r["fixture"] != records[0]["fixture"] for r in records)
            or not re.fullmatch("[a-f0-9]{64}", records[0]["fixture"]["pcmSHA256"])):
        raise ValueError("Incomplete or incorrect voice cases")
    raw = json.loads(raw_bytes(directory))
    if (raw["baselineName"] != acquisition["capture"] or not re.fullmatch("spectral-[0-9a-f]{32}", raw["baselineName"])
            or sha(directory / "raw-baseline.json.gz") != result["rawBaselineSHA256"]
            or not acquisition["before"]["atUTC"] < env["recordedAtUTC"] < acquisition["after"]["atUTC"]):
        raise ValueError("Unbound voice capture")
    cases = dict(fixture=records[0]["fixture"], casesSHA256=digest(records))
    return raw, cases, acquisition


def verify_export(directory, distributions, read):
    expected = {case: {metric: dict(sampleCount=values["samples"], **{
        field: values[field] for field in ("p50", "p95", "p99", "maximum")})
        for metric, values in row.items()} for case, row in distributions.items()}
    if read(directory / "distributions.json") != expected:
        raise ValueError("Production distributions differ from the captured histograms")
