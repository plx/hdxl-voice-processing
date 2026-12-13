"""Check the shipped DocC content offline, against the same checkout as the public graphs."""
from dataclasses import dataclass, field
from pathlib import Path
import re
import textwrap
from urllib.parse import unquote, urlsplit

from ProfileDossier import report
from ProfileDossier.report import ROOT, MODULE, file, read_object, require

MODULES = (MODULE, MODULE + "Audio", MODULE + "Visualization")
CATALOG = report.SOURCES / f"{MODULE}.docc"
ARTICLES = ("SamplesAndLevels", "FrequencyAndProminence", "PeriodicityAndCycles", "ResonancesAndHarmonics")
LESSONS = {
    "OfflinePCM": "signal offline outcome run-offline short-input",
    "ChangeSmoothing": "profile compare-profiles",
    "InspectStages": "spectrum freeze view",
    "CompareTakes": "take publish compare",
    "ForegroundCapture": "permission owner intent activation live-profile start events finish",
    "PersonalFeedback": "candidate clock feedback gap stale reasons",
}
REPOSITORY = "https://github.com/plx/hdxl-voice-processing"
BLOB = REPOSITORY + "/blob/main/"


@dataclass
class Entry:
    links: set[tuple[str, str]] = field(default_factory=set)
    details: list[str] = field(default_factory=list)


def catalog(graph):
    """Use the register's names, native output units and evidence, plus the compiler's source locations."""
    rows = report.read(report.REGISTRY)["families"]
    recipes = report.read(report.NATIVE)["recipes"]
    sources = {symbol["pathComponents"][0]: unquote(urlsplit(symbol["location"]["uri"]).path)
               for symbol in graph["symbols"] if len(symbol["pathComponents"]) == 1 and "location" in symbol}
    sections = {}
    for name in ARTICLES:
        for section in (CATALOG / f"{name}.md").read_text().split("\n## ")[1:]:
            heading, _, body = section.partition("\n")
            require(heading not in sections, f"duplicate catalog entry {heading}")
            sections[heading] = body
    require(set(sections) == {report.family_heading(r) for r in rows.values()}, "catalog and register disagree")
    required = {}
    for key, row in rows.items():
        body = sections[report.family_heading(row)]
        symbol = re.search(r"``(\w+)``", body)
        require(symbol and symbol[1] in sources, f"missing public implementation for {key}")
        source = Path(sources[symbol[1]]).relative_to(ROOT).as_posix()
        links = {"Profiles": f"Documentation/Profiles/README.md#{key}", "Source": source,
                 "Method": row["guide"], "Tests": row["check"], "Evidence": row["evidence"],
                 f"`{row['benchmark']}`": report.BENCHMARKS if key == "schedule" else report.CATALOG}
        for label, target in links.items():
            require(f"[{label}]({BLOB}{target})" in body, f"stale {label} for {key}")
        targets = {(label.strip("`"), BLOB + target) for label, target in links.items()}
        targets.add((symbol[1], f"/documentation/{MODULE}/{symbol[1]}".lower()))
        names = row["variants"]
        outputs = []
        for kind in row["kinds"]:
            units = {unit for name in names for unit in recipes[f"{key}.{name}"]["outputs"].get(kind, [])}
            outputs.append(f"`{kind}` ({report.codes(sorted(units))})")
        expected = [f"**Registered recipes** {report.codes(names)}."]
        if outputs:
            expected.insert(0, f"**Recorded scalars** {', '.join(outputs)}.")
        require([line for line in body.splitlines() if line.startswith(("**Registered", "**Recorded"))]
                == expected, f"stale recipes or units for {key}")
        required[row["name"]] = Entry(targets, expected)
    return required


def details(items):
    """Recover the register's two formatted lines, preserving scalar-unit grouping."""
    parts = []
    for item in items:
        if item["type"] == "text":
            parts.append(item["text"])
        elif item["type"] == "codeVoice":
            parts.append(f"`{item['code']}`")
        elif item["type"] == "strong":
            parts.append(f"**{details(item['inlineContent'])}**")
    return "".join(parts)


def rendered_catalog(data, required):
    """A shared destination must be clickable in each applicable section, under its own label."""
    seen = {}
    for article in ARTICLES:
        page = read_object(data / "documentation" / MODULE.lower() / f"{article.lower()}.json")
        heading = None
        for group in page["primaryContentSections"]:
            for block in group["content"]:
                if block["type"] == "heading" and block["level"] == 2:
                    heading = block["text"]
                    if heading in required:
                        require(heading not in seen, f"duplicate rendered section {heading}")
                        seen[heading] = Entry()
                if heading in seen and block["type"] == "paragraph":
                    text = details(block["inlineContent"])
                    if text.startswith(("**Registered", "**Recorded")):
                        seen[heading].details.append(text)
                    for ref in block["inlineContent"]:
                        if ref["type"] == "reference" and ref["isActive"]:
                            target = page["references"][ref["identifier"]]
                            seen[heading].links.add((ref.get("overridingTitle", target["title"]), target["url"]))
    for heading, entry in required.items():
        section = seen.get(heading, Entry())
        missing = entry.links - section.links
        require(not missing, f"missing rendered link in {heading}: {sorted(missing)}")
        require(entry.details == section.details, f"missing or stale rendered recipes or units in {heading}")


def listing(ref, name):
    """A listing is a verbatim, dedented range of the compiled file named by the reader's step."""
    filename = ref["fileName"]
    host = filename in {"Monitor.swift", "Recipes.swift", "AudioPolicy.swift", "TargetLesson.swift", "LessonView.swift"}
    require(host or filename in {"Comparison.swift", "Inspection.swift", "Offline.swift"}, f"unknown file {filename}")
    folder = "VoiceWorkbench/Sources/Workbench" if host else "VoiceGuide/Sources/VoiceGuide"
    source = file(f"Examples/{folder}/{filename}").read_text()
    code = "\n".join(ref["content"])
    require(ref["type"] == "file" and ref["syntax"] == "swift" and code.strip(), f"invalid listing {name}")
    blocks = re.findall(rf"^ *// guide: {re.escape(name)}\n(.*?)^ *// end-guide$", source, re.M | re.S)
    require(len(blocks) == 1 and textwrap.dedent(blocks[0]).rstrip("\n") == code,
            f"{name}.txt differs from {filename}")


def illustration(root, name, variant):
    url = variant["url"]
    require(url.startswith("/images/") and Path(url).name == name, "wrong illustration URL")
    path = root / url[1:]
    require(path.resolve().is_relative_to(root.resolve()) and path.is_file() and path.stat().st_size > 0,
            f"missing or empty chapter illustration {name}")
    require(path.read_bytes() == (CATALOG / "Tutorials/Resources" / name).read_bytes(),
            f"changed chapter illustration {name}")


def tutorial(data):
    overview = read_object(data / "tutorials/voiceguide.json")
    require(overview["kind"] == "overview", "missing tutorial overview")
    chapters = [c for group in overview["sections"] if group["kind"] == "volume" for c in group["chapters"]]
    lessons = [link.split("/")[-1] for chapter in chapters for link in chapter["tutorials"]]
    require(lessons == list(LESSONS), "unexpected tutorial order or missing lesson")
    for chapter in chapters:
        image = overview["references"][chapter["image"]]
        require(image["alt"] and image["variants"], "missing chapter image or description")
        for variant in image["variants"]:
            illustration(data.parent, chapter["image"], variant)
    for lesson in lessons:
        path = data / "tutorials" / MODULE.lower() / f"{lesson.lower()}.json"
        page = read_object(path)
        require(page["kind"] == "project", f"wrong page for {lesson}")
        steps = [step["code"] for group in page["sections"] if group["kind"] == "tasks"
                 for task in group["tasks"] for step in task["stepsSection"]]
        require(steps == [f"{name}.txt" for name in LESSONS[lesson].split()], f"wrong listings in {lesson}")
        for key in steps:
            listing(page["references"][key], Path(key).stem)
        questions = [question for group in page["sections"] if group["kind"] == "assessments"
                     for question in group["assessments"]]
        require(questions and all(len(q["choices"]) > 1 and sum(c["isCorrect"] is True for c in q["choices"]) == 1
                                  for q in questions), f"missing or ambiguous assessment in {lesson}")
    # DocC chapter headings are navigation targets without standalone render nodes.
    return {"/tutorials/voiceguide/" + c["name"].lower().replace(" ", "-") for c in chapters}


def link(url, targets):
    if url.startswith("/"):
        require(url in targets, f"missing DocC destination {url}")
        return
    parsed = urlsplit(url)
    require(parsed.scheme == "https" and parsed.hostname, f"invalid link {url}")
    if url == REPOSITORY + "/issues/74":
        return
    if parsed.hostname in {"github.com", "www.github.com", "raw.githubusercontent.com"}:
        require(url.startswith(BLOB) and not parsed.query, f"unsupported repository link {url}")
        path = file(url[len(BLOB):].split("#")[0])
        if anchor := parsed.fragment:
            content = path.read_text()
            require(unquote(anchor) in report.heading_anchors(content),
                    f"missing repository anchor {anchor}")


def archive(root, expected):
    data = root / "data"
    require((root / "index.html").stat().st_size > 0, "empty archive")
    landing = read_object(data / "documentation.json")
    products = [url.split("/")[-1] for group in landing["topicSections"] for url in group["identifiers"]]
    require(sorted(products) == sorted((*MODULES, "VoiceGuide")), "missing or unexpected landing page")
    targets = tutorial(data)
    links, symbols = set(), set()
    for path in data.rglob("*.json"):
        page = read_object(path)
        route = "/" + path.relative_to(data).with_suffix("").as_posix()
        targets.add(route)
        if identifier := page["metadata"].get("externalID"):
            symbols.add(identifier)
        for section in page["sections"]:
            for item in [section, *section.get("tasks", [])]:
                if "anchor" in item:
                    targets.add(route + "#" + item["anchor"])
        for ref in page["references"].values():
            if ref["type"] in ("topic", "link", "section"):
                links.add(ref["url"])
            elif ref["type"] == "unresolvable":
                # Synthesized protocol relationships for system modules have no local archive.
                require(ref["title"].startswith(("Swift.", "SwiftUICore.", "Observation.", "_Concurrency.")),
                        f"unresolved reference {ref['title']}")
    require(expected and expected <= symbols, f"{len(expected - symbols)} missing public symbols")
    for name in (*ARTICLES, "ReadingMeasurements"):
        route = f"/documentation/{MODULE}/{name}".lower()
        require(route in links and route in targets, f"missing guide article {name}")
    for url in sorted(links):
        link(url, targets)


def sample(output):
    lines = output.splitlines()
    messages = ["Available frames 71 of 71", "Short input Unavailable (insufficientData)",
                "Inspection 2049 spectrum bins and 7 CPPS stages",
                'Comparison withheld ["unreportedConditions"]',
                "Passed offline, unavailable, profiles, spectrum, cepstrum and replay"]
    require(all(lines.count(line) == 1 for line in messages) and lines[-1] == messages[-1],
            "incomplete VoiceGuide run")
    profiles = re.findall(r"^(Reference|Wider smoothing) ([0-9a-f]{64})$", output, re.M)
    require([name for name, _ in profiles] == ["Reference", "Wider smoothing"]
            and profiles[0][1] != profiles[1][1], "missing or identical example profiles")
