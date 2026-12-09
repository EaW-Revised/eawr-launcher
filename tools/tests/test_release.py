"""tools/release.py: deterministic zip, contents, manifest, and the class cache Godot needs."""
from __future__ import annotations

import hashlib
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
import unittest
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import release  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent.parent


class ReleaseTest(unittest.TestCase):
    def setUp(self) -> None:
        self.work = Path(tempfile.mkdtemp(prefix="eawr-release-test-"))
        self.addCleanup(shutil.rmtree, self.work, ignore_errors=True)
        self.version = release.project_version(ROOT / "project")

    def build(self, name: str, project: Path | None = None) -> dict:
        return release.build(self.version, project or self.copy_project(), self.work / name)

    def copy_project(self) -> Path:
        """A copy of the tracked project files in its own git repository (release.py ships tracked files)."""
        copy = self.work / f"copy{len(list(self.work.glob('copy*')))}"
        for rel in release.git_paths(ROOT / "project", "--cached"):
            target = copy / rel
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(ROOT / "project" / rel, target)
        subprocess.run(["git", "init", "-q"], cwd=copy, check=True, capture_output=True)
        subprocess.run(["git", "-c", "core.autocrlf=false", "add", "-A"], cwd=copy, check=True, capture_output=True)
        return copy

    def test_same_tree_gives_same_sha256(self) -> None:
        first = self.build("a")
        # Touch every file of a copy so only timestamps differ between the two builds.
        copy = self.copy_project()
        later = time.time() + 3600
        for path in copy.rglob("*"):
            os.utime(path, (later, later))
        second = self.build("b", copy)
        self.assertEqual(first["artifact"]["sha256"], second["artifact"]["sha256"])
        zip_name = first["artifact"]["file"]
        self.assertEqual((self.work / "a" / zip_name).read_bytes(), (self.work / "b" / zip_name).read_bytes())
        digest = hashlib.sha256((self.work / "a" / zip_name).read_bytes()).hexdigest()
        self.assertEqual(digest, first["artifact"]["sha256"])
        self.assertEqual((self.work / "a" / (zip_name + ".sha256")).read_text(encoding="utf-8"),
                         f"{digest}  {zip_name}\n")

    def test_changed_file_changes_sha256(self) -> None:
        first = self.build("a")
        copy = self.copy_project()
        (copy / "data" / "known-chains.json").write_text('{"format": "eawr-known-chains", "version": 1, "chains": []}\n', encoding="utf-8")
        self.assertNotEqual(first["artifact"]["sha256"], self.build("b", copy)["artifact"]["sha256"])

    def test_contents_and_manifest(self) -> None:
        manifest = self.build("a")
        with zipfile.ZipFile(self.work / "a" / manifest["artifact"]["file"]) as archive:
            names = archive.namelist()
            infos = archive.infolist()
        self.assertEqual(names, sorted(names))
        for required in ("project.godot", "main.tscn", "revised-logo.png", "data/known-chains.json", release.CLASS_CACHE):
            self.assertIn(required, names)
        self.assertFalse([name for name in names if name.startswith("tests/")])
        self.assertTrue(all(info.date_time == release.FIXED_TIME for info in infos))
        written = json.loads((self.work / "a" / "manifest.json").read_text(encoding="utf-8"))
        self.assertEqual(written, manifest)
        self.assertEqual(written["launcher_version"], self.version)
        self.assertEqual(written["protocol"], {"major": 1, "min_minor": 17})
        self.assertEqual(written["game"], release.GAME_RANGE)
        self.assertEqual([entry["path"] for entry in written["files"]], names)

    def test_untracked_file_stops_the_release(self) -> None:
        copy = self.copy_project()
        (copy / "data" / "stray.meg").write_bytes(bytes([0]) + b"mod archive")
        with self.assertRaises(SystemExit) as raised:
            self.build("a", copy)
        self.assertIn("data/stray.meg", str(raised.exception))
        subprocess.run(["git", "-c", "core.autocrlf=false", "add", "-A"], cwd=copy, check=True, capture_output=True)
        names = [entry["path"] for entry in self.build("b", copy)["files"]]
        self.assertIn("data/stray.meg", names)  # once committed it is a reviewed file like any other

    def test_version_must_match_project(self) -> None:
        with self.assertRaises(SystemExit):
            release.build("9.9.9", ROOT / "project", self.work / "a")
        with self.assertRaises(SystemExit):
            release.build("1.0", ROOT / "project", self.work / "a")

    def test_version_pattern_takes_three_or_four_parts(self) -> None:
        for good in ("0.3.8", "0.3.8.1", "0.3.10", "10.20.30.40"):
            self.assertTrue(release.VERSION_PATTERN.match(good), good)
        for bad in ("0.3", "0.3.8.1.2", "0.3.8.", "v0.3.8", "0.3.x", "0.3.8.1-preview", ""):
            self.assertFalse(release.VERSION_PATTERN.match(bad), bad)

    @unittest.skipUnless(os.environ.get("EAWR_GODOT"), "needs EAWR_GODOT (run through tools/run_tests.py)")
    def test_class_cache_matches_godot_import(self) -> None:
        manifest = self.build("a")
        unpacked = self.work / "unpacked"
        with zipfile.ZipFile(self.work / "a" / manifest["artifact"]["file"]) as archive:
            archive.extractall(unpacked)
        ours = (unpacked / release.CLASS_CACHE).read_text(encoding="utf-8")
        shutil.rmtree(unpacked / ".godot")
        subprocess.run([os.environ["EAWR_GODOT"], "--headless", "--path", str(unpacked), "--import"],
                       capture_output=True, timeout=300, check=False)
        self.assertEqual(ours, (unpacked / release.CLASS_CACHE).read_text(encoding="utf-8"))


if __name__ == "__main__":
    unittest.main()
