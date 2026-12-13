"""Exercise normal application dependencies and extract exactly the API they can import."""
import json
import math
from pathlib import Path
import re

from Performance.command import run
from ProfileDossier.report import MODULE, ROOT, file, require

MODULES = (MODULE, MODULE + "Audio", MODULE + "Visualization")
EXAMPLES = ROOT / "Examples"
HANDOFFS = {f"Sources/{MODULE}Audio/{name}.swift": f"{name}:Sendable"
            for name in ("PCMTransfer", "PreparedCaptureTap")}
CLIENTS = {"AudioConsumer", "CalibrationWorkflow", "CoreConsumer", "MacOSCaptureHost",
           "PersonalTargetWorkflow", "SessionWorkflow", "VisualizationConsumer", "VoiceGuide"}
PLATFORMS = {"macOS": ("macosx", "arm64-apple-macosx27.0"), "iOS": ("iphoneos", "arm64-apple-ios27.0")}


def invoke(*command, cwd=ROOT):
    return run(list(map(str, command)), cwd=cwd, timeout=900).stdout


def inspect_sources(sources):
    """Use Xcode's own host libraries without a SwiftPM client dependency."""
    swiftc = Path(invoke("xcrun", "--find", "swiftc").strip())
    host = swiftc.parent.parent / "lib/swift/host"
    records = json.loads(invoke("xcrun", "swift", "-I", host, "-L", host, file("Tools/API/SourceInspection.swift"),
                                *(file(source) for source in sources)))
    require(isinstance(records, list) and len(records) == len(sources) and sources,
            "missing Swift inspection records")
    return dict(zip(sources, records, strict=True))


def check_ownership(records):
    """Keep the reviewed exceptions tied to their declarations and source files."""
    found = []
    for path, inspection in records.items():
        require(isinstance(inspection["unchecked"], list), f"invalid ownership record for {path}")
        for conformance in inspection["unchecked"]:
            found.append((path, conformance))
    require(sorted(found) == sorted(HANDOFFS.items()), "review unchecked conformances and update ownership evidence")


def check_dependency(description, root=ROOT):
    deps = description["dependencies"]
    require(isinstance(deps, list) and len(deps) == 1 and deps[0]["type"] == "fileSystem"
            and deps[0]["path"] == str(root) and deps[0]["identity"] == root.name.lower(),
            "expected only the local dependency on this checkout")


def check_imports(name, target, sources):
    dependencies = set(target.get("product_dependencies", []))
    imports = set()
    for source, declarations in sources.items():
        require(isinstance(declarations, list), f"invalid imports in {source}")
        for dependency in declarations:
            module, attributes = dependency["module"], dependency["attributes"]
            require(isinstance(module, str) and module and isinstance(attributes, list),
                    f"invalid import in {source}")
            if module.startswith(MODULE):
                require(not {"testable", "_spi", "_private"}.intersection(attributes),
                        f"private import in {source}")
                imports.add(module)
    require(imports <= dependencies and imports <= set(MODULES),
            f"{target['name']} must declare its product imports: {sorted(imports - dependencies)}")
    if target["type"] == "executable":
        require(imports and imports == dependencies, f"unexpected product graph for {name}")
        if name == "CoreConsumer":
            require(imports == {MODULE}, "CoreConsumer must import only Core")


def xcode_products(name, data):
    objects = data["objects"]
    project = objects[data["rootObject"]]
    references = {key for key, item in objects.items()
                  if item["isa"] in ("XCLocalSwiftPackageReference", "XCRemoteSwiftPackageReference")}
    require(project["isa"] == "PBXProject" and not project.get("projectDirPath")
            and len(references) == 1 and project["packageReferences"] == sorted(references),
            f"expected a single package reference in {name}")
    reference = next(iter(references))
    package = objects[reference]
    require(package["isa"] == "XCLocalSwiftPackageReference" and package["relativePath"] == "../.."
            and (EXAMPLES / name / package["relativePath"]).resolve() == ROOT,
            f"expected package from this checkout in {name}")
    products = set()
    for key in project["targets"]:
        for product_id in objects[key].get("packageProductDependencies", []):
            item = objects[product_id]
            require(item["isa"] == "XCSwiftPackageProductDependency"
                    and item.get("package", reference) == reference and item["productName"] in MODULES,
                    f"unexpected product in {name}")
            products.add(item["productName"])
    require(products, f"missing products in {name}")
    return products


def xcode_examples():
    projects = sorted(EXAMPLES.glob("*/*.xcodeproj"))
    require({"IOSCaptureHost", "VoiceWorkbench", "WatchFeasibilityProbe"} <= {p.stem for p in projects},
            "missing independent Xcode project")
    for project in projects:
        name = project.stem
        require(project.parent.name == name, f"unexpected project path for {name}")
        pbx = file(f"Examples/{name}/{name}.xcodeproj/project.pbxproj")
        data = json.loads(invoke("plutil", "-convert", "json", "-o", "-", pbx))
        products = xcode_products(name, data)
        paths = sorted(p.relative_to(ROOT).as_posix() for folder in ("Sources", "Tests", "Journeys")
                       for p in (project.parent / folder).rglob("*.swift"))
        require(paths, f"missing Swift sources for {name}")
        yield name, dict(name=name, type="executable", product_dependencies=products), paths


def examples():
    packages = {p.parent.name for p in EXAMPLES.glob("*/Package.swift")}
    require(CLIENTS <= packages, "missing independent Swift package")
    consumers = []
    for name in sorted(packages):
        description = json.loads(invoke("swift", "package", "--package-path", EXAMPLES / name,
                                        "describe", "--type", "json"))
        check_dependency(description)
        targets = description["targets"]
        require(any(t["type"] == "executable" and t["name"] == name for t in targets),
                f"missing consumer target {name}")
        for target in targets:
            paths = [f"Examples/{name}/{target['path']}/{source}" for source in target["sources"]]
            require(paths, f"missing sources in {name}")
            consumers.append((name, target, paths))
    consumers.extend(xcode_examples())
    product_paths = sorted(p.relative_to(ROOT).as_posix() for module in MODULES
                           for p in (ROOT / "Sources" / module).rglob("*.swift"))
    example_paths = {p for _, _, paths in consumers for p in paths}
    scanned = inspect_sources([*product_paths, *sorted(example_paths)])
    check_ownership({p: scanned[p] for p in product_paths})
    for name, target, paths in consumers:
        check_imports(name, target, {p: scanned[p]["imports"] for p in paths})


def verify_linkage(name, output):
    """Inspect the install names from otool -L, excluding the executable heading."""
    lines = output.splitlines()
    require(lines and lines[0].endswith(":"), f"missing otool heading for {name}")
    libraries = set()
    version = r"[0-9]+\.[0-9]+\.[0-9]+"
    entry = re.compile(rf"\s+(.+) \(compatibility version {version}, current version {version}"
                       r"(?:, (?:weak|reexport|upward|lazy))*\)")
    for line in lines[1:]:
        match = entry.fullmatch(line)
        require(match and Path(match[1]).name, f"invalid otool dependency for {name}")
        libraries.add(Path(match[1]).name)
    require("libswiftCore.dylib" in libraries, f"missing Swift linkage for {name}")
    forbidden = ["SwiftUI", "Charts", MODULES[2], "Benchmark", "jemalloc",
                 "MallocInterposer", "SwiftRuntimeInterposer"]
    if name == "CoreConsumer":
        forbidden += ["AVFAudio", "AVFoundation", MODULES[1]]
    for library in libraries:
        require(not any(component in library for component in forbidden),
                f"{name} unexpectedly links {library}")


def compare(scalar, visual):
    """An identical synthetic frame must survive the choice of presentation."""
    def result(output, curves):
        lines = [line for line in output.splitlines() if line.startswith("CPPS frame ")]
        require(len(lines) == 1, "missing or repeated consumer result")
        match = re.fullmatch(r"CPPS frame 20 ([0-9a-f]{64}) (\S+) dB " + str(curves) + " curves", lines[0])
        require(match, "unexpected profile, frame, unit or curve count")
        value = float(match[2])
        require(math.isfinite(value), "nonfinite consumer result")
        return match[1], value

    a, x = result(scalar, 0)
    b, y = result(visual, 7)
    require(a == b and math.isclose(x, y, rel_tol=0, abs_tol=1e-10),
            "scalar-only and inspected CPPS disagree")


def mac(work, name, examples=EXAMPLES, configuration="debug"):
    options = ("--package-path", examples / name, "--scratch-path", work / name, "-c", configuration)
    output = invoke("swift", "run", *options, "--explicit-target-dependency-import-check", "error",
                    "-Xswiftc", "-strict-concurrency=complete", "-Xswiftc", "-warnings-as-errors", name)
    products = Path(invoke("swift", "build", *options, "--show-bin-path").strip())
    require(products.resolve().is_relative_to(work / name) and (products / name).is_file(),
            f"missing fresh executable for {name}")
    return output, products


def ios(work, name="VoiceGuide", examples=EXAMPLES, configuration="Debug"):
    derived = work / "device" / name
    invoke("xcodebuild", "-quiet", "-scheme", name, "-configuration", configuration,
           "-destination", "generic/platform=iOS", "-derivedDataPath", derived,
           "-skipPackageUpdates", "-disableAutomaticPackageResolution", "CODE_SIGNING_ALLOWED=NO",
           "SWIFT_STRICT_CONCURRENCY=complete", "SWIFT_TREAT_WARNINGS_AS_ERRORS=YES",
           "COMPILER_INDEX_STORE_ENABLE=NO", "build", cwd=examples / name)
    return derived / "Build/Products" / f"{configuration}-iphoneos"


def module_directory(platform, products):
    # SwiftPM's native builder uses Modules. Its Xcode backend and xcodebuild
    # put the modules beside the product. Require one complete set per client.
    candidates = [products, products / "Modules"] if platform == "macOS" else [products]
    matches = [path for path in candidates if all((path / f"{m}.swiftmodule").exists() for m in MODULES)]
    require(len(matches) == 1, f"missing or ambiguous {platform} module directory")
    return matches[0]


def extract(platform, products, work):
    # SwiftPM's package-wide symbol dump can enable the development benchmark trait.
    # Read the actual modules compiled as dependencies of the independent example.
    modules = module_directory(platform, products)
    directory = work / platform
    directory.mkdir()
    sdk, target = PLATFORMS[platform]
    sdk_path = invoke("xcrun", "--sdk", sdk, "--show-sdk-path").strip()
    for module in MODULES:
        invoke("xcrun", "swift-symbolgraph-extract", "-module-name", module, "-I", modules,
               "-target", target, "-sdk", sdk_path, "-minimum-access-level", "public",
               "-skip-synthesized-members", "-emit-extension-block-symbols", "-output-dir", directory)
    return directory


def exercise(work):
    examples()
    scalar, products = mac(work, "CoreConsumer")
    verify_linkage("CoreConsumer", invoke("otool", "-L", products / "CoreConsumer"))
    visual, products = mac(work, "VoiceGuide")
    compare(scalar, visual)
    return visual, {"macOS": extract("macOS", products, work), "iOS": extract("iOS", ios(work), work)}
