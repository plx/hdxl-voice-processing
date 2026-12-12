#!/usr/bin/env python3
"""Run the release catalog validator with independent diagnostic and measurement channels."""
import argparse
import json
from pathlib import Path
import sys

from generate import FIXTURES

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import ci
from Performance import native_report


def measure(output):
    path = native_report.destination(output)
    command = ["env", f"HDXL_SYNTHETIC_REPORT={path}", "swift", "test", "-c", "release",
               "--filter", "syntheticNativeValidationPerformance"]
    with (output / "native-validation.log").open("x") as log:
        ci.run_command(command, log, [])
    record = native_report.read(path)
    native_report.validation_trials(record, "synthetic-catalog-decode-contract-hash-validation")
    catalog = json.loads((FIXTURES / "catalog.json").read_bytes())
    if (record.get("catalogIdentity") != catalog["catalogIdentity"]
            or record.get("caseCount") != len(catalog["cases"])):
        raise ValueError("Measured synthetic catalog differs")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    measure(parser.parse_args().output)
