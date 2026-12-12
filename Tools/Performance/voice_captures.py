"""Representative production pairs use the existing #55 receipt and validation boundaries."""
import datetime
import gzip
import json
import re
import shutil
import sys

import benchmark
from Performance import command as process, denominators, histograms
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
        process.run(command, cwd=tree, timeout=1200, log=destination.with_suffix(".capture.log"))
    finally:
        entries = list(source.iterdir()) if source.is_dir() else []
        if len(entries) == 1:
            # Only the numeric observations and the approved workload records leave the worktree.
            folder = entries[0]
            destination.mkdir()
            for filename in ("environment.json", "resolution.json", "result.json", "commands.log", "workloads.json",
                             "workload-manifest.json", "distributions.json", "p99.json"):
                if (folder / filename).is_file():
                    shutil.copyfile(folder / filename, destination / filename)
            archive = folder / "raw-baseline.json.gz"
            if archive.is_file():
                acquisition["archiveSHA256"] = sha(archive)
                raw = json.loads(gzip.decompress(archive.read_bytes()))
                acquisition["histogramsSHA256"] = histograms.publish(raw, destination, tree=tree)
            folder.rename(tree / ".build" / folder.name)
    if len(entries) != 1:
        raise ValueError("Missing or duplicate voice output")
    acquisition.update(after=benchmark.conditions(), capture=entries[0].name)
    with (destination / "acquisition.json").open("x") as stream:
        json.dump(acquisition, stream, sort_keys=True, indent=2, allow_nan=False)
        stream.write("\n")


def evidence(directory, result, env, mode, read, digest):
    acquisition = read(directory / "acquisition.json")
    denominators.verify_manifest(directory, result, mode, dict(caseFile="workloads.json", exportFile="p99.json",
                                    environmentFile="environment.json", distributionFile="distributions.json"))
    records = read(directory / "workloads.json")
    if (len(records) != len(CASES) or {"VoiceSuite.Run." + r["name"] for r in records} != CASES
            or any(r["fixture"]["name"] != FIXTURE or r["fixture"] != records[0]["fixture"] for r in records)
            or not re.fullmatch("[a-f0-9]{64}", records[0]["fixture"]["pcmSHA256"])):
        raise ValueError("Incomplete or incorrect voice cases")
    raw = read(directory / "histograms.json")
    stamps = [datetime.datetime.fromisoformat(stamp) for stamp in
              (acquisition["before"]["atUTC"], env["recordedAtUTC"], acquisition["after"]["atUTC"])]
    if (raw["capture"] != acquisition["capture"] or not re.fullmatch("spectral-[0-9a-f]{32}", raw["capture"])
            or acquisition["archiveSHA256"] != result["rawBaselineSHA256"]
            or not re.fullmatch("[0-9a-f]{64}", acquisition["archiveSHA256"])
            or any(t.utcoffset() != datetime.timedelta(0) for t in stamps) or not stamps[0] < stamps[1] < stamps[2]):
        raise ValueError("Unbound voice capture")
    cases = dict(fixture=records[0]["fixture"], casesSHA256=digest(records))
    return raw, cases, acquisition


def verify_export(directory, distributions, read):
    expected = {case: {metric: dict(sampleCount=values["samples"], **{
        field: values[field] for field in ("p50", "p95", "p99", "maximum")})
        for metric, values in row.items()} for case, row in distributions.items()}
    if read(directory / "distributions.json") != expected:
        raise ValueError("Production distributions differ from the captured histograms")
