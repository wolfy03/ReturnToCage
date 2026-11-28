"""Run one validation command and leave evidence behind, whatever happens to it.

    python tools/run_validation_step.py --name lifecycle-rendered --evidence build/validation \
        [--exe build/windows/candidate/ReturnToCage_Demo.exe] [--godot <godot>] [--timeout 900] -- <command ...>

The command's output is shown live and kept in ``<evidence>/<name>.controller.log``. ``<evidence>/<name>.evidence.json``
records the commit, the Godot version, the EXE's SHA-256, the exit code and how the step ended. The file is
written before the command starts (``NOT_EVALUATED``) and rewritten when it ends, so a step the runner kills still
leaves a record saying it did not finish.

The exit code is the command's own. Nothing here turns a failure into a pass: a timeout exits 124.
"""
from __future__ import annotations

import argparse
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import threading
import time

ROOT = Path(__file__).resolve().parents[1]
TIMEOUT_EXIT = 124
NATIVE_CRASH = 3221225477  # 0xC0000005


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as file:
        for chunk in iter(lambda: file.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def git_commit() -> str:
    try:
        return subprocess.run(["git", "rev-parse", "HEAD"], cwd=ROOT, capture_output=True, text=True, timeout=10).stdout.strip()
    except (OSError, subprocess.SubprocessError):
        return ""


def godot_version(godot: str | None) -> str:
    if not godot:
        return ""
    try:
        return subprocess.run([godot, "--version"], capture_output=True, text=True, timeout=20).stdout.strip()
    except (OSError, subprocess.SubprocessError):
        return ""


def outcome(code: int | None, timed_out: bool) -> str:
    """How the step ended, from the exit code alone. What failed is in the logs, not here."""
    if timed_out:
        return "TIMEOUT"
    if code is None:
        return "NOT_EVALUATED"
    if code == 0:
        return "PASS"
    if code & 0xFFFFFFFF == NATIVE_CRASH:
        return "NATIVE_CRASH"
    return "FAIL"


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--name", required=True)
    parser.add_argument("--evidence", type=Path, required=True)
    parser.add_argument("--exe", type=Path)
    parser.add_argument("--godot", default=os.environ.get("GODOT"))
    parser.add_argument("--timeout", type=float, help="seconds; the step is killed and exits 124 after this long")
    parser.add_argument("command", nargs=argparse.REMAINDER)
    args = parser.parse_args(argv)
    command = args.command[1:] if args.command[:1] == ["--"] else args.command
    if not command:
        parser.error("no command given after --")
    args.evidence.mkdir(parents=True, exist_ok=True)
    log_path = args.evidence / f"{args.name}.controller.log"
    record_path = args.evidence / f"{args.name}.evidence.json"
    record = {
        "name": args.name, "command": command, "git_commit": git_commit(),
        "github_sha": os.environ.get("GITHUB_SHA", ""), "github_run": os.environ.get("GITHUB_RUN_ID", ""),
        "godot_version": godot_version(args.godot),
        "exe": str(args.exe) if args.exe else "",
        "exe_sha256": sha256(args.exe) if args.exe and args.exe.is_file() else "",
        "started_utc": datetime.now(timezone.utc).isoformat(), "timeout_seconds": args.timeout,
        "exit_code": None, "exit_code_hex": None, "outcome": "NOT_EVALUATED", "wall_seconds": None,
    }

    def save() -> None:
        record_path.write_text(json.dumps(record, indent=2), encoding="utf-8")

    save()
    started = time.monotonic()
    timed_out = False
    code: int | None = None
    with log_path.open("wb") as log:
        try:
            process = subprocess.Popen(command, cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        except OSError as error:
            log.write(str(error).encode())
            print(error, file=sys.stderr)
            record.update(outcome="FAIL", exit_code=127, exit_code_hex="0x0000007F", wall_seconds=0.0)
            save()
            return 127

        def pump() -> None:
            for line in iter(process.stdout.readline, b""):
                log.write(line)
                log.flush()
                sys.stdout.buffer.write(line)
                sys.stdout.buffer.flush()

        reader = threading.Thread(target=pump, daemon=True)
        reader.start()
        try:
            code = process.wait(timeout=args.timeout)
        except subprocess.TimeoutExpired:
            timed_out = True
            if sys.platform == "win32":
                # The step's game processes are its descendants; leave none behind holding log files.
                subprocess.run(["taskkill", "/F", "/T", "/PID", str(process.pid)], capture_output=True)
            process.kill()
            code = process.wait(timeout=15)
        reader.join(timeout=10)
    record.update(exit_code=code, exit_code_hex=f"0x{code & 0xFFFFFFFF:08X}", outcome=outcome(code, timed_out),
                  wall_seconds=round(time.monotonic() - started, 1),
                  finished_utc=datetime.now(timezone.utc).isoformat())
    if args.exe and args.exe.is_file():
        record["exe_sha256_after"] = sha256(args.exe)
    save()
    print(f"VALIDATION STEP {args.name}: {record['outcome']} exit={code} ({record['exit_code_hex']}) "
          f"in {record['wall_seconds']} s", flush=True)
    if timed_out:
        return TIMEOUT_EXIT
    return code if 0 <= code <= 255 else 1


if __name__ == "__main__":
    raise SystemExit(main())
