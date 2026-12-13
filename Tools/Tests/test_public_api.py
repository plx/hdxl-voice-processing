"""Offline tests for the application API inventory and paired consumer gates."""
from copy import deepcopy
import json
from pathlib import Path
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
        for path in clients.HANDOFFS:
            self.assertTrue((clients.ROOT / path).is_file())
            self.assertIn(f"../../{path}", ownership.read_text())

    def test_xcode_projects_use_the_local_root_and_its_products(self):
        project = {"rootObject": "root", "objects": {
            "root": {"isa": "PBXProject", "packageReferences": ["ref"], "targets": ["app"]},
            "ref": {"isa": "XCLocalSwiftPackageReference", "relativePath": "../.."},
            "app": {"isa": "PBXNativeTarget", "packageProductDependencies": ["dep"]},
            "dep": {"isa": "XCSwiftPackageProductDependency", "productName": clients.MODULE},
        }}
        name = "IOSCaptureHost"
        self.assertEqual(clients.xcode_products(name, project), {clients.MODULE})
        for key, field, value in (("ref", "relativePath", "../../other"),
                                  ("ref", "isa", "XCRemoteSwiftPackageReference"),
                                  ("root", "packageReferences", []), ("root", "projectDirPath", "../.."),
                                  ("app", "packageProductDependencies", []),
                                  ("dep", "package", "other"), ("dep", "productName", "Unrelated")):
            changed = deepcopy(project)
            changed["objects"][key][field] = value
            with self.subTest(key=key, field=field), self.assertRaises(ValueError):
                clients.xcode_products(name, changed)
        with patch.object(clients, "EXAMPLES", self.root), self.assertRaisesRegex(ValueError, "Xcode project"):
            list(clients.xcode_examples())

    def test_module_layouts_select_one_complete_import_directory(self):
        native = self.root / "Modules"
        native.mkdir()
        for name in clients.MODULES:
            (native / f"{name}.swiftmodule").touch()
        self.assertEqual(clients.module_directory("macOS", self.root), native)
        with self.assertRaises(ValueError):
            clients.module_directory("iOS", self.root)
        for name in clients.MODULES:
            (self.root / f"{name}.swiftmodule").mkdir()
        with self.assertRaises(ValueError):
            clients.module_directory("macOS", self.root)
        (native / f"{clients.MODULE}.swiftmodule").unlink()
        for platform in clients.PLATFORMS:
            self.assertEqual(clients.module_directory(platform, self.root), self.root)
        (self.root / f"{clients.MODULES[1]}.swiftmodule").rmdir()
        with self.assertRaises(ValueError):
            clients.module_directory("macOS", self.root)

    def test_ownership_checks_declarations_and_declaring_files(self):
        records = {p: {"unchecked": [value]} for p, value in clients.HANDOFFS.items()}
        clients.check_ownership(records)
        path = next(iter(records))
        for replacement in ([], ["Replacement:Sendable"], records[path]["unchecked"] * 2):
            with self.subTest(replacement=replacement), self.assertRaises(ValueError):
                clients.check_ownership({**records, path: {"unchecked": replacement}})
        records["Sources/Extra.swift"] = records.pop(path)
        with self.assertRaises(ValueError):
            clients.check_ownership(records)

    def test_package_identity_and_exact_checkout_are_required(self):
        dependency = dict(type="fileSystem", path=str(clients.ROOT), identity=clients.ROOT.name.lower())
        clients.check_dependency({"dependencies": [dependency]})
        for deps in ([], [dependency, dependency], [dict(dependency, type="sourceControl")],
                     [dict(dependency, identity="other")],
                     [dict(dependency, path=str(self.root / clients.ROOT.name))]):
            with self.subTest(deps=deps), self.assertRaises(ValueError):
                clients.check_dependency({"dependencies": deps})

    def test_missing_consumer_or_component_fails(self):
        with patch.object(clients, "EXAMPLES", self.root), self.assertRaisesRegex(ValueError, "independent"):
            clients.examples()
        with patch.object(clients, "invoke", return_value="/sdk"), self.assertRaisesRegex(ValueError, "module"):
            clients.extract("iOS", self.root, self.root)
        with patch.object(clients, "invoke", return_value=str(self.root)), self.assertRaisesRegex(ValueError, "fresh"):
            clients.mac(self.root, "CoreConsumer")

    def test_imports_are_direct_and_public(self):
        module, audio, views = clients.MODULES
        target = dict(name="Example", type="executable", product_dependencies=[module, views])
        default = [{"module": name, "attributes": []} for name in (module, views)]

        def check(items, name="Example"):
            clients.check_imports(name, target, {"Example.swift": items})

        check(default)
        check(default + [{"module": "MyHost", "attributes": ["@", "testable"]}])
        with self.assertRaises(ValueError):
            check(default, "CoreConsumer")
        for edit in ([default[1]], default + [{"module": audio, "attributes": []}],
                     default + [{"module": module, "attributes": ["@", "testable"]}],
                     default + [{"module": views, "attributes": ["@", "_spi", "(", "Probe", ")"]}],
                     default + [{"module": views, "attributes": ["@", "_private"]}]):
            with self.subTest(edit=edit), self.assertRaises(ValueError):
                check(edit)

    def test_multiline_import_and_missing_parse_output_are_rejected(self):
        # The native parser also runs a multiline/conditional control before every scan.
        client = self.root / "Example.swift"
        client.write_text("@_spi(Probe)\nimport HDXLVoiceProcessing\n")
        source = "Example.swift"
        target = dict(name="Example", type="executable", product_dependencies=[clients.MODULE])
        parsed = [{"imports": [{"module": clients.MODULE, "attributes": ["@", "_spi", "(", "Probe", ")"]}],
                   "unchecked": []}]
        with patch.object(clients, "file", return_value=client):
            with patch.object(clients, "invoke", side_effect=["/bin/swiftc", json.dumps(parsed)]):
                with self.assertRaisesRegex(ValueError, "private import"):
                    scan = clients.inspect_sources([source])
                    clients.check_imports("Example", target, {source: scan[source]["imports"]})
            with patch.object(clients, "invoke", side_effect=["/bin/swiftc", "[]"]):
                with self.assertRaisesRegex(ValueError, "missing Swift"):
                    clients.inspect_sources([source])

    def test_linkage_uses_dependency_entries_and_ignores_checkout_names(self):
        heading = "/Users/user/Benchmarks/SwiftUI/CoreConsumer:\n"
        library = " (compatibility version 1.0.0, current version 1.0.0)\n"
        valid = heading + "\t/usr/lib/swift/libswiftCore.dylib" + library
        clients.verify_linkage("CoreConsumer", valid)
        clients.verify_linkage("AudioConsumer", valid + "\t/System/AVFAudio.framework/AVFAudio" + library)
        clients.verify_linkage("CoreConsumer", valid.replace("0.0)", "0.0, weak)"))
        for bad in ("", heading, "invalid\n", valid + "\tunexpected\n",
                    heading + "\t/usr/lib/swift/libswiftCore.dylib (compatibility version ",
                    valid.replace("current version 1.0.0", "current version abc"),
                    valid.rstrip(")\n"), valid.rstrip() + " trailing text",
                    valid + "\t/System/AVFoundation.framework/AVFoundation" + library,
                    valid + "\t@rpath/libBenchmark.dylib" + library,
                    valid + "\t/System/SwiftUI.framework/SwiftUI" + library):
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                clients.verify_linkage("CoreConsumer", bad)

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

    def test_inventory_detects_type_identity_and_conditional_conformance_changes(self):
        module = clients.MODULES[0]
        graph = self.graph(module, "macosx")
        fragment = {"spelling": "Result", "kind": "typeIdentifier", "preciseIdentifier": "s:First.Result"}
        graph["symbols"][0]["declarationFragments"] = [{"spelling": "typealias Test = "}, fragment]
        condition = {"kind": "conformance", "lhs": "T", "rhs": "Swift.Equatable"}
        edge = graph["relationships"][0]
        edge["swiftConstraints"] = [condition]

        def manifest():
            with patch.object(inventory, "file"):
                return inventory.document(list(inventory.records(graph, module, "macOS")))

        baseline = manifest()
        fragment["preciseIdentifier"] = "s:Other.Result"
        self.assertNotEqual(manifest(), baseline)
        fragment["preciseIdentifier"] = "s:First.Result"
        self.assertEqual(manifest(), baseline)
        condition["rhs"] = "Swift.Hashable"
        self.assertNotEqual(manifest(), baseline)
        condition["rhs"] = "Swift.Equatable"
        edge["target"] = "otherProtocol"
        self.assertNotEqual(manifest(), baseline)

    def test_membership_and_extension_sources_are_independent_of_graph_order(self):
        module = clients.MODULES[1]
        name = module + "@" + clients.MODULE
        graph = self.graph(name, "macosx")
        base = graph["symbols"].pop()
        graph["relationships"] = []
        for target, child in (("ExtA", "first"), ("ExtB", "second")):
            extension = deepcopy(base)
            del extension["location"]
            extension["kind"]["identifier"] = "swift.extension"
            extension["identifier"]["precise"] = target
            graph["symbols"].append(extension)
            member = deepcopy(base)
            member["identifier"]["precise"] = child
            member["pathComponents"].append(child)
            member["location"]["uri"] = (inventory.ROOT / "Sources" / module / f"{child}.swift").as_uri()
            graph["symbols"].append(member)
            graph["relationships"].extend([
                {"kind": "extensionTo", "source": target, "target": "External.Test"},
                {"kind": "memberOf", "source": child, "target": target},
            ])

        def render(data):
            with patch.object(inventory, "file"):
                return sorted(inventory.records(data, name, "macOS"), key=inventory.canonical)

        rows = render(graph)
        self.assertEqual(sorted(r["source"] for r in rows), ["first.swift"] * 2 + ["second.swift"] * 2)
        graph["symbols"].reverse()
        graph["relationships"].reverse()
        self.assertEqual(rows, render(graph))
        for index in range(len(graph["relationships"])):
            altered = deepcopy(graph)
            del altered["relationships"][index]
            with self.assertRaises(ValueError):
                render(altered)
        changed = deepcopy(graph)
        changed["relationships"][1]["target"] = "External.Other"
        self.assertNotEqual(rows, render(changed))
        changed = deepcopy(graph)
        changed["relationships"][0]["target"] = "ExtA"
        changed["relationships"][2]["target"] = "ExtB"
        self.assertNotEqual(rows, render(changed))
        changed = deepcopy(graph)
        changed["relationships"][0]["kind"] = "requirementOf"
        self.assertNotEqual(rows, render(changed))
        changed["relationships"][0]["target"] = "missing"
        with self.assertRaises(ValueError):
            render(changed)

    def test_members_in_other_files_keep_their_declaring_location(self):
        module = clients.MODULES[0]
        graph = self.graph(module, "macosx")
        member = deepcopy(graph["symbols"][0])
        member["identifier"]["precise"] = "method"
        member["pathComponents"].append("method")
        member["location"]["uri"] = (inventory.ROOT / "Sources" / module / "Other.swift").as_uri()
        graph["symbols"].append(member)
        graph["relationships"].append({"kind": "memberOf", "source": "method", "target": "Test"})
        with patch.object(inventory, "file"):
            rows = list(inventory.records(graph, module, "macOS"))
            self.assertEqual(rows[1]["source"], "Other.swift")
            self.assertIn("[Other.swift]", inventory.markdown([dict(r, platforms=["macOS"]) for r in rows]))
            del member["location"]
            self.assertEqual(list(inventory.records(graph, module, "macOS"))[1]["source"], "Test.swift")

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
