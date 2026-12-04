"""Run-attempt and release-evidence regression tests."""

from copy import deepcopy
import json
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from build_windows_demo import collect_validations
from select_windows_ci_evidence import ARTIFACT_NAMES, VALIDATION_JOBS, select_evidence


RUN = 47102951220
SHA = "9" * 40
EXE = "a" * 64
RENDERED = "windows-exe-lifecycle-rendered"


def stamp(minute):
    return f"2026-12-03T12:{minute:02}:00Z"


def job(name, job_id, start, result="success"):
    return {"name": name, "id": job_id, "run_id": RUN, "head_sha": SHA,
            "status": "completed", "conclusion": result,
            "started_at": stamp(start), "completed_at": stamp(start + 2)}


def artifact(name, number, job_id, minute):
    return {"name": f"{ARTIFACT_NAMES[name]}-attempt-{number}", "id": job_id,
            "created_at": stamp(minute), "expired": False,
            "workflow_run": {"id": RUN, "head_sha": SHA}}


class WindowsEvidenceTests(unittest.TestCase):
    def setUp(self):
        original = [job(name, i, 10 + i * 3, "failure" if name == RENDERED else "success")
                    for i, name in enumerate(ARTIFACT_NAMES)]
        retried = [{**entry, "id": entry["id"] + 100} if entry["name"] != RENDERED
                   else job(RENDERED, 173, 42) for entry in original]
        self.attempts = [original, retried]
        self.artifacts = [artifact(name, 1, 200 + i, 11 + i * 3) for i, name in enumerate(ARTIFACT_NAMES)]
        self.artifacts.append(artifact(RENDERED, 2, 199, 43))  # Numeric ID ordering does not define recency.

    def select(self):
        return select_evidence(RUN, SHA, SHA, self.attempts, self.artifacts, ARTIFACT_NAMES)

    def test_retried_job_uses_only_new_evidence_and_retains_unchanged_jobs(self):
        records = self.select()["jobs"]
        self.assertEqual((records[RENDERED]["attempt"], records[RENDERED]["artifact_id"]), (2, 199))
        self.assertEqual((records["windows-build"]["attempt"], records["windows-build"]["artifact_id"]), (1, 200))
        self.assertEqual(records["windows-build"]["job_id"], 0)

    def test_failed_latest_job_cannot_fall_back(self):
        self.attempts[0][-1]["conclusion"] = "success"
        self.attempts[1][-1]["conclusion"] = "failure"
        self.artifacts.pop()
        with self.assertRaisesRegex(RuntimeError, "did not pass"):
            self.select()

    def test_latest_artifact_missing_duplicate_expired_or_wrong_commit_rejects(self):
        valid = deepcopy(self.artifacts)
        for label, edit in (
            ("missing", lambda records: records.pop()),
            ("duplicate", lambda records: records.append(records[-1].copy())),
            ("expired", lambda records: records[-1].update(expired=True)),
            ("foreign", lambda records: records[-1]["workflow_run"].update(head_sha="0" * 40)),
            ("wrong upload time", lambda records: records[-1].update(created_at=stamp(20))),
        ):
            with self.subTest(label=label):
                self.artifacts = deepcopy(valid)
                edit(self.artifacts)
                with self.assertRaises(RuntimeError):
                    self.select()

    def test_publisher_reads_the_selected_jobs_only_and_rejects_bad_records(self):
        selected = self.select()
        manifest = {"git_commit": SHA, "sha256": EXE}
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            retired = root / f"{ARTIFACT_NAMES[RENDERED]}-attempt-1" / "rendered-lifecycle"
            retired.mkdir(parents=True)
            (retired / "validation.json").write_text('{"status":"fail"}', encoding="utf-8")
            for name, modes in VALIDATION_JOBS.items():
                source = selected["jobs"][name]
                for mode, checks in modes.items():
                    validation = root / source["name"] / f"{mode}-{'-'.join(checks)}" / "validation.json"
                    validation.parent.mkdir(parents=True)
                    record = {"status": "pass", "git_commit": SHA, "exe_sha256": EXE, "mode": mode,
                              "checks": checks, "summary": {},
                              "ci": {"run_id": RUN, "attempt": source["attempt"], "job": name}}
                    validation.write_text(json.dumps(record), encoding="utf-8")
            self.assertEqual(len(collect_validations([root], manifest, selected)), 6)
            latest = root / selected["jobs"][RENDERED]["name"] / "rendered-lifecycle" / "validation.json"
            good = json.loads(latest.read_text(encoding="utf-8"))
            for changes in ({"status": "fail"}, {"git_commit": "0" * 40}, {"exe_sha256": "0" * 64},
                            {"mode": "headless"}, {"checks": ["content"]},
                            {"ci": {**good["ci"], "attempt": 1}}, {"ci": {**good["ci"], "job": "windows-build"}}):
                with self.subTest(changes=changes):
                    latest.write_text(json.dumps({**good, **changes}), encoding="utf-8")
                    with self.assertRaises(RuntimeError):
                        collect_validations([root], manifest, selected)
            latest.write_text("{", encoding="utf-8")
            with self.assertRaises(json.JSONDecodeError):
                collect_validations([root], manifest, selected)
            latest.unlink()
            with self.assertRaisesRegex(RuntimeError, "missing"):
                collect_validations([root], manifest, selected)
