#!/usr/bin/env python3
"""Cut a launcher release artifact (Python 3 standard library only).

    python tools/release.py --version 0.1.1

Zips the files git tracks under project/, without tests/; refuses to run while project/ holds untracked
files. Adds the global script class cache
Godot needs to resolve class_name types when it runs the folder with --path, and writes into out/release/:

- eawr-launcher-<version>.zip            the project folder; the game release unpacks it as launcher/
- eawr-launcher-<version>.zip.sha256     the zip's SHA-256 ("<digest>  <file name>")
- manifest.json                          launcher_version, protocol range, game range, the zip's digest
                                         and every file in the zip with its SHA-256

The zip is deterministic: entries sorted by path, fixed timestamps, fixed attributes and compression, so the
same tree always gives the same SHA-256. --version must equal application/config/version in project.godot,
which is also what the launcher sends as client_version.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import subprocess
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GAME_RANGE = ">=0.3.0 <0.4.0"  # placeholder until the first pinned game release (owner decides)
EXCLUDED_TOP = {"tests", ".godot"}
FIXED_TIME = (1980, 1, 1, 0, 0, 0)
CLASS_CACHE = ".godot/global_script_class_cache.cfg"
VERSION_PATTERN = re.compile(r"^\d+\.\d+\.\d+(\.\d+)?$")


def project_version(project: Path) -> str:
    text = (project / "project.godot").read_text(encoding="utf-8")
    match = re.search(r'^config/version="([^"]*)"', text, re.MULTILINE)
    if not match:
        raise SystemExit("release: project.godot has no application config/version")
    return match.group(1)


def protocol_range(project: Path) -> dict[str, int]:
    text = (project / "src/service/service_protocol.gd").read_text(encoding="utf-8")
    values = {}
    for key, constant in (("major", "PROTOCOL_MAJOR"), ("min_minor", "PROTOCOL_MIN_MINOR")):
        match = re.search(rf"^const {constant}: int = (\d+)$", text, re.MULTILINE)
        if not match:
            raise SystemExit(f"release: service_protocol.gd has no {constant}")
        values[key] = int(match.group(1))
    return values


def git_paths(project: Path, *options: str) -> list[str]:
    """Paths under project (relative to it) that `git ls-files <options>` lists."""
    try:
        listed = subprocess.run(["git", "ls-files", "-z", *options, "--", "."], cwd=project,
                                capture_output=True, check=True).stdout.decode("utf-8")
    except (OSError, subprocess.CalledProcessError) as error:
        raise SystemExit(f"release: {project} is not in a git checkout ({error})") from error
    return [name for name in listed.split("\0") if name]


def release_files(project: Path) -> list[tuple[str, bytes]]:
    """(zip path, content) of every shipped file, sorted by path.

    Only files git tracks are shipped, so a stray file (a mod archive, a local log) can never reach a release;
    an untracked, not ignored file under project/ (outside tests/) stops the release instead of being skipped silently.
    """
    untracked = [rel for rel in git_paths(project, "--others", "--exclude-standard")
                 if rel.split("/", 1)[0] not in EXCLUDED_TOP]
    if untracked:
        raise SystemExit("release: untracked files under project/ (commit or remove them): " + ", ".join(untracked))
    files = []
    for rel in git_paths(project, "--cached"):
        if rel.split("/", 1)[0] in EXCLUDED_TOP:
            continue
        path = project / rel
        if not path.is_file():
            raise SystemExit(f"release: {rel} is tracked but missing from the working tree")
        files.append((rel, path.read_bytes()))
    return sorted(files)


def class_cache(files: list[tuple[str, bytes]]) -> bytes:
    """The global_script_class_cache.cfg Godot 4.7 writes on import, for the shipped scripts."""
    entries = []
    for rel, content in files:
        if not rel.endswith(".gd"):
            continue
        text = content.decode("utf-8")
        name = re.search(r"^class_name\s+(\w+)", text, re.MULTILINE)
        if not name:
            continue
        base = re.search(r"^extends\s+(\S+)", text, re.MULTILINE)
        if not base or not re.fullmatch(r"\w+", base.group(1)):
            raise SystemExit(f"release: {rel} must extend a class by name")
        icon = re.search(r'^@icon\("([^"]*)"\)', text, re.MULTILINE)
        entries.append({
            "base": base.group(1),
            "class": name.group(1),
            "icon": icon.group(1) if icon else "",
            "is_abstract": re.search(r"^@abstract\b", text, re.MULTILINE) is not None,
            "is_tool": re.search(r"^@tool\b", text, re.MULTILINE) is not None,
            "path": "res://" + rel,
        })
    entries.sort(key=lambda entry: entry["class"])
    blocks = []
    for entry in entries:
        blocks.append(
            "{\n"
            f'"base": &"{entry["base"]}",\n'
            f'"class": &"{entry["class"]}",\n'
            f'"icon": "{entry["icon"]}",\n'
            f'"is_abstract": {str(entry["is_abstract"]).lower()},\n'
            f'"is_tool": {str(entry["is_tool"]).lower()},\n'
            '"language": &"GDScript",\n'
            f'"path": "{entry["path"]}"\n'
            "}"
        )
    return ("list=[" + ", ".join(blocks) + "]\n").encode("utf-8")


def write_zip(path: Path, files: list[tuple[str, bytes]]) -> None:
    with zipfile.ZipFile(path, "w") as archive:
        for rel, content in files:
            info = zipfile.ZipInfo(rel, date_time=FIXED_TIME)
            info.compress_type = zipfile.ZIP_DEFLATED
            info.create_system = 0
            info.external_attr = 0
            archive.writestr(info, content, compresslevel=9)


def sha256(content: bytes) -> str:
    return hashlib.sha256(content).hexdigest()


def build(version: str, project: Path, out: Path, game: str = GAME_RANGE) -> dict:
    if not VERSION_PATTERN.match(version):
        raise SystemExit(f"release: version {version!r} is not x.y.z or x.y.z.w")
    declared = project_version(project)
    if declared != version:
        raise SystemExit(f"release: --version {version} differs from project.godot config/version {declared}")
    files = release_files(project)
    files = sorted(files + [(CLASS_CACHE, class_cache(files))])
    out.mkdir(parents=True, exist_ok=True)
    zip_name = f"eawr-launcher-{version}.zip"
    zip_path = out / zip_name
    write_zip(zip_path, files)
    zip_digest = sha256(zip_path.read_bytes())
    (out / (zip_name + ".sha256")).write_text(f"{zip_digest}  {zip_name}\n", encoding="utf-8", newline="\n")
    manifest = {
        "launcher_version": version,
        "protocol": protocol_range(project),
        "game": game,
        "artifact": {"file": zip_name, "sha256": zip_digest},
        "files": [{"path": rel, "size": len(content), "sha256": sha256(content)} for rel, content in files],
    }
    (out / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8", newline="\n")
    return manifest


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--version", required=True, help="launcher version x.y.z (must match project.godot)")
    parser.add_argument("--project", type=Path, default=ROOT / "project", help=argparse.SUPPRESS)
    parser.add_argument("--out", type=Path, default=ROOT / "out" / "release", help="output folder")
    parser.add_argument("--game", default=GAME_RANGE, help=f"tested game release range (default {GAME_RANGE!r})")
    arguments = parser.parse_args()
    manifest = build(arguments.version, arguments.project, arguments.out, arguments.game)
    print(f"{manifest['artifact']['sha256']}  {arguments.out.as_posix()}/{manifest['artifact']['file']}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
