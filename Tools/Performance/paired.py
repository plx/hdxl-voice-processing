#!/usr/bin/env python3
"""Counterbalanced release smoke comparisons of two local commits in isolated checkouts."""
import argparse
from contextlib import contextmanager, ExitStack
import datetime
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import uuid

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "Tools"))
import ci
from Performance import regression, voice_captures
from Performance.records import sha


def git(*args, root=ROOT):
    return subprocess.check_output(["git", *args], cwd=root, text=True).strip()


@contextmanager
def worktree(directory, commit):
    git("worktree", "add", "--detach", str(directory), commit)
    try:
        yield directory
    finally:
        git("worktree", "remove", str(directory))


def clean(tree, commit):
    if git("rev-parse", "HEAD", root=tree) != commit or git("status", "--porcelain", root=tree):
        raise ValueError("Measured checkout changed")


def capture(tree, session, row, destination):
    mode, commit = row["mode"], session["commits"][row["revision"]]
    clean(tree, commit)
    development = session["execution"] == "development"
    if destination.exists():
        raise ValueError("Refusing to reuse a previous sample")
    if session["suite"] == "voice":
        voice_captures.capture(tree, mode, development, destination)
    else:
        source = tree / "Benchmarks/.build/artifacts" / mode / "run"
        if source.exists():
            raise ValueError("Expected a fresh smoke output directory")
        command = [sys.executable, str(ROOT / "Tools/benchmark.py"), mode, "--paired-source"]
        if development:
            command.append("--development-toolchain")
        try:
            subprocess.run(command, cwd=tree, check=True)
        finally:
            if source.exists():
                shutil.move(source, destination)
    clean(tree, commit)
    return regression.sample(destination, mode, commit, session["execution"], session["suite"])


def compare(tree, mode, folders, output, suite):
    """The plugin may translate threshold exit codes 2 and 4 into SwiftPM exit 1."""
    target = voice_captures.TARGET if suite == "voice" else "VoiceDSPBenchmarks"
    names = []
    for folder in folders:
        raw = (voice_captures.raw_bytes(folder) if suite == "voice"
               else (folder / "captured-baseline.json").read_bytes())
        name = json.loads(raw)["baselineName"]
        directory = tree / "Benchmarks/.benchmarkBaselines" / target / name
        directory.mkdir(parents=True)
        (directory / "results.json").write_bytes(raw)
        names.append(name)
    common = ["swift", "package", "--package-path", "Benchmarks", "--scratch-path", f".build/{mode}",
              "--force-resolved-versions", "-c", "release"]
    if mode == "allocation":
        common.extend(["--traits", "AllocationDiagnostics"])
    commands = []
    for operation in ("compare", "check"):
        command = [*common, "--allow-writing-to-package-directory", "benchmark",
                   "--target", target, "baseline", operation, *names]
        proc = subprocess.run(command, cwd=tree, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                              text=True, errors="replace")
        log = output.with_suffix("." + operation + ".log")
        log.write_text(ci.redact(proc.stdout))
        commands.append(dict(arguments=command, log=log.name, exitCode=proc.returncode))
        if operation == "compare" and proc.returncode:
            raise ValueError("Benchmark comparison failed")
        if operation == "check":
            regression.check_result(log.read_text(), names, proc.returncode)
    regression.write(output, commands)


def measure(args, directory):
    if any(not re.fullmatch("[0-9a-f]{40}", revision) for revision in (args.base, args.head)):
        raise ValueError("Specify two full commit IDs")
    commits = {"base": args.base, "head": args.head}
    if any(git("rev-parse", value + "^{commit}") != value for value in commits.values()):
        raise ValueError("Both commits must be present locally")
    if (args.controlled or args.development_toolchain) and "CI" in os.environ:
        raise ValueError("Hosted CI only accepts pinned informational timing")
    driver = git("rev-parse", "HEAD")
    clean(ROOT, driver)
    execution = "development" if args.development_toolchain else "controlled" if args.controlled else "informational"
    session = dict(schemaVersion=1, session=uuid.uuid4().hex, commits=commits, execution=execution, suite=args.suite,
                   startedAtUTC=datetime.datetime.now(datetime.UTC).isoformat(),
                   driverCommit=driver, driverSHA256=regression.driver_identity(), policySHA256=sha(regression.POLICY),
                   repeats=args.repeats, order=regression.plan(args.repeats))
    regression.write(directory / "session.json", session)
    shutil.copyfile(regression.POLICY, directory / "policy.json")
    with tempfile.TemporaryDirectory(dir=ROOT / ".build") as scratch, ExitStack() as stack:
        trees = {key: stack.enter_context(worktree(Path(scratch) / key, value)) for key, value in commits.items()}
        samples = {}
        for row in session["order"]:
            name, side = row["name"], row["revision"]
            print(f"Measuring {name} at {commits[side]}", flush=True)
            samples[side] = capture(trees[side], session, row, directory / name)
            if len(samples) == 2:
                regression.match(samples["base"], samples["head"])
                folders = [directory / (row["pair"] + "-" + role) for role in ("base", "head")]
                compare(trees["head"], row["mode"], folders, directory / (row["pair"] + ".json"), args.suite)
                clean(trees["head"], commits["head"])
                samples.clear()
    clean(ROOT, driver)
    if session["driverSHA256"] != regression.driver_identity() or session["policySHA256"] != sha(regression.POLICY):
        raise ValueError("Comparison tools changed during acquisition")
    regression.write(directory / "checksums.json", regression.checksums(directory))
    return regression.replay(directory)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("base")
    parser.add_argument("head")
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--suite", choices=("smoke", "voice"), default="smoke")
    parser.add_argument("--repeats", type=int, default=2)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--development-toolchain", action="store_true", help="Local observations with actual tool versions")
    mode.add_argument("--controlled", action="store_true",
                      help="Attest a dedicated approved machine, quiescent, AC powered, no debugger or profiler")
    args = parser.parse_args()
    directory = args.output.resolve()
    if not directory.is_relative_to((ROOT / ".build").resolve()):
        parser.error("Use a fresh directory below .build")
    directory.mkdir(parents=True)
    return regression.report(directory, lambda: measure(args, directory))


if __name__ == "__main__":
    sys.exit(main())
