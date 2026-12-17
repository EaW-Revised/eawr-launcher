#!/usr/bin/env python3
"""Repository lint for eawr-launcher (Python 3 standard library only).

    python tools/lint.py --godot <Godot console executable>
    python tools/lint.py --no-godot          # text checks only

Checks that Godot itself does not do:
- file length caps (.gd 400 lines, tools .py 600 lines);
- tracked text holds no absolute paths, drive letters, home folders, or words from the forbidden list
  (owner and host names; stored as SHA-256 digests so this file does not publish them);
- OS.execute* and process creation only in the named service and game launch adapters;
- network classes only under project/src/workshop/;
- every .gd declares `extends` and types every function parameter and return.
Then the Godot pass: the console Godot runs headless over the project (import, then --check-only on every
script with the project's warnings-as-errors settings), so parse and type errors fail the lint.

Prints one line per finding ("path:line: message") and exits 1 when there is any.
"""
from __future__ import annotations

import argparse
import hashlib
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import test_host_guard  # noqa: E402  (tools/ is not a package when run as a script)

ROOT = Path(__file__).resolve().parent.parent
PROJECT = ROOT / "project"

GD_MAX_LINES = 400
PY_MAX_LINES = 600

# Process boundaries: service pipes and the game's direct-launch fallback.
PROCESS_ALLOWED = {"project/src/service/pipe_transport.gd", "project/src/manager/game_launcher.gd",
                   "project/src/updater/update_apply.gd", "project/src/updater/apply_update_helper.gd",
                   # Edit files with: opens a launcher-made copy in the program the player chose.
                   "project/src/diff/external_open.gd",
                   # Valve's SteamCMD in its own window, and the tools that unpack and check it; the test runs a fake one.
                   "project/src/workshop/steamcmd_process.gd", "project/tests/test_steamcmd.gd",
                   "project/tests/link_maker.gd"}
# The capture driver may start one process, on the line right after this marker comment; nothing else in the file.
PROCESS_MARKER = "lint: allow-process (capture driver)"
PROCESS_MARKER_FILES = {"project/tests/capture_real.gd"}
PROCESS_PATTERN = re.compile(r"\bOS\s*\.\s*(execute\w*|create_process|create_instance|kill)\b")

# Network access is reserved for the Workshop (W2) code and the updater transport.
NETWORK_ALLOWED_PREFIXES = ("project/src/workshop/", "project/src/updater/update_download.gd")
NETWORK_CLASSES = (
    "HTTPRequest", "HTTPClient", "StreamPeerTCP", "TCPServer", "PacketPeerUDP", "UDPServer",
    "StreamPeerTLS", "DTLSServer", "PacketPeerDTLS", "WebSocketPeer", "WebSocketMultiplayerPeer",
    "WebRTCPeerConnection", "WebRTCMultiplayerPeer", "WebRTCDataChannel", "ENetConnection",
    "ENetMultiplayerPeer", "ENetPacketPeer", "IP", "Upnp", "UPNP", "UPNPDevice",
)
NETWORK_PATTERN = re.compile(r"\b(" + "|".join(NETWORK_CLASSES) + r")\b")

# Absolute paths: a drive letter not preceded by a letter (so res:// and steam:// pass), UNC shares,
# and home folders.
PATH_PATTERNS = (
    (re.compile(r"(?<![A-Za-z0-9])[A-Za-z]:[\\/]"), "absolute Windows path (drive letter)"),
    (re.compile(r"\\\\[A-Za-z0-9_.-]+\\"), "UNC path"),
    (re.compile(r"(?<![\w.])/(home|Users)/[A-Za-z0-9_.-]+"), "home folder path"),
)

# SHA-256 of lower-case words that must not appear in tracked text: owner and machine names.
# Add a word with: python -c "import hashlib;print(hashlib.sha256(b'word').hexdigest())"
FORBIDDEN_DIGESTS = {
    "01d512b9bba397b3147bb7596acd88c5ea0600d7271a42bff3dc02910130501d",
    "161f96d6e80ece2ecd2c30b1bc5e7f79976ecb5fe55904d53f7dd1438efe6136",
    "603444b89dab4f0ee3daf323e6f9f12ddadfdeb1f3e85bb2a15945e3d30f15ac",
    "8808fd4e67cdd7a4861b43bb6689643a89e1fd19171aaf99a9fadc565cec75d8",
    "8acee1c1128f263a25c22905569acae98ccdaa827fcade96c7513c4429be2270",
    "9729a1ad64d67769ad13ba04ece78bd0be2ce64192eaea3018cc8607ca3292f6",
    "afb10bc983c82d8a937240207b14c2ec6e274971520799bc7e8f695fe46ff3d6",
    "b5d69007154c4a3aaaa74dcdda55dc426f59fe298d2e477764cd56fff8d0b91a",
    "e87f5dc0d594884862f7f5831d2e84806492f2876d3e3c160ee8e4d466909e6a",
    "ef4d03317880c7b2e13f5b8a48b59b7d2f9f8620d1ae6d62f38696e1ab0335a3",
}

# Every file is scanned as text unless its suffix is a known binary type or it does not decode as UTF-8,
# so a new kind of text file (.yml, .ps1, .xml, ...) is covered the day it is added.
BINARY_SUFFIXES = {
    ".png", ".jpg", ".jpeg", ".webp", ".bmp", ".tga", ".dds", ".ico", ".ttf", ".otf", ".woff", ".woff2",
    ".ogg", ".wav", ".mp3", ".zip", ".7z", ".exe", ".dll", ".so", ".pck", ".bin", ".res", ".scn",
}
SKIP_DIRS = {".git", ".godot", "out", "__pycache__"}

FUNC_PATTERN = re.compile(r"^\s*(static\s+)?func\s+(\w+)\s*\(")


def tracked_files() -> list[Path]:
    """Files git tracks plus untracked, not-ignored ones; a plain walk outside a git checkout."""
    try:
        listed = subprocess.run(
            ["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard"],
            cwd=ROOT, capture_output=True, check=True,
        ).stdout.decode("utf-8")
        paths = [ROOT / name for name in listed.split("\0") if name]
        return sorted(path for path in paths if path.is_file())
    except (OSError, subprocess.CalledProcessError):
        found = []
        for folder, dirs, files in os.walk(ROOT):
            dirs[:] = [name for name in dirs if name not in SKIP_DIRS]
            found.extend(Path(folder) / name for name in files)
        return sorted(found)


def relative(path: Path) -> str:
    return path.relative_to(ROOT).as_posix()


def read_text(path: Path) -> str | None:
    if path.suffix.lower() in BINARY_SUFFIXES:
        return None
    try:
        text = path.read_bytes().decode("utf-8")
    except (UnicodeDecodeError, OSError):
        return None
    return None if chr(0) in text else text


def word_digest(word: str) -> str:
    return hashlib.sha256(word.lower().encode("utf-8")).hexdigest()


def check_text(rel: str, text: str, findings: list[str]) -> None:
    lines = text.split("\n")
    if rel.endswith((".gd", ".tscn", ".md")):
        if text.startswith("\ufeff"):
            findings.append(f"{rel}:1: UTF-8 BOM is not allowed")
        for number, line in enumerate(lines, start=1):
            if re.search(r"\u00e2\u20ac|\u00c2|\u00c3", line):
                findings.append(f"{rel}:{number}: probable UTF-8 mojibake")
    if rel.endswith(".gd") and len(lines) > GD_MAX_LINES:
        findings.append(f"{rel}:1: {len(lines)} lines, the cap for .gd files is {GD_MAX_LINES}")
    if rel.startswith("tools/") and rel.endswith(".py") and len(lines) > PY_MAX_LINES:
        findings.append(f"{rel}:1: {len(lines)} lines, the cap for tool scripts is {PY_MAX_LINES}")
    for number, line in enumerate(lines, start=1):
        for pattern, label in PATH_PATTERNS:
            if pattern.search(line):
                findings.append(f"{rel}:{number}: {label}")
        for token in re.findall(r"[A-Za-z0-9_-]+", line):
            for word in {token, *re.split(r"[-_]", token)}:
                if word and word_digest(word) in FORBIDDEN_DIGESTS:
                    findings.append(f"{rel}:{number}: forbidden word (owner or host name)")
        code = line.split("#", 1)[0] if rel.endswith(".gd") else line
        marked = rel in PROCESS_MARKER_FILES and number > 1 and PROCESS_MARKER in lines[number - 2]
        if rel.endswith(".gd") and rel not in PROCESS_ALLOWED and not marked and PROCESS_PATTERN.search(code):
            findings.append(f"{rel}:{number}: processes may only be started in {', '.join(sorted(PROCESS_ALLOWED))}")
        if rel.endswith((".gd", ".tscn")) and not rel.startswith(NETWORK_ALLOWED_PREFIXES):
            match = NETWORK_PATTERN.search(code)
            if match:
                findings.append(f"{rel}:{number}: network class {match.group(1)} outside {' or '.join(NETWORK_ALLOWED_PREFIXES)}")


def split_parameters(text: str) -> list[str]:
    """Split a parameter list on commas outside brackets and strings."""
    parts, depth, current, quote = [], 0, "", ""
    for char in text:
        if quote:
            current += char
            if char == quote:
                quote = ""
            continue
        if char in "\"'":
            quote = char
        elif char in "([{":
            depth += 1
        elif char in ")]}":
            depth -= 1
        elif char == "," and depth == 0:
            parts.append(current)
            current = ""
            continue
        current += char
    if current.strip():
        parts.append(current)
    return [part.strip() for part in parts]


def check_gdscript(rel: str, text: str, findings: list[str]) -> None:
    lines = text.split("\n")
    if not any(re.match(r"^extends\s+\S", line) for line in lines):
        findings.append(f"{rel}:1: the script does not declare extends")
    for index, line in enumerate(lines):
        match = FUNC_PATTERN.match(line)
        if not match:
            continue
        signature = line
        following = index
        while signature.count("(") > signature.count(")") and following + 1 < len(lines):
            following += 1
            signature += " " + lines[following].strip()
        open_at = signature.index("(")
        depth, close_at = 0, -1
        for position in range(open_at, len(signature)):
            if signature[position] == "(":
                depth += 1
            elif signature[position] == ")":
                depth -= 1
                if depth == 0:
                    close_at = position
                    break
        if close_at < 0:
            findings.append(f"{rel}:{index + 1}: cannot read the signature of {match.group(2)}")
            continue
        for parameter in split_parameters(signature[open_at + 1:close_at]):
            if ":" not in parameter.split("=", 1)[0]:
                findings.append(f"{rel}:{index + 1}: parameter '{parameter}' of {match.group(2)} has no type")
        if not re.match(r"\s*->\s*[\w.\[\], ]+:", signature[close_at + 1:]):
            findings.append(f"{rel}:{index + 1}: {match.group(2)} has no return type")


def godot_check(godot: str, scripts: list[str], findings: list[str]) -> None:
    """Import the project (builds the class cache), then let Godot compile each script (--check-only)."""
    # A throwaway APPDATA / XDG_DATA_HOME: Godot's own logs (user://logs) never land in the real launcher's folder.
    with tempfile.TemporaryDirectory(prefix="eawr-lint-user-", ignore_cleanup_errors=True) as user_data:
        _godot_check(godot, scripts, findings, dict(os.environ, NO_COLOR="1", APPDATA=user_data, XDG_DATA_HOME=user_data))


def _godot_check(godot: str, scripts: list[str], findings: list[str], environment: dict[str, str]) -> None:
    base = [godot, "--headless", "--path", str(PROJECT)]
    steps = [("import", "project/project.godot", base + ["--import"])]
    for rel in scripts:
        resource = "res://" + rel.removeprefix("project/")
        steps.append(("check", rel, base + ["--check-only", "--script", resource]))
    for label, rel, command in steps:
        try:
            completed = subprocess.run(command, capture_output=True, text=True, encoding="utf-8",
                                       errors="replace", timeout=300, env=environment)
        except (OSError, subprocess.TimeoutExpired) as error:
            findings.append(f"{rel}:1: Godot {label} did not run: {error}")
            return
        output = completed.stdout + completed.stderr
        errors = [line.strip() for line in output.splitlines()
                  if line.startswith(("SCRIPT ERROR", "ERROR")) or "Parse Error" in line]
        for error in errors:
            findings.append(f"{rel}:1: Godot {label}: {error}")
        if completed.returncode != 0 and not errors:
            findings.append(f"{rel}:1: Godot {label} exited with {completed.returncode}")


def main() -> int:
    refused = test_host_guard.refusal("lint")
    if refused:
        print(refused, file=sys.stderr)
        return 2
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--godot", default=os.environ.get("EAWR_GODOT", ""),
                        help="console Godot 4.7.2 executable (default: env EAWR_GODOT)")
    parser.add_argument("--no-godot", action="store_true", help="skip the Godot script check")
    arguments = parser.parse_args()

    findings: list[str] = []
    scripts: list[str] = []
    for path in tracked_files():
        rel = relative(path)
        if rel.startswith("project/") and rel.endswith(".gd"):
            scripts.append(rel)
        text = read_text(path)
        if text is None:
            continue
        check_text(rel, text, findings)
        if rel.endswith(".gd"):
            check_gdscript(rel, text, findings)
    if not arguments.no_godot:
        if not arguments.godot:
            findings.append("tools/lint.py:1: no Godot executable: pass --godot, set EAWR_GODOT or use --no-godot")
        else:
            godot_check(arguments.godot, scripts, findings)
    for finding in findings:
        print(finding)
    return 1 if findings else 0


if __name__ == "__main__":
    sys.exit(main())
