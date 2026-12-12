"""Separate acquisition failures from rejected observations without changing the producer's verdict."""
import gzip
import hashlib
import json
import os
import zlib
from Performance.records import sha


def observations(output, result, name):
    """The producer validates the archived observations, then annotate checks they are still present."""
    compressed = (output / "raw-baseline.json.gz").read_bytes()
    try:
        raw = json.loads(gzip.decompress(compressed))
    except (OSError, EOFError, zlib.error, ValueError) as error:
        raise ValueError("Unreadable measurement archive") from error
    if (not isinstance(raw, dict) or raw.get("baselineName") != name
            or not isinstance(raw.get("machine"), dict) or raw["machine"].get("hostname") != "<host>"
            or not isinstance(raw.get("results"), list) or not raw["results"] or len(raw["results"]) % 2):
        raise ValueError("Missing observations or mismatched archive identity")
    digest = hashlib.sha256(compressed).hexdigest()
    if result.get("rawBaselineSHA256", digest) != digest:
        raise ValueError("Measurement archive changed")
    result["rawBaselineSHA256"] = digest
    return raw


def annotate(output, result, suite):
    raw = output / "raw-baseline.json.gz"
    observed = sha(raw) if raw.is_file() and raw.stat().st_size else None
    if observed and observed == result.get("rawBaselineSHA256"):
        status = "validated" if result["status"] == "passed" else "rejected"
    else:
        status = "unavailable"
        if observed:
            result["unverifiedArchiveSHA256"] = observed
        if result["status"] == "passed":
            result.update(status="failed", error="Raw benchmark evidence is missing, changed or unverified")
    result["measurementAvailability"] = status
    summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary:
        with open(summary, "a") as stream:
            print(f"- {suite} {result['mode']} evidence {status}. See the original receipt in the attempt artifact.", file=stream)
