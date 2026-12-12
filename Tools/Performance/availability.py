"""Separate acquisition failures from rejected observations without changing the producer's verdict."""
import os
from Performance.records import sha


def annotate(output, result, suite):
    raw = output / "raw-baseline.json.gz"
    if raw.is_file() and raw.stat().st_size:
        result["rawBaselineSHA256"] = sha(raw)
        status = "validated" if result["status"] == "passed" else "rejected"
    else:
        status = "unavailable"
        if result["status"] == "passed":
            result.update(status="failed", error="Raw benchmark evidence is missing")
    result["measurementAvailability"] = status
    summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary:
        with open(summary, "a") as stream:
            print(f"- {suite} {result['mode']} evidence {status}. See the original receipt in the attempt artifact.", file=stream)
