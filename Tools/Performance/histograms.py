"""Portable observations only. Keep framework storage and hostnames local to each worktree."""
import hashlib
import json
import re

from Performance.records import sha

GEOMETRY = ("subBucketHalfCountMagnitude", "unitMagnitude", "_totalCount", "maxValue", "minNonZeroValue", "counts")


def private_path(tree, name):
    if not re.fullmatch(r"(?:(?:timing|allocation)-capture|spectral)-[0-9a-f]{32}", name):
        raise ValueError("Unknown capture identity")
    return tree / ".build/paired-inputs" / (name + ".json")


def series(results):
    records = []
    for identity, measurements in zip(results[::2], results[1::2], strict=True):
        metrics = []
        for observation in measurements:
            metric, = observation["metric"]
            histogram = observation["statistics"]["histogram"]
            metrics.append(dict(metric=metric, scale=observation["scalingFactor"], units=observation["timeUnits"],
                                warmups=observation["warmupIterations"], bins={k: histogram[k] for k in GEOMETRY}))
        records.append(dict(target=identity["target"], case=identity["name"], metrics=metrics))
    return records


def publish(raw, directory, *, tree=None):
    name = raw["baselineName"]
    if tree is not None:
        path = private_path(tree, name)
        path.parent.mkdir(parents=True, exist_ok=True)
        with path.open("x") as stream:
            json.dump({**raw, "machine": {**raw["machine"], "hostname": "<host>"}}, stream, allow_nan=False)
    machine = raw["machine"]
    host = {key: machine[key] for key in ("processorType", "memory", "processors")}
    host["kernelSHA256"] = hashlib.sha256(machine["kernelVersion"].encode()).hexdigest()
    receipt = dict(schemaVersion=1, capture=name, host=host, series=series(raw["results"]),
                   sourceResultsSHA256=hashlib.sha256(json.dumps(raw["results"], sort_keys=True).encode()).hexdigest())
    path = directory / "histograms.json"
    with path.open("x") as stream:
        json.dump(receipt, stream, separators=(",", ":"), sort_keys=True, allow_nan=False)
        stream.write("\n")
    return sha(path)
