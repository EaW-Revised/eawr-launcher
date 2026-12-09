from __future__ import annotations

import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import test_host_guard  # noqa: E402


class TestHostGuard(unittest.TestCase):
    def test_no_marker_allows(self):
        with tempfile.TemporaryDirectory() as folder:
            env = {"EAWR_NO_TEST_RUNS_MARKER": str(Path(folder) / "absent")}
            self.assertIsNone(test_host_guard.refusal("lint", env))

    def test_marker_refuses_and_names_the_marker(self):
        with tempfile.TemporaryDirectory() as folder:
            marker = Path(folder) / "no-test-runs"
            marker.write_text("", encoding="utf-8")
            message = test_host_guard.refusal("run_tests", {"EAWR_NO_TEST_RUNS_MARKER": str(marker)})
            self.assertIsNotNone(message)
            self.assertIn("run_tests", message)
            self.assertIn(str(marker), message)

    def test_explicit_override_allows_one_run(self):
        with tempfile.TemporaryDirectory() as folder:
            marker = Path(folder) / "no-test-runs"
            marker.write_text("", encoding="utf-8")
            env = {"EAWR_NO_TEST_RUNS_MARKER": str(marker), "EAWR_ALLOW_TEST_RUNS_HERE": "1"}
            self.assertIsNone(test_host_guard.refusal("lint", env))

    def test_a_marker_directory_is_not_a_marker(self):
        with tempfile.TemporaryDirectory() as folder:
            self.assertIsNone(test_host_guard.refusal("lint", {"EAWR_NO_TEST_RUNS_MARKER": folder}))


if __name__ == "__main__":
    unittest.main()
