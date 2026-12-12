"""One exclusive output per Swift Testing invocation. Console text is diagnostic only."""
import json
import math
from pathlib import Path
import uuid

# The largest current producer is the 36-trial delivery report (under 2 MiB).
MAX_REPORT_BYTES = 8 << 20


def output_path(requested: Path, root: Path) -> Path:
    """Keep CLI evidence under the project's build directory, outside the source and fixture trees."""
    path = root / requested
    if (requested.is_absolute() or ".." in requested.parts or len(requested.parts) < 2
            or requested.parts[0] != ".build" or path.resolve() != path
            or any(part.is_symlink() for part in (path, *path.parents) if part.is_relative_to(root))):
        raise ValueError("Use a relative evidence path below .build without symlinks or parent traversal")
    return path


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
    with path.open("rb") as stream:
        data = stream.read(MAX_REPORT_BYTES + 1)
    if len(data) > MAX_REPORT_BYTES:
        raise ValueError("Native measurement exceeds the report byte budget")
    return json.loads(data, object_pairs_hook=unique, parse_constant=finite, parse_float=finite)


def validation_trials(record, workload):
    if (not isinstance(record, dict) or type(record.get("schemaVersion")) is not int or record["schemaVersion"] != 1
            or record.get("workload") != workload or record.get("algorithmPerformance") is not False):
        raise ValueError("Wrong native validation workload")
    samples = record.get("trialsSeconds")
    if (not isinstance(samples, list) or len(samples) != 10
            or any(type(x) not in (int, float) or not math.isfinite(x) or x <= 0 for x in samples)):
        raise ValueError("Expected ten positive native trials")
    return samples
