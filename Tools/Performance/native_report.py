"""One exclusive output per Swift Testing invocation. Console text is diagnostic only."""
import json
import math
from pathlib import Path
import uuid


def destination(output: Path) -> Path:
    directory = output.resolve() / "native-report"
    directory.mkdir()  # No reuse, even after a failed run.
    return directory / f"samples-{uuid.uuid4().hex}.json"


def unique(items):
    result = {}
    for key, value in items:
        if key in result:
            raise ValueError(f"Duplicate report field {key!r}")
        result[key] = value
    return result


def finite(value):
    number = float(value)
    if not math.isfinite(number):
        raise ValueError("Nonfinite measurement")
    return number


def read(path: Path):
    if list(path.parent.iterdir()) != [path] or path.is_symlink() or not path.is_file():
        raise ValueError("Expected exactly one fresh measurement file")
    return json.loads(path.read_bytes(), object_pairs_hook=unique, parse_constant=finite, parse_float=finite)


def validation_trials(record, workload):
    if (not isinstance(record, dict) or type(record.get("schemaVersion")) is not int or record["schemaVersion"] != 1
            or record.get("workload") != workload or record.get("algorithmPerformance") is not False):
        raise ValueError("Wrong native validation workload")
    samples = record.get("trialsSeconds")
    if (not isinstance(samples, list) or len(samples) != 10
            or any(type(x) not in (int, float) or not math.isfinite(x) or x <= 0 for x in samples)):
        raise ValueError("Expected ten positive native trials")
    return samples
