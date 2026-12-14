"""Play the shipped quests and achievements from a new game with real input, in an isolated profile.

Headless runs use --fixed-fps 60: the same 60 Hz simulation, faster than real time. --rendered plays in a
window in real time (about 13 minutes) and can save the screens.
"""
import argparse
from pathlib import Path
import sys
import tempfile

from check_project import ERRORS
from development_environment import user_environment
from process_diagnostics import run_logged

ROOT = Path(__file__).resolve().parents[1]
SCENE = "res://tests/integration/production_playthrough_probe.tscn"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", required=True)
    parser.add_argument("--rendered", action="store_true")
    parser.add_argument("--rendering-method", choices=("gl_compatibility", "forward_plus"), default="gl_compatibility")
    parser.add_argument("--fast", action="store_true", help="rendered run at fixed 60 fps instead of real time")
    parser.add_argument("--shots", type=Path, help="directory for the screens of a rendered run")
    args = parser.parse_args()
    if args.shots and not args.rendered:
        parser.error("--shots needs --rendered")
    command = [args.godot, "--path", str(ROOT)]
    command += ["--rendering-method", args.rendering_method, "--audio-driver", "Dummy"] if args.rendered else ["--headless"]
    if args.fast or not args.rendered:
        command += ["--fixed-fps", "60"]
    command.append(SCENE)
    if args.shots:
        command += ["--", "--shots", str(args.shots.resolve())]
    with tempfile.TemporaryDirectory(prefix="rtc-playthrough-") as profile:
        result = run_logged(command, cwd=ROOT, env=user_environment(Path(profile)), timeout=1800)
    output = result.stdout + result.stderr
    for line in output.splitlines():
        if "PLAYTHROUGH" in line or ERRORS.search(line):
            print(line)
    passed = result.returncode == 0 and "PRODUCTION PLAYTHROUGH PASS" in output and not ERRORS.search(output)
    print(f"RESULT {'PASS' if passed else 'FAIL'} exit={result.returncode}")
    return int(not passed)


if __name__ == "__main__":
    sys.exit(main())
