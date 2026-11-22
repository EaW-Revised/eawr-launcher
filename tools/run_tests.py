#!/usr/bin/env python3
"""Run every launcher test headless (Python 3 standard library only).

    python tools/run_tests.py --godot <Godot 4.7.2 console executable>   (or env EAWR_GODOT)

1. the tool tests in tools/tests (Python unittest);
2. a Godot import of project/ (builds the class cache);
3. the GDScript tests: project/tests/runner.tscn runs every test_* method of project/tests/test_*.gd;
4. the typing gate: one probe script per typed-GDScript rule must fail to compile;
5. smoke runs of the main scene, headless with --quit-after-frames: without a service ("service not
   found"), against the hello transcript, and from an unpacked release zip.

Prints one line per test ("PASS name" / "FAIL name: reason"), then a JSON summary line, and exits 1 when
anything failed. Works with the Windows console binary and the Linux binary alike.
"""
from __future__ import annotations

import argparse
import ctypes
import json
import queue
import re
import os
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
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
        passed = (code == 0 and not errors and "eawr-mods: idle mode=attended" in output
                  and "idle mode=unattended" not in output)
        results.add("smoke::attended_without_game", passed, errors[0] if errors else f"exit {code}, wrong idle line")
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


def idle_exit_smoke(godot: str, results: Results, transcript: str) -> None:
    """A manager that idles with a running game wakes (attended again) once the game's state file is gone."""
    work = Path(tempfile.mkdtemp(prefix="eawr-idle-exit-"))
    process = None
    try:
        launcher_folder = work / "launcher"
        launcher_folder.mkdir()
        state = launcher_folder / "game-running.json"
        state.write_text('{"profile":"idle-probe","pid":4}', encoding="utf-8")
        command = [godot, "--headless", "--path", str(PROJECT), "--", "--quit-after-frames", "600",
                   "--eawr-mods-replay", transcript, "--user-data", str(work),
                   "--eawr-launch-loop", str(launcher_folder / "next-action.json"),
                   "--eawr-launch-loop-stay-open", str(state)]
        process = subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
                                   encoding="utf-8", errors="replace", env=dict(os.environ, NO_COLOR="1"))
        lines: queue.Queue = queue.Queue()

        def pump() -> None:
            for line in process.stdout:
                lines.put(line.rstrip())
            lines.put(None)

        threading.Thread(target=pump, daemon=True).start()
        deadline = time.monotonic() + 120
        removed = woke = False
        started = None
        while time.monotonic() < deadline:
            try:
                line = lines.get(timeout=1)
            except queue.Empty:
                continue
            if line is None:
                break
            if "eawr-mods: idle mode=unattended" in line and not removed:
                state.unlink()
                removed = True
                started = time.monotonic()
            elif "eawr-mods: idle mode=attended" in line and removed:
                woke = True
                break
        woke_after = f"{time.monotonic() - started:.1f} s" if started else "never idle"
        results.add("smoke::idle_wakes_when_the_game_exits", woke, f"removed={removed}, woke after {woke_after}")
    finally:
        if process is not None and process.poll() is None:
            process.kill()
            process.wait(timeout=10)
        shutil.rmtree(work, ignore_errors=True)


def smoke_tests(godot: str, results: Results) -> None:
    transcript = str(PROJECT / "tests" / "transcripts" / "hello.jsonl")
    idle_smoke(godot, results, transcript)
    idle_exit_smoke(godot, results, transcript)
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
    previous_appdata = os.environ.get("APPDATA")
    previous_xdg = os.environ.get("XDG_DATA_HOME")
    try:
        with tempfile.TemporaryDirectory(prefix="eawr-launcher-tests-") as test_data:
            os.environ["APPDATA"] = test_data
            os.environ["XDG_DATA_HOME"] = test_data
            results = Results()
            if not arguments.filter:
                python_tests(results)
            gdscript_tests(arguments.godot, results, arguments.filter)
            if not arguments.filter:
                typing_gate(arguments.godot, results)
                smoke_tests(arguments.godot, results)
                update_integration.run_all(arguments.godot, PROJECT, run_godot, results)
                update_integration.run_helper_tests(arguments.godot, PROJECT, run_godot, results)
            summary = results.summary()
            print("SUMMARY " + json.dumps(summary, sort_keys=True))
            return 0 if summary["failed"] == 0 and summary["total"] > 0 else 1
    finally:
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
