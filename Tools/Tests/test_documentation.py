"""Exercise failures in the DocC gate without invoking Swift, DocC, or network services."""
import json
from pathlib import Path
import re
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from Documentation import build, verify


class DocumentationTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)

    def test_destination_is_local_and_fresh(self):
        with patch.object(build, "ROOT", self.root):
            path = build.destination(".build/Guide.doccarchive")
            path.mkdir(parents=True)
            for value in (".build/Guide.doccarchive", ".build/../A.doccarchive", "/tmp/A.doccarchive"):
                with self.subTest(value=value), self.assertRaises(ValueError):
                    build.destination(value)
            path.rmdir()
            path.symlink_to(self.root / "absent")
            with self.assertRaises(ValueError):
                build.destination(".build/Guide.doccarchive")
            path.unlink()
            path.parent.rmdir()
            path.parent.symlink_to(self.root)
            with self.assertRaises(ValueError):
                build.destination(".build/Guide.doccarchive")

    def test_rendered_listing_must_match_the_compiled_source(self):
        resources = verify.CATALOG / "Tutorials/Resources"
        for name, source in (("signal", "Offline.swift"), ("permission", "Monitor.swift")):
            ref = dict(type="file", syntax="swift", fileName=source,
                       content=(resources / f"{name}.txt").read_text().splitlines())
            verify.listing(ref, name)
            ref["content"][0] += " changed"
            with self.assertRaisesRegex(ValueError, "differs"):
                verify.listing(ref, name)
            with self.assertRaisesRegex(ValueError, "invalid listing"):
                verify.listing({**ref, "content": []}, name)

    def test_swapping_steps_within_one_host_file_fails(self):
        contents = (verify.CATALOG / "Tutorials/Resources/finish.txt").read_text().splitlines()
        ref = dict(type="file", syntax="swift", fileName="Monitor.swift", content=contents)
        verify.listing(ref, "finish")
        with self.assertRaisesRegex(ValueError, "permission.txt differs"):
            verify.listing(ref, "permission")

    def test_heading_anchors_keep_duplicate_suffixes_and_skip_punctuation(self):
        text = "# Choose input, levels and coverage\n## Repeat!\n## Repeat-1\n### Repeat?\n"
        text += "```sh\n# Not a heading\n```\n### [A label](a.md)\n"
        self.assertEqual(verify.report.heading_anchors(text),
                         {"choose-input-levels-and-coverage", "repeat", "repeat-1", "repeat-2", "a-label"})
        url = verify.BLOB + "Sources/HDXLVoiceProcessing/HDXLVoiceProcessing.docc/SamplesAndLevels.md#"
        verify.link(url + "choose-input-levels-and-coverage", set())
        with self.assertRaisesRegex(ValueError, "anchor"):
            verify.link(url + "choose-input,-levels-and-coverage", set())

    def test_fences_and_comments_cannot_supply_anchors(self):
        for marker in ("~~~", "```", "````", "~~~~~"):
            with self.subTest(marker=marker):
                content = f"  {marker}sh\n# Installation\n<a id=\"hidden\"></a>\n{marker}\n## Installation"
                self.assertEqual(verify.report.heading_anchors(content), {"installation"})
        text = '<!--\n## Hidden\n<a id="hidden"></a>\n-->\n## Visible\n<a id="real"></a>\n'
        self.assertEqual(verify.report.heading_anchors(text), {"visible", "real"})
        self.assertEqual(verify.report.heading_anchors("~~~~\n~~~\n# Still fenced"), set())

    def test_unsupported_revisions_and_repository_forms_fail(self):
        verify.link(verify.REPOSITORY + "/issues/74", set())
        for route in ("/blob/mian/", "/tree/main/", "/blob/old/", "/raw/main/"):
            with self.subTest(route=route), self.assertRaisesRegex(ValueError, "unsupported repository"):
                verify.link(verify.REPOSITORY + route + "Examples/VoiceGuide/README.md", set())

    def test_illustrations_must_be_complete(self):
        path = self.root / "images/Window.svg"
        path.parent.mkdir()
        variant = {"url": "/images/Window.svg"}
        for content in (b"", b"<svg>"):
            path.write_bytes(content)
            with self.assertRaisesRegex(ValueError, "illustration"):
                verify.illustration(self.root, path.name, variant)
        path.write_bytes((verify.CATALOG / "Tutorials/Resources/Window.svg").read_bytes())
        verify.illustration(self.root, path.name, variant)

    def test_required_rendered_links_are_checked_per_section(self):
        output = self.root / "documentation" / verify.MODULE.lower()
        output.mkdir(parents=True)
        link = {"type": "reference", "identifier": "example", "isActive": True}
        block = {"type": "paragraph", "inlineContent": [{**link, "overridingTitle": "Evidence"}]}
        page = {"references": {"example": {"title": "Evidence", "url": "/evidence"}},
                "primaryContentSections": [{"content": [
                    {"type": "heading", "level": 2, "text": "First"},
                    {"type": "paragraph", "inlineContent": [link]},
                    {"type": "heading", "level": 2, "text": "Second"}, block]}]}
        required = {name: verify.Entry({("Evidence", "/evidence")}) for name in ("First", "Second")}
        path = output / "guide.json"
        with patch.object(verify, "ARTICLES", ("Guide",)):
            path.write_text(json.dumps(page))
            verify.rendered_catalog(self.root, required)
            for change in ({"type": "codeListing"}, {"inlineContent": [{**link, "isActive": False}]},
                           {"inlineContent": []}, {"inlineContent": [{**link, "overridingTitle": "Other"}]}):
                altered = json.loads(json.dumps(page))
                altered["primaryContentSections"][0]["content"][-1].update(change)
                path.write_text(json.dumps(altered))
                with self.subTest(change=change), self.assertRaisesRegex(ValueError, "link in Second"):
                    verify.rendered_catalog(self.root, required)

    def test_hidden_or_regrouped_catalog_details_fail(self):
        output = self.root / "documentation" / verify.MODULE.lower()
        output.mkdir(parents=True)
        path = output / "guide.json"
        required = {"Example": verify.Entry(details=[
            "**Recorded scalars** `pitch` (`hertz`).", "**Registered recipes** `preset`."])}
        heading = {"type": "heading", "level": 2, "text": "Example"}
        scalars = {"type": "paragraph", "inlineContent": [
            {"type": "strong", "inlineContent": [{"type": "text", "text": "Recorded scalars"}]},
            {"type": "text", "text": " "}, {"type": "codeVoice", "code": "pitch"},
            {"type": "text", "text": " ("}, {"type": "codeVoice", "code": "hertz"},
            {"type": "text", "text": ")."}]}
        recipes = {"type": "paragraph", "inlineContent": [
            {"type": "strong", "inlineContent": [{"type": "text", "text": "Registered recipes"}]},
            {"type": "text", "text": " "}, {"type": "codeVoice", "code": "preset"},
            {"type": "text", "text": "."}]}

        def render(blocks):
            path.write_text(json.dumps({"primaryContentSections": [{"content": [heading, *blocks]}]}))
            verify.rendered_catalog(self.root, required)

        with patch.object(verify, "ARTICLES", ("Guide",)):
            render([scalars, recipes])
            for bad in ([], [recipes], [scalars], [scalars, recipes, recipes]):
                with self.subTest(bad=bad), self.assertRaisesRegex(ValueError, "rendered recipes"):
                    render(bad)
            scalars["inlineContent"][3]["text"] = " "
            with self.assertRaisesRegex(ValueError, "rendered recipes"):
                render([scalars, recipes])

    def test_link_requires_a_page_and_anchor(self):
        url = verify.BLOB + "Documentation/Profiles/README.md#cpps"
        verify.link(url, set())
        verify.link("/lesson#here", {"/lesson#here"})
        for missing in (url + "-unknown", verify.BLOB + "missing.md", "/lesson#gone", "relative.md"):
            with self.subTest(missing=missing), self.assertRaises(ValueError):
                verify.link(missing, {"/lesson#here"})

    def test_sample_requires_all_outcomes_and_a_complete_run(self):
        lines = ["Available frames 71 of 71", "Short input Unavailable (insufficientData)",
                 "Reference " + "a" * 64, "Wider smoothing " + "b" * 64,
                 "Inspection 2049 spectrum bins and 7 CPPS stages",
                 'Comparison withheld ["unreportedConditions"]',
                 "Passed offline, unavailable, profiles, spectrum, cepstrum and replay"]
        verify.sample("\n".join(lines))
        missing = [lines[:i] + lines[i + 1:] for i in range(len(lines))]
        duplicate = lines.copy()
        duplicate[3] = "Wider smoothing " + "a" * 64
        for bad in [[], duplicate, lines + lines, lines + ["truncated"], *missing]:
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                verify.sample("\n".join(bad))

    def test_catalog_requires_the_registered_profiles_and_symbols(self):
        symbols = []
        for page in verify.ARTICLES:
            name = f"{page}.md"
            text = (verify.CATALOG / name).read_text()
            (self.root / name).write_text(text)
            for section in text.split("\n## ")[1:]:
                api = re.search(r"``(\w+)``", section)[1]
                source = section.split(f"[Source]({verify.BLOB}")[1].split(")")[0]
                symbols.append(dict(pathComponents=[api], location={"uri": (verify.ROOT / source).as_uri()}))
        with patch.object(verify, "CATALOG", self.root):
            verify.catalog({"symbols": symbols})
            with self.assertRaisesRegex(ValueError, "implementation"):
                verify.catalog({"symbols": symbols[1:]})
            path = self.root / "FrequencyAndProminence.md"
            text = path.read_text()
            for field in ("Registered recipes", "Recorded scalars", "[Evidence]", "[Tests]", "[Source]"):
                path.write_text(text.replace(field, "changed", 1))
                with self.subTest(field=field), self.assertRaises(ValueError):
                    verify.catalog({"symbols": symbols})

    def test_missing_archive_content(self):
        data = self.root / "data"
        data.mkdir()
        (self.root / "index.html").write_text("DocC")
        landing = data / "documentation.json"
        with self.assertRaises(OSError):
            verify.archive(self.root, {"public"})
        page = {"topicSections": [{"identifiers": list(verify.MODULES)}],
                "metadata": {}, "sections": [], "references": {}}
        landing.write_text(json.dumps(page))
        with self.assertRaisesRegex(ValueError, "landing page"):
            verify.archive(self.root, {"public"})
        page["topicSections"][0]["identifiers"].append("VoiceGuide")
        landing.write_text(json.dumps(page))
        with patch.object(verify, "tutorial", return_value=set()):
            with self.assertRaisesRegex(ValueError, "missing public symbols"):
                verify.archive(self.root, {"public"})
            with self.assertRaisesRegex(ValueError, "missing public symbols"):
                verify.archive(self.root, set())

    def test_missing_or_misordered_tutorial(self):
        folder = self.root / "tutorials"
        folder.mkdir()
        path = folder / "voiceguide.json"
        for lessons in ([], list(reversed(verify.LESSONS))):
            path.write_text(json.dumps({"kind": "overview", "sections": [
                {"kind": "volume", "chapters": [{"tutorials": lessons}]}]}))
            with self.assertRaisesRegex(ValueError, "missing lesson"):
                verify.tutorial(self.root)

    def test_empty_graph_and_docc_diagnostics_fail_the_build(self):
        for symbols, fragment in (([], "empty"), ([{"identifier": {"precise": "member"}}], "diagnostics")):
            module = verify.MODULES[1]
            work = self.root / fragment
            work.mkdir()
            (self.root / f"{module}.symbols.json").write_text(json.dumps(
                {"module": {"name": module}, "symbols": symbols}))
            (work / f"{module}.json").write_text(json.dumps({"diagnostics": [{"severity": "warning"}]}))
            with patch.object(build, "invoke"), self.assertRaisesRegex(ValueError, fragment):
                build.convert(module, {"macOS": self.root}, work)
