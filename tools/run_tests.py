#!/usr/bin/env python3
"""Run every launcher test headless (Python 3 standard library only).

    python tools/run_tests.py --godot <Godot 4.7.2 console executable>   (or env EAWR_GODOT)

1. the tool tests in tools/tests (Python unittest);
2. a Godot import of project/ (builds the class cache);
3. the GDScript tests: project/tests/runner.tscn runs every test_* method of project/tests/test_*.gd;
4. the typing gate: one probe script per typed-GDScript rule must fail to compile;
5. smoke runs of the main scene, headless with --quit-after-frames: without a service ("service not
   found"), against the hello transcript, and from an unpacked release zip.

Every Godot process runs with a throwaway APPDATA / XDG_DATA_HOME (deleted after the run), so user:// never
resolves to the real launcher's folder; the test scenes refuse to start without that sandbox (EAWR_TEST_USER_ROOT).
Two guards: Godot's reported user dir lies inside the sandbox, and the real user folder is unchanged after the run.

Prints one line per test ("PASS name" / "FAIL name: reason"), then a JSON summary line, and exits 1 when
anything failed. Works with the Windows console binary and the Linux binary alike.
"""
from __future__ import annotations

import argparse
import ctypes
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import unittest
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PROJECT = ROOT / "project"
TIMEOUT_SECONDS = 300

sys.path.insert(0, str(ROOT / "tools"))
import release  # noqa: E402
import update_integration  # noqa: E402
import test_host_guard  # noqa: E402


class Results:
    def __init__(self) -> None:
        self.tests: list[dict] = []

    def add(self, name: str, passed: bool, reason: str = "") -> None:
        self.tests.append({"name": name, "passed": passed})
        print(f"PASS {name}" if passed else f"FAIL {name}: {reason}", flush=True)

    def summary(self) -> dict:
        failed = sum(1 for test in self.tests if not test["passed"])
        return {"total": len(self.tests), "passed": len(self.tests) - failed, "failed": failed,
                "failures": [test["name"] for test in self.tests if not test["passed"]]}


def run_godot(godot: str, project: Path, arguments: list[str]) -> tuple[int, str]:
    sandbox = os.environ.get("EAWR_TEST_USER_ROOT", "")
    if not sandbox or not os.path.isdir(sandbox) or os.environ.get("APPDATA") != sandbox             or os.environ.get("XDG_DATA_HOME") != sandbox:
        # Called from a script that skipped main(): Godot would write into the real launcher's user folder.
        return -1, "refused: no test sandbox for user:// (start the tests through tools/run_tests.py main())"
    command = [godot, "--headless", "--path", str(project), *arguments]
    job = None
    process = None
    try:
        if os.name == "nt":
            kernel = ctypes.WinDLL("kernel32", use_last_error=True)
            kernel.CreateJobObjectW.argtypes = [ctypes.c_void_p, ctypes.c_wchar_p]
            kernel.CreateJobObjectW.restype = ctypes.c_void_p
            kernel.AssignProcessToJobObject.argtypes = [ctypes.c_void_p, ctypes.c_void_p]
            kernel.TerminateJobObject.argtypes = [ctypes.c_void_p, ctypes.c_uint]
            kernel.CloseHandle.argtypes = [ctypes.c_void_p]
            job = kernel.CreateJobObjectW(None, None)
            if not job:
                raise ctypes.WinError(ctypes.get_last_error())
        process = subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
                                   encoding="utf-8", errors="replace", env=dict(os.environ, NO_COLOR="1"),
                                   start_new_session=os.name != "nt")
        if job and not kernel.AssignProcessToJobObject(job, int(process._handle)):
            process.kill()
            process.communicate(timeout=10)
            raise ctypes.WinError(ctypes.get_last_error())
        try:
            output, _ = process.communicate(timeout=TIMEOUT_SECONDS)
            return process.returncode, output
        except subprocess.TimeoutExpired:
            if job:
                if not kernel.TerminateJobObject(job, 1):
                    raise ctypes.WinError(ctypes.get_last_error())
            else:
                os.killpg(process.pid, signal.SIGKILL)
            process.communicate(timeout=10)
            return -1, f"timed out after {TIMEOUT_SECONDS} s (process tree terminated)"
    except (OSError, subprocess.TimeoutExpired) as error:
        return -1, f"could not start or stop Godot: {error}"
    finally:
        if job:
            kernel.CloseHandle(job)



def script_errors(output: str) -> list[str]:
    return [line.strip() for line in output.splitlines() if line.startswith(("SCRIPT ERROR", "ERROR:"))]


def _inside(path: Path, root: Path) -> bool:
    return os.path.normcase(os.path.abspath(path)).startswith(os.path.normcase(os.path.abspath(root)) + os.sep)


def real_user_dir() -> Path:
    """The launcher's real user:// folder as Godot resolves it for this user (before run_tests redirects it)."""
    name = "EAWR Mods"
    xdg = os.environ.get("XDG_DATA_HOME", "")
    if xdg and os.path.isabs(xdg):
        base = Path(xdg)
    elif os.name == "nt":
        base = Path(os.environ.get("APPDATA") or Path.home() / "AppData" / "Roaming")
    elif sys.platform == "darwin":
        base = Path.home() / "Library" / "Application Support"
    else:
        base = Path.home() / ".local" / "share"
    return base / ("godot" if sys.platform.startswith("linux") else "Godot") / "app_userdata" / name


def snapshot(folder: Path) -> dict[str, tuple[int, int]]:
    """Every entry under folder with its size and modification time (empty when the folder does not exist)."""
    entries: dict[str, tuple[int, int]] = {}
    if folder.is_dir():
        for path in [folder, *folder.rglob("*")]:
            try:
                info = path.lstat()
            except OSError:
                continue
            entries[path.relative_to(folder).as_posix()] = (info.st_size if path.is_file() else -1, info.st_mtime_ns)
    return entries


def guard_real_user_dir(results: Results, folder: Path, before: dict[str, tuple[int, int]]) -> None:
    """Tests run in a throwaway user dir: the real launcher's user folder must come out exactly as it went in."""
    after = snapshot(folder)
    added = sorted(set(after) - set(before))
    removed = sorted(set(before) - set(after))
    changed = sorted(key for key in set(before) & set(after) if before[key] != after[key])
    clean = not (added or removed or changed)
    results.add("guard::real_user_dir_untouched", clean,
                f"{folder}: added {added[:10]}, removed {removed[:10]}, changed {changed[:10]}")


def python_tests(results: Results) -> None:
    suite = unittest.defaultTestLoader.discover(str(ROOT / "tools" / "tests"), top_level_dir=str(ROOT / "tools"))
    for test in _flatten(suite):
        outcome = unittest.TestResult()  # one per test, so a reason always belongs to its own test
        test.run(outcome)
        broken = outcome.failures + outcome.errors
        skipped = [reason for _case, reason in outcome.skipped]
        name = "python::" + test.id().removeprefix("tests.")
        if skipped:
            print(f"SKIP {name}: {skipped[0]}", flush=True)
        else:
            results.add(name, not broken, broken[0][1].strip().splitlines()[-1] if broken else "")


def _flatten(suite: unittest.TestSuite):
    for item in suite:
        if isinstance(item, unittest.TestSuite):
            yield from _flatten(item)
        else:
            yield item


def gdscript_tests(godot: str, results: Results, test_filter: str) -> None:
    code, output = run_godot(godot, PROJECT, ["--import"])
    errors = script_errors(output)
    results.add("godot::import", code == 0 and not errors, errors[0] if errors else f"exit {code}")
    user_arguments = ["--", f"--filter={test_filter}"] if test_filter else []
    code, output = run_godot(godot, PROJECT, ["res://tests/runner.tscn", *user_arguments])
    summary_seen = False
    user_dirs = [line[len("TEST-USER-DIR "):].strip() for line in output.splitlines() if line.startswith("TEST-USER-DIR ")]
    sandbox = os.environ.get("EAWR_TEST_USER_ROOT", "")
    inside = bool(user_dirs) and bool(sandbox) and _inside(Path(user_dirs[0]), Path(sandbox))
    results.add("guard::godot_user_dir_in_sandbox", inside,
                f"Godot user dir {user_dirs[0] if user_dirs else 'not printed'}, test root {sandbox}: {output[-300:]}")
    for line in output.splitlines():
        if line.startswith("PASS ") or line.startswith("FAIL "):
            passed = line.startswith("PASS ")
            name, _, reason = line[5:].partition(": ")
            results.add("gdscript::" + name, passed, reason)
        elif line.startswith("TEST-SUMMARY "):
            summary_seen = True
    errors = script_errors(output)
    clean = code == 0 and summary_seen and not errors
    results.add("gdscript::runner", clean, errors[0] if errors else f"exit {code}, summary {summary_seen}")


# One script per typed-GDScript rule in project.godot; each must fail to compile. "control" must compile.
TYPING_PROBES = {
    "untyped_declaration": ["func probe() -> void:", "\tvar value = 1", "\tprint(value)"],
    "untyped_parameter": ["func probe(value) -> void:", "\tprint(value)"],
    "inference_on_variant": ["func probe() -> void:", "\tvar data: Dictionary = {}",
                             "\tvar value := data.get(\"a\")", "\tprint(value)"],
    "unsafe_property_access": ["func probe() -> void:", "\tvar thing: Object = null",
                               "\tprint(thing.missing_property)"],
    "unsafe_method_access": ["func probe() -> void:", "\tvar thing: Object = null", "\tthing.missing_method()"],
    "unsafe_cast": ["func probe() -> void:", "\tvar value: Variant = 1", "\tvar number: int = value as int",
                    "\tprint(number)"],
    "unsafe_call_argument": ["func probe() -> void:", "\tvar value: Variant = 1", "\ttake(value)", "", "",
                             "func take(number: int) -> void:", "\tprint(number)"],
    "control": ["func probe() -> void:", "\tvar value: int = 1", "\tprint(value)"],
}


def typing_gate(godot: str, results: Results) -> None:
    """Prove the project's warnings-as-errors settings reject each untyped or unsafe pattern."""
    work = Path(tempfile.mkdtemp(prefix="eawr-typing-"))
    try:
        copy = work / "project"
        shutil.copytree(PROJECT, copy, ignore=shutil.ignore_patterns(".godot", "tests"))
        for rule, body in TYPING_PROBES.items():
            source = "\n".join(["extends RefCounted", "", "", *body]) + "\n"
            (copy / f"probe_{rule}.gd").write_text(source, encoding="utf-8", newline="\n")
        for rule in TYPING_PROBES:
            code, output = run_godot(godot, copy, ["--check-only", "--script", f"res://probe_{rule}.gd"])
            if rule == "control":
                passed = code == 0 and not script_errors(output)
            else:
                passed = code != 0 and "(Warning treated as error.)" in output
            results.add(f"typing::{rule}", passed, f"exit {code}: {' / '.join(script_errors(output)[:1])}")
    finally:
        shutil.rmtree(work, ignore_errors=True)


def smoke(godot: str, results: Results, name: str, project: Path, user_arguments: list[str], expect: str) -> None:
    code, output = run_godot(godot, project, ["--", "--quit-after-frames", "10", *user_arguments])
    errors = script_errors(output)
    states = [line for line in output.splitlines() if line.startswith("eawr-mods: state=")]
    passed = code == 0 and not errors and any(line.startswith(f"eawr-mods: state={expect}") for line in states)
    results.add("smoke::" + name, passed, errors[0] if errors else f"exit {code}, states {states}")


def idle_smoke(godot: str, results: Results, transcript: str) -> None:
    """The stay-open manager starts in low-processor mode (no render loop at full rate) while a game runs."""
    work = Path(tempfile.mkdtemp(prefix="eawr-idle-"))
    try:
        launcher_folder = work / "launcher"
        launcher_folder.mkdir()
        arguments = ["--eawr-mods-replay", transcript, "--user-data", str(work),
                     "--eawr-launch-loop", str(launcher_folder / "next-action.json"),
                     "--eawr-launch-loop-stay-open", str(launcher_folder / "game-running.json")]
        # Headless windows have no focus, so a running game must put the manager in unattended mode.
        (launcher_folder / "game-running.json").write_text('{"profile":"idle-probe","pid":4}', encoding="utf-8")
        code, output = run_godot(godot, PROJECT, ["--", "--quit-after-frames", "6", *arguments])
        errors = script_errors(output)
        passed = code == 0 and not errors and "eawr-mods: idle mode=unattended" in output
        results.add("smoke::idle_with_running_game", passed, errors[0] if errors else f"exit {code}, no unattended line")
        (launcher_folder / "game-running.json").unlink()
        code, output = run_godot(godot, PROJECT, ["--", "--quit-after-frames", "6", *arguments])
        errors = script_errors(output)
        # An unfocused window is idle with or without a game (issue 8659); focus brings the normal rate back
        # (unit tests: test_idle_governor.gd), which a headless window cannot have.
        passed = code == 0 and not errors and "eawr-mods: idle mode=unattended" in output
        results.add("smoke::unfocused_without_game_is_idle", passed, errors[0] if errors else f"exit {code}, wrong idle line")
    finally:
        shutil.rmtree(work, ignore_errors=True)


def idle_rate_smoke(godot: str, results: Results, transcript: str) -> None:
    """Issue 64: a 5 s replay run with no game and no open request keeps the loop at idle rates.

    Headless has no drawing window (the dummy display never draws), so frames drawn per second need a windowed
    run; the launcher.log idle-stats line reports them there. Only the loop iterations are asserted here.
    """
    limits = {"attended": 70.0, "unattended": 5.0}
    for name, limit in limits.items():
        work = Path(tempfile.mkdtemp(prefix="eawr-rate-"))
        try:
            launcher_folder = work / "launcher"
            launcher_folder.mkdir()
            if name == "unattended":
                (launcher_folder / "game-running.json").write_text('{"profile":"idle-probe","pid":4}', encoding="utf-8")
            arguments = ["--eawr-mods-replay", transcript, "--user-data", str(work),
                         "--eawr-launch-loop", str(launcher_folder / "next-action.json"),
                         "--eawr-launch-loop-stay-open", str(launcher_folder / "game-running.json")]
            code, output = run_godot(godot, PROJECT, ["--", "--quit-after-seconds", "5", *arguments])
            errors = script_errors(output)
            match = re.search(r"idle-stats seconds=([\d.]+) iterations_per_s=([\d.]+) drawn_per_s=([\d.]+).* requests=(\d+)", output)
            rate = float(match.group(2)) if match else -1.0
            passed = code == 0 and not errors and match is not None and rate <= limit
            reason = errors[0] if errors else f"exit {code}, {rate} iterations/s (limit {limit}), line {match.group(0) if match else 'missing'}"
            results.add("smoke::idle_rate_" + name, passed, reason)
        finally:
            shutil.rmtree(work, ignore_errors=True)


def smoke_tests(godot: str, results: Results) -> None:
    code, output = run_godot(godot, PROJECT, ["--script", "res://src/updater/self_check.gd", "--", "--eawr-self-check"])
    results.add("smoke::self_check", code == 0 and "EAWR_SELF_CHECK_OK" in output and not script_errors(output), output)
    if sys.platform.startswith("linux"):
        with tempfile.TemporaryDirectory(prefix="eawr-recovery-") as directory:
            image = Path(directory) / "launcher.AppImage"
            image.write_text("new")
            Path(str(image) + ".previous").write_text("old")
            Path(str(image) + ".update-pending").write_text(json.dumps({"id": "test", "owner": 0, "phase": "ready"}))
            prior = os.environ.get("APPIMAGE")
            os.environ["APPIMAGE"] = str(image)
            try:
                code, output = run_godot(godot, PROJECT, ["--", "--quit-after-frames", "10"])
            finally:
                if prior is None:
                    del os.environ["APPIMAGE"]
                else:
                    os.environ["APPIMAGE"] = prior
            passed = code == 0 and image.read_text() == "old" and Path(str(image) + ".update-failed").exists()
            results.add("smoke::recovery_without_service", passed, output)
    transcript = str(PROJECT / "tests" / "transcripts" / "hello_1_17.jsonl")
    idle_smoke(godot, results, transcript)
    idle_rate_smoke(godot, results, transcript)
    smoke(godot, results, "no_service", PROJECT, [], "service not found")
    smoke(godot, results, "missing_service", PROJECT, ["--eawr-mods-service", str(PROJECT / "no-such.exe")], "error")
    smoke(godot, results, "hello_replay", PROJECT, ["--eawr-mods-replay", transcript], "ready")
    work = Path(tempfile.mkdtemp(prefix="eawr-smoke-"))
    try:
        manifest = release.build(release.project_version(PROJECT), PROJECT, work / "release")
        with zipfile.ZipFile(work / "release" / manifest["artifact"]["file"]) as archive:
            archive.extractall(work / "launcher")
        smoke(godot, results, "release_zip_hello_replay", work / "launcher",
              ["--eawr-mods-replay", transcript], "ready")
    finally:
        shutil.rmtree(work, ignore_errors=True)


def main() -> int:
    refused = test_host_guard.refusal("run_tests")
    if refused:
        print(refused, file=sys.stderr)
        return 2
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--godot", default=os.environ.get("EAWR_GODOT", ""),
                        help="console Godot 4.7.2 executable (default: env EAWR_GODOT)")
    parser.add_argument("--filter", default="", help="run only GDScript tests whose file::method contains this")
    arguments = parser.parse_args()
    if not arguments.godot:
        print("run_tests: pass --godot or set EAWR_GODOT", file=sys.stderr)
        return 2
    os.environ["EAWR_GODOT"] = arguments.godot
    os.environ["EAWR_TEST_PYTHON"] = sys.executable
    # Every Godot process inherits a throwaway APPDATA / XDG_DATA_HOME, so user:// of every test resolves inside
    # test_data and never in the real launcher's folder; the test scenes refuse to run without EAWR_TEST_USER_ROOT.
    real_folder = real_user_dir()
    before = snapshot(real_folder)
    previous_appdata = os.environ.get("APPDATA")
    previous_xdg = os.environ.get("XDG_DATA_HOME")
    previous_root = os.environ.get("EAWR_TEST_USER_ROOT")
    try:
        with tempfile.TemporaryDirectory(prefix="eawr-launcher-tests-", ignore_cleanup_errors=True) as test_data:
            os.environ["APPDATA"] = test_data
            os.environ["XDG_DATA_HOME"] = test_data
            os.environ["EAWR_TEST_USER_ROOT"] = test_data
            results = Results()
            if not arguments.filter:
                python_tests(results)
            gdscript_tests(arguments.godot, results, arguments.filter)
            if not arguments.filter:
                typing_gate(arguments.godot, results)
                smoke_tests(arguments.godot, results)
                update_integration.run_all(arguments.godot, PROJECT, run_godot, results)
                update_integration.run_helper_tests(arguments.godot, PROJECT, run_godot, results)
            guard_real_user_dir(results, real_folder, before)
            summary = results.summary()
            print("SUMMARY " + json.dumps(summary, sort_keys=True))
            return 0 if summary["failed"] == 0 and summary["total"] > 0 else 1
    finally:
        if previous_root is None:
            os.environ.pop("EAWR_TEST_USER_ROOT", None)
        else:
            os.environ["EAWR_TEST_USER_ROOT"] = previous_root
        if previous_appdata is None:
            os.environ.pop("APPDATA", None)
        else:
            os.environ["APPDATA"] = previous_appdata
        if previous_xdg is None:
            os.environ.pop("XDG_DATA_HOME", None)
        else:
            os.environ["XDG_DATA_HOME"] = previous_xdg



if __name__ == "__main__":
    sys.exit(main())
