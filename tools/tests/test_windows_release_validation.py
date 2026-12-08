"""Release publication/provenance boundaries; actual EXE checks remain separate."""
import argparse
import contextlib
import hashlib
import io
import json
import os
from pathlib import Path
import struct
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import build_windows_demo as build


def pe_fixture() -> bytes:
    data = bytearray(256)
    data[:2] = b"MZ"
    struct.pack_into("<I", data, 0x3C, 64)
    data[64:68] = b"PE\0\0"
    struct.pack_into("<H", data, 68, 0x8664)
    data += struct.pack("<Q4s", 32, b"GDPC")
    return bytes(data)


class ReleaseBoundaryTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="rtc_release_boundary_")
        self.root = Path(self.temporary.name).resolve()
        self.root_patch = patch.object(build, "ROOT", self.root)
        self.root_patch.start()
        self.env_patch = patch.dict(os.environ, {"GITHUB_ACTIONS": "false"})
        self.env_patch.start()
        (self.root / ".godot-version").write_text("4.7.2\n")
        (self.root / ".gitignore").write_text("/build/\n")
        (self.root / "tracked.txt").write_text("committed source\n")
        for arguments in [("init",), ("config", "user.name", "Release validation"),
                          ("config", "user.email", "validation@example.invalid"),
                          ("add", "."), ("commit", "-m", "fixture")]:
            subprocess.run(["git", *arguments], cwd=self.root, check=True, capture_output=True)
        self.output = self.root / "build/windows/ReturnToCage_Demo.exe"
        self.output.parent.mkdir(parents=True)
        self.output.write_bytes(b"previous verified release")
        self.manifest = self.output.parent / "build_manifest.json"
        self.manifest.write_text("previous manifest")

    def tearDown(self):
        self.env_patch.stop()
        self.root_patch.stop()
        self.temporary.cleanup()

    def run_build(self, outcome="pass"):
        real_output = subprocess.check_output

        def version(command, **kwargs):
            if command[0] == "fixture-godot":
                return "4.7.2.stable.fixture"
            return real_output(command, **kwargs)

        def fake_export(command, log):
            log.write_text("fixture subprocess\n")
            if "--export-release" in command:
                Path(command[-1]).write_bytes(pe_fixture())

        owner = self

        class Checks:
            def __init__(self, *args):
                self.results = {"export-content": {"display_server": "headless", "rendering_method": "dummy",
                                                   "content_ids": ["default_game_start"]},
                                "lifecycle": {"status": "pass"}}

            def run(self):
                if outcome == "validation_failure":
                    raise RuntimeError("fixture GUI/roster validation rejected")
                if outcome == "source_changed":
                    (owner.root / "tracked.txt").write_text("changed during validation\n")

            def close(self):
                pass

        with patch.object(sys, "platform", "win32"), \
                patch.object(sys, "argv", ["build_windows_demo.py", "--godot", "fixture-godot", "--output", str(self.output)]), \
                patch.object(build.subprocess, "check_output", side_effect=version), \
                patch.object(build, "run", side_effect=fake_export), patch.object(build, "ExportChecks", Checks), \
                contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
            return build.main()

    def test_dirty_source_requires_explicit_local_preflight(self):
        (self.root / "tracked.txt").write_text("local edits\n")
        with self.assertRaisesRegex(RuntimeError, "dirty"):
            build.source_identity()
        self.assertTrue(build.source_identity(True)["source_dirty"])

    def test_validation_failure_preserves_previous_release_and_manifest(self):
        self.assertEqual(self.run_build("validation_failure"), 1)
        self.assertEqual(self.output.read_bytes(), b"previous verified release")
        self.assertEqual(self.manifest.read_text(), "previous manifest")

    def test_source_mutation_during_validation_blocks_publication(self):
        self.assertEqual(self.run_build("source_changed"), 1)
        self.assertEqual(self.output.read_bytes(), b"previous verified release")
        self.assertEqual(self.manifest.read_text(), "previous manifest")

    def test_manifest_binds_binary_to_exact_clean_commit(self):
        commit = build.source_identity()["git_commit"]
        self.assertEqual(self.run_build(), 0)
        manifest = json.loads(self.manifest.read_text())
        self.assertEqual(manifest["git_commit"], commit)
        self.assertEqual(manifest["sha256"], hashlib.sha256(self.output.read_bytes()).hexdigest())
        self.assertFalse(manifest["source_dirty"])
        self.assertFalse(manifest["manual_two_pc_test"])
        self.assertEqual((manifest["protocol"], manifest["save"], manifest["profile"]), (21, 6, 1))

    # --- the same rule when CI splits the work into stages -------------------------------------------------

    def staged(self, **values):
        defaults = dict(godot="fixture-godot", output=self.output, rendering_method=None, allow_dirty=False,
                        candidate=self.root / "build/windows/candidate/ReturnToCage_Demo.exe", mode="headless",
                        checks="content,enet,lifecycle", artifacts=None, validations=[])
        return argparse.Namespace(**{**defaults, **values})

    def build_candidate(self):
        def fake_export(command, log):
            log.write_text("fixture subprocess\n")
            if "--export-release" in command:
                Path(command[-1]).write_bytes(pe_fixture())
        with patch.object(build, "run", side_effect=fake_export), contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(build.stage_build(self.staged(), "4.7.2.stable.fixture"), 0)
        candidate = self.staged().candidate
        return candidate, json.loads((candidate.parent / build.CANDIDATE_MANIFEST).read_text())

    def validation(self, manifest, mode, checks, **changes):
        summary = {"mode": mode, "checks": list(checks)}
        if "content" in checks:
            summary["content"] = {"display_server": "Windows", "rendering_method": "forward_plus", "content_definitions": 37}
        if "lifecycle" in checks:
            summary["lifecycle"] = {"status": "pass"}
        record = {"schema_version": 1, "exe_sha256": manifest["sha256"], "git_commit": manifest["git_commit"],
                  "mode": mode, "checks": list(checks), "status": "pass", "summary": summary, **changes}
        folder = self.root / "build/validation" / f"{mode}-{'-'.join(checks)}"
        folder.mkdir(parents=True, exist_ok=True)
        (folder / "validation.json").write_text(json.dumps(record))
        return folder

    def publish(self, folders):
        with contextlib.redirect_stdout(io.StringIO()):
            return build.stage_publish(self.staged(validations=folders), "4.7.2.stable.fixture")

    def test_building_a_candidate_publishes_nothing(self):
        candidate, manifest = self.build_candidate()
        self.assertEqual(manifest["sha256"], hashlib.sha256(candidate.read_bytes()).hexdigest())
        self.assertFalse(manifest["published"])
        self.assertEqual(self.output.read_bytes(), b"previous verified release")
        self.assertEqual(self.manifest.read_text(), "previous manifest")

    def test_staged_publication_needs_every_validation_of_this_binary(self):
        candidate, manifest = self.build_candidate()
        folders = [self.validation(manifest, mode, checks) for mode in build.MODES
                   for checks in (("content", "enet"), ("lifecycle",))]
        with self.assertRaisesRegex(RuntimeError, "missing: rendered:lifecycle"):
            self.publish(folders[:-1])
        self.assertEqual(self.output.read_bytes(), b"previous verified release")
        self.assertEqual(self.publish(folders), 0)
        published = json.loads(self.manifest.read_text())
        self.assertEqual(published["sha256"], hashlib.sha256(self.output.read_bytes()).hexdigest())
        self.assertEqual(published["sha256"], manifest["sha256"])
        self.assertEqual(published["git_commit"], manifest["git_commit"])
        self.assertEqual([entry["rendered"] for entry in published["validations"]], [False, True])
        self.assertEqual((published["protocol"], published["save"], published["profile"]), (21, 6, 1))

    def test_staged_publication_refuses_a_failed_or_foreign_validation(self):
        candidate, manifest = self.build_candidate()
        good = [self.validation(manifest, mode, build.CHECKS) for mode in build.MODES]
        for changes, message in (({"status": "fail"}, "did not pass"), ({"exe_sha256": "0" * 64}, "another binary or commit"),
                                 ({"git_commit": "0" * 40}, "another binary or commit")):
            self.validation(manifest, "rendered", build.CHECKS, **changes)
            with self.assertRaisesRegex(RuntimeError, message):
                self.publish(good)
            self.assertEqual(self.output.read_bytes(), b"previous verified release")
        self.validation(manifest, "rendered", build.CHECKS)
        self.assertEqual(self.publish(good), 0)

    def test_a_candidate_that_changed_after_its_build_is_refused(self):
        candidate, manifest = self.build_candidate()
        folders = [self.validation(manifest, mode, build.CHECKS) for mode in build.MODES]
        candidate.write_bytes(pe_fixture() + b"\0")
        with self.assertRaises(RuntimeError):
            self.publish(folders)
        self.assertEqual(self.output.read_bytes(), b"previous verified release")

    def test_a_candidate_of_another_commit_is_refused(self):
        candidate, manifest = self.build_candidate()
        folders = [self.validation(manifest, mode, build.CHECKS) for mode in build.MODES]
        (self.root / "tracked.txt").write_text("the next commit\n")
        subprocess.run(["git", "commit", "-am", "next"], cwd=self.root, check=True, capture_output=True)
        with self.assertRaisesRegex(RuntimeError, "this checkout is"):
            self.publish(folders)
        self.assertEqual(self.output.read_bytes(), b"previous verified release")


if __name__ == "__main__":
    unittest.main()
