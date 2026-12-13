#!/usr/bin/env python3
"""Rehearse a source release locally. This command has no tag, push or publication step."""
import argparse
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "Tools"))

import ci
from Documentation import build
from ProfileDossier.report import file, read, read_object, require
from Release import consume, evidence, source
from Release.source import encoded, sha


def destination(value):
    require(re.fullmatch(r"\.build/[A-Za-z0-9][A-Za-z0-9._-]*", value), "choose a fresh .build/NAME")
    path = ROOT / value
    require(not path.parent.is_symlink() and not path.is_symlink() and not path.exists(),
            "expected an unused local output directory")
    return path


def toolchain(actual, pinned, development):
    require(actual["architecture"] == "arm64" and not actual["workingTreeDirty"],
            "run on an arm64 Mac from a clean checkout")
    expected = pinned
    if development:
        # #163 is a named development environment, never the hosted qualification lane.
        require("GITHUB_ACTIONS" not in os.environ, "the hosted workflow requires the pinned toolchain")
        expected = dict(pinned, xcodeVersion="27.2", xcodeBuild="27B52", swiftCompilerVersion="6.4.2.1.9",
                        sdkVersions={"macOS": "27.2", "iOS": "27.2", "iOSSimulator": "27.2"})
    ci.validate_environment(actual, expected)
    return {
        "scope": "local development #163" if development else "pinned",
        "architecture": actual["architecture"], "macOS": actual["hostOS"], "macOSBuild": actual["hostOSBuild"],
        "xcode": actual["xcode"], "sdks": actual["sdks"], "swiftCompilerVersion": expected["swiftCompilerVersion"],
        "python": actual["python"],
    }


def guide(archive):
    # Viewer indexes and JSON object order can vary between DocC invocations.
    # Identify normalized render nodes, preserving array order and visible content.
    root = archive / "data"
    pages = {p.relative_to(root).as_posix(): sha(encoded(read_object(p))) for p in sorted(root.rglob("*.json"))}
    require("documentation.json" in pages and "tutorials/voiceguide.json" in pages, "incomplete reader index")
    return {"pageCount": len(pages), "canonicalPagesSHA256": sha(encoded(pages))}


def checklist(metadata, notes):
    revision = metadata["revision"]
    version = metadata["version"]
    base = f"{source.REPO}/blob/{revision}"
    license_pending = metadata["projectLicense"]["status"] == "pending-owner-decision"
    license_step = ("[ ] Publication is blocked by the [license decision](" + source.REPO + "/issues/78). "
                    "Obtain the owner’s decision and rerun publication provenance."
                    if license_pending else "[x] Publication provenance passed. Confirm distribution terms with the owner.")
    return f"""# {version} · Release rehearsal

**Draft only. Publication is not authorized.** This run created no tag.

Proposed tag `{metadata['tag']}` at [`{revision}`]({source.REPO}/commit/{revision}).
Source tree `{metadata['tree']}`. Environment scope is `{metadata['toolchain']['scope']}`.

## Proposed change log

{notes.decode().strip()}

## Checked in this rehearsal

- [x] Verified the Git source, version, manifest, provenance and exact contents of the source ZIP.
- [x] Ran the scalar and visualization tutorial clients on macOS and compiled both for generic iOS without signing.
- [x] Matched the release declarations to the checked macOS and iOS inventories and built the DocC tutorials.
- [x] Indexed {len(metadata['registeredExamples'])} example recipe identities and {metadata['fixtureCount']} fixture records in `evidence.json`.

## Owner checklist

- {license_step}
- [ ] Recheck the tag against the full remote history. Approve the version, change log and [compatibility decisions]({base}/Documentation/Architecture/0005-public-api.md).
- [ ] Match the exact tree to the correctness, numerical, session, accessibility and performance results in the [acceptance review]({source.REPO}/issues/72). Confirm the pinned toolchain results separately from local development.
- [ ] Confirm the [platform scope]({base}/{evidence.SUPPORT}). Physical input, thermal and energy qualification remain [pending]({source.REPO}/issues/74). No controlled performance baseline or physical-device budget is approved.
- [ ] Review [dependency and profile updates]({base}/{evidence.PROCEDURE}), all notices and outstanding issues. Obtain explicit owner authorization before any distribution.

Verify the sibling files with `shasum -a 256 -c SHA256SUMS`. The development repository includes test material and development tools. The reviewed consumer ZIP has a smaller file set.
""".encode()


def write_bundle(folder, contents):
    require(contents, "empty release bundle")
    folder.mkdir()
    for name, data in sorted(contents.items()):
        require(re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]*", name) and data, "unexpected release file")
        (folder / name).write_bytes(data)
    hashes = "".join(f"{sha(data)}  {name}\n" for name, data in sorted(contents.items())).encode()
    (folder / "SHA256SUMS").write_bytes(hashes)
    verify_bundle(folder, {**contents, "SHA256SUMS": hashes})
    return sha(hashes)


def verify_bundle(folder, expected):
    require({p.name for p in folder.iterdir()} == set(expected), "release file set changed")
    for name, data in expected.items():
        path = folder / name
        require(not path.is_symlink() and path.is_file() and path.read_bytes() == data,
                f"release file changed before verification: {name}")


def validate_version(version, tag):
    source.proposal(version, tag, source.git("tag", "--list").splitlines())


def rehearse(output, version, tag, development):
    validate_version(version, tag)
    snapshot = source.Snapshot.current()
    actual = ci.environment("release")
    require(snapshot.commit == actual["commit"], "different checkout selected")
    tools = toolchain(actual, read(file(evidence.BUILD)), development)
    notes = source.changes(snapshot.read(source.CHANGELOG), version)
    record = evidence.provenance()
    metadata = evidence.index(snapshot, record)
    entries = source.members(snapshot, version, record["projectLicense"])
    prefix = "hdxl-voice-processing-" + version
    package = source.archive(entries, prefix)
    print(f"Verified source inputs and {len(entries)} archive members at {snapshot.commit}", flush=True)
    with tempfile.TemporaryDirectory(dir=output, prefix="work-") as temporary:
        work = Path(temporary)
        extracted = source.unpack(package, entries, prefix, work)
        optimized = consume.exercise(snapshot, extracted, entries, work)
        print("Both independent clients exercised on macOS and built for iOS", flush=True)
        archive = work / "VoiceProcessing.doccarchive"
        build.generate(archive)
        index = archive.with_suffix(".api.json")
        expected = read(index)["declarations"]
        require(optimized and consume.signatures(optimized) == consume.signatures(expected),
                "release declarations differ from checkout")
        api = index.read_bytes()
        metadata.update(revision=snapshot.commit, tree=snapshot.tree, version=version, tag=tag,
                        toolchain=tools, sourceArchive={"name": prefix + ".zip", "sha256": sha(package),
                                                       "members": len(entries), "bytes": len(package)},
                        apiSHA256=sha(api), documentation=guide(archive), published=False)
        bundle = work / "bundle"
        digest = write_bundle(bundle, {
            prefix + ".zip": package,
            "evidence.json": encoded(metadata),
            "public-api.json": api,
            "CHECKLIST.md": checklist(metadata, notes),
        })
        require(source.Snapshot.current() == snapshot, "release checkout changed during verification")
        validate_version(version, tag)
        archive.rename(output / archive.name)
        bundle.rename(output / bundle.name)
    return {
        "schemaVersion": 1, "status": "passed", "mode": "dry-run", "published": False,
        "publicationAuthorized": False, "projectLicense": metadata["projectLicense"]["status"],
        "physicalEvidence": metadata["microphoneThermalEnergy"]["status"], "toolchain": tools,
        "version": version, "tag": tag, "revision": snapshot.commit, "tree": snapshot.tree,
        "archive": metadata["sourceArchive"], "checksumsSHA256": digest, "apiSHA256": sha(api),
        "documentation": metadata["documentation"],
        "clients": {"macOS": "release execution", "iOS": "unsigned release build"},
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--version", required=True)
    parser.add_argument("--tag", required=True)
    parser.add_argument("--output", required=True)
    parser.add_argument("--development-27-2", action="store_true", help="local #163 toolchain only")
    args = parser.parse_args()
    try:
        output = destination(args.output)
        output.mkdir(parents=True)
    except (OSError, ValueError) as error:
        parser.error(ci.redact(str(error)))
    result = {"schemaVersion": 1, "status": "failed", "mode": "dry-run", "published": False}
    try:
        result = rehearse(output, args.version, args.tag, args.development_27_2)
        print(f"Verified dry run {result['version']} in {args.output}. No publication authorized.")
        print(f"License status {result['projectLicense']}. Physical evidence pending #74.")
    except subprocess.CalledProcessError as error:
        parser.error(ci.redact(f"{error.cmd[0]} failed ({error.returncode})\n{(error.stdout or '')[-2500:]}"))
    except (AttributeError, KeyError, IndexError, TypeError, ValueError, OSError, RuntimeError,
            subprocess.TimeoutExpired, zipfile.BadZipFile) as error:
        parser.error(ci.redact(str(error)))
    finally:
        with (output / "result.json").open("xb") as stream:
            stream.write(encoded(result))


if __name__ == "__main__":
    main()
