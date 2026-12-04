"""Build and validate a pinned Windows release before publishing the demo EXE.

Without ``--stage`` this builds, runs every validation and publishes in one process (local use).
CI splits the same work so that one slow validation cannot take the others, or the evidence, with it:

    --stage build                       import, export a *candidate* EXE and its manifest; publishes nothing
    --stage validate --mode M --checks  run some of content / enet / lifecycle against that exact candidate
    --stage publish                     publish the candidate only if every required validation of that
                                        exact binary and commit is present and passed

The publication rule is the same either way: no EXE is published unless content, ENet and lifecycle passed,
headless and rendered, against the bytes being published.
"""
from __future__ import annotations

import argparse
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import struct
import subprocess
import sys
import tempfile

from test_windows_export import ERRORS, ExportChecks
from select_windows_ci_evidence import ARTIFACT_NAMES, VALIDATION_JOBS

ROOT = Path(__file__).resolve().parents[1]
MODES = ("headless", "rendered")
CHECKS = ("content", "enet", "lifecycle")
REQUIRED_VALIDATIONS = tuple((mode, check) for mode in MODES for check in CHECKS)
CANDIDATE_MANIFEST = "candidate_manifest.json"


def source_identity(allow_dirty: bool = False) -> dict:
    def git(*arguments: str) -> bytes:
        return subprocess.check_output(["git", *arguments], cwd=ROOT, timeout=15)
    commit = git("rev-parse", "HEAD").decode().strip()
    status = git("status", "--porcelain").decode().strip()
    if status and not allow_dirty:
        raise RuntimeError("Release source is dirty; commit changes first (local preflight may use --allow-dirty)")
    if os.environ.get("GITHUB_ACTIONS") == "true" and os.environ.get("GITHUB_SHA") != commit:
        raise RuntimeError("GitHub build SHA differs from the checked-out commit")
    fingerprint = hashlib.sha256(git("diff", "--binary", "HEAD"))
    for name in git("ls-files", "--others", "--exclude-standard", "-z").split(b"\0"):
        if name:
            path = ROOT / os.fsdecode(name)
            fingerprint.update(name)
            fingerprint.update(path.read_bytes())
    return {"git_commit": commit, "git_branch": git("branch", "--show-current").decode().strip(),
            "source_dirty": bool(status), "fingerprint": fingerprint.hexdigest()}


def run(command: list[str], log: Path) -> None:
    result = subprocess.run(command, cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=180)
    output = result.stdout.decode("utf-8", errors="replace")
    log.write_text(output, encoding="utf-8")
    if result.returncode or ERRORS.search(output):
        # Name the exit code: an engine crash at exit leaves no error text at all.
        code = result.returncode
        raise RuntimeError(f"Command failed (exit={code}, 0x{code & 0xFFFFFFFF:08X}): {subprocess.list2cmdline(command)}\n{output}")


def inspect_executable(path: Path) -> dict:
    with path.open("rb") as file:
        if file.read(2) != b"MZ":
            raise RuntimeError("Export is not a Windows PE executable")
        file.seek(0x3C)
        header = struct.unpack("<I", file.read(4))[0]
        file.seek(header)
        if file.read(4) != b"PE\0\0" or struct.unpack("<H", file.read(2))[0] != 0x8664:
            raise RuntimeError("Export is not Windows x86_64")
        file.seek(-12, 2)
        pack_size, magic = struct.unpack("<Q4s", file.read(12))
    if magic != b"GDPC" or not 0 < pack_size < path.stat().st_size:
        raise RuntimeError("Export has no valid embedded PCK footer")
    digest = hashlib.sha256()
    with path.open("rb") as file:
        for chunk in iter(lambda: file.read(1024 * 1024), b""):
            digest.update(chunk)
    return {"architecture": "x86_64", "embedded_pck": True, "size": path.stat().st_size,
            "sha256": digest.hexdigest()}


def validation_summary(mode: str, checks: tuple[str, ...], results: dict) -> dict:
    """What one validation run established, in the shape the manifest records."""
    summary: dict = {"mode": mode, "checks": list(checks)}
    if "content" in checks:
        content = results["export-content"]
        summary["content"] = {"display_server": content["display_server"], "rendering_method": content["rendering_method"],
                              "content_definitions": len(content["content_ids"])}
    if "lifecycle" in checks:
        summary["lifecycle"] = results["lifecycle"]
    return summary


def stage_build(args, actual: str) -> int:
    candidate = args.candidate.resolve()
    candidate.parent.mkdir(parents=True, exist_ok=True)
    logs = ROOT / "build/validation/build"
    logs.mkdir(parents=True, exist_ok=True)
    source = source_identity(args.allow_dirty)
    run([args.godot, "--headless", "--path", str(ROOT), "--editor", "--quit"], logs / "import.log")
    run([args.godot, "--headless", "--path", str(ROOT), "--export-release", "Windows Desktop", str(candidate)], logs / "export.log")
    manifest = inspect_executable(candidate)
    if source_identity(args.allow_dirty) != source:
        raise RuntimeError("Source changed during the build; refusing to record a candidate")
    manifest.update({"schema_version": 1, "git_commit": source["git_commit"], "git_branch": source["git_branch"],
                     "source_dirty": source["source_dirty"], "source_fingerprint": source["fingerprint"],
                     "engine": actual, "built_at_utc": datetime.now(timezone.utc).isoformat(), "published": False})
    (candidate.parent / CANDIDATE_MANIFEST).write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    print("WINDOWS RELEASE CANDIDATE BUILT", candidate, manifest["sha256"], flush=True)
    return 0


def read_candidate(candidate: Path, allow_dirty: bool) -> dict:
    """The candidate's manifest, after checking that the file and this checkout are what it describes."""
    manifest = json.loads((candidate.parent / CANDIDATE_MANIFEST).read_text(encoding="utf-8"))
    actual = inspect_executable(candidate)
    if actual["sha256"] != manifest["sha256"] or actual["size"] != manifest["size"]:
        raise RuntimeError("The candidate EXE is not the binary its manifest describes")
    source = source_identity(allow_dirty)
    if source["git_commit"] != manifest["git_commit"]:
        raise RuntimeError(f"The candidate was built from {manifest['git_commit']}, this checkout is {source['git_commit']}")
    return manifest


def stage_validate(args) -> int:
    candidate = args.candidate.resolve()
    manifest = read_candidate(candidate, args.allow_dirty)
    checks = tuple(part.strip() for part in args.checks.split(",") if part.strip())
    if not checks or any(check not in CHECKS for check in checks) or args.mode not in MODES:
        raise RuntimeError(f"--checks takes {', '.join(CHECKS)}; --mode takes {' or '.join(MODES)}")
    artifacts = (args.artifacts or ROOT / "build/validation" / f"{args.mode}-{'-'.join(checks)}").resolve()
    if artifacts.exists() and any(artifacts.iterdir()):
        raise RuntimeError(f"Validation artifacts directory is not empty: {artifacts}")
    record = {"schema_version": 1, "exe_sha256": manifest["sha256"], "git_commit": manifest["git_commit"],
              "mode": args.mode, "checks": list(checks), "status": "fail"}
    if os.environ.get("GITHUB_ACTIONS") == "true":
        record["ci"] = {"run_id": int(os.environ["GITHUB_RUN_ID"]),
                        "attempt": int(os.environ["GITHUB_RUN_ATTEMPT"]), "job": os.environ["GITHUB_JOB"]}
    runner = ExportChecks(args.godot, candidate, artifacts, args.mode == "rendered", args.rendering_method)
    try:
        try:
            runner.run(checks)
            if inspect_executable(candidate)["sha256"] != manifest["sha256"]:
                raise RuntimeError("EXE changed during validation")
            record.update(status="pass", summary=validation_summary(args.mode, checks, runner.results))
        finally:
            runner.close()
            (artifacts / "validation.json").write_text(json.dumps(record, indent=2), encoding="utf-8")
            print("Build validation artifacts:", artifacts, flush=True)
    except (OSError, RuntimeError, subprocess.SubprocessError) as error:
        print(error, file=sys.stderr)
        return 1
    print(f"WINDOWS RELEASE VALIDATION PASS {args.mode} {','.join(checks)}", flush=True)
    return 0


def collect_validations(paths: list[Path], manifest: dict, selected: dict | None = None) -> dict:
    """``(mode, check) -> summary`` for the validations that passed against exactly this candidate."""
    files: dict[Path, tuple[str, str] | None] = {}
    if selected is None:
        for path in paths:
            files.update(dict.fromkeys(sorted(path.rglob("validation.json")) if path.is_dir() else [path]))
    else:
        if len(paths) != 1 or selected["sha"] != manifest["git_commit"]:
            raise RuntimeError("CI validation evidence does not match the candidate commit")
        for job, modes in VALIDATION_JOBS.items():
            attempt = selected["jobs"][job]["attempt"]
            artifact_name = f"{ARTIFACT_NAMES[job]}-attempt-{attempt}"
            if selected["jobs"][job]["name"] != artifact_name:
                raise RuntimeError(f"Unexpected artifact name for {job}")
            folder = paths[0] / artifact_name
            actual = set(folder.rglob("validation.json"))
            expected = {folder / f"{mode}-{'-'.join(checks)}" / "validation.json": (job, mode)
                        for mode, checks in modes.items()}
            if actual != set(expected):
                raise RuntimeError(f"Unexpected or missing validation evidence for {job}")
            files.update(expected)
    covered: dict = {}
    for file, expected_source in files.items():
        record = json.loads(file.read_text(encoding="utf-8"))
        if record.get("status") != "pass":
            raise RuntimeError(f"A validation did not pass: {file}")
        if record.get("exe_sha256") != manifest["sha256"] or record.get("git_commit") != manifest["git_commit"]:
            raise RuntimeError(f"A validation is of another binary or commit: {file}")
        if expected_source is not None:
            job, mode = expected_source
            identity = {"run_id": selected["run_id"], "attempt": selected["jobs"][job]["attempt"], "job": job}
            if record.get("ci") != identity or record["mode"] != mode or record["checks"] != VALIDATION_JOBS[job][mode]:
                raise RuntimeError(f"Validation evidence identity does not match the selected job: {file}")
        for check in record["checks"]:
            key = (record["mode"], check)
            if key in covered:
                raise RuntimeError(f"Duplicate validation evidence for {key}")
            covered[key] = record["summary"]
    missing = [f"{mode}:{check}" for mode, check in REQUIRED_VALIDATIONS if (mode, check) not in covered]
    if missing:
        raise RuntimeError("Required validations are missing: " + ", ".join(missing))
    return covered


def stage_publish(args, actual: str) -> int:
    candidate = args.candidate.resolve()
    output = args.output.resolve()
    manifest = read_candidate(candidate, args.allow_dirty)
    selection_path = getattr(args, "ci_selection", None)
    selected = json.loads(selection_path.read_text(encoding="utf-8")) if selection_path else None
    if os.environ.get("GITHUB_ACTIONS") == "true":
        if selected is None or selected["run_id"] != int(os.environ["GITHUB_RUN_ID"]) \
                or selected["attempt"] != int(os.environ["GITHUB_RUN_ATTEMPT"]):
            raise RuntimeError("Missing CI selection for the current publication run and attempt")
    covered = collect_validations([path.resolve() for path in args.validations], manifest, selected)
    if manifest["engine"] != actual:
        raise RuntimeError(f"The candidate was built with {manifest['engine']}; this is {actual}")
    validations = []
    for mode in MODES:
        content = covered[(mode, "content")]["content"]
        validations.append({"rendered": mode == "rendered", "display_server": content["display_server"],
                            "rendering_method": content["rendering_method"],
                            "content_definitions": content["content_definitions"], "content_parity": True,
                            "host_join": True, "session_recovery": covered[(mode, "lifecycle")]["lifecycle"]})
    published = {key: manifest[key] for key in ("architecture", "embedded_pck", "size", "sha256", "schema_version",
                                                "git_commit", "git_branch", "source_dirty", "built_at_utc")}
    published.update({"manual_two_pc_test": False, "validations": validations,
                      "audio_driver_requested": os.environ.get("RTC_VALIDATION_AUDIO_DRIVER", "default"),
                      "audio_playback_verified": False, "engine": actual, "protocol": 20, "save": 5, "profile": 1,
                      "release": True, "validation_artifacts": [str(path) for path in args.validations],
                      "rendered_checked": True})
    output.parent.mkdir(parents=True, exist_ok=True)
    pending = output.with_name(output.stem + ".pending.exe")
    pending.write_bytes(candidate.read_bytes())
    if inspect_executable(pending)["sha256"] != manifest["sha256"]:
        pending.unlink()
        raise RuntimeError("The copy to publish differs from the validated candidate")
    pending.replace(output)
    (output.parent / "build_manifest.json").write_text(json.dumps(published, indent=2), encoding="utf-8")
    (output.parent / "SHA256SUMS.txt").write_text(f"{published['sha256']}  {output.name}\n", encoding="utf-8")
    print("WINDOWS DEMO BUILD AND EXE VALIDATION PASS", output, flush=True)
    print(json.dumps(published, indent=2), flush=True)
    return 0


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--godot", default=os.environ.get("GODOT", "godot"))
    parser.add_argument("--output", type=Path, default=ROOT / "build/windows/ReturnToCage_Demo.exe")
    parser.add_argument("--rendered", action="store_true", help="Verify the default Windows renderer as well as headless execution")
    parser.add_argument("--rendering-method", choices=("gl_compatibility", "forward_plus"))
    parser.add_argument("--allow-dirty", action="store_true", help="Local preflight only; manifest records source_dirty=true")
    parser.add_argument("--stage", choices=("all", "build", "validate", "publish"), default="all")
    parser.add_argument("--candidate", type=Path, default=ROOT / "build/windows/candidate/ReturnToCage_Demo.exe",
                        help="The unpublished EXE that --stage build writes and the other stages read")
    parser.add_argument("--mode", choices=MODES, default="headless", help="--stage validate")
    parser.add_argument("--checks", default=",".join(CHECKS), help="--stage validate: comma separated content, enet, lifecycle")
    parser.add_argument("--artifacts", type=Path, help="--stage validate: an empty directory for this validation's evidence")
    parser.add_argument("--ci-selection", type=Path, help="--stage publish: selected Windows CI artifact identities")
    parser.add_argument("--validations", type=Path, nargs="*", default=[],
                        help="--stage publish: validation.json files, or directories that contain them")
    args = parser.parse_args()
    if sys.platform != "win32":
        parser.error("This release validation requires actual Windows EXE execution")
    version = (ROOT / ".godot-version").read_text().strip()
    actual = subprocess.check_output([args.godot, "--version"], text=True, timeout=15).strip()
    if not actual.startswith(version + "."):
        raise RuntimeError(f"Expected Godot {version}; found {actual}")
    if args.stage != "all":
        try:
            if args.stage == "build":
                return stage_build(args, actual)
            if args.stage == "validate":
                return stage_validate(args)
            return stage_publish(args, actual)
        except (OSError, RuntimeError, ValueError, KeyError, subprocess.SubprocessError) as error:
            print(error, file=sys.stderr)
            return 1
    output = args.output.resolve()
    output.parent.mkdir(parents=True, exist_ok=True)
    validation_root = ROOT / "build/validation"
    validation_root.mkdir(parents=True, exist_ok=True)
    artifacts = Path(tempfile.mkdtemp(prefix="windows-release-", dir=validation_root))
    pending = output.with_name(output.stem + ".pending.exe")
    try:
        source = source_identity(args.allow_dirty)
        run([args.godot, "--headless", "--path", str(ROOT), "--editor", "--quit"], artifacts / "import.log")
        run([args.godot, "--headless", "--path", str(ROOT), "--export-release", "Windows Desktop", str(pending)], artifacts / "export.log")
        manifest = inspect_executable(pending)
        validations = []
        for rendered in ([False, True] if args.rendered else [False]):
            checks = ExportChecks(args.godot, pending, artifacts / ("rendered" if rendered else "headless"),
                                  rendered, args.rendering_method)
            try:
                checks.run()
                content = checks.results["export-content"]
                validations.append({"rendered": rendered, "display_server": content["display_server"],
                                    "rendering_method": content["rendering_method"],
                                    "content_definitions": len(content["content_ids"]),
                                    "content_parity": True, "host_join": True,
                                    "session_recovery": checks.results["lifecycle"]})
            finally:
                checks.close()
        if source_identity(args.allow_dirty) != source:
            raise RuntimeError("Source changed during release validation; refusing publication")
        if inspect_executable(pending) != manifest:
            raise RuntimeError("EXE changed during validation; refusing publication")
        manifest.update({"schema_version": 1, "git_commit": source["git_commit"], "git_branch": source["git_branch"],
                         "source_dirty": source["source_dirty"], "built_at_utc": datetime.now(timezone.utc).isoformat(),
                         "manual_two_pc_test": False, "validations": validations,
                         "audio_driver_requested": os.environ.get("RTC_VALIDATION_AUDIO_DRIVER", "default"),
                         "audio_playback_verified": False})
        pending.replace(output)
        manifest.update({"engine": actual, "protocol": 20, "save": 5, "profile": 1,
                         "release": True, "validation_artifacts": str(artifacts),
                         "rendered_checked": args.rendered})
        (output.parent / "build_manifest.json").write_text(json.dumps(manifest, indent=2), encoding="utf-8")
        (output.parent / "SHA256SUMS.txt").write_text(f"{manifest['sha256']}  {output.name}\n", encoding="utf-8")
        print("WINDOWS DEMO BUILD AND EXE VALIDATION PASS", output, flush=True)
        print(json.dumps(manifest, indent=2), flush=True)
        return 0
    except (OSError, RuntimeError, subprocess.SubprocessError) as error:
        print(error, file=sys.stderr)
        return 1
    finally:
        print("Build validation artifacts:", artifacts, flush=True)


if __name__ == "__main__":
    raise SystemExit(main())
