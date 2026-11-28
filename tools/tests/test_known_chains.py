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


REMAKE_BASE = "1770851727"      # Remake 4.0: the base, lowest priority, loses file conflicts
REMAKE_HOLDOUTS = "2794270450"  # patch on the base
REMAKE_FRENCH_FRIED = "3229239424"  # patch on the holdouts patch (and so on the base)


def _chains():
    entries = json.loads((DATA / "known-chains.json").read_text(encoding="utf-8"))["chains"]
    return {entry["id"]: entry["parents"] for entry in entries}


def order_warnings(player_order, chains):
    """Mirror of the service's chain.check ordering rule (src/mods/chain.cpp check_order).

    player_order is highest priority first, so the base (lowest priority, loses conflicts) is the last item.
    A warning (child, parent) fires when a parent is listed above its child: the child must be above its parent.
    """
    position = {key: index for index, key in enumerate(player_order)}
    found = []
    for child, parents in chains.items():
        for parent in parents:
            if child in position and parent in position and position[parent] < position[child]:
                found.append((child, parent))
    return found


class ChainDirectionTest(unittest.TestCase):
    def test_remake_base_is_the_parent_and_patches_are_children(self):
        chains = _chains()
        self.assertEqual(chains[REMAKE_FRENCH_FRIED], [REMAKE_HOLDOUTS, REMAKE_BASE])
        self.assertEqual(chains[REMAKE_HOLDOUTS], [REMAKE_BASE])
        self.assertEqual(chains[REMAKE_BASE], [])

    def test_a_base_never_lists_its_own_patch_as_parent(self):
        chains = _chains()
        for child, parents in chains.items():
            for parent in parents:
                self.assertNotIn(child, chains[parent], child + " and " + parent + " list each other")

    def test_no_cycles_in_parent_links(self):
        chains = _chains()
        for start in chains:
            seen, stack = set(), list(chains[start])
            while stack:
                key = stack.pop()
                self.assertNotEqual(key, start, "cycle through " + start)
                if key not in seen:
                    seen.add(key)
                    stack.extend(chains[key])

    def test_order_puts_remake_base_lowest_and_patches_above(self):
        chains = _chains()
        saved_orders = [  # the owner's saved profile orders, highest priority first
            [REMAKE_FRENCH_FRIED, REMAKE_HOLDOUTS, REMAKE_BASE],
            ["3690009359", REMAKE_HOLDOUTS, REMAKE_BASE],
        ]
        for order in saved_orders:
            self.assertEqual(order[-1], REMAKE_BASE, "base is the last row, the lowest priority")
            self.assertEqual(order_warnings(order, chains), [])

    def test_wrong_way_round_warning_names_patch_then_base(self):
        chains = _chains()
        self.assertEqual(order_warnings([REMAKE_BASE, REMAKE_HOLDOUTS], chains), [(REMAKE_HOLDOUTS, REMAKE_BASE)])
        self.assertEqual(order_warnings([REMAKE_BASE, REMAKE_FRENCH_FRIED], chains), [(REMAKE_FRENCH_FRIED, REMAKE_BASE)])
        self.assertEqual(order_warnings([REMAKE_HOLDOUTS, REMAKE_FRENCH_FRIED], chains), [(REMAKE_FRENCH_FRIED, REMAKE_HOLDOUTS)])


if __name__ == "__main__":
    unittest.main()
