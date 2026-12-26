"""Check the application targets that load package frameworks before XCTest starts."""
import json
from pathlib import Path
import subprocess
import unittest

EXAMPLES = Path(__file__).resolve().parents[2] / "Examples"


class IOSHostProjectTests(unittest.TestCase):
    def test_applications_resolve_embedded_frameworks(self):
        # Test bundles have their own search paths. They cannot help dyld launch
        # the host executable on a phone, even when a Simulator test works.
        for name in ("IOSCaptureHost", "VoiceWorkbench"):
            with self.subTest(application=name):
                project = EXAMPLES / name / f"{name}.xcodeproj" / "project.pbxproj"
                with project.open("rb") as stream:
                    source = stream.read(256 * 1024)
                    self.assertFalse(stream.read(1))
                model = json.loads(subprocess.check_output(
                    ["plutil", "-convert", "json", "-o", "-", "-"], input=source, timeout=10))
                objects = model["objects"]
                targets = [objects[key] for key in objects[model["rootObject"]]["targets"]]
                app, = [t for t in targets if t.get("productType") == "com.apple.product-type.application"
                        and t["name"] == name]
                keys = objects[app["buildConfigurationList"]]["buildConfigurations"]
                self.assertCountEqual([objects[key]["name"] for key in keys], ["Debug", "Release"])
                for key in keys:
                    config = objects[key]
                    with self.subTest(configuration=config["name"]):
                        paths = config["buildSettings"].get("LD_RUNPATH_SEARCH_PATHS[sdk=iphone*]", "")
                        self.assertIn("@executable_path/Frameworks", paths.split())
                        self.assertIn("$(inherited)", paths.split())
