"""A source API inventory for the normal arm64 macOS and iOS clients."""
from collections import defaultdict
import hashlib
import json
from pathlib import Path
from urllib.parse import unquote, urlsplit

from API.clients import MODULES, PLATFORMS
from ProfileDossier.report import ROOT, file, read_object, require

BASELINE = ROOT / "Documentation/API/Inventory.md"
GRAPHS = (*MODULES, f"{MODULES[1]}@{MODULES[0]}", f"{MODULES[2]}@SwiftUICore")


def canonical(value):
    return json.dumps(value, sort_keys=True, separators=(",", ":"), ensure_ascii=False)


def source_path(symbol, module):
    path = Path(unquote(urlsplit(symbol["location"]["uri"]).path))
    source = path.relative_to(ROOT / "Sources" / module)
    file(f"Sources/{module}/{source}")
    return source.as_posix()


def records(graph, name, platform, *, include_source=True):
    module = name.partition("@")[0]
    info = graph["module"]
    target = info["platform"]
    os_name = {"macOS": "macosx", "iOS": "ios"}[platform]
    require(info["name"] == module and target["architecture"] == "arm64"
            and target["operatingSystem"]["name"] == os_name, f"wrong public graph {name} for {platform}")
    symbols = {s["identifier"]["precise"]: s for s in graph["symbols"]}
    require(symbols and len(symbols) == len(graph["symbols"]), f"empty or duplicate symbol in {name}")
    conformances = defaultdict(list)
    relations = {}
    members = defaultdict(list)
    for edge in graph["relationships"]:
        kind, key, target = edge["kind"], edge["source"], edge["target"]
        require(key in symbols and isinstance(target, str) and target, f"unknown endpoint in {name}")
        if kind == "conformsTo":
            protocol = edge.get("targetFallback") or ".".join(symbols[target]["pathComponents"])
            conformance = {"protocol": protocol, "target": target}
            if "swiftConstraints" in edge:
                constraints = edge["swiftConstraints"]
                require(isinstance(constraints, list), "invalid conformance constraints")
                conformance["swiftConstraints"] = sorted(constraints, key=canonical)
            conformances[key].append(conformance)
            continue

        require(kind in ("memberOf", "extensionTo", "requirementOf") and key not in relations,
                f"unexpected relationship {kind} in {name}")
        path = symbols[key]["pathComponents"]
        if kind == "extensionTo":
            require(symbols[key]["kind"]["identifier"] == "swift.extension", f"invalid extension {path}")
        else:
            require(len(path) > 1 and target in symbols and symbols[target]["pathComponents"] == path[:-1],
                    f"invalid owner {path}")
            members[target].append(key)
        relations[key] = {"kind": kind, "target": target}

    # A synthesized initializer may omit its location. External extension nodes
    # can also lack one. Resolve by exact membership, never by type spelling.
    locations = {key: source_path(s, module) for key, s in symbols.items()
                 if include_source and "location" in s}
    for key, symbol in symbols.items():
        if symbol["kind"]["identifier"] == "swift.extension":
            require(relations.get(key, {}).get("kind") == "extensionTo", "missing extended type")
            if include_source and key not in locations:
                paths = {locations[m] for m in members[key] if m in locations}
                require(len(paths) == 1, f"missing or ambiguous extension source in {name}")
                locations[key] = paths.pop()

    def declaring_file(key):
        # Member paths lose one component per edge, so this walk terminates.
        while key not in locations:
            parent = relations.get(key)
            require(parent and parent["kind"] != "extensionTo", f"missing API source in {name}")
            key = parent["target"]
        return locations[key]

    for key, symbol in symbols.items():
        path = symbol["pathComponents"]
        require(symbol["accessLevel"] == "public" and path, f"invalid API {path}")
        require(len(path) == 1 or key in relations, f"missing API owner {path}")
        require(all("benchmark" not in part.lower() for part in path), f"benchmark API in client {path}")
        fragments = symbol["declarationFragments"]
        declaration = "".join(item["spelling"] for item in fragments)
        require(declaration.strip(), f"missing declaration {path}")
        row = dict(graph=name, path=path, kind=symbol["kind"]["identifier"], declaration=declaration)
        if include_source:
            row["source"] = declaring_file(key)
        # Spelling alone cannot distinguish, for example, A.Result from B.Result
        # when both appear unqualified. Keep each reference at its fragment index.
        references = [(index, item["preciseIdentifier"]) for index, item in enumerate(fragments)
                      if "preciseIdentifier" in item]
        if references:
            row["references"] = references
        if key in conformances:
            row["conformsTo"] = sorted(conformances[key], key=canonical)
        if key in relations:
            row["relationship"] = relations[key]
        for attribute in ("swiftGenerics", "swiftExtension", "availability"):
            if attribute in symbol:
                row[attribute] = symbol[attribute]
        yield row


def collect(directories, *, include_source=True):
    require(directories.keys() == PLATFORMS.keys(), "expected both macOS and iOS")
    combined = {}
    for platform, directory in directories.items():
        paths = {p.name for p in directory.glob("*.symbols.json")}
        require(paths == {f"{name}.symbols.json" for name in GRAPHS}, f"review {platform} graph set")
        for name in GRAPHS:
            data = read_object(directory / f"{name}.symbols.json")
            for row in records(data, name, platform, include_source=include_source):
                platforms = combined.setdefault(canonical(row), [])
                require(platform not in platforms, f"duplicate declaration {row['path']}")
                platforms.append(platform)
    return [dict(json.loads(key), platforms=sorted(combined[key])) for key in sorted(combined)]


def document(entries):
    return canonical({"schemaVersion": 1, "declarations": entries}) + "\n"


def counts(rows):
    return [sum(platform in r["platforms"] for r in rows) for platform in PLATFORMS]


def markdown(entries):
    digest = hashlib.sha256(document(entries).encode()).hexdigest()
    mac, ios = counts(entries)
    blocks = [
        "# Public API inventory",
        f"The ordinary clients see {mac:,} entries on macOS and {ios:,} on iOS, "
        f"with {len(entries):,} distinct entries across the two platforms. "
        "Counts include members, cases, requirements and extension nodes. "
        "The tables group declarations by source file. An outer name marked ‘members’ has its type "
        "declaration elsewhere. Synthesized entries without a location inherit their owner’s file.",
        "See [the API decision](../Architecture/0005-public-api.md) for stability, limitations and commands. "
        "The file links point to the implementation. The machine inventory also includes signatures, "
        "conformances, generic constraints and the platform set for each entry.",
        f"Full inventory SHA-256 `{digest}`",
    ]
    for module in MODULES:
        rows = [r for r in entries if r["graph"].partition("@")[0] == module]
        groups = defaultdict(list)
        for row in rows:
            groups[row["source"]].append(row)
        mac, ios = counts(rows)
        blocks.append(f"## {module}")
        blocks.append(f"macOS exports {mac:,} entries and iOS exports {ios:,}.")
        table = ["Declaration file | Outer names | macOS | iOS", "--- | --- | ---: | ---:"]
        for source, group in sorted(groups.items()):
            owners = {r["path"][0]: r["kind"] for r in group if len(r["path"]) == 1}
            names = sorted({r["path"][0] for r in group})
            mac, ios = counts(group)
            titles = ", ".join(("extension " if owners.get(name) == "swift.extension" else "")
                               + f"`{name}`" + ("" if name in owners else " (members)") for name in names)
            table.append(f"[{source}](../../Sources/{module}/{source}) | {titles} | {mac} | {ios}")
        blocks.append("\n".join(table))
    return "\n\n".join(blocks) + "\n"


def verify(directories, output):
    entries = collect(directories)
    with output.open("x") as stream:
        stream.write(document(entries))
    require(BASELINE.read_text() == markdown(entries),
            f"review the API change using {output.name} and Tools/API/candidate.py")
