"""Refuse Godot test, lint and import runs on a machine that is marked as not for test runs.

A machine opts out by holding the marker file ``~/.eawr/no-test-runs`` (another path can be named in
``EAWR_NO_TEST_RUNS_MARKER``). The project uses it for a maintainer's own desktop, where test runs would disturb
measurements and daily use. ``EAWR_ALLOW_TEST_RUNS_HERE=1`` overrides the refusal for one run, on purpose only.
"""
from __future__ import annotations

import os
from pathlib import Path
from typing import Mapping, Optional

DEFAULT_MARKER = "~/.eawr/no-test-runs"


def marker_path(environ: Optional[Mapping[str, str]] = None) -> Path:
    env = os.environ if environ is None else environ
    return Path(env.get("EAWR_NO_TEST_RUNS_MARKER") or DEFAULT_MARKER).expanduser()


def refusal(tool: str, environ: Optional[Mapping[str, str]] = None) -> Optional[str]:
    """The message to print and stop with, or None when this machine may run the tool."""
    env = os.environ if environ is None else environ
    if env.get("EAWR_ALLOW_TEST_RUNS_HERE") == "1":
        return None
    marker = marker_path(env)
    if not marker.is_file():
        return None
    return (f"{tool}: this machine is marked as not for test runs ({marker}). "
            "Run it on a build host or a test rig instead.")
