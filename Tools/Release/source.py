"""Bind a dry run to a clean Git tree and build a deterministic library archive."""
from dataclasses import dataclass
import hashlib
import io
from pathlib import Path, PurePosixPath
import re
import stat
import zipfile

from API.clients import MODULES
from API.inventory import canonical
from Performance.command import run
from ProfileDossier.report import MODULE, ROOT, file, require

REPO = "https://github.com/plx/hdxl-voice-processing"
DISTRIBUTION = "Tools/Release/Package.swift"
CHANGELOG = "CHANGELOG.md"
NOTICES = "THIRD_PARTY_NOTICES.md"
MAX_MEMBER = 512 * 1024
MAX_SOURCE = 8 * 1024 * 1024
NUMBER = r"(?:0|[1-9][0-9]*)"
VERSION = re.compile(rf"{NUMBER}\.{NUMBER}\.{NUMBER}(?:-([a-zA-Z0-9-]+(?:\.[a-zA-Z0-9-]+)*))?")


def sha(data):
    return hashlib.sha256(data).hexdigest()


def encoded(value):
    return (canonical(value) + "\n").encode()


def git(*args):
    return run(["git", *args], cwd=ROOT, timeout=90).stdout


def proposal(version, tag, existing):
    """Bare SemVer tags only. Build metadata does not distinguish releases."""
    match = VERSION.fullmatch(version)
    require(match and len(version) <= 80, "expected a release version or prerelease without build metadata")
    # Git excludes a .lock suffix. SwiftPM represents the three components as Int.
    require(not version.endswith(".lock") and
            all(int(n) <= (1 << 63) - 1 for n in version.partition("-")[0].split(".")),
            "version cannot be used as a SwiftPM Git tag")
    if match[1]:
        for part in match[1].split("."):
            require(not part.isdigit() or re.fullmatch(NUMBER, part), "leading zero in prerelease")
    require(tag == version, "the proposed bare tag must equal the version")
    for name in existing:
        release, _, tool = name.partition("@swift-")
        candidate = release.removeprefix("v").partition("+")[0]
        require(candidate != tag and not name.startswith(tag + "/"),
                "a tag already names this version or occupies its ref")
        # A marker for the supported Swift series can hide *all* bare versions,
        # even when it is attached to an older release.
        require(not (VERSION.fullmatch(candidate) and re.fullmatch(r"6(?:\.4(?:\.[0-9]+)?)?", tool)),
                "review Swift 6.4 version-specific tags before proposing a bare tag")


def changes(data, version):
    # Use a narrow release-note grammar. Never borrow bullets from a previous
    # heading or from a fenced example in an otherwise empty section.
    text = data.decode().splitlines()
    headings = []
    for index, line in enumerate(text):
        require(not re.match(r"\s*(?:`{3,}|~{3,}|<)", line) and "<!--" not in line,
                "use plain change log text without fenced examples or HTML blocks")
        if re.match(r"##(?:\s|$)", line.lstrip()):
            require(line.startswith("## ") and VERSION.fullmatch(line[3:]), "use plain ## VERSION headings")
            headings.append(index)
        require(not re.fullmatch(r"-+|=+", line.strip()), "use plain ## VERSION headings")
    require(headings and text[headings[0]] == "## " + version and text.count("## " + version) == 1,
            "prepare the current version at the top of CHANGELOG.md")
    lines = text[headings[0] + 1:headings[1] if len(headings) > 1 else None]
    bullet = found = False
    for line in lines:
        if not line.strip() or line.startswith("### "):
            bullet = False
        elif line.startswith("- ") and line[2:].strip():
            bullet = found = True
        else:
            require(bullet and line.startswith("  "), "expected a change log bullet or its continuation")
    require(found, "empty change log")
    return ("\n".join(lines).strip() + "\n").encode()


@dataclass(frozen=True)
class Snapshot:
    commit: str
    tree: str
    blobs: dict

    @classmethod
    def current(cls):
        require(not git("status", "--porcelain=v1", "--untracked-files=all"), "start with a clean checkout")
        commit, tree = git("rev-parse", "HEAD", "HEAD^{tree}").splitlines()
        require(all(re.fullmatch(r"[a-f0-9]{40}", x) for x in (commit, tree)), "expected Git SHA-1 identities")
        blobs = {}
        for entry in git("ls-tree", "-r", "-z", "--full-tree", tree).split("\0"):
            if entry:
                metadata, path = entry.split("\t", 1)
                mode, kind, oid = metadata.split()
                require(path not in blobs and kind == "blob" and mode in ("100644", "100755"),
                        "expected regular tracked source files")
                blobs[path] = oid
        require(blobs, "missing Git tree")
        return cls(commit, tree, blobs)

    def read(self, name, *, limit=None):
        require(name in self.blobs, f"missing tracked release input {name}")
        path = file(name)
        if limit is None:
            data = path.read_bytes()
        else:
            require(0 < path.stat().st_size <= limit, f"consumer size limit exceeded by {name}")
            with path.open("rb") as stream:
                data = stream.read(limit + 1)
            require(len(data) <= limit, f"consumer size limit exceeded by {name}")
        # Bind even inputs with ignored local modifications to the exact Git blob.
        oid = hashlib.sha1(f"blob {len(data)}\0".encode() + data).hexdigest()
        require(oid == self.blobs[name], f"checkout differs from the selected revision for {name}")
        return data

    def link(self, path):
        return f"{REPO}/blob/{self.commit}/{path}"


def text_member(name, data):
    require(0 < len(data) <= MAX_MEMBER, f"empty or oversized consumer file {name}")
    text = data.decode("utf-8")
    require(not re.search(r"[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]", text), f"non-text consumer file {name}")
    require(not re.search(r"file://|/(?:Users|home|Volumes|tmp|private/(?:tmp|var)|Applications|var/folders)/"
                          r"|[A-Za-z]:[\\/]Users[\\/]", text, re.IGNORECASE)
            and str(ROOT) not in text and str(Path.home()) not in text, f"local path in {name}")
    return data


def catalog_or_code(name):
    path = PurePosixPath(name)
    parts = path.parts
    require(len(parts) >= 3 and parts[0] == "Sources" and parts[1] in MODULES
            and str(path) == name and ".." not in parts and all(re.fullmatch(r"[\w.+-]+", p) for p in parts),
            "unexpected source path")
    if path.name == "REVIEW.md":
        return False
    if parts[2] == parts[1] + ".docc":
        require(path.suffix in {".md", ".tutorial", ".txt", ".svg"}, f"unexpected catalog input {name}")
    else:
        require(path.suffix == ".swift", f"unexpected consumer input {name}")
    return True


def members(snapshot, version, license_record):
    names = sorted(p for p in snapshot.blobs if p.startswith("Sources/") and catalog_or_code(p))
    for module in MODULES:
        require(any(p.startswith(f"Sources/{module}/") and p.endswith(".swift") for p in names)
                and f"Sources/{module}/{module}.docc/{module}.md" in names, f"incomplete product {module}")
    selected = {p: p for p in names}
    selected["Package.swift"] = DISTRIBUTION
    selected[NOTICES] = NOTICES
    if license_record["status"] == "selected":
        require(license_record["path"] in ("LICENSE", "LICENSE.md", "LICENSE.txt"), "review license location")
        selected[license_record["path"]] = license_record["path"]
    else:
        require(license_record["status"] == "pending-owner-decision", "unrecognized license decision")
    intro = (
        f"# {MODULE} {version}\n\nLocal dry run only. Publication is not authorized.\n\n"
        f"Source revision `{snapshot.commit}`. Project license status `{license_record['status']}`. "
        "Review THIRD_PARTY_NOTICES.md before any distribution.\n\n"
        f"See the [support matrix]({snapshot.link('Documentation/Release/Support.md')}) and "
        f"[client guide]({snapshot.link('Documentation/DeveloperGuide.md')}). "
        "The examples, reference tools and tests live in that checkout. "
        "Add this directory as a local Swift package and depend directly on each library you import.\n"
    ).encode()
    entries = {"README.md": text_member("README.md", intro)}
    remaining = MAX_SOURCE - len(intro)
    for name, path in selected.items():
        data = snapshot.read(path, limit=min(MAX_MEMBER, remaining))
        entries[name] = text_member(name, data)
        remaining -= len(data)
    require(len({p.casefold() for p in entries}) == len(entries), "ambiguous consumer paths")
    return entries


def archive(entries, prefix):
    """Use a fixed epoch, permissions and order. Stored entries avoid compressor differences."""
    stream = io.BytesIO()
    with zipfile.ZipFile(stream, "w") as package:
        for name, data in sorted(entries.items()):
            info = zipfile.ZipInfo(f"{prefix}/{name}", (1980, 1, 1, 0, 0, 0))
            info.create_system = 3
            info.external_attr = (stat.S_IFREG | 0o644) << 16
            package.writestr(info, data)
    return stream.getvalue()


def unpack(data, expected, prefix, work):
    """Require exactly the planned archive before writing verified members to a fresh directory."""
    require(re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9.-]*", prefix) and expected
            and all(all(re.fullmatch(r"[\w.+-]+", part) and part not in (".", "..")
                        for part in name.split("/")) for name in expected), "invalid distribution path")
    require(data == archive(expected, prefix), "source archive differs from the reviewed plan")
    root = work / prefix
    root.mkdir()
    with zipfile.ZipFile(io.BytesIO(data)) as package:
        require(package.namelist() == [f"{prefix}/{p}" for p in sorted(expected)], "unexpected source members")
        for name, content in expected.items():
            raw = package.read(f"{prefix}/{name}")
            require(raw == content, f"source member mismatch for {name}")
            dest = root / name
            dest.parent.mkdir(parents=True, exist_ok=True)
            with dest.open("xb") as stream:
                stream.write(raw)
    return root
