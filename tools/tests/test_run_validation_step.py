"""run_validation_step.py: the evidence a validation step leaves behind, and that it never hides a failure."""
from __future__ import annotations

import json
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import run_validation_step  # noqa: E402


def step(evidence: Path, name: str, code: str, *extra: str) -> tuple[int, dict, str]:
    result = run_validation_step.main(["--name", name, "--evidence", str(evidence), *extra, "--", sys.executable, "-c", code])
    record = json.loads((evidence / f"{name}.evidence.json").read_text(encoding="utf-8"))
    return result, record, (evidence / f"{name}.controller.log").read_text(encoding="utf-8", errors="replace")


class ValidationStepTests(unittest.TestCase):
    def setUp(self) -> None:
        self.directory = tempfile.TemporaryDirectory()
        self.evidence = Path(self.directory.name) / "evidence"

    def tearDown(self) -> None:
        self.directory.cleanup()

    def test_a_passing_step_is_recorded_as_a_pass(self) -> None:
        code, record, log = step(self.evidence, "ok", "print('SESSION LIFECYCLE RECOVERY PASS')")
        self.assertEqual(code, 0)
        self.assertEqual((record["outcome"], record["exit_code"]), ("PASS", 0))
        self.assertIn("SESSION LIFECYCLE RECOVERY PASS", log)
        self.assertTrue(record["git_commit"])

    def test_a_failing_step_keeps_its_exit_code_and_its_output(self) -> None:
        code, record, log = step(self.evidence, "bad", "import sys; print('missing lethal damage target'); sys.exit(1)")
        self.assertEqual(code, 1)
        self.assertEqual((record["outcome"], record["exit_code"], record["exit_code_hex"]), ("FAIL", 1, "0x00000001"))
        self.assertIn("missing lethal damage target", log)

    def test_a_native_crash_is_named_and_is_not_a_pass(self) -> None:
        code, record, _ = step(self.evidence, "crash", "import ctypes; ctypes.windll.kernel32.ExitProcess(0xC0000005)" if sys.platform == "win32"
                               else "import sys; sys.exit(5)")
        self.assertNotEqual(code, 0)
        if sys.platform == "win32":
            self.assertEqual((record["outcome"], record["exit_code_hex"]), ("NATIVE_CRASH", "0xC0000005"))

    def test_a_step_that_outlives_its_limit_is_a_timeout_with_its_partial_log(self) -> None:
        code, record, log = step(self.evidence, "slow", "import time; print('started', flush=True); time.sleep(60)", "--timeout", "2")
        self.assertEqual(code, run_validation_step.TIMEOUT_EXIT)
        self.assertEqual(record["outcome"], "TIMEOUT")
        self.assertIn("started", log)
        self.assertLess(record["wall_seconds"], 30)

    def test_the_record_exists_before_the_command_ends(self) -> None:
        marker = self.evidence / "seen.json"
        program = ("import json, pathlib; p = pathlib.Path(r'%s'); "
                   "pathlib.Path(r'%s').write_text(p.read_text(encoding='utf-8'), encoding='utf-8')"
                   % (self.evidence / "early.evidence.json", marker))
        code, record, _ = step(self.evidence, "early", program)
        self.assertEqual(code, 0)
        self.assertEqual(json.loads(marker.read_text(encoding="utf-8"))["outcome"], "NOT_EVALUATED")
        self.assertEqual(record["outcome"], "PASS")

    def test_the_exe_hash_is_recorded_before_and_after(self) -> None:
        self.evidence.mkdir(parents=True)
        exe = self.evidence / "game.exe"
        exe.write_bytes(b"MZ-not-really")
        _, record, _ = step(self.evidence, "hash", "print(1)", "--exe", str(exe))
        self.assertEqual(record["exe_sha256"], run_validation_step.sha256(exe))
        self.assertEqual(record["exe_sha256_after"], record["exe_sha256"])

    def test_outcome_names(self) -> None:
        self.assertEqual(run_validation_step.outcome(None, False), "NOT_EVALUATED")
        self.assertEqual(run_validation_step.outcome(0, True), "TIMEOUT")
        self.assertEqual(run_validation_step.outcome(3221225477, False), "NATIVE_CRASH")
        self.assertEqual(run_validation_step.outcome(-1073741819, False), "NATIVE_CRASH")


if __name__ == "__main__":
    unittest.main()
