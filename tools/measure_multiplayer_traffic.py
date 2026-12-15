"""Measure host traffic with up to four players in the Forest Trail (separate ENet processes).

Phases: idle, moving, combat, then scope (the last client returns to the Settlement). For each phase the host's
ENet bytes and packets sent, and each client's received RPC counts by NetworkManager signal, are written as
JSON. This is a measurement, not a pass/fail regression: it fails only when the scenario itself cannot run.
"""
from __future__ import annotations

import argparse
import json
import socket
import subprocess
import time
from pathlib import Path

from development_environment import user_environment
from process_diagnostics import new_log_directory

ROOT = Path(__file__).resolve().parents[1]
SCENE = "res://tests/integration/multiplayer_traffic_probe.tscn"
MARKER = "TRAFFIC RESULT "
CHANNEL_SIGNALS = ("player_transform_snapshot_received", "enemy_snapshot_received", "player_combat_runtime_snapshot_received",
                   "player_runtime_snapshot_received", "player_attack_presented_received")


def free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as probe:
        probe.bind(("127.0.0.1", 0))
        return int(probe.getsockname()[1])


def summary(result: dict) -> list[str]:
    lines = []
    for phase, data in result["phases"].items():
        seconds = data["seconds"]
        received = {name: 0 for name in CHANNEL_SIGNALS}
        total = 0
        worlds = []
        for client in data["clients"].values():
            worlds.append(client["world"])
            for name, count in client["received"].items():
                total += count
                if name in received:
                    received[name] += count
        per_second = ", ".join(f"{name.removesuffix('_received')}={count / seconds:.1f}/s" for name, count in received.items())
        lines.append(f"{phase}: host {data['host_sent_bytes'] / seconds / 1024:.1f} KiB/s, {data['host_sent_packets'] / seconds:.1f} packets/s,"
                     f" moving transforms produced {data['moving_snapshots_produced'] / seconds:.1f}/s,"
                     f" enemies stationary {100 * data['enemy_samples_stationary_moving'][0] / max(1, sum(data['enemy_samples_stationary_moving'])):.0f}%;"
                     f" clients received {total / seconds:.1f} RPC/s ({per_second}); worlds={worlds}")
    lines.append(f"recipient list: {result['recipient_list_usec']:.2f} us per build")
    return lines


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default="godot")
    parser.add_argument("--players", type=int, choices=(2, 3, 4), default=4)
    parser.add_argument("--phase-seconds", type=float, default=5.0)
    parser.add_argument("--timeout", type=float, default=120.0)
    parser.add_argument("--output", type=Path, help="write the JSON result here")
    args = parser.parse_args()
    port = free_port()
    common = [args.godot, "--headless", "--path", str(ROOT), SCENE, "--",
              f"--port={port}", f"--players={args.players}", f"--phase-seconds={args.phase_seconds}"]
    directory = Path(new_log_directory("return_to_cage_traffic_"))
    print(f"TRAFFIC LOGS {directory}", flush=True)
    processes = []
    try:
        for index in range(args.players):
            name = "host" if index == 0 else f"client-{index}"
            log = (directory / f"{name}.log").open("wb")
            process = subprocess.Popen(
                common + [f"--role={'host' if index == 0 else 'client'}", f"--index={index}",
                          f"--local-profile-path={directory / f'{name}-profile.json'}"],
                env=user_environment(directory / name), stdout=log, stderr=subprocess.STDOUT)
            processes.append((name, process, directory / f"{name}.log", log))
            if index == 0:
                deadline = time.monotonic() + 15
                while "TRAFFIC HOST LISTENING" not in (directory / "host.log").read_text(encoding="utf-8", errors="replace"):
                    if process.poll() is not None or time.monotonic() > deadline:
                        raise RuntimeError("host did not start listening")
                    time.sleep(0.05)
        deadline = time.monotonic() + args.timeout
        while time.monotonic() < deadline and any(p.poll() is None for _, p, _, _ in processes):
            if any(p.poll() not in (None, 0) for _, p, _, _ in processes):
                break
            time.sleep(0.1)
        result = None
        for name, process, path, log in processes:
            if process.poll() is None:
                process.kill()
            process.wait(timeout=5)
            log.close()
            output = path.read_text(encoding="utf-8", errors="replace")
            print(f"TRAFFIC EXIT {name} code={process.returncode} pass={'TRAFFIC PROBE PASS' in output}")
            for line in output.splitlines():
                if line.startswith(MARKER):
                    result = json.loads(line[len(MARKER):])
        if result is None:
            print((directory / "host.log").read_text(encoding="utf-8", errors="replace"))
            return 1
        if args.output:
            args.output.parent.mkdir(parents=True, exist_ok=True)
            args.output.write_text(json.dumps(result, indent=2), encoding="utf-8")
        for line in summary(result):
            print(line)
        return 0
    finally:
        for _, process, _, log in processes:
            if process.poll() is None:
                process.kill()
                process.wait(timeout=5)
            if not log.closed:
                log.close()


if __name__ == "__main__":
    raise SystemExit(main())
