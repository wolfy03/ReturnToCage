"""Resolve artifacts to the latest actual execution of each required Windows job."""

import argparse
from datetime import datetime
import json
import os
from pathlib import Path
import subprocess
import sys


ARTIFACT_NAMES = {
    "windows-build": "Windows-Release-Candidate",
    "windows-exe-content-enet": "Windows-Content-ENet-Logs",
    "windows-exe-lifecycle-headless": "Windows-Lifecycle-Headless-Logs",
    "windows-exe-lifecycle-rendered": "Windows-Lifecycle-Rendered-Logs",
}
VALIDATION_JOBS = {
    "windows-exe-content-enet": {"headless": ["content", "enet"], "rendered": ["content", "enet"]},
    "windows-exe-lifecycle-headless": {"headless": ["lifecycle"]},
    "windows-exe-lifecycle-rendered": {"rendered": ["lifecycle"]},
}


def timestamp(value):
    return datetime.fromisoformat(value.replace("Z", "+00:00"))


def select_evidence(run_id, sha, run_head_sha, attempts, artifacts, jobs):
    # GitHub repeats successful jobs in later attempt responses with new IDs but
    # identical execution times. A new execution has its own start/end times.
    latest_attempt = len(attempts)
    result = {"run_id": run_id, "attempt": latest_attempt, "sha": sha, "jobs": {}}
    for name in jobs:
        execution = None
        origin_attempt = None
        origin_job_id = None
        latest = None
        for number, records in enumerate(attempts, 1):
            matching = [job for job in records if job["name"] == name]
            if not matching and number != latest_attempt:
                continue
            if len(matching) != 1:
                raise RuntimeError(f"Expected one {name} job in attempt {number}")
            latest = matching[0]
            if latest["run_id"] != run_id or latest["head_sha"] != run_head_sha:
                raise RuntimeError(f"Foreign job identity for {name}")
            times = latest["started_at"], latest["completed_at"]
            if times != execution:
                execution, origin_attempt, origin_job_id = times, number, latest["id"]
        if latest["status"] != "completed" or latest["conclusion"] != "success":
            raise RuntimeError(f"Latest {name} job did not pass")
        started, completed = map(timestamp, execution)
        artifact_name = f"{ARTIFACT_NAMES[name]}-attempt-{origin_attempt}"
        matching = [item for item in artifacts if item["name"] == artifact_name
                    and started <= timestamp(item["created_at"]) <= completed]
        if len(matching) != 1:
            raise RuntimeError(f"Expected one {artifact_name} artifact from the latest {name} job")
        item = matching[0]
        if item["expired"] or item["workflow_run"]["id"] != run_id or item["workflow_run"]["head_sha"] != run_head_sha:
            raise RuntimeError(f"Unavailable or foreign artifact {item['id']} for {name}")
        result["jobs"][name] = {"job_id": origin_job_id, "attempt": origin_attempt,
                                "artifact_id": item["id"], "name": artifact_name, "created_at": item["created_at"]}
    return result


def list_records(endpoint, key):
    # There are fewer than 100 jobs/artifacts in this workflow. Fail closed if
    # the list is ever truncated instead of choosing from incomplete evidence.
    page = json.loads(subprocess.check_output(["gh", "api", endpoint + "?per_page=100"], timeout=30))
    if len(page[key]) != page["total_count"]:
        raise RuntimeError(f"Incomplete Actions {key} list")
    return page[key]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--publication", type=Path, help="Write the selected release evidence identities")
    args = parser.parse_args()
    run_id = int(os.environ["GITHUB_RUN_ID"])
    number = int(os.environ["GITHUB_RUN_ATTEMPT"])
    sha = os.environ["GITHUB_SHA"]
    base = f"repos/{os.environ['GITHUB_REPOSITORY']}/actions/runs/{run_id}"
    run = json.loads(subprocess.check_output(["gh", "api", base], timeout=30))
    if run["id"] != run_id or run["run_attempt"] != number:
        raise RuntimeError("Unexpected workflow run identity")
    attempts = [list_records(f"{base}/attempts/{attempt}/jobs", "jobs") for attempt in range(1, number + 1)]
    names = tuple(ARTIFACT_NAMES) if args.publication else ("windows-build",)
    selected = select_evidence(run_id, sha, run["head_sha"], attempts,
                               list_records(f"{base}/artifacts", "artifacts"), names)
    print(json.dumps(selected, indent=2))
    records = selected["jobs"]
    with Path(os.environ["GITHUB_OUTPUT"]).open("a", encoding="utf-8") as outputs:
        outputs.write(f"candidate_id={records['windows-build']['artifact_id']}\n")
        if args.publication:
            ids = ",".join(str(records[name]["artifact_id"]) for name in VALIDATION_JOBS)
            outputs.write(f"evidence_ids={ids}\n")
            args.publication.parent.mkdir(parents=True, exist_ok=True)
            args.publication.write_text(json.dumps(selected, indent=2), encoding="utf-8")


if __name__ == "__main__":
    try:
        main()
    except (KeyError, ValueError, TypeError, OSError, RuntimeError, subprocess.SubprocessError) as error:
        sys.exit(f"Cannot select Windows CI evidence: {error}")
