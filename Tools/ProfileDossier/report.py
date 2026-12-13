"""Verify and render the v1 measurement register offline. Only stdout receives candidates."""
import argparse
import hashlib
import json
import math
import os
from pathlib import Path
import re
import sys
from uuid import UUID

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "Tools"))
from Scheduling.workloads import expected_cases

MODULE = "HDXLVoiceProcessing"
SOURCES = ROOT / "Sources" / MODULE
DIRECTORY = ROOT / "Documentation/Profiles"
OUTPUT = DIRECTORY / "README.md"
NATIVE = DIRECTORY / "recipes-v1.json"
REGISTRY = DIRECTORY / "registry-v1.json"
CATALOG = "Documentation/Evidence/voice-algorithm-catalog.json"
PRIMITIVES = "Tests/HDXLVoiceProcessingTests/Fixtures/Reference/primitives.json"
BENCHMARKS = "Benchmarks/Benchmarks/ScheduleBenchmarks/ScheduleBenchmarks.swift"
OPERATIONS = "Benchmarks/Sources/ScheduleWorkload/ScheduleCase.swift"
INTERPRETATION = "Documentation/MeasurementProfiles.md"

# This list is deliberately separate from the register. Expanding the scalar
# contract or implementing one of these cases requires a scope decision.
RESERVED = {"calibratedSPL", "spectralSkewness", "spectralKurtosis"}
CLAIMS = {"Reference", "Defined", "Exploratory", "Limited"}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def unique(pairs):
    result = {}
    for key, value in pairs:
        require(key not in result, f"duplicate field {key}")
        result[key] = value
    return result


def finite_number(token):
    value = float(token)
    require(math.isfinite(value), "nonfinite JSON number")
    return value


def read_object(path):
    value = json.loads(path.read_bytes(), object_pairs_hook=unique,
                       parse_float=finite_number, parse_constant=finite_number)
    require(isinstance(value, dict), f"expected JSON object in {path.name}")
    return value


def read(path):
    value = read_object(path)
    require(type(value.get("schemaVersion")) is int
            and value["schemaVersion"] == 1, f"expected v1 in {path.name}")
    return value


def file(name):
    require(re.fullmatch(r"[\w./-]+", name) and not name.startswith("/"), "invalid link")
    path = ROOT
    for part in name.split("/"):
        require(part not in ("", ".", ".."), f"invalid path {name}")
        path /= part
        require(not path.is_symlink(), f"unexpected symlink {name}")
    require(path.is_file() and path.stat().st_size > 0, f"missing or empty {name}")
    return path


def link(name, label):
    return f"[{label}]({os.path.relpath(file(name), DIRECTORY)})"


def fingerprint(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def recipe_hash(item):
    # Bind the public type, actual settings, upstream and emitted units as well as
    # the profile identity. The registry pins these independently of rendering.
    data = json.dumps(item, sort_keys=True, ensure_ascii=False, allow_nan=False, separators=(",", ":"))
    return hashlib.sha256(data.encode()).hexdigest()


def swift_code(path):
    return re.sub(r"//[^\n]*|/\*[\s\S]*?\*/", "", path.read_text())


def source_inventory():
    # Fast gate for ordinary tooling runs. Release checks also use the compiled
    # symbol graph, which includes conditional exports on the selected platform.
    declaration = re.compile(
        r"\b(?:public|open)\s+(?:(?:final|nonisolated|distributed|indirect)\s+)*"
        r"(?:struct|enum|class|actor)\s+(\w+(?:Profile|Configuration))\b")
    names = set()
    for path in SOURCES.rglob("*.swift"):
        names.update(declaration.findall(swift_code(path)))
    return names


def compare(actual, expected, label):
    require(actual == expected, f"{label} differs by {sorted(actual ^ expected)}")


def exported(native, graph=None):
    profiles = {item["type"] for item in native["recipes"].values()}
    settings = {name for name in profiles if name.endswith(("Profile", "Configuration"))}
    # Nested settings, generic descriptor and personal policy are not independent
    # PCM measurements. They have examples in the same native document.
    settings.update(("CPPConfiguration", "CPPSConfiguration", "AnalysisProfile",
                     "PersonalTargetFeedbackConfiguration"))
    compare(source_inventory(), settings, "public configuration inventory")
    if graph is None:
        return
    require(graph["module"]["name"] == MODULE, "wrong module")
    types, methods = set(), []
    enums, type_ids = set(), {}
    expected = {
        "MeasurementKind": set(native["acceptedUnits"]),
        "MeasurementUnit": set(native["units"]),
        "MeasurementWarning": set(native["warnings"]),
        "MeasurementOutcome": {"available", "unavailable"},
        "UnavailabilityReason": set(native["unavailable"]),
    }
    cases = {key: [] for key in expected}
    for symbol in graph["symbols"]:
        if symbol["accessLevel"] not in ("public", "open"):
            continue
        path, kind = symbol["pathComponents"], symbol["kind"]["identifier"]
        if kind in ("swift.struct", "swift.class", "swift.enum", "swift.actor"):
            types.add(".".join(path))
            if kind == "swift.enum" and len(path) == 1:
                enums.add(path[0])
            if len(path) == 1 and path[0] in ("ProfileIdentity", "SpectrogramLayout"):
                type_ids[path[0]] = symbol["identifier"]["precise"]
        elif kind == "swift.enum.case" and len(path) == 2 and path[0] in cases:
            cases[path[0]].append(path[1].split("(")[0])
        elif kind == "swift.method" and path[-1].startswith("identity("):
            methods.append((path, symbol["functionSignature"]))
    for key in cases:
        require(key in enums, f"missing exported enum {key}")
        compare(set(cases[key]), expected[key], key)
        require(len(cases[key]) == len(expected[key]), f"duplicate case {key}")
    compare({name for name in types if name.endswith(("Profile", "Configuration"))},
            settings, "compiled profiles")
    require(profiles <= types, "unexported recipe type")
    # The energy detector binds MaskProvenance. Layout has a profile property
    # and the product enum transports the underlying layout or cepstrogram.
    owners = (profiles | {"AnalysisProfile"}) - {
        "EnergyEligibilityConfiguration", "SpectrogramLayout", "SpectralProductConfiguration"}
    require(set(type_ids) == {"ProfileIdentity", "SpectrogramLayout"}
            and all(type_ids.values()) and len(set(type_ids.values())) == 2, "missing exported type ID")
    identities = set()
    for path, signature in methods:
        returns = signature["returns"]
        if (len(returns) != 1 or returns[0]["kind"] != "typeIdentifier"
                or returns[0]["spelling"] != "ProfileIdentity"
                or returns[0].get("preciseIdentifier") != type_ids["ProfileIdentity"]):
            continue
        parameters = []
        for parameter in signature.get("parameters", []):
            fragments = parameter["declarationFragments"]
            decl = "".join(part["spelling"] for part in fragments)
            identifiers = tuple(part.get("preciseIdentifier") for part in fragments
                                if part["kind"] == "typeIdentifier")
            parameters.append((parameter["name"], decl.partition(":")[2].strip(), identifiers))
        identities.add((".".join(path[:-1]), path[-1], tuple(parameters)))
    required = {(name, "identity()", ()) for name in owners - {"SpectralShapeProfile"}}
    required.add(("SpectralShapeProfile", "identity(for:selectionProfile:)",
                  (("for", "SpectrogramLayout", (type_ids["SpectrogramLayout"],)),
                   ("selectionProfile", "ProfileIdentity?", (type_ids["ProfileIdentity"],)))))
    compare(identities, required, "public profile identity methods")


def schedule_workloads(registration):
    # The schedule postdates the shared catalog. Bind the recorded Run IDs to
    # the unchanged registration and matrix sources from both measured modes.
    sources = {BENCHMARKS, OPERATIONS, "Benchmarks/Package.swift",
               "Benchmarks/Sources/ScheduleWorkload/ScheduleWorkload.swift"}
    require(registration["sourceSHA256"] == {name: fingerprint(file(name)) for name in sources},
            "schedule sources differ from the recorded workload registration")
    manifests = registration["manifestSHA256"]
    require(re.fullmatch("[0-9a-f]{40}", registration["sourceCommit"])
            and set(manifests) == {"timing", "allocation"}
            and all(re.fullmatch("[0-9a-f]{64}", sha) for sha in manifests.values()),
            "missing schedule evidence versions")
    expected = sorted("Schedule.Run." + key for key in expected_cases())
    require(len(expected) == 24 and registration["runIDs"] == expected, "incomplete schedule inventory")
    operation = swift_code(file(OPERATIONS))
    benchmark = swift_code(file(BENCHMARKS))
    require(re.search(r'enum ScheduleOperation\b[^{]*\{[^}]*\bcase\s+run\s*=\s*"Run"', operation)
            and 'for item in try! ScheduleCase.matrix()' in benchmark
            and 'for operation in ScheduleOperation.allCases' in benchmark
            and r'Benchmark("Schedule.\(operation.rawValue).\(item.name)"' in benchmark
            and 'workload.run()' in benchmark, "missing Schedule.Run registration")


def workloads(registration):
    keys = set()
    for family in read(file(CATALOG))["families"]:
        for group in family["operationGroups"]:
            require(group["cases"], "empty benchmark group")
            for operation in group["operations"]:
                if operation == "Kernel":
                    keys.update("Kernel." + name.split(".")[0] for name in group["cases"])
                else:
                    keys.add(operation)
    schedule_workloads(registration)
    keys.add("Schedule.Run")
    return keys


def examples(native):
    recipe = native["recipes"]["levels.example"]
    vectors = {item["id"]: item for item in read(file(PRIMITIVES))["vectors"]}
    epochs = {name: item["timing"]["source"]["epoch"] for name, item in native["results"].items()}
    require(set(epochs) == {"impulse", "zero", "missing"}, "unexpected example inventory")
    for epoch in epochs.values():
        require(isinstance(epoch, dict) and set(epoch) == {"streamID", "sequence"}
                and type(epoch["sequence"]) is int and epoch["sequence"] == 0
                and isinstance(epoch["streamID"], str)
                and str(UUID(epoch["streamID"])).upper() == epoch["streamID"], "invalid example epochs")
    require(epochs["missing"] == epochs["zero"]
            and epochs["zero"]["streamID"] != epochs["impulse"]["streamID"], "inconsistent example epochs")
    for name, source, kind in (("impulse", "impulse", "meanSquare"), ("zero", "silence", "rms"),
                               ("missing", "silence", "levelDBFS")):
        record, vector = native["results"][name], vectors[source]
        measurement, timing = record["measurement"], record["timing"]
        require(record["schemaVersion"] == 1 and record["profile"] == recipe["identity"]
                and measurement["algorithm"] == recipe["identity"]["identifier"]
                and measurement["kind"] == kind and [measurement["unit"]] == recipe["outputs"][kind],
                f"wrong {name} provenance")
        clock = timing["source"]
        require(all(type(value) is int for value in (clock["startSample"], clock["sampleCount"],
                                                      timing["includedSampleCount"]))
                and clock["sampleCount"] == timing["includedSampleCount"] == len(vector["samples"])
                == recipe["settings"]["windowLength"] == 8
                and clock["sampleRate"] == vector["sampleRate"] == recipe["settings"]["sampleRate"] == 8000
                and clock["startSample"] == 0 and timing["effectiveDelaySeconds"] == 0.0005,
                f"wrong {name} timing")
        if name == "missing":
            outcome = {"status": "unavailable", "reason": "silence"}
        else:
            require(type(record["outcome"].get("estimate", {}).get("value")) in (int, float),
                    f"expected numeric {name} value")
            outcome = {"status": "available", "estimate": {"warnings": [], "value": vector[kind]}}
        require(record["outcome"] == outcome, f"wrong {name} outcome")


# The grid belongs to the shape identity even though the serialized shape
# settings do not own the underlying spectrum. Check both ends of the link.
SHAPE_INPUTS = {
    "shape.frame": ("spectra.frames", "equalFrames", "octavesFromOneHertz", "decibelsPerOctave"),
    "shape.longTermSpectrum": ("spectra.duration", "newlyCoveredSamples", "hertz", "decibelsPerHertz"),
}


def check_descriptor(name, item, family, recipes):
    outputs = item["outputs"]
    # A standalone tracker only reranks candidates. The tracked YIN profile
    # couples it to an estimator and owns an F0 descriptor.
    kinds = [] if name == "yin.tracker" else family["kinds"]
    require(isinstance(outputs, dict) and sorted(outputs) == kinds, f"wrong descriptors {name}")
    if name in SHAPE_INPUTS:
        source, weighting, coordinate, unit = SHAPE_INPUTS[name]
        require(item.get("upstream") == source and source in recipes
                and recipes[source]["type"] == "SpectrogramLayout"
                and recipes[source]["settings"]["weighting"] == weighting
                and item["settings"]["source"] == name.split(".")[1]
                and item["settings"]["fitCoordinate"] == coordinate
                and outputs["spectralSlope"] == [unit], f"wrong spectral grid {name}")
    else:
        require("upstream" not in item, f"unexpected grid {name}")


def check_versions(value):
    """All enclosed native recipes in this edition use v1."""
    if isinstance(value, list):
        for item in value:
            check_versions(item)
    if isinstance(value, dict):
        for key, item in value.items():
            if key in ("schemaVersion", "version"):
                require(type(item) is int and item == 1, f"unexpected {key}")
            else:
                check_versions(item)


def validate(registry, native, graph=None):
    families, recipes = registry["families"], native["recipes"]
    require(families and recipes and registry["schemaVersion"] == native["schemaVersion"] == 1,
            "empty or mismatched register")
    require(registry["contractOnly"] == sorted(RESERVED), "review contract-only scope")
    check_versions(native)
    for field in ("units", "warnings", "unavailable", "signposts"):
        names = native[field]
        require(isinstance(names, list) and names and all(isinstance(s, str) and s for s in names)
                and len(names) == len(set(names)), f"invalid vocabulary {field}")
    exported(native, graph)
    stages = set(native["signposts"])
    require("ReferenceValidation" in stages and native["unavailable"], "missing diagnostics or statuses")
    accepted = native["acceptedUnits"]
    require(RESERVED <= accepted.keys(), "missing reserved scalar")
    require(all(units and units == sorted(set(units)) and set(units) <= set(native["units"])
                for units in accepted.values()), "invalid units")
    require(native["contractExample"]["schemaVersion"] == 1 and native["feedbackControls"]
            and native["contextMetrics"], "missing non-estimator settings")
    groups = {key: {} for key in families}
    for name, item in recipes.items():
        key, separator, suffix = name.partition(".")
        require(key in groups and separator and suffix, f"unregistered recipe {name}")
        identity = item["identity"]
        require(type(identity["identifier"]["version"]) is int
                and identity["identifier"]["version"] == 1 and identity["identifier"]["name"]
                and re.fullmatch("[a-f0-9]{64}", identity["sha256"]), f"invalid identity {name}")
        settings = item["settings"]
        require(settings and settings.get("schemaVersion", 1) == 1, f"invalid settings {name}")
        check_descriptor(name, item, families[key], recipes)
        for kind, units in item["outputs"].items():
            require(kind in accepted and units and units == sorted(set(units))
                    and set(units) <= set(accepted[kind]), f"unsupported descriptor {name}/{kind}")
        groups[key][name] = item

    operations = workloads(registry["scheduleRegistration"])
    observed = set()
    for key, row in families.items():
        require(re.fullmatch("[a-z-]+", key) and row["claim"] in CLAIMS
                and all(row[field].strip() for field in ("name", "definition", "support", "selection", "accuracy")),
                f"incomplete statement {key}")
        group = groups[key]
        require(group and row["types"] == sorted({item["type"] for item in group.values()})
                and row["kinds"] == sorted({kind for item in group.values() for kind in item["outputs"]}),
                f"missing profile or kind for {key}")
        bindings = {
            name.split(".", 1)[1]: {
                "algorithm": item["identity"]["identifier"]["name"],
                "recipeSHA256": recipe_hash(item),
            }
            for name, item in group.items()
        }
        require(bindings == row["variants"], f"changed algorithm or variant for {key}")
        observed.update(row["kinds"])
        require(row["signposts"] and set(row["signposts"]) <= stages, f"unknown diagnostics {key}")
        require(row["benchmark"] in operations, f"unregistered workload {key}")
        for field in ("guide", "evidence", "fixture", "check"):
            file(row[field])
        require(row["check"].endswith("Tests.swift"), f"missing Swift test {key}")
    compare(observed, set(accepted) - RESERVED, "implemented scalars")
    examples(native)
    return groups


def codes(names):
    return ", ".join(f"`{name}`" for name in names)


def fixture(row):
    path = file(row["fixture"])
    if row["tally"] is None:
        require(row["fixture"] == row["check"], "expected an analytic test")
        label = "analytic test inputs"
    else:
        cases = read(path)[row["tally"]]
        require(isinstance(cases, list) and cases, f"missing cases in {path.name}")
        noun = 'catalog entries' if row['tally'] == 'catalog' else row['tally']
        label = f"v1 · {len(cases)} {noun}"
    return f"{link(row['fixture'], label)} (`{fingerprint(path)[:12]}`)"


def family_heading(row):
    # Preserve scientific notation such as H1*−H2* through Markdown rendering.
    return row["name"].replace("*", r"\*")


def section(key, row, group, lines):
    yield f'<a id="{key}"></a>\n\n## {family_heading(row)} · {row["claim"]}'
    yield row["definition"]
    yield f"**Input and timing.** {row['support']}"
    yield f"**Coverage and failure.** {row['selection']}"
    yield f"**Evidence and limits.** {row['accuracy']}"
    if row["kinds"]:
        pairs = []
        for kind in row["kinds"]:
            units = sorted({unit for item in group.values() for unit in item["outputs"].get(kind, [])})
            pairs.append(f"`{kind}` ({codes(units)})")
        yield "**Descriptors.** " + ", ".join(pairs) + "."
    workload = BENCHMARKS if key == "schedule" else CATALOG
    yield " · ".join((link(row["guide"], "Definition"), link(row["evidence"], "Evidence"),
                      fixture(row), link(row["check"], "Swift checks"),
                      link(workload, f"`{row['benchmark']}`"), codes(row["signposts"])))
    table = ["Exact recipe | Public type | Profile ID | SHA-256 prefix", "--- | --- | --- | ---"]
    for name, item in group.items():
        profile = item["identity"]
        identifier = profile["identifier"]
        source = item.get("upstream")
        upstream = f" + [{source}](recipes-v1.json#L{lines[source]})" if source else ""
        table.append(f"[{name}](recipes-v1.json#L{lines[name]}){upstream} | `{item['type']}` | "
                     f"`{identifier['name']}` v{identifier['version']} | `{profile['sha256'][:12]}`")
    yield "\n".join(table)


def render(graph=None):
    registry, native = read(REGISTRY), read(NATIVE)
    groups = validate(registry, native, graph)
    lines = {match[1]: number for number, line in enumerate(NATIVE.read_text().splitlines(), 1)
             if (match := re.match(r'^    "([^"]+)": ', line))}
    require(lines.keys() == native["recipes"].keys(), "missing recipe line anchors")
    families = registry["families"]
    count = len(native["acceptedUnits"]) - len(RESERVED)
    blocks = [
        "# Measurement register v1",
        f"{len(families)} families · {len(lines)} exact recipes · {count} implemented scalar kinds. "
        "Start with the " + link(INTERPRETATION, "interpretation and release guide") + ". "
        "The [registry](registry-v1.json) describes the methods. The [native export](recipes-v1.json) "
        "gives complete settings, digests, result records and the accepted unit vocabulary. "
        "Each example fixes one choice of parameters. Use the full identity to compare runs.",
        "**Reference** identifies a bounded external comparison on the stated inputs. "
        "**Defined** identifies a package equation, product or aggregation with direct checks. "
        "**Limited** flags a discrepancy or narrower comparison. "
        "**Exploratory** flags extra interpretation risk even with numerical agreement. "
        "The scope follows each entry. A reference match for one stage cannot certify its inputs or downstream use.",
        "The evidence links give the reference revisions, error rules and tested environments. "
        "See " + link("Documentation/Evidence/algorithm-equivalence.md", "platform and replay coverage")
        + " for the composition tests. Physical validation is "
        "[pending #74](https://github.com/plx/hdxl-voice-processing/issues/74). "
        "Each workload is a related benchmark operation or kernel prefix. The adjacent names are "
        + link("Documentation/Instrumentation.md", "diagnostic stages") + ". "
        "Fixture counts describe inventory, including negative inputs. Hex prefixes identify fixture "
        "file contents or native profiles as labeled.",
    ]
    table = ["Family | Review scope | Public settings and adapters", "--- | --- | ---"]
    table.extend(f"[{family_heading(row)}](#{key}) | {row['claim']} | {codes(row['types'])}"
                 for key, row in families.items())
    blocks.append("\n".join(table))
    blocks += [
        "## Reading an outcome",
        "An `available` estimate keeps its raw value, optional algorithm confidence and any warnings "
        f"({codes(sorted(native['warnings']))}). An `unavailable` result carries a reason "
        f"({codes(native['unavailable'])}). Retain status, timing, included samples and profile together. "
        "The absent part of an interval contributes no artificial zero.",
        f"The generic contract also admits {codes(sorted(RESERVED))}. No estimator ships for those kinds. "
        "The descriptor lists below use the units of the named recipes. A profile may declare an output "
        "that is inapplicable in a given mode. The native `acceptedUnits` map also includes allowed "
        "representations outside these examples. A fraction of 0.02 is 2 percent.",
        "## Example on the sample clock",
        "The [native results](recipes-v1.json) use `levels.example` over samples [0, 8) in separate "
        "streams for the impulse and silence in the "
        + link(PRIMITIVES, "8 kHz rectangular fixture")
        + ". Eight included samples give a 1 ms window and 0.5 ms effective delay. "
        "The profile SHA-256 is `" + native["recipes"]["levels.example"]["identity"]["sha256"] + "`.",
    ]
    results = ["Input | Scalar | Unit | Status | Value or reason", "--- | --- | --- | --- | ---"]
    for name in ("impulse", "zero", "missing"):
        record = native["results"][name]
        description, outcome = record["measurement"], record["outcome"]
        value = outcome["reason"] if "reason" in outcome else outcome["estimate"]["value"]
        source = "Impulse" if name == "impulse" else "Silence"
        results.append(f"{source} | `{description['kind']}` | `{description['unit']}` | "
                       f"`{outcome['status']}` | {value}")
    blocks.append("\n".join(results))
    for key, row in families.items():
        blocks.extend(section(key, row, groups[key], lines))
    blocks.extend([
        "## Reproduction",
        "Generated by " + link("Tools/ProfileDossier/report.py", "the offline reader")
        + " with " + link("Tests/HDXLVoiceProcessingTests/MeasurementDossierTests.swift", "the Swift witnesses")
        + ". Follow the interpretation guide to validate or propose a change.",
        f"Native document SHA-256 `{fingerprint(NATIVE)}`\nRegistry SHA-256 `{fingerprint(REGISTRY)}`",
    ])
    document = "\n\n".join(blocks) + "\n"
    verify_links(OUTPUT, document)
    verify_links(file(INTERPRETATION), file(INTERPRETATION).read_text(), generated=document)
    return document


def visible_lines(markdown):
    """Exclude fenced code and HTML comments before extracting guide anchors."""
    fence, comment = None, False
    for line in markdown.splitlines():
        if fence:
            if fence.fullmatch(line):
                fence = None
            continue
        if not comment and (match := re.match(r" {0,3}(`{3,}|~{3,})", line)):
            marker = match[1]
            fence = re.compile(r" {0,3}" + re.escape(marker[0]) + "{%d,}" % len(marker) + r"[ \t]*")
            continue
        visible = ""
        while line:
            if comment:
                _, end, line = line.partition("-->")
                comment = not end
            else:
                part, start, line = line.partition("<!--")
                visible += part
                comment = bool(start)
        if visible.strip() and not visible.startswith(("    ", "\t")):
            yield visible


def heading_anchors(markdown):
    """GitHub-style slugs for the ATX headings used by the linked repository guides."""
    anchors = set()
    markdown = "\n".join(visible_lines(markdown))
    for text in re.findall(r"^ {0,3}#{1,6} +(.+)$", markdown, re.M):
        text = re.sub(r"\[([^]]+)\]\([^)]+\)", r"\1", text)
        base = re.sub(r"[^\w -]", "", text.strip().lower()).replace(" ", "-")
        slug, index = base, 0
        while slug in anchors:
            index += 1
            slug = f"{base}-{index}"
        anchors.add(slug)
    return anchors | set(re.findall(r'<a\s+(?:id|name)="([^"]+)">', markdown))


def verify_links(path, text, generated=None):
    """Check the local inline links and anchors used in these two documents."""
    for target in re.findall(r"\]\(([^)]+)\)", text):
        if target.startswith("https://"):
            continue
        relative, _, anchor = target.partition("#")
        require(not Path(relative).is_absolute(), f"absolute link {target}")
        destination = Path(os.path.normpath(path.parent / relative)) if relative else path
        if destination == OUTPUT:
            content = generated if generated is not None else text
        else:
            verified = file(destination.relative_to(ROOT).as_posix())
            if not anchor:
                continue
            content = verified.read_text()
        if anchor.startswith("L") and anchor[1:].isdecimal():
            require(0 < int(anchor[1:]) <= len(content.splitlines()), f"invalid line {target}")
        elif anchor:
            require(anchor in heading_anchors(content), f"invalid section {target}")


def check(graph=None):
    require(OUTPUT.read_bytes() == render(graph).encode(), "stale profile report")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--symbols", help="repository-relative HDXLVoiceProcessing symbol graph")
    parser.add_argument("--markdown", action="store_true", help="print a candidate instead of checking")
    args = parser.parse_args()
    try:
        graph = read_object(file(args.symbols)) if args.symbols is not None else None
        if args.markdown:
            sys.stdout.write(render(graph))
        else:
            check(graph)
    except (KeyError, ValueError, TypeError, OSError, AttributeError) as error:
        parser.error(str(error))


if __name__ == "__main__":
    main()
