"""Run the quest GUI against 2–4 independent local Windows ENet peers."""
import argparse
from pathlib import Path
import socket
import subprocess
import tempfile
import time

from development_environment import user_environment
from process_diagnostics import engine_error
from traversal_process import ProcessScope

ROOT = Path(__file__).resolve().parents[1]
SCENE = "res://tests/integration/quest_gui_enet_probe.tscn"
PRODUCTION_SCENE = "res://tests/integration/production_quest_enet_probe.tscn"
HOST_CHANGE_SCENE = "res://tests/integration/quest_gui_host_change_probe.tscn"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", required=True)
    parser.add_argument("--players", type=int, choices=(2, 3, 4), required=True)
    parser.add_argument("--rendered", action="store_true")
    parser.add_argument("--rendering-method", choices=("gl_compatibility", "forward_plus"), default="gl_compatibility")
    parser.add_argument("--host-change", action="store_true",
                        help="replace the host twice instead (a new session, then a restored save); needs 3 players")
    parser.add_argument("--production", action="store_true",
                        help="play the shipped quests instead of fixtures: real expeditions, fights and command races")
    parser.add_argument("--artifacts", type=Path, help="keep the peer logs and sentinels here")
    args = parser.parse_args()
    if args.host_change and args.players != 3:
        parser.error("--host-change runs with --players 3")
    if args.artifacts:
        args.artifacts.mkdir(parents=True, exist_ok=True)
    directory = Path(tempfile.mkdtemp(prefix="rtc-quest-gui-enet-", dir=args.artifacts and args.artifacts.resolve()))
    print(f"EVIDENCE {directory}", flush=True)
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
    scene = HOST_CHANGE_SCENE if args.host_change else PRODUCTION_SCENE if args.production else SCENE
    processes = []
    scope = ProcessScope()

    def start(index: int) -> None:
        mode = ["--rendering-method", args.rendering_method, "--audio-driver", "Dummy"] if args.rendered else ["--headless"]
        command = [args.godot, "--path", str(ROOT), *mode, scene, "--",
                   str(directory), str(index), str(args.players), str(port)]
        log = directory / f"peer-{index}.log"
        with log.open("wb") as stream:
            process = subprocess.Popen(command, stdout=stream, stderr=subprocess.STDOUT,
                                       env=user_environment(directory / f"profile-{index}"))
        processes.append((index, process, log))
        scope.attach(process)
        print(f"START peer={index} pid={process.pid}", flush=True)

    try:
        start(0)
        deadline = time.monotonic() + 25
        ready = directory / ("p1-host" if args.host_change else "host")
        while not ready.exists() and processes[0][1].poll() is None and time.monotonic() < deadline:
            time.sleep(0.05)
        if not ready.exists():
            print(processes[0][2].read_text(encoding="utf-8", errors="replace"))
            print("Host did not publish readiness", flush=True)
            return 1
        for index in range(1, args.players):
            start(index)
        # Includes one remote expedition round trip (two world loads) before reconnect.
        deadline = time.monotonic() + (300 if args.production else 120)
        while any(process.poll() is None for _, process, _ in processes) and time.monotonic() < deadline:
            time.sleep(0.05)
        failed = False
        for index, process, log in processes:
            if process.poll() is None:
                process.kill()
                process.wait(timeout=5)
                print(f"TIMEOUT peer={index}")
                failed = True
            output = log.read_text(encoding="utf-8", errors="replace")
            print(output)
            marker = f"QUEST GUI ENET PASS role={index}" in output
            if process.returncode == 0xC0000005 and marker and not engine_error(output):
                print(f"KNOWN_ENGINE_CRASH peer={index} code={process.returncode}")
            print(f"EXIT peer={index} code={process.returncode} marker={marker}")
            failed |= process.returncode != 0 or not marker or engine_error(output)
        return int(failed or scope.active_processes() not in (None, 0))
    finally:
        for _, process, _ in processes:
            if process.poll() is None:
                process.kill()
                process.wait(timeout=5)
        scope.close()


if __name__ == "__main__":
    raise SystemExit(main())
