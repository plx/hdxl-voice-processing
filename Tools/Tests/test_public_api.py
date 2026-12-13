"""Offline tests for the application API inventory and paired consumer gates."""
from copy import deepcopy
import json
from pathlib import Path
import re
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from API import candidate, clients, inventory
from Documentation import build
from ProfileDossier import report


class PublicAPITests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)

    def test_ownership_and_stability_records_point_to_live_code(self):
        docs = clients.ROOT / "Documentation"
        ownership = docs / "API/Ownership.md"
        for page in (inventory.BASELINE, ownership, docs / "Architecture/0005-public-api.md"):
            report.verify_links(page, page.read_text())
        handoffs = []
        for module in clients.MODULES:
            for source in (clients.ROOT / "Sources" / module).rglob("*.swift"):
                text = source.read_text()
                for match in re.finditer(r"@unchecked\s+(?:Swift\.)?Sendable\b", text):
                    handoffs.append(source.stem)
                    self.assertIn(f"../../Sources/{module}/{source.name}", ownership.read_text())
        self.assertEqual(sorted(handoffs), ["PCMTransfer", "PreparedCaptureTap"])

    def test_missing_consumer_or_component_fails(self):
        with patch.object(clients, "EXAMPLES", self.root), self.assertRaisesRegex(ValueError, "independent"):
            clients.examples()
        with patch.object(clients, "invoke", return_value="/sdk"), self.assertRaisesRegex(ValueError, "module"):
            clients.extract("iOS", self.root, self.root)
        with patch.object(clients, "invoke", return_value=str(self.root)), self.assertRaisesRegex(ValueError, "fresh"):
            clients.mac(self.root, "CoreConsumer")

    def test_imports_are_direct_and_public(self):
        client = self.root / "Example.swift"
        module, audio, views = clients.MODULES
        target = dict(name="Example", type="executable", sources=["Example.swift"], path="Sources",
                      product_dependencies=[module, views])
        with patch.object(clients, "file", return_value=client):
            client.write_text(f"import {module}\nimport {views}\n")
            clients.check_imports("Example", target)
            with self.assertRaises(ValueError):
                clients.check_imports("CoreConsumer", target)
            for edit in (f"import {audio}", f"@testable import {module}", f"@_spi(Probe) import {views}"):
                client.write_text(f"import {module}\nimport {views}\n{edit}\n")
                with self.subTest(edit=edit), self.assertRaises(ValueError):
                    clients.check_imports("Example", target)
            client.write_text(f"import {views}\n")
            with self.assertRaises(ValueError):
                clients.check_imports("Example", target)

    def test_comparison_requires_the_same_recipe_and_measurement_but_different_exports(self):
        digest = "a" * 64
        scalar = f"CPPS frame 20 {digest} 18.2 dB 0 curves"
        visual = scalar.replace("0 curves", "7 curves")
        clients.compare(scalar, visual)
        for bad in ("", visual + "\n" + visual, scalar, visual.replace("18.2", "18.21"),
                    visual.replace(digest, "b" * 64), visual.replace("18.2", "nan"),
                    visual.replace("dB", "Hz"), visual.replace("20 ", "19 ")):
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                clients.compare(scalar, bad)
        with self.assertRaises(ValueError):
            clients.compare(visual, visual)

    def graph(self, name, platform):
        base = name.partition("@")[0]
        return {
            "module": {"name": base, "platform": {
                "architecture": "arm64", "operatingSystem": {"name": platform}}},
            "symbols": [{
                "identifier": {"precise": "Test"}, "pathComponents": ["Test"],
                "kind": {"identifier": "swift.struct"}, "accessLevel": "public",
                "declarationFragments": [{"spelling": "struct Test"}],
                "location": {"uri": (inventory.ROOT / "Sources" / base / "Test.swift").as_uri()},
            }],
            "relationships": [{"source": "Test", "kind": "conformsTo", "target": "id",
                               "targetFallback": "Swift.Sendable"}],
        }

    def test_inventory_detects_equal_count_changes_and_ignores_source_positions(self):
        name = clients.MODULES[0]
        graph = self.graph(name, "macosx")

        def manifest(data):
            with patch.object(inventory, "file"):
                return inventory.document(list(inventory.records(data, name, "macOS")))

        baseline = manifest(graph)
        graph["symbols"][0]["location"]["position"] = {"line": 99}
        graph["symbols"][0]["docComment"] = {"lines": [{"text": "Reworded."}]}
        self.assertEqual(manifest(graph), baseline)
        for key, value in (("declarationFragments", [{"spelling": "@MainActor struct Test"}]),
                           ("swiftGenerics", {"constraints": [{"kind": "conformance"}]}),
                           ("availability", [{"domain": "macOS", "isUnavailable": True}])):
            altered = deepcopy(graph)
            altered["symbols"][0][key] = value
            self.assertNotEqual(manifest(altered), baseline)
        graph["relationships"].clear()
        self.assertNotEqual(manifest(graph), baseline)

    def test_inventory_rejects_incomplete_or_development_graphs(self):
        name = clients.MODULES[0]
        graph = self.graph(name, "macosx")
        symbol = graph["symbols"][0]
        with patch.object(inventory, "file"):
            for bad in ([], [symbol, symbol], [{**symbol, "accessLevel": "package"}],
                        [{**symbol, "pathComponents": ["KernelBenchmarkRing"]}],
                        [{**symbol, "declarationFragments": []}]):
                with self.subTest(bad=bad), self.assertRaises(ValueError):
                    list(inventory.records({**graph, "symbols": bad}, name, "macOS"))
            with self.assertRaises(ValueError):
                list(inventory.records(graph, name, "iOS"))

    def test_both_platforms_all_products_and_extension_graphs_are_required(self):
        directories = {name: self.root / name for name in clients.PLATFORMS}
        for name, folder in directories.items():
            folder.mkdir()
            for graph in inventory.GRAPHS:
                data = self.graph(graph, "macosx" if name == "macOS" else "ios")
                (folder / f"{graph}.symbols.json").write_text(json.dumps(data))
        with patch.object(inventory, "file"):
            rows = inventory.collect(directories)
            self.assertEqual(len(rows), len(inventory.GRAPHS))
            self.assertTrue(all(row["platforms"] == ["iOS", "macOS"] for row in rows))
            with self.assertRaises(ValueError):
                inventory.collect({"iOS": directories["iOS"]})
            baseline = self.root / "Inventory.md"
            baseline.write_text(inventory.markdown(rows))
            output = self.root / "snapshot.api.json"
            with patch.object(inventory, "BASELINE", baseline):
                inventory.verify(directories, output)
                with self.assertRaises(FileExistsError):
                    inventory.verify(directories, output)
                baseline.write_text("stale\n")
                with self.assertRaisesRegex(ValueError, "review the API change"):
                    inventory.verify(directories, self.root / "new.api.json")
            name = inventory.GRAPHS[-1]
            (directories["iOS"] / f"{name}.symbols.json").unlink()
            with self.assertRaisesRegex(ValueError, "graph set"):
                inventory.collect(directories)

    def test_sidecar_is_fresh_and_local(self):
        with patch.object(build, "ROOT", self.root):
            sidecar = self.root / ".build/Test.api.json"
            sidecar.parent.mkdir()
            sidecar.touch()
            with self.assertRaises(ValueError):
                build.destination(".build/Test.doccarchive")
            sidecar.unlink()
            sidecar.symlink_to(self.root / "absent")
            with self.assertRaises(ValueError):
                build.destination(".build/Test.doccarchive")
        for bad in ("/tmp/Test.api.json", ".build/../Test.api.json", ".build/Test.json"):
            with self.assertRaises(ValueError):
                candidate.render(bad)
