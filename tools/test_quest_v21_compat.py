"""Run the current protocol and the older protocol v21 generations against each other over real Windows ENet.

The older generations are checked out from this repository's history into temporary worktrees, so a pair
runs the real old source in the pinned editor binary. Released EXE pairs are a separate release check.

The current code speaks protocol v22 (one quest/achievement baseline per connection). The current pair runs
the whole quest journey; every pair of a v21 generation with the current one must be refused at the handshake
in both roles, since a v21 client would wait for a per-world baseline a v22 host no longer sends.
"""
import argparse
from pathlib import Path
import shutil
import socket
import subprocess
import tempfile
import time

from development_environment import user_environment
from process_diagnostics import engine_error
from traversal_process import ProcessScope

ROOT = Path(__file__).resolve().parents[1]
PROBE = "tests/integration/quest_v21_compat_probe"
# 622cd1c added structured intent results to protocol v21.
REVISIONS = {
    "plain": "8c458c98bb654464aff13a80cf764ba342267637",  # its parent: the last host without them
    "structured": "06bfb8e88d924194daa2d25fa821e693c1a8523e",  # STEP 5.2
}
# gui = the current checkout (v22); a mixed pair is expected to be refused.
PAIRS = [("gui", "gui"), ("gui", "structured"), ("structured", "gui"), ("plain", "gui"), ("gui", "plain")]


def run_pair(args, roots, host, client, directory):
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
                    [args.godot, "--headless", "--path", str(roots[kind]), f"res://{PROBE}.tscn", "--",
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
    parser.add_argument("--pair", action="append", metavar="HOST:CLIENT", help="run only these pairs")
    args = parser.parse_args()
    pairs = [tuple(value.split(":")) for value in args.pair] if args.pair else PAIRS
    work = Path(tempfile.mkdtemp(prefix="rtc-v21-compat-"))
    print(f"EVIDENCE {work}", flush=True)
    roots, results = {"gui": ROOT}, {}
    try:
        for kind in sorted({kind for pair in pairs for kind in pair} - {"gui"}):
            revision = subprocess.check_output(["git", "rev-parse", REVISIONS[kind]], cwd=ROOT, text=True).strip()
            roots[kind] = work / kind
            subprocess.run(["git", "worktree", "add", "--detach", str(roots[kind]), revision], cwd=ROOT, check=True, capture_output=True)
            for suffix in (".gd", ".tscn"):
                shutil.copy2(ROOT / (PROBE + suffix), roots[kind] / (PROBE + suffix))
            subprocess.run([args.godot, "--headless", "--path", str(roots[kind]), "--editor", "--quit"],
                           capture_output=True, timeout=400)
            print(f"REVISION {kind} {revision}", flush=True)
        for host, client in pairs:
            print(f"PAIR host={host} client={client}", flush=True)
            results[(host, client)] = run_pair(args, roots, host, client, work / f"{host}-{client}")
    finally:
        for kind, root in roots.items():
            if kind != "gui":
                subprocess.run(["git", "worktree", "remove", "--force", str(root)], cwd=ROOT, capture_output=True)
    for (host, client), passed in results.items():
        print(f"RESULT host={host} client={client} {'PASS' if passed else 'FAIL'}")
    return int(not results or not all(results.values()))


if __name__ == "__main__":
    raise SystemExit(main())
