"""Index the evidence used to assess a candidate. Never copy fixture payloads."""
from collections import Counter
import sys

from Performance.command import run
from ProfileDossier import report
from ProfileDossier.report import ROOT, file, read, require
from Release.source import CHANGELOG, DISTRIBUTION, NOTICES, REPO, sha

SUPPORT = "Documentation/Release/Support.md"
PROCEDURE = "Documentation/Release/README.md"
PROVENANCE = "Configuration/provenance.json"
BUILD = "Configuration/build.json"
RECIPES = "Documentation/Profiles/recipes-v1.json"
REGISTRY = "Documentation/Profiles/registry-v1.json"
COMPARISON = "Configuration/benchmark-comparisons-v1.json"
BUDGET = "Configuration/performance-budget-v1.json"
FIXTURES = "Tests/HDXLVoiceProcessingTests/Fixtures/"
MANIFESTS = {FIXTURES + name + "/manifest.json" for name in (
    "CPP", "CPPS", "Calibration", "Cepstrum", "Corpus", "HNR", "HNRCausal", "HNRStages", "Jitter", "Masks",
    "PulseHistories", "PulseSourceTiming", "PulseYIN", "Pulses", "SWIPE", "Sessions", "Shimmer", "ShimmerPCM", "YIN",
)} | {FIXTURES + "Sessions/calibration-manifest.json"}
REQUIRED = {
    "Package.swift", DISTRIBUTION, CHANGELOG, SUPPORT, PROCEDURE, BUILD, PROVENANCE, NOTICES, RECIPES, REGISTRY,
    COMPARISON, BUDGET, "Configuration/benchmark.json", "Configuration/benchmark-environment-v1.schema.json",
    "Configuration/portable-workloads-v1.json", "Benchmarks/Package.swift", "Benchmarks/Package.resolved",
    "Tools/Reference/toolchain.json", "Tools/verify-provenance.py", "Tools/Documentation/build.py",
    "Documentation/Profiles/README.md", "Documentation/Evidence/algorithm-equivalence.md",
    "Documentation/Evidence/voice-algorithm-catalog.json", "Documentation/Evidence/references.md",
    "Documentation/VoiceCorpus.md", "Documentation/ProvenancePolicy.md", "Documentation/BenchmarkProtocol.md",
    "Documentation/BenchmarkComparisons.md", "Documentation/SustainedPerformance.md",
    "Documentation/NativeCaptureAcceptance.md", "Documentation/WatchFeasibility.md",
    "Documentation/SessionArchiveFormat.md", "Documentation/SessionInterchange.md",
    "Documentation/Calibration.md", "Documentation/PersonalTargets.md",
    "Documentation/Architecture/0005-public-api.md", "Documentation/API/Inventory.md",
    "Documentation/API/Ownership.md", "Documentation/ContinuousIntegration.md", "Documentation/DeveloperGuide.md",
    ".github/workflows/release-dry-run.yml", "Tools/Release/dry_run.py", "Tools/Release/source.py",
    "Tools/Release/evidence.py", "Tools/Release/consume.py",
}
PENDING = "Provenance check failed: Publication blocked: project license awaits owner decision (#78)"


def provenance():
    command = [sys.executable, "Tools/verify-provenance.py"]
    run(command, cwd=ROOT, timeout=300)
    record = read(file(PROVENANCE))
    publication = run(command + ["--for-publication"], cwd=ROOT, timeout=300, check=False)
    check_publication(record["projectLicense"], publication.returncode, publication.stdout)
    return record


def check_publication(decision, code, output):
    if decision["status"] == "pending-owner-decision":
        require(decision == {"status": "pending-owner-decision", "identifier": None, "path": None,
                             "decisionURL": REPO + "/issues/78"} and code == 1 and output.strip() == PENDING,
                "unexpected publication gate or project license status")
    else:
        require(decision["status"] == "selected" and code == 0 and output.startswith("Provenance verified:"),
                "publication provenance did not pass")


def policies(comparison, budget):
    require("controlledApproval" in comparison and comparison["controlledApproval"] is None,
            "review controlled baseline status and link the new approval")
    require(budget["status"] == "deferred" and budget["limits"] is None
            and budget["followupIssue"] == REPO + "/issues/74",
            "review device status and link the new thermal, energy and budget evidence")
    return {
        "controlledBaseline": {"status": "unapproved", "configuration": COMPARISON},
        "deviceBudgets": {"status": "deferred", "configuration": BUDGET},
        "microphoneThermalEnergy": {"status": "pending physical validation", "followup": budget["followupIssue"],
                                    "protocol": "Documentation/SustainedPerformance.md"},
    }


def fixture_index(data):
    fixtures = sorted(data["fixtures"], key=lambda item: item["path"])
    paths = {item["path"] for item in fixtures}
    require(len(paths) == len(fixtures) and MANIFESTS <= paths, "incomplete fixture manifest coverage")
    # The provenance gate already verified each payload and generator against this record.
    return [{"path": row["path"], "sha256": row["sha256"], "license": row["redistribution"]["license"],
             "permission": row["redistribution"]["permission"]} for row in fixtures]


def reference_paths(snapshot, families):
    observed = {p for p in snapshot.blobs if p.startswith(FIXTURES) and p.endswith("manifest.json")}
    require(observed == MANIFESTS, "review reference manifest set")
    paths = REQUIRED | MANIFESTS | {family[field] for family in families.values()
                                   for field in ("guide", "evidence", "check", "fixture")}
    references = {}
    for path in sorted(paths):
        data = snapshot.read(path)
        require(data.decode().strip(), f"empty release evidence {path}")
        references[path] = {"url": snapshot.link(path), "sha256": sha(data)}
    return references


def index(snapshot, record):
    report.check()
    for name in (SUPPORT, PROCEDURE):
        report.verify_links(file(name), file(name).read_text())
    native = read(file(RECIPES))["recipes"]
    families = read(file(REGISTRY))["families"]
    require(len(families) == 24 and len(native) == 70, "review measurement coverage and support matrix")
    identities = {name: recipe["identity"] for name, recipe in sorted(native.items())}
    fixtures = fixture_index(record)
    return {
        "schemaVersion": 1,
        "projectLicense": record["projectLicense"],
        "fixtureCount": len(fixtures),
        "fixturePermissions": dict(Counter(f["permission"] for f in fixtures)),
        "fixtures": fixtures,
        "families": sorted(families),
        "registeredExamples": identities,
        "references": reference_paths(snapshot, families),
        **policies(read(file(COMPARISON)), read(file(BUDGET))),
    }
