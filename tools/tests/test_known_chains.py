"""Offline publication checks for the reviewed Workshop hints and their source table."""
import json
from pathlib import Path
import unittest


DATA = Path(__file__).resolve().parents[2] / "project" / "data"


class KnownChainsTest(unittest.TestCase):
    def test_utf8_schema_complete_parent_lists_and_per_item_sources(self):
        document = json.loads((DATA / "known-chains.json").read_text(encoding="utf-8"))
        sources = (DATA / "known-chains.sources.md").read_text(encoding="utf-8")
        self.assertEqual(document["format"], "eawr-known-chains")
        self.assertEqual(document["version"], 1)
        source_parents = {}
        for line in sources.splitlines():
            cells = [cell.strip() for cell in line.split("|")]
            if len(cells) >= 5 and cells[1].isdigit():
                source_parents[cells[1]] = [] if cells[3] == "None listed" else cells[3].split(", ")
        entries = document["chains"]
        self.assertLessEqual(len(entries), 10)
        indexed = {entry["id"]: entry for entry in entries}
        self.assertEqual(len(indexed), len(entries))
        self.assertEqual(indexed["3229239424"]["parents"], ["2794270450", "1770851727"])
        self.assertEqual(indexed["2794270450"]["parents"], ["1770851727"])
        for entry in entries:
            self.assertEqual(set(entry), {"id", "name", "parents"})
            self.assertTrue(entry["id"].isascii() and entry["id"].isdigit())
            self.assertTrue(entry["name"])
            self.assertNotIn("\ufffd", entry["name"])
            self.assertIn(entry["name"], sources)
            self.assertIn("https://steamcommunity.com/sharedfiles/filedetails/?id=" + entry["id"], sources)
            self.assertEqual(entry["parents"], source_parents[entry["id"]])
            self.assertEqual(len(entry["parents"]), len(set(entry["parents"])))
            for parent in entry["parents"]:
                self.assertIn(parent, indexed)
                self.assertNotEqual(parent, entry["id"])
                # The service's hints schema uses an already complete parent list.
                self.assertTrue(set(indexed[parent]["parents"]).issubset(entry["parents"]))


if __name__ == "__main__":
    unittest.main()
