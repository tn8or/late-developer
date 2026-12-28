# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.

"""Tests for changelog.py: python3 -m unittest discover ci"""

import json
import os
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, os.path.dirname(__file__))
import changelog


class Texts(unittest.TestCase):
    def test_a_file_needs_both_languages(self):
        self.assertEqual(changelog.parse("da: Hej: du\nen: Hi\nonly: Mac\n"), {"da": "Hej: du", "en": "Hi", "only": "Mac"})
        for wrong in ("da: Hej", "da: Hej\nen:", "da: a\nen: b\nonly: iPad", "da: a\nda: b\nen: c", "Hej", "da: a < b\nen: c", "da: a\nen: b 🎉"):
            with self.assertRaises(ValueError, msg=wrong):
                changelog.parse(wrong)

    def test_a_long_list_loses_its_oldest_lines(self):
        text = changelog.compose("da", "115", [f"{i} " + "æ" * 100 for i in range(50)], "Spørgsmål")
        self.assertLessEqual(len(text.encode()), changelog.LIMIT)
        self.assertIn("- 0 æ", text)
        self.assertNotIn("- 49 æ", text)
        self.assertRegex(text, r"- og \d+ ting mere\n\nSpørgsmål$")

    def test_signature(self):
        der = bytes([0x30, 69, 2, 33, 0]) + b"\xff" * 32 + bytes([2, 31]) + b"\x01" * 31
        self.assertEqual(changelog.raw_signature(der), b"\xff" * 32 + b"\0" + b"\x01" * 31)


class History(unittest.TestCase):
    """In a small repository of its own."""

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.addCleanup(os.chdir, os.getcwd())
        os.chdir(folder.name)
        self.git("init", "-q", "-b", "main")
        self.write("docs/changelog/always.da.txt", "Prøv den")
        self.write("docs/changelog/always.en.txt", "Try it")
        self.line("old", "Gammelt", "Old")
        self.base = self.commit()
        self.write(changelog.EXTERNAL, f"# comment\n115 {self.base} 2026-12-28\n")
        self.commit()

    def git(self, *args):
        return subprocess.run(["git", "-c", "user.name=t", "-c", "user.email=t@example.com", *args],
                              check=True, capture_output=True, text=True).stdout.strip()

    def write(self, path, text):
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as f:
            f.write(text)

    def line(self, name, da, en, extra=""):
        self.write(f"docs/changelog/{name}.md", f"da: {da}\nen: {en}\n{extra}")

    def commit(self):
        self.git("add", "-A")
        self.git("commit", "-qm", "x", "--allow-empty")
        return self.git("rev-parse", "HEAD")

    def test_the_list_starts_over_at_the_external_build(self):
        self.assertTrue(changelog.texts("Mac")["en"].startswith("Nothing new to see"))
        self.line("a", "Nyt", "New")
        self.line("m", "Kun Mac", "Mac only", "only: Mac\n")
        built = self.commit()
        self.assertIn("- Nyt\n", changelog.texts("iPhone")["da"])
        self.assertNotIn("Kun Mac", changelog.texts("iPhone")["da"])
        self.assertIn("Kun Mac", changelog.texts("Mac")["da"])
        self.assertNotIn("Gammelt", changelog.texts("Mac")["da"])
        # Merged after the build, but before Tommy makes it the external one.
        self.line("b", "Senere", "Later")
        self.commit()
        changelog.mark_external("116", built, "2027-01-04")
        self.commit()
        self.assertEqual(changelog.texts("iPhone")["en"],
                         "New since the last external version (build 116):\n\n- Later\n\nTry it")

    def test_the_list_in_the_app(self):
        self.line("a", "Nyt på æ", "New")
        self.line("m", "Kun Mac", "Mac only", "only: Mac\n")
        self.commit()
        self.assertEqual(json.loads(changelog.for_app("iPhone")), {"since": "115", "changes": [{"da": "Nyt på æ", "en": "New"}]})
        self.assertEqual(len(json.loads(changelog.for_app("Mac"))["changes"]), 2)

    def test_merges_without_a_line_are_named(self):
        for name, line in (("told", True), ("silent", False)):
            self.git("checkout", "-qb", name)
            self.write(f"LateDeveloper/{name}.swift", name)
            if line:
                self.line(name, "Nyt", "New")
            self.commit()
            self.git("checkout", "-q", "main")
            self.git("merge", "-q", "--no-ff", "-m", f"Merge {name}", name)
        self.assertEqual(changelog.without_line(self.base), ["Merge silent"])

    def test_publish(self):
        calls = []

        def call(method, path, query=None, body=None):
            calls.append((method, path, body))
            if path == "/v1/apps":
                return {"data": [{"id": "app"}]}
            if path == "/v1/builds":
                self.assertEqual(query["filter[preReleaseVersion.platform]"], "MAC_OS")
                return {"data": [{"id": "b1"}]}
            if method == "GET":
                return {"data": [{"id": "l1", "attributes": {"locale": "en-GB"}}]}
            return {}

        with mock.patch.object(changelog, "call", call), mock.patch("builtins.print"):
            changelog.publish("Mac", "116")
        written = [c for c in calls if c[0] != "GET"]
        self.assertEqual([(m, p) for m, p, _ in written],
                         [("PATCH", "/v1/betaBuildLocalizations/l1"), ("POST", "/v1/betaBuildLocalizations")])
        self.assertIn("Try it", written[0][2]["data"]["attributes"]["whatsNew"])
        self.assertEqual(written[1][2]["data"]["attributes"]["locale"], "da")


if __name__ == "__main__":
    unittest.main()
