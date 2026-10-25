#!/usr/bin/env python3
"""Run every launcher test headless (Python 3 standard library only).

    python tools/run_tests.py --godot <Godot 4.7.2 console executable>   (or env EAWR_GODOT)

1. the tool tests in tools/tests (Python unittest);
2. a Godot import of project/ (builds the class cache);
3. the GDScript tests: project/tests/runner.tscn runs every test_* method of project/tests/test_*.gd;
4. smoke runs of the main scene, headless with --quit-after-frames: without a service ("service not
   found"), against the hello transcript, and from an unpacked release zip.

Prints one line per test ("PASS name" / "FAIL name: reason"), then a JSON summary line, and exits 1 when
anything failed. Works with the Windows console binary and the Linux binary alike.
"""
from __future__ import annotations

import argparse
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PROJECT = ROOT / "project"
TIMEOUT_SECONDS = 300

sys.path.insert(0, str(ROOT / "tools"))
import release  # noqa: E402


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
    try:
        completed = subprocess.run(command, capture_output=True, text=True, encoding="utf-8", errors="replace",
                                   timeout=TIMEOUT_SECONDS, env=dict(os.environ, NO_COLOR="1"))
    except subprocess.TimeoutExpired:
        return -1, f"timed out after {TIMEOUT_SECONDS} s"
    except OSError as error:
        return -1, f"could not start Godot: {error}"
    return completed.returncode, completed.stdout + completed.stderr


def script_errors(output: str) -> list[str]:
    return [line.strip() for line in output.splitlines() if line.startswith(("SCRIPT ERROR", "ERROR:"))]


def python_tests(results: Results) -> None:
    suite = unittest.defaultTestLoader.discover(str(ROOT / "tools" / "tests"), top_level_dir=str(ROOT / "tools"))
    outcome = unittest.TestResult()
    tests = list(_flatten(suite))
    for test in tests:
        before = len(outcome.failures) + len(outcome.errors)
        test.run(outcome)
        broken = (outcome.failures + outcome.errors)[before:]
        skipped = [reason for case, reason in outcome.skipped if case is test]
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


def smoke(godot: str, results: Results, name: str, project: Path, user_arguments: list[str], expect: str) -> None:
    code, output = run_godot(godot, project, ["--", "--quit-after-frames", "10", *user_arguments])
    errors = script_errors(output)
    states = [line for line in output.splitlines() if line.startswith("eawr-mods: state=")]
    passed = code == 0 and not errors and any(line.startswith(f"eawr-mods: state={expect}") for line in states)
    results.add("smoke::" + name, passed, errors[0] if errors else f"exit {code}, states {states}")


def smoke_tests(godot: str, results: Results) -> None:
    transcript = str(PROJECT / "tests" / "transcripts" / "hello.jsonl")
    smoke(godot, results, "no_service", PROJECT, [], "service not found")
    smoke(godot, results, "missing_service", PROJECT, ["--eawr-mods-service", str(PROJECT / "no-such.exe")], "error")
    smoke(godot, results, "hello_replay", PROJECT, ["--eawr-mods-replay", transcript], "ready")
    work = Path(tempfile.mkdtemp(prefix="eawr-smoke-"))
    try:
        manifest = release.build(release.project_version(PROJECT), PROJECT, work / "release")
        with zipfile.ZipFile(work / "release" / manifest["artifact"]["file"]) as archive:
            archive.extractall(work / "launcher")
        smoke(godot, results, "release_zip_hello_replay", work / "launcher", ["--eawr-mods-replay", transcript], "ready")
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
    results = Results()
    if not arguments.filter:
        python_tests(results)
    gdscript_tests(arguments.godot, results, arguments.filter)
    if not arguments.filter:
        smoke_tests(arguments.godot, results)
    summary = results.summary()
    print("SUMMARY " + json.dumps(summary, sort_keys=True))
    return 0 if summary["failed"] == 0 and summary["total"] > 0 else 1


if __name__ == "__main__":
    sys.exit(main())
