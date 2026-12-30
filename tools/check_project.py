"""Validate the 3D park without using the player's settings or save directory."""
import argparse
from pathlib import Path
import subprocess
import sys
import tempfile

from test_park3d_multiplayer import BAD, ROOT, user_environment


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default="godot")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="rtc-park-") as directory:
        env = user_environment(Path(directory))
        for options, marker in [
            (["--import"], ""),
            (["--quit-after", "10"], ""),
            (["--quit-after", "120", "res://tests/test_runner.tscn"], "PARK UNIT PASS"),
            (["--fixed-fps", "60", "--quit-after", "10000", "res://tests/park3d_smoke.tscn"], "PARK SMOKE PASS"),
        ]:
            run = subprocess.run(
                [args.godot, "--headless", *options], cwd=ROOT, env=env,
                stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=240,
                encoding="utf-8", errors="replace",
            )
            print(run.stdout, flush=True)
            if run.returncode or BAD.search(run.stdout) or marker not in run.stdout:
                raise SystemExit(f"Godot validation failed at {options}")
        subprocess.run(
            [sys.executable, "tools/test_park3d_multiplayer.py", "--godot", args.godot, "--players", "4"],
            cwd=ROOT, env=env, check=True, timeout=240,
        )


if __name__ == "__main__":
    main()
