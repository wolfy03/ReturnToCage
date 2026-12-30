"""Plays the shared 3D park in separate processes over real ENet.

    python tools/test_park3d_multiplayer.py --godot <godot 4.8> --players 2
"""
from __future__ import annotations

import argparse
import os
import re
import socket
import subprocess
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def user_environment(directory):
    env = os.environ.copy()
    for name in ("APPDATA", "LOCALAPPDATA", "XDG_DATA_HOME", "XDG_CONFIG_HOME", "XDG_CACHE_HOME"):
        path = directory / name.lower()
        path.mkdir(parents=True, exist_ok=True)
        env[name] = str(path)
    env["PYTHONUTF8"] = "1"
    return env


def free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as probe:
        probe.bind(("127.0.0.1", 0))
        return int(probe.getsockname()[1])


def wait_for_marker(process: subprocess.Popen[bytes], path: Path, marker: str, timeout: float) -> None:
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if process.poll() is not None:
            raise RuntimeError(f"host exited before {marker} (exit {process.returncode})")
        if path.exists() and marker in path.read_text(encoding="utf-8", errors="replace"):
            return
        time.sleep(0.05)
    raise RuntimeError(f"timeout waiting for {marker}")


SCENE = "res://tests/integration/park3d_net_probe.tscn"
BAD = re.compile(r"SCRIPT ERROR:|^(ERROR|WARNING):|Parse Error|ObjectDB instances leaked|resources still in use", re.MULTILINE)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default="godot")
    parser.add_argument("--players", type=int, choices=(2, 3, 4), default=2)
    parser.add_argument("--timeout", type=float, default=90.0)
    args = parser.parse_args()
    port = free_port()
    running: list[tuple[str, subprocess.Popen[bytes], Path, object]] = []
    failures: list[str] = []
    with tempfile.TemporaryDirectory(prefix="return_to_cage_park_", ignore_cleanup_errors=True) as temporary:
        def launch(role: str, index: int) -> None:
            name = f"{role}{index}"
            log = Path(temporary) / f"{name}.log"
            stream = log.open("wb")
            process = subprocess.Popen(
                [args.godot, "--headless", "--path", str(ROOT), SCENE, "--", f"--role={role}", f"--index={index}",
                 f"--players={args.players}", f"--port={port}"],
                env=user_environment(Path(temporary) / name), stdout=stream, stderr=subprocess.STDOUT)
            running.append((name, process, log, stream))

        try:
            launch("host", 0)
            host = running[0]
            wait_for_marker(host[1], host[2], "LISTENING", 20.0)
            late = args.players > 2
            for index in range(1, args.players - int(late)):
                launch("guest", index)
            if late:
                wait_for_marker(host[1], host[2], "BUILT", 60.0)
                launch("guest", args.players - 1)
            if args.players == 4:
                wait_for_marker(host[1], host[2], "EVERYONE", 30.0)
                launch("extra", 4)
            deadline = time.monotonic() + args.timeout
            while time.monotonic() < deadline and any(entry[1].poll() is None for entry in running):
                time.sleep(0.1)
        except RuntimeError as error:
            failures.append(str(error))
        finally:
            for name, process, log, stream in running:
                if process.poll() is None:
                    process.kill()
                    failures.append(f"{name} timed out")
                process.wait(timeout=5)
                stream.close()
                output = log.read_text(encoding="utf-8", errors="replace")
                print(f"[{name}]\n{output}")
                if process.returncode != 0 or f"PARK NET {name} PASS" not in output or BAD.search(output):
                    failures.append(f"{name} failed with exit code {process.returncode}")
    print("PARK MULTIPLAYER " + ("PASS" if not failures else "FAIL: " + "; ".join(failures)))
    return int(bool(failures))


if __name__ == "__main__":
    raise SystemExit(main())
