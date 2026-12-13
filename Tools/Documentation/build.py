#!/usr/bin/env python3
"""Build the three public DocC catalogs, check their merge and run the tutorial."""
import argparse
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "Tools"))

import ci
from Documentation import verify
from Performance.command import run
from ProfileDossier import report


def destination(name):
    if not re.fullmatch(r"\.build/[\w-]+\.doccarchive", name):
        raise ValueError("choose .build/NAME.doccarchive")
    path = ROOT / name
    if path.parent.is_symlink() or path.is_symlink() or path.exists():
        raise ValueError("use a fresh archive under the local .build directory")
    return path


def invoke(*command):
    return run(list(map(str, command)), cwd=ROOT, timeout=900).stdout


def convert(module, graphs, work):
    inputs = work / module
    inputs.mkdir()
    primary = graphs / f"{module}.symbols.json"
    symbols = []
    for graph in [primary, *sorted(graphs.glob(f"{module}@*.symbols.json"))]:
        data = report.read_object(graph)
        report.require(data["module"]["name"] == module and data["symbols"], f"empty or wrong graph {graph.name}")
        if module == report.MODULE and graph == primary:
            report.check(data)
        symbols.extend(symbol["identifier"]["precise"] for symbol in data["symbols"])
        shutil.copyfile(graph, inputs / graph.name)

    output = work / f"{module}.doccarchive"
    diagnostics = work / f"{module}.json"
    dependency = [] if module == report.MODULE else ["--dependency", work / f"{report.MODULE}.doccarchive"]
    invoke("xcrun", "docc", "convert", ROOT / "Sources" / module / f"{module}.docc",
           "--additional-symbol-graph-dir", inputs, "--output-dir", output, "--warnings-as-errors",
           "--diagnostics-file", diagnostics, "--enable-experimental-external-link-support",
           "--fallback-bundle-identifier", f"org.hdxl.{module}", *dependency)
    report.require(report.read_object(diagnostics)["diagnostics"] == [], f"DocC diagnostics for {module}")
    return output, symbols


def generate(output):
    output.parent.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=output.parent, prefix="guide-") as temporary:
        work = Path(temporary)
        scratch = work / "package"
        invoke("swift", "package", "--scratch-path", scratch, "dump-symbol-graph",
               "--skip-synthesized-members", "--minimum-access-level", "public")
        graphs, = scratch.rglob(f"symbolgraph/{report.MODULE}.symbols.json")
        archives, expected = [], set()
        for module in verify.MODULES:
            archive, symbols = convert(module, graphs.parent, work)
            archives.append(archive)
            expected.update(symbols)
        combined = work / "VoiceProcessing.doccarchive"
        invoke("xcrun", "docc", "merge", *archives, "--synthesized-landing-page-name", "Voice Processing",
               "--output-path", combined)
        verify.archive(combined, expected)
        verify.rendered_catalog(combined / "data", verify.catalog(report.read_object(graphs)))
        result = invoke("swift", "run", "--package-path", "Examples/VoiceGuide",
                        "--scratch-path", work / "client", "-Xswiftc", "-warnings-as-errors", "VoiceGuide")
        verify.sample(result)
        combined.rename(output)
        print(f"Verified {len(expected)} public symbols and the VoiceGuide tutorials in {output.relative_to(ROOT)}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", default=".build/VoiceProcessing.doccarchive")
    args = parser.parse_args()
    try:
        output = destination(args.output)
        ci.validate_environment(ci.environment("debug"), report.read_object(ROOT / "Configuration/build.json"))
        generate(output)
    except subprocess.CalledProcessError as error:
        parser.error(ci.redact(f"{error.cmd[0]} failed ({error.returncode})\n{error.stdout[-4000:]}"))
    except (ValueError, TypeError, OSError, KeyError, RuntimeError) as error:
        parser.error(ci.redact(str(error)))


if __name__ == "__main__":
    main()
