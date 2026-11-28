"""repeat_stability.py: the one-word result of a run, and that no failure is counted as a pass."""
from __future__ import annotations

import contextlib
import io
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import repeat_stability as stability  # noqa: E402

CRASH = stability.NATIVE_CRASH


def judged(code, text, *, marker=True, timeout=False, children=0):
    record = {"code": code, "timeout": timeout, "marker": marker and "RECOVERY PASS" in text, "cowdata": False,
              "remaining_children": children}
    record["functional_result"], record["process_result"] = stability.classify(record, text)
    return stability.combined(record, text)


class CombinedResultTests(unittest.TestCase):
    def test_a_clean_run_is_a_pass(self) -> None:
        self.assertEqual(judged(0, "SESSION LIFECYCLE RECOVERY PASS"), "PASS")

    def test_a_known_engine_crash_after_success_is_not_a_pass(self) -> None:
        self.assertEqual(judged(CRASH, "SESSION LIFECYCLE RECOVERY PASS"), "KNOWN_ENGINE_CRASH")

    def test_a_native_crash_before_success_is_unknown(self) -> None:
        self.assertEqual(judged(1, "D exit=3221225477\nSession lifecycle validation failed", marker=False), "UNKNOWN_NATIVE_CRASH")

    def test_a_failure_is_functional_unless_the_controller_showed_it_was_the_fixture(self) -> None:
        self.assertEqual(judged(1, "PROBE FAIL D: missing lethal damage target"), "FUNCTIONAL_FAIL")
        self.assertEqual(judged(1, "LIFECYCLE FAILURE CLASS: FUNCTIONAL_FAIL - no evidence\nPROBE FAIL"), "FUNCTIONAL_FAIL")
        self.assertEqual(judged(1, "LIFECYCLE FAILURE CLASS: UNKNOWN - no trace\nPROBE FAIL"), "FUNCTIONAL_FAIL")
        self.assertEqual(judged(1, "LIFECYCLE FAILURE CLASS: FIXTURE_FAIL - focus\nPROBE FAIL"), "FIXTURE_FAIL")

    def test_a_timeout_is_a_timeout(self) -> None:
        self.assertEqual(judged(None, "", timeout=True), "TIMEOUT")
        self.assertEqual(judged(1, "B timeout waiting for 12/pass; command timeout"), "TIMEOUT")

    def test_a_run_that_never_started_is_not_evaluated(self) -> None:
        self.assertEqual(judged(None, "[WinError 2] The system cannot find the file specified"), "NOT_EVALUATED")

    def test_a_success_marker_with_a_non_zero_exit_is_not_a_pass(self) -> None:
        self.assertEqual(judged(1, "SESSION LIFECYCLE RECOVERY PASS"), "FUNCTIONAL_FAIL")

    def test_the_summary_passes_only_when_every_run_passed(self) -> None:
        rows = [{"case": "exe-lifecycle", "run": index + 1, "result": result, "commit": "abcdef0123"}
                for index, result in enumerate(["PASS", "PASS", "KNOWN_ENGINE_CRASH"])]
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            self.assertFalse(stability.summarize(rows))
            self.assertTrue(stability.summarize(rows[:2]))
            self.assertFalse(stability.summarize([]))
        self.assertIn("runs=3 PASS=2 FUNCTIONAL_FAIL=0 FIXTURE_FAIL=0 TIMEOUT=0 KNOWN_ENGINE_CRASH=1", out.getvalue())
        self.assertIn("not PASS: exe-lifecycle run 3: KNOWN_ENGINE_CRASH", out.getvalue())


if __name__ == "__main__":
    unittest.main()
