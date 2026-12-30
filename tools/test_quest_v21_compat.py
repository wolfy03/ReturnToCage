"""Run the current protocol and the older protocol v21 generations against each other over real Windows ENet.

The older generations are checked out from this repository's history into temporary worktrees, so a pair
runs the real old source in the pinned editor binary. Released EXE pairs are a separate release check.

The current code speaks protocol v49 (v22's one quest/achievement baseline per connection, the v23 skill
channel, the v24 perk channel, v25 potions, v26 Fireball, v27 Heal, v28 mana regeneration, v29 mana perks, v30 ground movement, v31 enemy movement, v32 Fireball depth, v33 enemy arrows, v34 player bows, v35 cursor aiming, v36 arrow depth, v37 village trade, v38 expedition sales, v39 forest maps, v40 trade quantities, v41 batch sales, v42 batch purchases, v43 overhead reactions, v44 traffic achievements, v45 storage slots, v46 storage sorting and splitting, v47 auto-deposit, v48 deposit-all and v49 crash-site progression). The current pair runs
the whole quest journey; every pair of an older generation with the current one must be refused at the
handshake in both roles (v21, v22, v23, v24, v25, v26, v27, v28, v29, v30, v31, v32, v33, v34, v35, v36, v37, v38, v39, v40, v41, v42, v43, v44, v45, v46, v47, v48).
"""
import argparse
import json
from pathlib import Path
import shutil
import socket
import subprocess
import tempfile
import time

from check_project import ERRORS as SCRIPT_ERRORS
from development_environment import user_environment
from process_diagnostics import engine_error, run_logged
from traversal_process import ProcessScope

ROOT = Path(__file__).resolve().parents[1]
PROBE = "tests/integration/quest_v21_compat_probe"
CONTENT_PROBE = "tests/integration/quest_content_mismatch_probe"
# 622cd1c added structured intent results to protocol v21.
REVISIONS = {
    "plain": "8c458c98bb654464aff13a80cf764ba342267637",  # its parent: the last host without them
    "structured": "06bfb8e88d924194daa2d25fa821e693c1a8523e",  # STEP 5.2
    # Protocol v22 (connection baseline) before the STEP 6.2 content. STEP 6.1 (a2ccb63), the earlier
    # content-only partner, speaks v21 and is now refused at the handshake.
    "v22base": "73df4411ca2830f7b68d6d6bed7c0c554a490e8d",
    # Protocol v23 (player skills S1-S9) before the constellation perks.
    "v23base": "f2b842f1a0ec534bcfe61afc7f69e8b732668ac6",
    # Protocol v24 (constellation perks P1-P10) before the potions and the eight-key hotbar.
    "v24base": "307f861164ba13c873ae6f92dafaec790fa86fc5",
    "v25base": "bb5743e91f28d9c55d87b5d9f41fe2774fb744d7",  # Two skills, before Fireball.
    "v26base": "a9713521365a0a10261065201f8073033147aa7b",  # Three skills, before Heal.
    "v27base": "49f2a76cb0d1137a71d8b192fee89731bbbc9099",  # Before passive mana recovery.
    "v28base": "7f161efdc094694b61b4f1a04c389ebe1366fcec",  # Before mana perks.
    "v29base": "ab5667e5e0a73610a949af37e79a70775936d559",  # Before ground movement.
    "v30base": "d75f61718dd875ab02d427a8c0ec7d9d7ff63cc1",  # Before enemy ground movement.
    "v31base": "79158e5ab6f94eb305c059edfaaf3ea0832b2271",  # Before Fireball launch depth.
    "v32base": "1f5577d6543d1144439afd4240779dc6f453e6d5",  # Before enemy arrow launches.
    "v33base": "be474c366e74643ce4e79b5480a7a0a426f8f51e",  # Before player bows.
    "v34base": "8bbeb4c1bd960ac28869116b612b3c2466780a66",  # Before aimed shots.
    "v48base": "82dea654e00ac6c790fc906aee277d16ca21f834",  # Before crash-site progression.
    "v47base": "1559b53d6891e88185f86b2280eb11a9ea372c3d",  # Before deposit-all.
    "v46base": "aa16f0b97bd8bc7d12b3087197c2c6a479596033",  # Before auto-deposit.
    "v45base": "9f06ceb5b340b03044af044ad695216ff369e788",  # Before storage sorting and splitting.
    "v44base": "b74ac804eb56ec837d7c91fe85266a230cc379c4",  # Before storage slot commands.
    "v43base": "d1e9bba6cc481a4c6e6b90af2fb8053d37f2699e",  # Before traffic kill achievements.
    "v42base": "c3d1fa9c496b3484271bf3c41f15627ffbd5f6da",  # Before overhead reactions.
    "v41base": "acb556529fda3da70097aefdd8cdd7059f53d08e",  # Before multi-item purchases.
    "v40base": "65c8c0c5cfdfa2f15888577fee96c479ceede4ac",  # Before multi-item sales.
    "v39base": "a5e290f419bbd1f98c097c85547059b4a8c17727",  # Before trade quantities.
    "v38base": "3086aa719375b7ed18cbf4f8cb62df347596a026",  # Before the forest split.
    "v37base": "f4f365379ab945907db581dff249849b4e973f0a",  # Before expedition sales.
    "v36base": "6b5160518c8c1c8499295244a53de1e41fa31ee7",  # Before village trade.
    "v35base": "b134b656a74bc8e0d9b5cacd008856a436707209",  # Before XYZ player arrows.
}
# Same protocol, different content. Protocol v23 has no build without the STEP 6.2 content, so only the
# current pair remains; v22base is now a mixed-protocol partner in PAIRS.
CONTENT_PAIRS = [("gui", "gui")]
# gui = the current checkout (v49); a mixed-protocol pair is expected to be refused.
PAIRS = [("gui", "gui"), ("gui", "structured"), ("structured", "gui"), ("plain", "gui"), ("gui", "plain"),
         ("gui", "v22base"), ("v22base", "gui"), ("gui", "v23base"), ("v23base", "gui"),
         ("gui", "v24base"), ("v24base", "gui"), ("gui", "v25base"), ("v25base", "gui"),
         ("gui", "v26base"), ("v26base", "gui"), ("gui", "v27base"), ("v27base", "gui"),
         ("gui", "v28base"), ("v28base", "gui"), ("gui", "v29base"), ("v29base", "gui"),
         ("gui", "v30base"), ("v30base", "gui"), ("gui", "v31base"), ("v31base", "gui"),
         ("gui", "v32base"), ("v32base", "gui"),
         ("gui", "v33base"), ("v33base", "gui"),
         ("gui", "v34base"), ("v34base", "gui"),
         ("gui", "v35base"), ("v35base", "gui"),
         ("gui", "v36base"), ("v36base", "gui"),
         ("gui", "v37base"), ("v37base", "gui"),
         ("gui", "v38base"), ("v38base", "gui"),
         ("gui", "v39base"), ("v39base", "gui"),
         ("gui", "v40base"), ("v40base", "gui"),
         ("gui", "v41base"), ("v41base", "gui"),
         ("gui", "v42base"), ("v42base", "gui"),
         ("gui", "v43base"), ("v43base", "gui"),
         ("gui", "v44base"), ("v44base", "gui"),
         ("gui", "v45base"), ("v45base", "gui"),
         ("gui", "v46base"), ("v46base", "gui"),
         ("gui", "v47base"), ("v47base", "gui"),
         ("gui", "v48base"), ("v48base", "gui")]


def import_project(godot, root, kind, revision, directory, timeout=400):
    """Import one checkout and say whether its result may be used.

    The command, commit, streams, exit code and verdict stay in directory. A crash of the editor keeps its
    nonzero exit code and fails the import like any other.
    """
    command = [godot, "--headless", "--path", str(root), "--editor", "--quit"]
    record = {"kind": kind, "revision": revision, "command": command, "timeout": False, "exit": None, "problems": []}
    try:
        result = run_logged(command, artifact_prefix=directory / f"import-{kind}", timeout=timeout)
    except subprocess.TimeoutExpired:
        record["timeout"] = True
        record["problems"].append("timeout")
    else:
        output = result.stdout + result.stderr
        record["exit"] = result.returncode
        if result.returncode:
            known = result.returncode == 0xC0000005 and not engine_error(output)
            record["problems"].append(f"{'KNOWN_ENGINE_CRASH' if known else 'exit'} {result.returncode}")
        if "Parse Error" in output:
            record["problems"].append("script parse error")
        if engine_error(output) or SCRIPT_ERRORS.search(output):
            record["problems"].append("engine error")
            print(output)
    (directory / f"import-{kind}.verdict.json").write_text(json.dumps(record, indent=2), encoding="utf-8")
    print(f"IMPORT {kind} {revision} exit={record['exit']} timeout={record['timeout']} "
          f"{'FAIL: ' + ', '.join(record['problems']) if record['problems'] else 'PASS'}", flush=True)
    return not record["problems"]


def run_pair(args, roots, host, client, directory, probe=PROBE):
    directory.mkdir(parents=True)
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
    scope, processes = ProcessScope(), []
    try:
        for role, kind in (("host", host), ("client", client)):
            if role == "client":
                deadline = time.monotonic() + 30
                while not (directory / "host").exists() and processes[0][1].poll() is None and time.monotonic() < deadline:
                    time.sleep(0.05)
            log = directory / f"{role}.log"
            with log.open("wb") as stream:
                process = subprocess.Popen(
                    [args.godot, "--headless", "--path", str(roots[kind]), f"res://{probe}.tscn", "--",
                     str(directory), role, str(port), host, client],
                    stdout=stream, stderr=subprocess.STDOUT, env=user_environment(directory / f"profile-{role}"))
            scope.attach(process)
            processes.append((role, process, log))
        deadline = time.monotonic() + 100
        while any(process.poll() is None for _, process, _ in processes) and time.monotonic() < deadline:
            time.sleep(0.05)
        passed = True
        for role, process, log in processes:
            if process.poll() is None:
                process.kill()
                process.wait(timeout=5)
            output = log.read_text(encoding="utf-8", errors="replace")
            marker = f"QUEST V21 COMPAT PASS role={role}" in output
            clean = process.returncode == 0 and marker and not engine_error(output)
            if process.returncode == 0xC0000005 and marker and not engine_error(output):
                print(f"KNOWN_ENGINE_CRASH {role} code={process.returncode}")
            elif not clean:
                print(output)
            print(f"EXIT {role} code={process.returncode} marker={marker}")
            passed &= clean
        return passed
    finally:
        for _, process, _ in processes:
            if process.poll() is None:
                process.kill()
                process.wait(timeout=5)
        scope.close()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", required=True)
    parser.add_argument("--content", action="store_true",
                        help="same protocol, different quest and achievement content (this build against v22 before STEP 6.2)")
    parser.add_argument("--pair", action="append", metavar="HOST:CLIENT", help="run only these pairs")
    args = parser.parse_args()
    pairs = [tuple(value.split(":")) for value in args.pair] if args.pair else CONTENT_PAIRS if args.content else PAIRS
    probe = CONTENT_PROBE if args.content else PROBE
    work = Path(tempfile.mkdtemp(prefix="rtc-v21-compat-"))
    print(f"EVIDENCE {work}", flush=True)
    roots, results, unusable = {"gui": ROOT}, {}, set()
    try:
        for kind in sorted({kind for pair in pairs for kind in pair} - {"gui"}):
            revision = subprocess.check_output(["git", "rev-parse", REVISIONS[kind]], cwd=ROOT, text=True).strip()
            roots[kind] = work / kind
            subprocess.run(["git", "worktree", "add", "--detach", str(roots[kind]), revision], cwd=ROOT, check=True, capture_output=True)
            for suffix in (".gd", ".tscn"):
                shutil.copy2(ROOT / (probe + suffix), roots[kind] / (probe + suffix))
            if not import_project(args.godot, roots[kind], kind, revision, work):
                unusable.add(kind)
        for host, client in pairs:
            if unusable & {host, client}:
                print(f"PAIR host={host} client={client} NOT RUN: import failed for {sorted(unusable & {host, client})}", flush=True)
                results[(host, client)] = False
                continue
            print(f"PAIR host={host} client={client}", flush=True)
            results[(host, client)] = run_pair(args, roots, host, client, work / f"{host}-{client}", probe)
    finally:
        for kind, root in roots.items():
            if kind != "gui":
                subprocess.run(["git", "worktree", "remove", "--force", str(root)], cwd=ROOT, capture_output=True)
    for (host, client), passed in results.items():
        print(f"RESULT host={host} client={client} {'PASS' if passed else 'FAIL'}")
    return int(not results or not all(results.values()))


if __name__ == "__main__":
    raise SystemExit(main())
