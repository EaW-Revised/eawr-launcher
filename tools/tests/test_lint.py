"""tools/lint.py: each text and GDScript rule finds what it should and passes clean code."""
from __future__ import annotations

import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import lint  # noqa: E402

CLEAN_GD = """extends Node
## A clean script.

const STEAM_LINK: String = "steam://url/CommunityFilePage/1"


func add(left: int, right: int = 2) -> int:
	return left + right


static func scaled(
		value: float,
		factor: float) -> float:
	return value * factor
"""


def text_findings(rel: str, text: str) -> list[str]:
    findings: list[str] = []
    lint.check_text(rel, text, findings)
    return findings


def gd_findings(text: str) -> list[str]:
    findings: list[str] = []
    lint.check_gdscript("project/src/x.gd", text, findings)
    return findings


class LintTest(unittest.TestCase):
    def test_clean_script_passes(self) -> None:
        self.assertEqual(text_findings("project/src/x.gd", CLEAN_GD), [])
        self.assertEqual(gd_findings(CLEAN_GD), [])

    def test_length_cap(self) -> None:
        findings = text_findings("project/src/x.gd", "extends Node\n" + "pass\n" * lint.GD_MAX_LINES)
        self.assertEqual(len(findings), 1)
        self.assertIn("cap", findings[0])

    def test_mojibake_and_bom(self) -> None:
        for rel in ("project/src/x.gd", "project/main.tscn", "README.md"):
            for sequence in ("\u00e2\u20ac\u201d", "\u00c2\u00b7", "\u00c3\u00a9"):
                self.assertIn("mojibake", text_findings(rel, sequence)[0])
            self.assertIn("BOM", text_findings(rel, "\ufefftext")[0])
            self.assertEqual(text_findings(rel, "Plain text - safe | done..."), [])

    def test_absolute_paths(self) -> None:
        drive = "D" + ":" + "\\" + "games"
        home = "/" + "home" + "/" + "someone"
        self.assertEqual(len(text_findings("README.md", f"see {drive}\n")), 1)
        self.assertEqual(len(text_findings("README.md", f"see {home}/x\n")), 1)
        self.assertEqual(text_findings("README.md", "res://main.tscn and steam://open\n"), [])

    def test_forbidden_words_by_digest(self) -> None:
        word = "pwd" + "11"
        self.assertEqual(len(text_findings("README.md", f"built on {word.upper()}\n")), 1)
        self.assertEqual(len(text_findings("README.md", f"host-{word}-x\n")), 1)
        self.assertEqual(text_findings("README.md", "built on a build host\n"), [])

    def test_process_start_only_in_named_adapters(self) -> None:
        line = "var pid: int = OS." + "create_process(path, [])\n"
        self.assertEqual(len(text_findings("project/src/main.gd", line)), 1)
        self.assertEqual(text_findings("project/src/service/pipe_transport.gd", line), [])
        self.assertEqual(text_findings("project/src/manager/game_launcher.gd", line), [])
        call = "OS." + "execute_with_pipe(path, [])\n"
        self.assertEqual(len(text_findings("project/src/x.gd", call)), 1)
        self.assertEqual(text_findings("project/src/x.gd", "# OS." + "execute is only in a comment\n"), [])

    def test_network_classes_only_in_workshop(self) -> None:
        line = "var request: " + "HTTPRequest = null\n"
        self.assertEqual(len(text_findings("project/src/x.gd", line)), 1)
        self.assertEqual(len(text_findings("project/main.tscn", '[node name="R" type="' + 'HTTPRequest"]\n')), 1)
        self.assertEqual(text_findings("project/src/workshop/lookup.gd", line), [])

    def test_unknown_text_suffixes_are_scanned(self) -> None:
        with tempfile.TemporaryDirectory() as folder:
            config = Path(folder) / "settings.yml"
            config.write_bytes(b"path: here\n")
            self.assertEqual(lint.read_text(config), "path: here\n")
            image = Path(folder) / "icon.png"
            image.write_bytes(b"not really a png")
            self.assertIsNone(lint.read_text(image))
            blob = Path(folder) / "data.dat"
            blob.write_bytes(bytes([0, 1, 2]))
            self.assertIsNone(lint.read_text(blob))

    def test_missing_extends(self) -> None:
        findings = gd_findings("class_name X\n\nfunc f() -> void:\n\tpass\n")
        self.assertEqual(len(findings), 1)
        self.assertIn("extends", findings[0])

    def test_untyped_signatures(self) -> None:
        findings = gd_findings("extends Node\n\nfunc f(a, b: int):\n\tpass\n")
        self.assertEqual(len(findings), 2)
        self.assertIn("parameter 'a'", findings[0])
        self.assertIn("return type", findings[1])
        self.assertEqual(gd_findings("extends Node\n\nfunc f(a := 1) -> void:\n\tpass\n"), [])


if __name__ == "__main__":
    unittest.main()
