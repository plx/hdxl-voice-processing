"""Representative production pairs use the existing #55 receipt and validation boundaries."""
import datetime
import gzip
import json
import math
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
CPPS = {"cpp", "cpps", "rollingCPPS"}
CORE = CPPS | {"yin", "trackedYin", "rms", "meanSquare", "peak", "kWeightedMeanSquare", "levelDBFS",
               "samplePeakDBFS", "clippingFraction", "crest"}
FULL = (CORE | {"hnrDB", "hnrPeriodicity", "swipePrime", "swipePrimeStrength", "spectrogram", "ltas",
                "ltsf", "speechInterval", "h1h2", "correctedH1H2", "pulses"}
        | {f"{prefix}{rank}" for prefix in ("formant", "bandwidth") for rank in range(1, 6)}
        | {f"{prefix}.{measure}" for prefix in ("frame", "ltas")
           for measure in ("bandEnergyRatio", "centroid", "flatness", "rollOff", "slope", "spread")}
        | {"jitter." + key for key in ("absolute", "ddp", "local", "ppq5", "rap")}
        | {"shimmer." + key for key in ("apq11", "apq3", "apq5", "db", "dda", "local")})
LANES = {"cpps": CPPS, "core": CORE, "full": FULL, "separateSpectra": FULL}


def validate_metric(metric):
    counts = metric["statusCounts"]
    if (not isinstance(counts, dict) or not counts
            or any(type(v) is not int or v < 0 for v in [metric["available"], metric["unavailable"], *counts.values()])
            or sum(counts.get(k, 0) for k in ("available", "finite", "measured", "voiced")) != metric["available"]
            or sum(counts.values()) != metric["available"] + metric["unavailable"] or not sum(counts.values())
            or type(metric["fingerprint"]) is not int or not 0 <= metric["fingerprint"] < 2**64
            or type(metric["sum"]) not in (int, float) or not math.isfinite(metric["sum"])):
        raise ValueError("Missing scientific measurements or invalid status coverage")


def validate_science(row):
    """Require measured outputs for every phase and every worker of the governed fixture."""
    kind, operation, _ = row["name"].split(".")
    composition = "cpps" if kind == "phase" else operation
    recipe = row.get("recipe")
    if (not isinstance(recipe, dict) or recipe.get("composition") != composition
            or not isinstance(recipe.get("schedule"), dict) or not recipe["schedule"].get("cpps")
            or not isinstance(recipe.get("rollingCPPS"), dict) or not recipe["rollingCPPS"].get("measurement")
            or not isinstance(recipe.get("scheduleIdentity"), dict)
            or not re.fullmatch("[0-9a-f]{64}", recipe["scheduleIdentity"].get("sha256", ""))
            or (composition in ("full", "separateSpectra") and not recipe.get("extensions"))):
        raise ValueError("Missing or incompatible scientific recipe")
    results = row.get("results")
    if kind == "phase":
        phase = row.get("phase")
        if (results != [] or not row.get("measurementBoundary") or not isinstance(phase, dict)
                or phase.get("phase") != operation or not phase.get("measuredOutputs")):
            raise ValueError("Missing phase measurements")
        validate_metric(phase["measuredOutputs"])
        if phase["measuredOutputs"]["statusCounts"] != {"available": 1}:
            raise ValueError("Phase requires one measured output")
    else:
        if (not isinstance(results, list) or len(results) != (2 if kind == "pair" else 1)
                or any(result != results[0] for result in results)):
            raise ValueError("Missing or inconsistent scientific results")
        for result in results:
            if (not isinstance(result, dict) or result.get("epochs") != 1 or result.get("analyzedSamples") != 8000
                    or not isinstance(result.get("lanes"), dict) or result["lanes"].keys() != LANES[composition]):
                raise ValueError("Incomplete scientific results")
            for metric in result["lanes"].values():
                validate_metric(metric)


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
            or records[0]["fixture"].get("sampleRate") != 16000 or records[0]["fixture"].get("sampleCount") != 8000
            or not re.fullmatch("[a-f0-9]{64}", records[0]["fixture"]["pcmSHA256"])):
        raise ValueError("Incomplete or incorrect voice cases")
    for record in records:
        validate_science(record)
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
