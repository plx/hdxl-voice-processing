"""Exercise normal application dependencies and extract exactly the API they can import."""
import json
import math
from pathlib import Path
import re

from Performance.command import run
from ProfileDossier.report import MODULE, ROOT, file, require

MODULES = (MODULE, MODULE + "Audio", MODULE + "Visualization")
EXAMPLES = ROOT / "Examples"
CLIENTS = {"AudioConsumer", "CalibrationWorkflow", "CoreConsumer", "MacOSCaptureHost",
           "PersonalTargetWorkflow", "SessionWorkflow", "VisualizationConsumer", "VoiceGuide"}
PLATFORMS = {"macOS": ("macosx", "arm64-apple-macosx27.0"), "iOS": ("iphoneos", "arm64-apple-ios27.0")}


def invoke(*command, cwd=ROOT):
    return run(list(map(str, command)), cwd=cwd, timeout=900).stdout


def check_imports(name, target):
    dependencies = set(target.get("product_dependencies", []))
    imports = set()
    for source in target["sources"]:
        text = file(f"Examples/{name}/{target['path']}/{source}").read_text()
        for line in text.splitlines():
            match = re.search(r"\bimport\s+(?:\w+\s+)?(HDXLVoiceProcessing\w*)\b", line)
            if match and not line.lstrip().startswith("//"):
                require("@testable" not in line and "@_spi" not in line, f"private import in {source}")
                imports.add(match[1])
    require(imports <= dependencies and imports <= set(MODULES),
            f"{target['name']} must declare its product imports: {sorted(imports - dependencies)}")
    if target["type"] == "executable":
        require(imports and imports == dependencies, f"unexpected product graph for {name}")
        if name == "CoreConsumer":
            require(imports == {MODULE}, "CoreConsumer must import only Core")


def examples():
    packages = {p.parent.name for p in EXAMPLES.glob("*/Package.swift")}
    require(CLIENTS <= packages, "missing independent Swift package")
    for name in sorted(packages):
        description = json.loads(invoke("swift", "package", "--package-path", EXAMPLES / name,
                                        "describe", "--type", "json"))
        targets = description["targets"]
        require(any(t["type"] == "executable" and t["name"] == name for t in targets),
                f"missing consumer target {name}")
        for target in targets:
            check_imports(name, target)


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


def mac(work, name):
    options = ("--package-path", EXAMPLES / name, "--scratch-path", work / name)
    output = invoke("swift", "run", *options, "--explicit-target-dependency-import-check", "error",
                    "-Xswiftc", "-strict-concurrency=complete", "-Xswiftc", "-warnings-as-errors", name)
    products = Path(invoke("swift", "build", *options, "--show-bin-path").strip())
    require(products.resolve().is_relative_to(work / name) and (products / name).is_file(),
            f"missing fresh executable for {name}")
    return output, products


def ios(work):
    derived = work / "device"
    invoke("xcodebuild", "-quiet", "-scheme", "VoiceGuide", "-configuration", "Debug",
           "-destination", "generic/platform=iOS", "-derivedDataPath", derived,
           "-skipPackageUpdates", "-disableAutomaticPackageResolution", "CODE_SIGNING_ALLOWED=NO",
           "SWIFT_STRICT_CONCURRENCY=complete", "SWIFT_TREAT_WARNINGS_AS_ERRORS=YES",
           "COMPILER_INDEX_STORE_ENABLE=NO", "build", cwd=EXAMPLES / "VoiceGuide")
    return derived / "Build/Products/Debug-iphoneos"


def extract(platform, products, work):
    # SwiftPM's package-wide symbol dump can enable the development benchmark trait.
    # Read the actual modules compiled as dependencies of the independent example.
    directory = work / platform
    directory.mkdir()
    sdk, target = PLATFORMS[platform]
    sdk_path = invoke("xcrun", "--sdk", sdk, "--show-sdk-path").strip()
    for module in MODULES:
        require((products / f"{module}.swiftmodule").exists(), f"missing {platform} module {module}")
        invoke("xcrun", "swift-symbolgraph-extract", "-module-name", module, "-I", products,
               "-target", target, "-sdk", sdk_path, "-minimum-access-level", "public",
               "-skip-synthesized-members", "-emit-extension-block-symbols", "-output-dir", directory)
    return directory


def exercise(work):
    examples()
    scalar, products = mac(work, "CoreConsumer")
    linkage = invoke("otool", "-L", products / "CoreConsumer")
    require("libswiftCore" in linkage and not any(name in linkage for name in
            ("AVFAudio", "AVFoundation", "SwiftUI", "Charts", "Benchmark", "jemalloc", *MODULES[1:])),
            "unexpected CoreConsumer linkage")
    visual, products = mac(work, "VoiceGuide")
    compare(scalar, visual)
    return visual, {"macOS": extract("macOS", products, work), "iOS": extract("iOS", ios(work), work)}
