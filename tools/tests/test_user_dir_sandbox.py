"""tools/run_tests.py: tests never touch the real launcher's user folder."""
from __future__ import annotations

import os
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import run_tests  # noqa: E402


class Collect:
    def __init__(self) -> None:
        self.rows: list[tuple[str, bool, str]] = []

    def add(self, name: str, passed: bool, reason: str = "") -> None:
        self.rows.append((name, passed, reason))


class UserDirSandboxTests(unittest.TestCase):
    def test_legacy_user_directory_is_pinned(self) -> None:
        project = (run_tests.PROJECT / "project.godot").read_text(encoding="utf-8")
        self.assertIn('config/use_custom_user_dir=true', project)
        self.assertIn('config/custom_user_dir_name="Godot/app_userdata/EAWR Mods"', project)
        self.assertEqual(run_tests.real_user_dir().name, "EAWR Mods")

    def test_guard_fails_on_a_new_entry_and_passes_on_none(self) -> None:
        with tempfile.TemporaryDirectory() as folder:
            real = Path(folder) / "EAWR Mods"
            (real / "launcher").mkdir(parents=True)
            (real / "launcher-settings.json").write_text("{}", encoding="utf-8")
            before = run_tests.snapshot(real)
            quiet = Collect()
            run_tests.guard_real_user_dir(quiet, real, before)
            self.assertEqual(quiet.rows[0][:2], ("guard::real_user_dir_untouched", True))
            (real / "updater-test-x").mkdir()
            (real / "launcher" / "test-steam-cache.json").write_text("{}", encoding="utf-8")
            noisy = Collect()
            run_tests.guard_real_user_dir(noisy, real, before)
            self.assertFalse(noisy.rows[0][1])
            self.assertIn("updater-test-x", noisy.rows[0][2])
            self.assertIn("launcher/test-steam-cache.json", noisy.rows[0][2])

    def test_missing_real_folder_is_an_empty_snapshot(self) -> None:
        with tempfile.TemporaryDirectory() as folder:
            self.assertEqual(run_tests.snapshot(Path(folder) / "absent"), {})

    def test_run_godot_refuses_without_the_sandbox(self) -> None:
        cleared = {key: value for key, value in os.environ.items()
                   if key not in ("EAWR_TEST_USER_ROOT", "APPDATA", "XDG_DATA_HOME")}
        with mock.patch.dict(os.environ, cleared, clear=True):
            code, output = run_tests.run_godot("no-such-godot", run_tests.PROJECT, ["--version"])
        self.assertEqual(code, -1)
        self.assertIn("refused: no test sandbox", output)

    def test_this_run_is_inside_the_sandbox(self) -> None:
        if not os.environ.get("EAWR_TEST_USER_ROOT"):
            self.skipTest("run through tools/run_tests.py")
        sandbox = Path(os.environ["EAWR_TEST_USER_ROOT"])
        self.assertEqual(os.environ.get("APPDATA"), str(sandbox))
        self.assertTrue(run_tests._inside(sandbox / "Godot" / "app_userdata" / "EAWR Mods", sandbox))
        self.assertFalse(run_tests._inside(Path(str(sandbox) + "-other") / "x", sandbox))
