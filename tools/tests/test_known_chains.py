"""Offline publication checks for the reviewed Workshop hints and their source table."""
import json
import re
from pathlib import Path
import unittest


DATA = Path(__file__).resolve().parents[2] / "project" / "data"


SOURCE_PATTERN = r"^(modinfo|owner-profile:[^\s:]+|workshop-page:\d{4}-\d{2}-\d{2})$"


class KnownChainsTest(unittest.TestCase):
    def test_utf8_schema_complete_parent_lists_and_per_item_sources(self):
        document = json.loads((DATA / "known-chains.json").read_text(encoding="utf-8"))
        sources = (DATA / "known-chains.sources.md").read_text(encoding="utf-8")
        self.assertEqual(document["format"], "eawr-known-chains")
        self.assertEqual(document["version"], 1)
        source_parents = {}
        source_tags = {}
        for line in sources.splitlines():
            cells = [cell.strip() for cell in line.split("|")]
            if len(cells) >= 7 and cells[1].isdigit():
                source_parents[cells[1]] = [] if cells[3] == "None listed" else cells[3].split(", ")
                source_tags[cells[1]] = cells[4]
        entries = document["chains"]
        self.assertLessEqual(len(entries), 20)
        indexed = {entry["id"]: entry for entry in entries}
        self.assertEqual(len(indexed), len(entries))
        self.assertEqual(indexed["3229239424"]["parents"], ["2794270450", "1770851727"])
        self.assertEqual(indexed["2794270450"]["parents"], ["1770851727"])
        for entry in entries:
            self.assertEqual(set(entry), {"id", "name", "parents", "source", "evidence"})
            # Every entry must say where it came from; no entry without evidence ships.
            self.assertRegex(entry.get("source", ""), SOURCE_PATTERN, entry["id"] + " has no valid source")
            self.assertTrue(entry.get("evidence", "").strip(), entry["id"] + " has no evidence path")
            self.assertIn(entry["source"], source_tags[entry["id"]])
            self.assertIn(entry["evidence"], sources)
            self.assertTrue(entry["id"].isascii() and entry["id"].isdigit())
            self.assertTrue(entry["name"])
            self.assertNotIn("\ufffd", entry["name"])
            self.assertIn(entry["name"], sources)
            self.assertEqual(entry["parents"], source_parents[entry["id"]])
            self.assertEqual(len(entry["parents"]), len(set(entry["parents"])))
            for parent in entry["parents"]:
                self.assertIn(parent, indexed)
                self.assertNotEqual(parent, entry["id"])
                # The service's hints schema uses an already complete parent list.
                self.assertTrue(set(indexed[parent]["parents"]).issubset(entry["parents"]))


    def test_entry_without_source_is_rejected(self):
        self.assertIsNone(re.match(SOURCE_PATTERN, ""))
        self.assertIsNone(re.match(SOURCE_PATTERN, "memory"))
        self.assertIsNotNone(re.match(SOURCE_PATTERN, "owner-profile:4ff7c61e"))
        self.assertIsNotNone(re.match(SOURCE_PATTERN, "workshop-page:2026-11-28"))

    def test_unevidenced_links_removed(self):
        ids = {entry["id"] for entry in json.loads((DATA / "known-chains.json").read_text(encoding="utf-8"))["chains"]}
        self.assertTrue(ids.isdisjoint({"3643661236", "3080006196", "1397421866", "1126880602"}))


if __name__ == "__main__":
    unittest.main()
