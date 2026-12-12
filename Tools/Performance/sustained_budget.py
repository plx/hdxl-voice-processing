"""Attach private operator observations and compare a sustained trial to #25 limits."""
import hashlib
import json
from pathlib import Path

from Capture import device_trial
from Performance import budgets
from Performance.sustained_trial import count, fields, load, number, require, text

BUILD = json.loads((Path(__file__).resolve().parents[2] / "Configuration/build.json").read_bytes())


def template(raw, digest):
    native = raw["plan"]["source"] in ("capture", "live")
    unavailable = dict(value=None, unit=None, method=None, limitation="unmeasured")
    return dict(schemaVersion=1, trialID=raw["trialID"], rawSHA256=digest, repetition=None,
                xcodeBuild=None, swiftCompilerBuild=None, sdk=None, debuggerAttached=None, profiler=None, ambientConditions=None,
                cooldownSeconds=None, otherLoad=None, powerSource=None, batteryStartPercent=None,
                batteryEndPercent=None, route=None if native else "none", ioBufferSeconds=None,
                captureRecord=None, stimulus=None if native else "generated", traces=[],
                attributableAllocation=unavailable.copy(), energy=unavailable.copy(),
                missedAudioDeadlines=None)


def artifact(folder, item):
    fields(item, "file sha256")
    require(text(item["file"]) and text(item["sha256"]), "Missing evidence path or digest")
    path = Path(item["file"])
    require(not path.is_absolute() and ".." not in path.parts, "Use bundle-relative evidence")
    current = folder
    for part in path.parts:
        current /= part
        require(not current.is_symlink(), "Symlink in evidence path")
    path = current
    require(path.is_file() and path.stat().st_size > 0, "Missing or empty supporting artifact")
    with path.open("rb") as stream:
        digest = hashlib.file_digest(stream, "sha256").hexdigest()
    require(digest == item["sha256"], "Mismatched observation artifact")
    return path


def functional(raw, context, folder):
    path = artifact(folder, context["captureRecord"])
    record, _ = load(path)
    receipt = device_trial.evaluate(record, path.parent)
    host = raw["host"]
    require(receipt["functionalStatus"] == "passed" and receipt["route"] == context["route"]
            and receipt["scenario"] not in device_trial.NO_CAPTURE_CASES
            and receipt["run"]["commit"] == host["revision"]
            and all(receipt["run"][k] == host[k] for k in ("deviceModel", "osBuild", "architecture")),
            "Need a matching, successful #59 input trial")
    last = receipt["epochs"][-1]
    require(last["sampleRate"] == raw["plan"]["rate"] and last["encoding"] == "float32"
            and all(last[k] == raw["queue"][k] for k in ("layout", "channels")),
            "Functional record has different PCM geometry")


def observations(raw, digest, path):
    context, context_hash = load(path, 1 << 20)
    expected = template(raw, digest)
    fields(context, " ".join(expected))
    require(count(context["schemaVersion"], 1, 1) and context["trialID"] == raw["trialID"]
            and context["rawSHA256"] == digest, "Observation belongs to a different trial")
    require(count(context["repetition"], 1) and number(context["cooldownSeconds"])
            and type(context["debuggerAttached"]) is bool
            and all(text(context[k]) for k in ("xcodeBuild", "swiftCompilerBuild", "sdk", "profiler", "ambientConditions", "otherLoad",
                                             "route", "stimulus"))
            and context["powerSource"] in ("AC", "battery", "charging", "full", "unavailable"),
            "Incomplete operator context")
    for k in ("batteryStartPercent", "batteryEndPercent"):
        require(context[k] is None or (number(context[k]) and context[k] <= 100), "Invalid battery observation")
    if raw["host"]["platform"] == "iOS" or context["powerSource"] in ("charging", "battery", "full"):
        require(None not in (context["batteryStartPercent"], context["batteryEndPercent"]),
                "Missing battery readings")
    native = raw["plan"]["source"] in ("capture", "live")
    if native:
        require(context["route"] in device_trial.ROUTES and number(context["ioBufferSeconds"])
                and context["ioBufferSeconds"] > 0, "Missing route or buffer period")
        if context["captureRecord"] is not None:
            functional(raw, context, path.parent)
    else:
        require(context["route"] == "none" and context["ioBufferSeconds"] is None
                and context["captureRecord"] is None and context["stimulus"] == "generated",
                "Unexpected input evidence for a software control")
    require(isinstance(context["traces"], list) and len(context["traces"]) <= 16, "Invalid trace list")
    for item in context["traces"]:
        artifact(path.parent, item)
    for name in ("attributableAllocation", "energy"):
        item = context[name]
        fields(item, "method value unit limitation")
        require(text(item["limitation"]), "Record measurement limitations")
        if item["value"] is None:
            require(item["unit"] is None and item["method"] is None, "Ambiguous unavailable measurement")
        else:
            require(number(item["value"]) and text(item["unit"]) and text(item["method"])
                    and context["traces"], "Missing attributed metric, unit, method or trace")
    if context["missedAudioDeadlines"] is not None:
        require(native and count(context["missedAudioDeadlines"]) and context["traces"],
                "Deadline review requires a native trace")
    return context, context_hash


def scope(raw, context):
    plan, host = raw["plan"], raw["host"]
    schedule = f'b08-v1-{plan["rate"]}Hz-16slots'
    if plan["source"] in ("live", "capture"):
        schedule += "-tap4096"
        if context:
            schedule += f'-{context["route"]}-{float(context["ioBufferSeconds"]).hex()}s'
        else:
            schedule += "-unknown"
    elif plan["source"] == "replay":
        schedule += "-10ms"
    stimulus = (context or {}).get("stimulus", "generated" if plan["source"] == "replay" else "unknown")
    return dict(deviceModel=host["deviceModel"], architecture=host["architecture"], osBuild=host["osBuild"],
                profileID=raw.get("profileID"), workloadID=f'b08-v1-{stimulus}-{plan["seconds"]}s',
                operation=plan["source"], acquisitionScheduleID=schedule)


def evaluate(raw, result, context, path):
    budget, digest = load(path, 1 << 20)
    budgets.validate(budget, path.parent)
    identity = scope(raw, context)
    host, plan = raw["host"], raw["plan"]
    excluded = list(result["gaps"]) + result["failures"]
    if result["runnerToolchain"] == "development":
        excluded.append("unpinned runner environment")
    if budget["status"] != "approved":
        excluded.append("limits deferred")
    elif any(identity[k] != budget[k] for k in budgets.SCOPE):
        excluded.append("different budget scope")
    if (plan["source"] not in ("live", "replay") or plan["diagnostics"] != "disabled"
            or host["configuration"] != "release" or host["sourceState"] != "clean"
            or host["platform"] == "iOS Simulator" or "unavailable" in identity.values()):
        excluded.append("control, traced, simulated or unverified build")
    if not context:
        excluded.append("missing operator observations")
    else:
        sdk = BUILD["sdkVersions"].get(host["platform"])
        if (context["xcodeBuild"] != BUILD["xcodeBuild"] or context["sdk"] != sdk
                or context["swiftCompilerBuild"] != BUILD["swiftCompilerVersion"]):
            excluded.append("unverified toolchain")
        if (context["debuggerAttached"] or context["profiler"] != "none" or context["traces"]
                or context["otherLoad"] != "none" or context["powerSource"] == "unavailable"):
            excluded.append("instrumented, competing load or unknown power")
        if plan["source"] == "live" and not context["captureRecord"]:
            excluded.append("missing functional capture evidence")
        if context["missedAudioDeadlines"]:
            excluded.append("missed audio deadlines")
    if len(result["lowPower"]) > 1 or result["thermal"] != ["nominal"]:
        excluded.append("power transition or non-nominal thermal history")
    timing = result["processingNS"] or {}
    q = result["queue"]
    age = result["cppsAgeNS"] or {}
    values = dict(sustainedCPU=result["cpuPerAudioSecond"], throughput=result["audioPerWallSecond"],
                  processingP50=timing.get("p50"), processingP95=timing.get("p95"), processingP99=timing.get("p99"),
                  resultAge=age.get("max"), memoryCap=result["peakRSS"],
                  backlog=result["backlogFrameUpperBound"] if plan["source"] == "replay" else None,
                  dropouts=q["admitted"]-q["accepted"] if q else None)
    metrics = {}
    for name, unit in budgets.UNITS.items():
        observed = values[name]
        status = "gap"
        limit = None
        if not excluded and observed is not None:
            limit = budget["limits"][name]["value"]
            ok = observed >= limit if name == "throughput" else observed <= limit
            status = "pass" if ok else "fail"
        metrics[name] = dict(unit=unit, observed=observed, status=status, limit=limit)
    states = {item["status"] for item in metrics.values()}
    return dict(status="fail" if "fail" in states else "gap" if "gap" in states else "pass",
                scope=identity, recordSHA256=digest, exclusions=excluded, metrics=metrics)
