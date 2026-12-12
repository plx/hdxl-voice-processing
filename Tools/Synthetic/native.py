#!/usr/bin/env python3
"""Run the release catalog validator with independent diagnostic and measurement channels."""
import argparse
import json
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import ci
from Performance import command, native_report


def measure(output):
    output = native_report.output_path(output, ci.ROOT)
    environment = ci.environment("release")
    ci.validate_environment(environment, json.loads((ci.ROOT / "Configuration/build.json").read_bytes()))
    path = native_report.destination(output)
    with (output / "native-environment.json").open("x") as stream:
        json.dump(environment, stream, indent=2, allow_nan=False)
        stream.write("\n")
    command.run(["env", f"HDXL_SYNTHETIC_REPORT={path}", "swift", "test", "-c", "release",
                 "--filter", "syntheticNativeValidationPerformance"], cwd=ci.ROOT, timeout=1200,
                log=output / "native-validation.log")
    record = native_report.read(path)
    native_report.validation_trials(record, "synthetic-catalog-decode-contract-hash-validation")
    catalog = json.loads((ci.ROOT / "Tests/HDXLVoiceProcessingTests/Fixtures/Synthetic/catalog.json").read_bytes())
    if (record.get("catalogIdentity") != catalog["catalogIdentity"] or type(record.get("caseCount")) is not int
            or record["caseCount"] != len(catalog["cases"])):
        raise ValueError("Measured synthetic catalog differs")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    measure(parser.parse_args().output)
