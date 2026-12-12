"""Check one B08 host receipt and derive statistics from the retained observations."""
import hashlib
import json
import math
from pathlib import Path
import re
import statistics
import uuid
from datetime import datetime, timedelta

MAX_SAMPLES = 262144
SECOND = 1_000_000_000
MIN_SUSTAINED = 900
WARMUP = 30 * SECOND
LANES = {"none": set(), "cpps": {"cpps"}, "core": {"cpps", "levels", "yin"},
         "full": {"cpps", "levels", "yin", "hnr", "swipePrime"}}
# Actual mono interleaved Float32 schedule identities, independently checked
# against the B05 streaming profile implementation. Input geometry is in the ID.
REPLAY = {
    44100: {
        "cpps": "9fc1a643a7026920931a7a2ac98499ee77070a0bc1f44115ef4485c2fa302a08",
        "core": "21bbd978c7a8ea623ecfde5838e0be219074931ef685ee0b5b1ea17fba336e67",
        "full": "c637af5e3a2397e8efcae13f472b0893afdbbc2b615ed6ebb14c12863e142251",
    },
    48000: {
        "cpps": "6cac8157c3a0bb5365071c29fc05787ddb4c43f12e0e5e93d2f78fbc823c4d2b",
        "core": "e1af57f993a86612c70328d702727519526365c20f4bae654f6159cf63bb83c4",
        "full": "6c6c936d4eb66d604693481c817f38c0bc612ad21a62ecbcec1776dcf4516abe",
    },
}


def require(ok, message):
    if not ok:
        raise ValueError(message)


def fields(row, required, optional=""):
    keys = set(required.split())
    require(isinstance(row, dict) and keys <= row.keys() <= keys | set(optional.split()),
            "Unexpected receipt fields, missing values or wrong schema")


def count(value, lower=0, upper=2**64-1):
    return type(value) is int and lower <= value <= upper


def number(value):
    return type(value) in (int, float) and math.isfinite(value) and value >= 0


def text(value):
    return isinstance(value, str) and 0 < len(value.strip()) <= 256 and len(value) <= 256


def sha(data):
    return hashlib.sha256(data).hexdigest()


def load(path, limit=32 << 20):
    def unique(pairs):
        result = dict(pairs)
        require(len(result) == len(pairs), "Duplicate field")
        return result
    with Path(path).open("rb") as handle:
        data = handle.read(limit+1)
    require(len(data) <= limit, "Oversized receipt")
    return json.loads(data, object_pairs_hook=unique), sha(data)


def distribution(values):
    if not values:
        return None
    ordered = sorted(values)
    return {"count": len(values), "max": ordered[-1],
            **{f"p{p}": ordered[math.ceil(p * len(values) / 100) - 1] for p in (50, 95, 99)}}


def check_header(r):
    fields(r, "schemaVersion trialID plan host startedUTC startUptimeNS activeStartNS activeEndNS "
           "interrupted preparedBytes series", "queue profileID")
    require(count(r["schemaVersion"], 1, 1) and text(r["trialID"]) and uuid.UUID(r["trialID"]).version == 4,
            "Invalid trial identity")
    require(text(r["startedUTC"]) and datetime.fromisoformat(r["startedUTC"]).utcoffset() == timedelta(0),
            "Expected UTC start")
    require(type(r["interrupted"]) is bool and count(r["startUptimeNS"], 1)
            and count(r["activeStartNS"]) and count(r["activeEndNS"], r["activeStartNS"] + 1)
            and count(r["preparedBytes"]), "Invalid clocks or prepared bytes")
    host = r["host"]
    fields(host, "revision sourceState system osBuild deviceModel architecture platform configuration",
           "runnerEnvironmentSHA256")
    require(all(map(text, host.values())) and host["configuration"] in ("debug", "release")
            and host["platform"] in ("macOS", "iOS", "iOS Simulator")
            and host["sourceState"] in ("clean", "dirty", "unavailable")
            and (re.fullmatch("[0-9a-f]{40}", host["revision"]) or
                 (host["revision"] == "unavailable" and host["sourceState"] != "clean")),
            "Invalid developer host")
    if "runnerEnvironmentSHA256" in host:
        require(re.fullmatch("[0-9a-f]{64}", host["runnerEnvironmentSHA256"]), "Bad runner binding")
    plan = r["plan"]
    fields(plan, "source tier seconds rate diagnostics")
    source, tier = plan["source"], plan["tier"]
    analysis = source in ("replay", "live")
    require(source in ("idle", "replay", "capture", "live") and text(tier) and tier in LANES
            and (tier != "none") == analysis and count(plan["rate"]) and plan["rate"] in REPLAY
            and count(plan["seconds"], 1, 1800) and plan["diagnostics"] in ("disabled", "sampled", "detailed")
            and (analysis or plan["diagnostics"] == "disabled"), "Invalid mode or profile")
    if analysis:
        require(text(r.get("profileID")) and re.fullmatch("[0-9a-f]{64}", r["profileID"])
                and r["preparedBytes"] > 0, "Missing profile or prepared storage")
        if source == "replay":
            require(r["profileID"] == REPLAY[plan["rate"]][tier], "Wrong replay profile")
    else:
        require("profileID" not in r and r["preparedBytes"] == 0, "Unexpected control profile")
    require(r["interrupted"] or r["activeEndNS"] - r["activeStartNS"] >= plan["seconds"] * SECOND,
            "Short trial marked complete")


def check_series(r, failures, gaps):
    s, plan = r["series"], r["plan"]
    fields(s, "readings lanes blocks frames processingNS sizes cppsAgeNS missingAges omittedAges "
           "knownGapFrames unknownGaps resets readyNS finishedNS", "peakRSS liveProfileJSON")
    if "liveProfileJSON" in s:
        require(plan["source"] == "live", "Unexpected native profile")
    require(all(count(s[k]) for k in ("blocks", "frames", "missingAges", "omittedAges",
                                      "knownGapFrames", "unknownGaps", "resets", "readyNS", "finishedNS")),
            "Invalid series counters")
    require(s["finishedNS"] >= s["readyNS"] >= r["activeStartNS"]
            and (r["interrupted"] or s["finishedNS"] >= r["activeEndNS"]),
            "Inconsistent end time")
    require("peakRSS" not in s or count(s["peakRSS"], 1), "Invalid peak RSS")
    for key in ("processingNS", "cppsAgeNS", "sizes"):
        require(isinstance(s[key], list) and len(s[key]) <= MAX_SAMPLES
                and all(count(v, 1 if key == "sizes" else 0) for v in s[key]), "Invalid raw series")
    require(len(s["processingNS"]) == len(s["sizes"]) == min(MAX_SAMPLES, s["blocks"])
            and sum(s["processingNS"]) <= s["finishedNS"] - s["readyNS"], "Missing block timings")
    if s["processingNS"]:
        require(any(s["processingNS"]), "Processing clock never advanced")
        if 0 in s["processingNS"]:
            gaps.append("some drains below clock resolution")
    if s["blocks"] > MAX_SAMPLES or s["omittedAges"]:
        gaps.append("raw observation capacity reached")
    lanes = s["lanes"]
    expected = LANES[plan["tier"]]
    require(isinstance(lanes, dict) and lanes.keys() <= expected, "Unexpected algorithm")
    if lanes.keys() != expected:
        gaps.append("missing algorithm output")
    for key, lane in lanes.items():
        fields(lane, "emitted available", "firstValidNS")
        require(count(lane["emitted"], 1) and count(lane["available"], 0, lane["emitted"])
                and ("firstValidNS" in lane) == (lane["available"] > 0), "Bad lane totals")
        if lane["available"]:
            require(count(lane["firstValidNS"], s["readyNS"], s["finishedNS"]), "Bad first result time")
        else:
            gaps.append(f"no eligible {key} result")
    if plan["source"] == "replay":
        require(all(x <= s["finishedNS"] - r["activeStartNS"] for x in s["cppsAgeNS"]),
                "Replay result predates source")
    require(len(s["cppsAgeNS"]) + s["missingAges"] + s["omittedAges"] ==
            lanes.get("cpps", {}).get("available", 0), "Missing CPPS observations")
    if plan["source"] == "replay" and s["cppsAgeNS"] and not s["missingAges"]:
        require(s["cppsAgeNS"][0] <= lanes["cpps"]["firstValidNS"] - r["activeStartNS"],
                "First CPPS result predates replay origin")
    if s["missingAges"]:
        gaps.append("unobservable result ages")
    if s["unknownGaps"] or s["knownGapFrames"] or s["resets"]:
        failures.append("discontinuous input")


def verify_live_profile(r):
    """Substitute mono geometry in the canonical profile and require the pinned replay digest."""
    q, plan = r["queue"], r["plan"]
    profile = r["series"].get("liveProfileJSON")
    expected = REPLAY[plan["rate"]][plan["tier"]]
    if profile is None and (q["channels"], q["layout"]) == (1, "interleaved"):
        require(r["profileID"] == expected, "Wrong mono live profile")
        return
    require(isinstance(profile, str) and len(profile) <= 65536 and sha(profile.encode()) == r["profileID"],
            "Missing or mismatched live profile")

    def geometry(channels, layout):
        fmt = dict(sampleRate=plan["rate"], channelCount=channels, encoding="float32", layout=layout)
        return '"inputFormat":' + json.dumps(fmt, separators=(",", ":"), sort_keys=True)

    original = geometry(q["channels"], q["layout"])
    require(profile.count(original) == 1 and
            sha(profile.replace(original, geometry(1, "interleaved")).encode()) == expected,
            "Wrong live recipe, tier or input geometry")


def populations(tier, rate, frames):
    """One left-aligned hop grid per continuous region, including at most one unavailable tail."""
    hop = rate // 100
    supports = {"levels": 2*hop, "yin": 4*hop+1, "hnr": 12*hop, "swipePrime": 8192, "cpps": 1000}
    result = {}
    for key in LANES[tier]:
        # The streaming conditioner produces floor(N * 10000 / sourceRate) samples.
        length, stride = (frames*10000//rate, 100) if key == "cpps" else (frames, hop)
        complete = max(0, 1+(length-supports[key])//stride)
        tail = int(complete*stride < length)
        result[key] = (complete, tail)
    return result


def check_population(r):
    plan, s = r["plan"], r["series"]
    for key, (complete, tail) in populations(plan["tier"], plan["rate"], s["frames"]).items():
        lane = s["lanes"].get(key, {})
        require(lane.get("emitted", 0) == complete+tail and lane.get("available", 0) <= complete,
                f"Unexpected continuous population for {key}")
        if plan["source"] == "replay":
            require(lane["available"] > 0, f"No eligible replay results for {key}")


def check_queue(r, failures):
    plan, s = r["plan"], r["series"]
    if plan["source"] == "idle":
        require("queue" not in r and not any(s[k] for k in (
            "frames", "blocks", "resets", "unknownGaps", "knownGapFrames")), "Idle control did work")
        return
    q = r.get("queue")
    fields(q, "channels layout slots maximumFrames storageBytes admitted accepted overflow oversized "
           "invalid droppedFrames highWater")
    require(all(count(v) for k, v in q.items() if k != "layout") and 1 <= q["channels"] <= 32
            and q["layout"] in ("interleaved", "planar") and q["slots"] == 16
            and q["storageBytes"] == q["slots"] * q["channels"] * q["maximumFrames"] * 4
            and q["highWater"] <= min(q["accepted"], q["slots"])
            and bool(q["highWater"]) == bool(q["accepted"]), "Invalid queue geometry")
    require(q["admitted"] == q["accepted"] + q["overflow"] + q["oversized"] + q["invalid"]
            and q["accepted"] == s["blocks"] and all(x <= q["maximumFrames"] for x in s["sizes"]),
            "Unreconciled admission counters")
    unretained = s["blocks"] - len(s["sizes"])
    require(unretained <= s["frames"]-sum(s["sizes"]) <= unretained*q["maximumFrames"],
            "Block sizes do not reconcile")
    if q["droppedFrames"] or q["overflow"] or q["oversized"] or q["invalid"]:
        failures.append("replay queue loss" if plan["source"] == "replay" else "capture loss")
    if not s["frames"]:
        failures.append("empty source")
    if plan["source"] == "replay":
        size = plan["rate"]//100
        planned = plan["seconds"] * 100
        require((q["layout"],q["channels"],q["maximumFrames"]) == ("interleaved",1,size)
                and q["admitted"] <= planned and (r["interrupted"] or q["admitted"] == planned)
                and q["droppedFrames"] == q["overflow"]*size
                and not q["invalid"] and not q["oversized"]
                and all(x == size for x in s["sizes"]) and s["frames"] == q["accepted"]*size,
                "Replay geometry or coverage mismatch")
    else:
        require(q["maximumFrames"] == 32768, "Invalid native transfer capacity")
        if plan["source"] == "live":
            verify_live_profile(r)
        active = (r["activeEndNS"] - r["activeStartNS"]) / SECOND
        if abs((s["frames"]+q["droppedFrames"])/plan["rate"]-active) > 0.25:
            failures.append("native delivery duration differs by over 250 ms")
    if not failures:
        check_population(r)


def history(r, gaps):
    s = r["series"]
    samples = s["readings"]
    q = r.get("queue", {})
    require(isinstance(samples, list) and 2 <= len(samples) <= 4096, "Missing resource observations")
    counters = ("chunks", "drops", "processingCount", "ageCount")
    for sample in samples:
        fields(sample, "elapsedNS chunks drops thermal lowPower processingCount ageCount",
               "cpuSeconds residentBytes depth")
        require(all(count(sample[k]) for k in counters) and count(sample["elapsedNS"])
                and sample["thermal"] in ("nominal", "fair", "serious", "critical", "unavailable")
                and type(sample["lowPower"]) is bool
                and ("cpuSeconds" not in sample or number(sample["cpuSeconds"]))
                and ("residentBytes" not in sample or count(sample["residentBytes"], 1))
                # The producer publishes occupancy just before its accepted counter.
                and ("depth" not in sample or (q and count(sample["depth"], 0, q["highWater"]))),
                "Invalid resource observation")
        # There is a single consumer and this sample is taken between drains.
        # Publication can precede the producer's accepted count by one block.
        chunks = sample["chunks"]
        low = max(0, chunks-q.get("highWater", 0))
        require(min(low, MAX_SAMPLES) <= sample["processingCount"] <= min(chunks+1, MAX_SAMPLES),
                "Worker progress inconsistent with queue occupancy")
        if r["plan"]["source"] == "replay":
            # The worker stamps this reading before requesting the transfer
            # snapshot. Its own processed population is stable throughout.
            due = max(0, sample["elapsedNS"]-r["activeStartNS"]) // 10_000_000
            processed = sample["processingCount"]
            require(processed <= due, "Replay progress ahead of source clock")
            # A complete CPPS observation needs 100 ms, then one hop per
            # result. The final partial frame cannot supply a valid age.
            require(sample["ageCount"] <= max(0, processed-9),
                    "Replay age count exceeds acquired support")
    require(samples[0]["elapsedNS"] <= s["readyNS"] and not any(samples[0][k] for k in counters)
            and samples[-1]["elapsedNS"] == s["finishedNS"]
            and samples[-1]["chunks"] == s["blocks"] and samples[-1]["drops"] == q.get("droppedFrames", 0)
            and samples[-1]["processingCount"] == len(s["processingNS"])
            and samples[-1]["ageCount"] == len(s["cppsAgeNS"])
            and (not q or samples[-1].get("depth") == 0), "Incomplete boundary observations")
    for a, b in zip(samples, samples[1:]):
        require(a["elapsedNS"] < b["elapsedNS"] and all(a[k] <= b[k] for k in counters),
                "Nonmonotonic history")
    cpu = [sample["cpuSeconds"] for sample in samples if "cpuSeconds" in sample]
    require(all(a <= b for a, b in zip(cpu, cpu[1:])), "Nonmonotonic CPU history")
    cadence = max(b["elapsedNS"]-a["elapsedNS"] for a,b in zip(samples,samples[1:]))
    if cadence > 3 * SECOND:
        gaps.append("resource observation interval exceeds three seconds")
    if q and not any("depth" in x and r["activeStartNS"] <= x["elapsedNS"] <= r["activeEndNS"]
                     for x in samples[1:-1]):
        gaps.append("no active queue depth observations")
    if any(x["thermal"] == "unavailable" for x in samples):
        gaps.append("unavailable thermal state")
    if any("residentBytes" not in x or "cpuSeconds" not in x for x in samples) or "peakRSS" not in s:
        gaps.append("partial CPU or RSS history")
    if "peakRSS" in s:
        require(all(x.get("residentBytes",0) <= s["peakRSS"] for x in samples), "Peak RSS below observation")
    return samples


def evaluate(r):
    check_header(r)
    failures, gaps = [], []
    if r["interrupted"]:
        failures.append("interrupted trial")
    check_series(r, failures, gaps)
    check_queue(r, failures)
    rows = history(r, gaps)
    plan, s = r["plan"], r["series"]
    if plan["seconds"] < MIN_SUSTAINED:
        gaps.append("short observation")
    # Warm statistics begin at the first actual sample following 30 seconds
    # of acquisition and stop at the last sample inside the active interval.
    warm = [x for x in rows if r["activeStartNS"]+WARMUP <= x["elapsedNS"] <= r["activeEndNS"]]
    first, last = rows[0], rows[-1]
    cpu = None
    if "cpuSeconds" in first and "cpuSeconds" in last:
        cpu = last["cpuSeconds"]-first["cpuSeconds"]
    window = None
    if len(warm) >= 2:
        a,b = warm[0],warm[-1]
        window = dict(startNS=a["elapsedNS"], endNS=b["elapsedNS"],
                      processingNS=distribution(s["processingNS"][a["processingCount"]:b["processingCount"]]),
                      cppsAgeNS=distribution(s["cppsAgeNS"][a["ageCount"]:b["ageCount"]]))
        if plan["source"] != "idle" and not window["processingNS"]:
            gaps.append("no warm processing observations")
        if plan["tier"] != "none" and not window["cppsAgeNS"]:
            gaps.append("no warm CPPS age observations")
        if all("residentBytes" in x for x in warm):
            size = min(30, len(warm)//2)
            window["rssMedianDeltaBytes"] = (statistics.median(x["residentBytes"] for x in warm[-size:])
                                             - statistics.median(x["residentBytes"] for x in warm[:size]))
            window["rssWindowSamples"] = size
        if "cpuSeconds" in a and "cpuSeconds" in b:
            window["cpuSecondsPerWallSecond"] = ((b["cpuSeconds"]-a["cpuSeconds"]) * SECOND
                                                 / (b["elapsedNS"] - a["elapsedNS"]))
    elif plan["seconds"] >= MIN_SUSTAINED:
        gaps.append("missing steady-state history")
    audio = s["frames"]/plan["rate"]
    queue = r.get("queue", {})
    return dict(schemaVersion=1, trialID=r["trialID"], plan=plan,
                acquisitionNS=r["activeEndNS"]-r["activeStartNS"], finishNS=s["finishedNS"],
                readyNS=s["readyNS"], processedSeconds=audio, profileID=r.get("profileID"), lanes=s["lanes"],
                softwareStatus="failed" if failures else "observed", failures=failures, gaps=gaps,
                physicalStatus="pending physical validation (#74)",
                cpuSeconds=cpu, cpuPerAudioSecond=cpu/audio if cpu is not None and audio else None,
                cpuPerWallSecond=cpu * SECOND / (last["elapsedNS"]-first["elapsedNS"]) if cpu is not None else None,
                audioPerWallSecond=audio * SECOND / s["finishedNS"] if audio else None,
                peakRSS=s.get("peakRSS"), preparedBytes=r["preparedBytes"], queue=r.get("queue"),
                processingNS=distribution(s["processingNS"]), cppsAgeNS=distribution(s["cppsAgeNS"]),
                missingAges=s["missingAges"], omittedAges=s["omittedAges"],
                omittedBlocks=s["blocks"]-len(s["sizes"]), sizes=distribution(s["sizes"]),
                backlogFrameUpperBound=queue["highWater"]*queue["maximumFrames"] if queue else None,
                thermal=sorted({x["thermal"] for x in rows}), lowPower=sorted({x["lowPower"] for x in rows}),
                warm=window)
