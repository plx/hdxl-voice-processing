"""Exercise the unpacked SwiftPM source with independent strict Swift 6 clients."""
import json

from API import clients, inventory
from API.clients import MODULES, invoke
from Documentation import verify
from ProfileDossier.report import MODULE, ROOT, require
from Release.source import sha


def graph(original, consumer):
    # Compare the complete package contracts. Only the package path, opt-in
    # trait, development targets and review-file exclusions may differ.
    require(not original["dependencies"] and original["name"] == MODULE, "unexpected runtime dependency")
    traits = original["traits"]
    require(len(traits) == 1 and traits[0]["name"] == "KernelBenchmarkAccess"
            and traits[0]["enabledTraits"] == [], "expected only the opt-in benchmark trait")
    products = original["products"]
    require({p["name"] for p in products} == set(MODULES) and len(products) == len(MODULES)
            and all(p["targets"] == [p["name"]] and p["type"] == {"library": ["automatic"]}
                    and not p.get("settings") for p in products), "unexpected public products")
    regular = [dict(target, exclude=[]) for target in original["targets"] if target["name"] in MODULES]
    require(len(regular) == len(MODULES) and {t["name"] for t in regular} == set(MODULES),
            "missing library target")
    for target in original["targets"]:
        if target["name"] in MODULES:
            require(all(p.split("/")[-1] == "REVIEW.md" for p in target["exclude"]),
                    "review excluded library files")
    for target in regular:
        dependencies = [] if target["name"] == MODULE else [{"byName": [MODULE, None]}]
        require(target["dependencies"] == dependencies and target["type"] == "regular"
                and target["resources"] == [] and target["settings"] == [] and not target.get("pluginUsages")
                and not target.get("path") and target.get("sources") is None,
                "review product graph and build settings")
    expected = dict(original, traits=[], targets=regular, packageKind=consumer["packageKind"])
    require(consumer == expected, "distribution manifest differs from the public product contracts")


def install_examples(snapshot, package, examples):
    for name in ("CoreConsumer", "VoiceGuide"):
        base = f"Examples/{name}/"
        manifest = base + "Package.swift"
        text = snapshot.read(manifest).decode()
        require(text.count('path: "../.."') == 1, f"expected checkout dependency for {name}")
        client = examples / name
        client.mkdir(parents=True)
        # These are sibling packages. Only the relative dependency location changes.
        (client / "Package.swift").write_text(text.replace('path: "../.."', f'path: "../../{package.name}"'))
        for path in sorted(snapshot.blobs):
            if path.startswith(base + "Sources/") and path.endswith(".swift"):
                dest = client / path.removeprefix(base)
                dest.parent.mkdir(parents=True, exist_ok=True)
                dest.write_bytes(snapshot.read(path))
        description = json.loads(invoke("swift", "package", "--package-path", client, "describe", "--type", "json"))
        clients.check_dependency(description, package)


def check_files(package, entries):
    files = list(package.rglob("*"))
    require(not any(p.is_symlink() for p in files), "unexpected link in distribution")
    actual = {p.relative_to(package).as_posix(): sha(p.read_bytes()) for p in files if p.is_file()}
    require(actual == {name: sha(data) for name, data in entries.items()}, "extracted files differ from archive")


def signatures(rows):
    # Optimized modules normally omit file locations. Compare every public field
    # per platform and preserve multiplicity. The archive check covers file bytes.
    return sorted(inventory.canonical(dict(
        {k: v for k, v in row.items() if k not in ("source", "platforms")}, platform=platform))
        for row in rows for platform in row["platforms"])


def ios_products(products, name):
    expected = {MODULE} if name == "CoreConsumer" else set(MODULES)
    modules = {m: products / f"{m}.swiftmodule" for m in MODULES}
    require((products / name).is_file() and (products / name).stat().st_size > 0
            and {m for m, folder in modules.items() if folder.exists()} == expected,
            f"unexpected iOS {name} build products")
    for module in expected:
        binary = modules[module] / "arm64-apple-ios.swiftmodule"
        require(binary.is_file() and binary.stat().st_size > 0, f"missing compiled iOS module {module}")
    return products


def exercise(snapshot, package, entries, work):
    check_files(package, entries)
    def dump(root):
        return json.loads(invoke("swift", "package", "--package-path", root, "dump-package"))
    graph(dump(ROOT), dump(package))
    examples = work / "Examples"
    install_examples(snapshot, package, examples)
    scalar, products = clients.mac(work, "CoreConsumer", examples, "release")
    clients.verify_linkage("CoreConsumer", invoke("otool", "-L", products / "CoreConsumer"))
    visual, products = clients.mac(work, "VoiceGuide", examples, "release")
    clients.compare(scalar, visual)
    verify.sample(visual)
    mac = clients.extract("macOS", products, work)
    ios_products(clients.ios(work, "CoreConsumer", examples, "Release"), "CoreConsumer")
    products = ios_products(clients.ios(work, "VoiceGuide", examples, "Release"), "VoiceGuide")
    ios = clients.extract("iOS", products, work)
    return inventory.collect({"macOS": mac, "iOS": ios}, include_source=False)
