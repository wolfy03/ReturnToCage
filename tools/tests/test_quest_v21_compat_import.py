"""An old checkout whose import failed must never look ready for the ENet pairs."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import test_quest_v21_compat as compat


class ImportVerdictTests(unittest.TestCase):
    def verdict(self, outcome):
        with tempfile.TemporaryDirectory() as directory, mock.patch.object(compat, "run_logged", side_effect=[outcome]), \
                mock.patch("builtins.print"):
            usable = compat.import_project("godot", Path("old"), "plain", "abc123", Path(directory))
            record = json.loads((Path(directory) / "import-plain.verdict.json").read_text(encoding="utf-8"))
        self.assertEqual(record["revision"], "abc123")
        self.assertIn("--editor", record["command"])
        return usable, record

    def result(self, code=0, stdout="", stderr=""):
        return subprocess.CompletedProcess([], code, stdout, stderr)

    def test_clean_import_is_usable(self):
        usable, record = self.verdict(self.result(stdout="[ DONE ] first_scan_filesystem"))
        self.assertTrue(usable)
        self.assertEqual((record["exit"], record["problems"]), (0, []))

    def test_every_failure_kind_is_refused(self):
        cases = [
            (self.result(code=1), "exit 1"),
            (self.result(code=0xC0000005), "KNOWN_ENGINE_CRASH 3221225477"),
            (self.result(stderr="SCRIPT ERROR: Parse Error: Unexpected token"), "script parse error"),
            (self.result(stdout="ERROR: Failed to import"), "engine error"),
            (subprocess.TimeoutExpired("godot", 400), "timeout"),
        ]
        for outcome, problem in cases:
            with self.subTest(problem=problem):
                usable, record = self.verdict(outcome)
                self.assertFalse(usable)
                self.assertIn(problem, record["problems"])

    def test_failed_import_skips_its_pairs(self):
        with tempfile.TemporaryDirectory() as directory, mock.patch.object(sys, "argv", ["compat", "--godot", "godot"]), \
                mock.patch.object(compat.tempfile, "mkdtemp", return_value=directory), \
                mock.patch.object(compat.subprocess, "check_output", return_value="abc\n"), \
                mock.patch.object(compat.subprocess, "run"), mock.patch.object(compat.shutil, "copy2"), \
                mock.patch.object(compat, "import_project", side_effect=lambda godot, root, kind, *rest: kind != "plain"), \
                mock.patch.object(compat, "run_pair", return_value=True) as run_pair, mock.patch("builtins.print"):
            self.assertEqual(compat.main(), 1)
        # PAIRS grows with every protocol generation, so the expectation follows it: every pair without the
        # failed checkout still runs, in order, and no pair with it does.
        skipped = [pair for pair in compat.PAIRS if "plain" in pair]
        self.assertEqual(skipped, [("plain", "gui"), ("gui", "plain")])
        self.assertEqual([call.args[2:4] for call in run_pair.call_args_list],
                         [pair for pair in compat.PAIRS if pair not in skipped])


if __name__ == "__main__":
    unittest.main()
