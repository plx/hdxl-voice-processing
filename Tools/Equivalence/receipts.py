"""Reconcile the native worker's counts and identities with its individual observations."""
from array import array
import base64
from collections import Counter
from itertools import islice
import math
import struct
import sys

from AlgorithmSuite.replay import MASK


def require(condition, message):
    if not condition:
        raise ValueError(message)


def status(row):
    tag = row.get("status", "available" if "value" in row else "unavailable")
    return tag + ("." + row["reason"] if "reason" in row else "")


def unpack_bins(sequence):
    values = array("d")
    values.frombytes(base64.b64decode(sequence["values"], validate=True))
    if sys.byteorder != "little":
        values.byteswap()
    require(all(type(r["count"]) is int and r["count"] >= 0 for r in sequence["rows"]), "Invalid spectral row size")
    require(all(math.isfinite(v) and v >= 0 for v in values), "Nonfinite or negative spectral power")
    require(sum(r["count"] for r in sequence["rows"]) == len(values), "Spectral row lengths differ")
    return values


def spectral_digest(sequence):
    """Reconstruct the Swift worker's ordered digest from its published little-endian bins."""
    words = (word for word, in struct.iter_unpack("<Q", base64.b64decode(sequence["values"], validate=True)))
    fingerprint = 14695981039346656037
    count = 0
    for row in sequence["rows"]:
        label = row["status"]
        if label in ("measured", "noEnergy"):
            status = [1 if label == "measured" else 2]
        else:
            require(label.startswith("unavailable."), "Unknown native spectral status")
            reason = label.removeprefix("unavailable.").encode()
            status = [3, len(reason), *reason]
        for word in (row["start"], *status, row["count"]):
            fingerprint = (fingerprint ^ word) * 1099511628211 & MASK
        for word in islice(words, row["count"]):
            fingerprint = (fingerprint ^ word) * 1099511628211 & MASK
            count += 1
    require(next(words, None) is None and count == sum(row["count"] for row in sequence["rows"]),
            "Native spectral digest has the wrong number of bins")
    return dict(rows=len(sequence["rows"]), bins=count, fingerprint=fingerprint)


def validate_spectra(reference, transform_length, separate):
    """Agreement between two empty exports cannot prove that the transforms ran."""
    observed = reference["conformance"]
    spectral = observed["spectra"]
    verification = reference["spectralVerification"]
    require(spectral.keys() == {"spectrogram", "ltas"} and
            verification["spectrogram"] == verification["accumulationInput"],
            "Incomplete shared-transform verification")
    for key, digest in (("spectrogram", "spectrogram"), ("ltas", "longTermSpectrum")):
        sequence = spectral[key]
        readings = observed["values"][key]
        rows = sequence["rows"]
        require(rows and len(rows) == len(readings), f"Missing spectral rows: {key}")
        if key == "spectrogram":
            require(reference["spectralRows"] == len(rows) * (2 if separate else 1),
                    "Spectrogram work count differs from emitted rows")
        else:
            require([row["start"] for row in rows] == [c["sourceOffset"] for c in observed["completions"]],
                    "LTAS must contain one row per acquired region")
        bins = unpack_bins(sequence)
        offset = 0
        for row, reading in zip(rows, readings):
            tag = status(reading)
            require(row["start"] == reading["sample"] and row["status"] == tag,
                    f"Spectral row position or status differs: {key}")
            if tag in ("measured", "noEnergy"):
                require(row["count"] == transform_length // 2 + 1 and reading.get("value") == bins[offset],
                        f"Spectral width or first bin differs: {key}")
            else:
                require(tag.startswith("unavailable.") and row["count"] == 0 and "value" not in reading,
                        f"Invalid unavailable spectral row: {key}")
            offset += row["count"]
        require(spectral_digest(sequence) == verification[digest], f"Native spectral digest differs: {key}")


def validate_completions(observed, composition):
    """Count scheduled emissions once per algorithm, including reported partial tails."""
    representative = {"cpps": "cpps.cpps"}
    if composition != "cpps":
        representative.update(levels="levels.rms", yin="yin.fundamentalFrequency")
    if composition in ("full", "separateSpectra"):
        representative.update(hnr="hnr.harmonicToNoiseRatio", swipePrime="swipePrime.fundamentalFrequency")
    support = observed["support"]
    counts = {stage: Counter(row["epoch"] for row in support[key]) for stage, key in representative.items()}
    for key, rows in support.items():
        stage = key.split(".")[0]
        require(stage in counts and Counter(row["epoch"] for row in rows) == counts[stage],
                f"Support count differs from scheduled emissions: {key}")
    cpps_rows = support["cpps.cpps"]
    for frame, scalar in zip(cpps_rows, observed["values"]["cpps"], strict=True):
        outcome = frame["outcome"]
        require(frame["dependencyStart"] == scalar["sample"] and status(outcome) == status(scalar)
                and outcome.get("estimate", {}).get("value") == scalar.get("value"),
                "CPPS scalar differs from its scheduled observation")
    available = Counter(row["epoch"] for row in cpps_rows if row["outcome"]["status"] == "available")
    for epoch, record in enumerate(observed["completions"]):
        framing = record["framing"]
        require(framing.keys() == representative.keys() - {"cpps"}, "Unexpected enabled stages at completion")
        require(type(record["emittedFrames"]) is int and
                record["emittedFrames"] == sum(c[epoch] for c in counts.values()),
                f"Completion frame count differs from emissions in epoch {epoch}")
        cpps = record["cpps"]
        require(type(cpps["frames"]) is int and type(cpps["available"]) is int
                and cpps["frames"] == counts["cpps"][epoch] and cpps["available"] == available[epoch],
                f"CPPS completion differs from observations in epoch {epoch}")
        for stage, frame in framing.items():
            tail = frame["disposition"] == "unavailablePartial"
            require(frame["cancelled"] is False and frame["source"] == record["source"]
                    and type(frame["completeFrames"]) is int and frame["completeFrames"] >= 0
                    and frame["completeFrames"] + int(tail) == counts[stage][epoch],
                    f"Framing completion differs from observations for {stage} in epoch {epoch}")
        if "hnr" in counts:
            totals = (record["hnrAvailableFrames"], record["hnrUnavailableFrames"])
            require(all(type(n) is int and n >= 0 for n in totals) and sum(totals) == counts["hnr"][epoch],
                    f"HNR completion differs from observations in epoch {epoch}")
        else:
            require("hnrAvailableFrames" not in record and "hnrUnavailableFrames" not in record,
                    "Disabled HNR stage reported observations")


def validate_quality(key, row):
    # These lanes pass MeasurementOutcome through SuiteResult.record. Other lanes
    # have distinct native outcome types or separate schedule support records.
    typed = key in {"rms", "meanSquare", "peak", "kWeightedMeanSquare", "crest", "h1h2", "correctedH1H2"}
    typed |= key.startswith(("formant", "bandwidth", "frame.", "ltas."))
    require(("quality" in row) == (typed and "value" in row), f"Missing or unexpected estimate quality: {key}")
    if "quality" in row:
        quality = row["quality"]
        require(isinstance(quality, dict) and set(quality) in ({"warnings"}, {"warnings", "confidence"}),
                f"Invalid quality fields: {key}")
        warnings = quality["warnings"]
        allowed = {"clipping", "lowConfidence", "partialCoverage", "exploratoryApplicability"}
        require(isinstance(warnings, list) and all(isinstance(w, str) and w in allowed for w in warnings)
                and warnings == sorted(set(warnings)), f"Invalid measurement warnings: {key}")
        if "confidence" in quality:
            confidence = quality["confidence"]
            require(type(confidence) in (int, float) and 0 <= confidence <= 1,
                    f"Invalid measurement confidence: {key}")


REJECTION_FIELDS = {
    "jitter": {"aboveMaximum", "belowMinimum", "bothAdjacentRatios", "ratioPairs"},
    "shimmer": {"aboveMaximumPairs", "amplitudeRatioPairs", "belowMinimumPairs", "insufficientSupport",
                "periodExclusion", "zeroAmplitudePairs"},
}
COMMON_REJECTIONS = {"discontinuity", "discontinuousPairs", "excluded", "invalidInput",
                     "missingAcquisition", "silence", "unreliable"}


def coverage_by_region(reference):
    """Whole cycles require at least one complete YIN window. Keep ineligible regions explicit."""
    observations = reference["conformance"]
    records = reference["perturbationCoverage"]
    eligible = [c["sourceOffset"] for c in observations["completions"] if c["framing"]["yin"]["completeFrames"]]
    require(type(reference["omittedPulseRegions"]) is int and len(set(eligible)) == len(eligible)
            and [r["startSample"] for r in records] == eligible and
            len(eligible) + reference["omittedPulseRegions"] == len(observations["completions"]),
            "Missing, duplicated or misplaced cycle coverage")
    for record in records:
        for stage, suffix, neighborhoods in (("jitter", "Period", ("RAP", "PPQ5")),
                                             ("shimmer", "Amplitude", ("APQ3", "APQ5", "APQ11"))):
            data = record[stage]
            fields = ["input" + suffix + "Count", "selected" + suffix + "Count", "accepted" + suffix + "Count"]
            fields += (["meanPeriodCount"] if stage == "jitter" else
                       ["positiveAmplitudeCount", "zeroAmplitudeCount", "normalizationAmplitudeCount"])
            fields.extend(prefix + kind + "Count" for prefix in ("accepted", "candidate")
                          for kind in ("Pair", *(n + "Neighborhood" for n in neighborhoods)))
            require(all(type(data.get(k)) is int and data[k] >= 0 for k in fields)
                    and isinstance(data.get("rejections"), dict)
                    and data["rejections"].keys() == COMMON_REJECTIONS | REJECTION_FIELDS[stage]
                    and all(type(v) is int and v >= 0 for v in data["rejections"].values()),
                    f"Incomplete {stage} coverage")
    return {r["startSample"]: r for r in records}


def validate_route(record):
    prior = record["priorContinuityEpochs"]
    origin = record["routeOrigin"]
    stream = prior[0]["streamID"] if prior else None
    require(isinstance(stream, str) and stream and all(type(p["sequence"]) is int for p in prior)
            and prior == [dict(streamID=stream, sequence=i) for i in range(len(record["gaps"]) + 1)]
            and origin["continuityEpoch"] == dict(streamID=stream, sequence=len(prior)),
            "Analysis continuity epoch reused or skipped across route change")
    require(origin["source"] == dict(epoch=dict(streamID=stream, sequence=1), startSample=0, sampleCount=0,
                                     sampleRate=record["routeSampleRate"]),
            "Unexpected acquisition origin after route change")
