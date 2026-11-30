"""Real operating-system input against a rendered game process (Windows only).

The lifecycle probe presses keys with ``Input.parse_input_event`` and clicks with ``Viewport.push_input``:
events that start inside the engine. This check sends the same things from outside, through the Windows input
queue (``SendInput``), to tell a defect of the synthetic path from one a player would also meet:

  1. a real D key press moves the player (the action is pressed by something that is not the probe);
  2. the game loses the foreground while the key is still physically down: the engine releases the action
     and the player stops (this is the engine's behaviour for every application focus loss);
  3. the game regains the foreground with the key still down: it does not start moving by itself;
  4. a real mouse click on an inventory tab button switches the tab.

It needs the desktop: the keys and the click go to whatever window is in front, so every send is preceded
by a check that the game's own window is the foreground window. If it cannot be brought to the front the
check ends as NOT_EVALUATED (exit 3) without sending anything.
"""
from __future__ import annotations

import argparse
import ctypes
from ctypes import wintypes
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time

from test_session_recovery import LifecycleChecks, input_verdict

NOT_EVALUATED = 3
INPUT_KEYBOARD, INPUT_MOUSE = 1, 0
KEYEVENTF_KEYUP, KEYEVENTF_SCANCODE = 0x0002, 0x0008
MOUSEEVENTF_LEFTDOWN, MOUSEEVENTF_LEFTUP = 0x0002, 0x0004
SCAN_D = 0x20


class NotEvaluated(RuntimeError):
    pass


if sys.platform == "win32":
    user32 = ctypes.WinDLL("user32", use_last_error=True)
    kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)

    class KEYBDINPUT(ctypes.Structure):
        _fields_ = [("wVk", wintypes.WORD), ("wScan", wintypes.WORD), ("dwFlags", wintypes.DWORD),
                    ("time", wintypes.DWORD), ("dwExtraInfo", ctypes.c_size_t)]

    class MOUSEINPUT(ctypes.Structure):
        _fields_ = [("dx", wintypes.LONG), ("dy", wintypes.LONG), ("mouseData", wintypes.DWORD),
                    ("dwFlags", wintypes.DWORD), ("time", wintypes.DWORD), ("dwExtraInfo", ctypes.c_size_t)]

    class _UNION(ctypes.Union):
        _fields_ = [("ki", KEYBDINPUT), ("mi", MOUSEINPUT)]

    class INPUT(ctypes.Structure):
        _fields_ = [("type", wintypes.DWORD), ("union", _UNION)]

    user32.SendInput.argtypes = [wintypes.UINT, ctypes.POINTER(INPUT), ctypes.c_int]
    user32.SendInput.restype = wintypes.UINT
    user32.GetForegroundWindow.restype = wintypes.HWND
    user32.GetShellWindow.restype = wintypes.HWND
    user32.GetWindowThreadProcessId.argtypes = [wintypes.HWND, ctypes.POINTER(wintypes.DWORD)]
    user32.SetForegroundWindow.argtypes = [wintypes.HWND]
    user32.IsWindowVisible.argtypes = [wintypes.HWND]


def window_pid(window) -> int:
    pid = wintypes.DWORD(0)
    user32.GetWindowThreadProcessId(window, ctypes.byref(pid))
    return int(pid.value)


def foreground_pid() -> int:
    window = user32.GetForegroundWindow()
    return window_pid(window) if window else 0


def top_window(pid: int):
    found = []
    callback_type = ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)

    def visit(window, _):
        if user32.IsWindowVisible(window) and window_pid(window) == pid:
            found.append(window)
        return True

    user32.EnumWindows(callback_type(visit), 0)
    return found[0] if found else None


def send(*events) -> None:
    array = (INPUT * len(events))(*events)
    if user32.SendInput(len(events), array, ctypes.sizeof(INPUT)) != len(events):
        raise RuntimeError(f"SendInput failed: winerror={ctypes.get_last_error()}")


def key(scan: int, down: bool):
    event = INPUT(type=INPUT_KEYBOARD)
    event.union.ki = KEYBDINPUT(0, scan, KEYEVENTF_SCANCODE | (0 if down else KEYEVENTF_KEYUP), 0, 0)
    return event


def mouse_button(down: bool):
    event = INPUT(type=INPUT_MOUSE)
    event.union.mi = MOUSEINPUT(0, 0, 0, MOUSEEVENTF_LEFTDOWN if down else MOUSEEVENTF_LEFTUP, 0, 0)
    return event


class OsInputCheck(LifecycleChecks):
    def game_pid(self) -> int:
        return self.roles["A"]["game_pid"]

    def to_front(self) -> None:
        """Bring the game to the foreground, or refuse to go on."""
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline:
            if foreground_pid() == self.game_pid():
                return
            self.call("A", "grab_focus")
            window = top_window(self.game_pid())
            if window:
                # Windows lets only the foreground thread hand the foreground over: join its input queue first.
                front = user32.GetForegroundWindow()
                front_thread = user32.GetWindowThreadProcessId(front, None) if front else 0
                own_thread = kernel32.GetCurrentThreadId()
                attached = bool(front_thread) and bool(user32.AttachThreadInput(own_thread, front_thread, True))
                user32.BringWindowToTop(window)
                user32.SetForegroundWindow(window)
                if attached:
                    user32.AttachThreadInput(own_thread, front_thread, False)
            time.sleep(0.2)
        raise NotEvaluated("the game window could not be brought to the foreground; nothing was sent to the desktop")

    def require_front(self) -> None:
        if foreground_pid() != self.game_pid():
            raise NotEvaluated("the game window lost the foreground before an input could be sent to it")

    def trace(self) -> list[dict]:
        return self.call("A", "noop")["input_trace"]

    def run_os_input(self) -> dict:
        report: dict = {}
        self.launch("A")
        self.call("A", "new_game")
        self.to_front()
        origin = self.call("A", "input_authority", axis=0)["input_sample"]
        key_is_down = False
        try:
            # 1. A real key press moves the player.
            self.require_front()
            send(key(SCAN_D, True))
            key_is_down = True
            moved = self.call("A", "input_authority", axis=1, from_x=origin["x"])["input_sample"]
            trace = self.trace()
            press = [event for event in trace if event["kind"] == "action_pressed" and event["action"] == "move_right"][-1]
            if press["by"] != "not the probe":
                raise RuntimeError(f"the press was attributed to a probe key event: {press}")
            report["os_key_moves_player"] = {"from_x": origin["x"], "x": moved["x"], "axes": moved["axes"], "pressed_by": press["by"]}

            # 2. The foreground goes elsewhere while the key is still down.
            user32.SetForegroundWindow(user32.GetShellWindow())
            deadline = time.monotonic() + 5
            while foreground_pid() == self.game_pid() and time.monotonic() < deadline:
                time.sleep(0.05)
            if foreground_pid() == self.game_pid():
                raise NotEvaluated("the foreground could not be moved away from the game window")
            stopped = self.call("A", "input_authority", axis=0)["input_sample"]
            verdict = input_verdict(self.trace(), "move_right")
            if verdict["class"] != "FIXTURE_FAIL" or "focus_out" not in verdict["reason"]:
                raise RuntimeError(f"the key was not released by the focus change: {verdict}")
            report["focus_loss_releases_held_key"] = {"x": stopped["x"], "velocity": stopped["velocity"], "trace": verdict["reason"]}
        finally:
            if key_is_down:
                send(key(SCAN_D, False))             # goes to whatever is in front; a lone key-up types nothing

        # 3. Back in front, nothing is held any more: the player stays where it stopped.
        self.to_front()
        time.sleep(0.5)
        resting = self.call("A", "input_authority", axis=0)["input_sample"]
        if abs(resting["x"] - stopped["x"]) > 0.5:
            raise RuntimeError(f"the player moved after focus returned without a new key press: {stopped['x']} -> {resting['x']}")
        report["no_resume_after_focus_returns"] = {"x": resting["x"]}

        # 4. A real mouse click on an inventory tab.
        target = self.call("A", "os_target", tab="quest")["os_target"]
        saved = wintypes.POINT()
        user32.GetCursorPos(ctypes.byref(saved))
        try:
            # The keyboard steps above are evaluated whatever happens here: a desktop in use can take the
            # foreground back at any moment, and then no click is sent.
            self.to_front()
            user32.SetCursorPos(int(target["screen_x"]), int(target["screen_y"]))
            time.sleep(0.3)
            self.require_front()
            where = wintypes.POINT()
            user32.GetCursorPos(ctypes.byref(where))
            if (where.x, where.y) != (int(target["screen_x"]), int(target["screen_y"])):
                raise NotEvaluated(f"the real cursor was moved away from the target before the click ({where.x}, {where.y})")
            send(mouse_button(True))
            time.sleep(0.08)
            send(mouse_button(False))
            report["os_mouse_click_switches_tab"] = self.call("A", "os_expect_tab", tab="quest")["os_target"]
        except NotEvaluated as error:
            report["os_mouse_click_switches_tab"] = {"result": "NOT_EVALUATED", "reason": str(error)}
        finally:
            user32.SetCursorPos(saved.x, saved.y)
        self.call("A", "quit")
        code = self.roles["A"]["process"].wait(timeout=15)
        self.roles["A"]["log_file"].close()
        if code:
            raise RuntimeError(f"A exit={code}")
        return report


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--godot", default=os.environ.get("GODOT", "godot"))
    parser.add_argument("--exe", type=Path)
    parser.add_argument("--artifacts", type=Path)
    args = parser.parse_args()
    if sys.platform != "win32":
        print("OS INPUT NOT_EVALUATED: this check sends Windows input")
        return NOT_EVALUATED
    artifacts = args.artifacts or Path(tempfile.mkdtemp(prefix="rtc_os_input_")) / "checks"
    checks = OsInputCheck(args.godot, args.exe, artifacts, True, None)
    checks.real_mouse = True                         # this check is about the real mouse
    try:
        report = checks.run_os_input()
        (checks.directory / "os_input.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
        print(json.dumps(report, indent=2))
        skipped = [name for name, entry in report.items() if isinstance(entry, dict) and entry.get("result") == "NOT_EVALUATED"]
        if skipped:
            print("OS INPUT NOT_EVALUATED:", ", ".join(skipped), "(the other steps passed)", flush=True)
            return NOT_EVALUATED
        print("OS INPUT PASS", flush=True)
        return 0
    except NotEvaluated as error:
        print("OS INPUT NOT_EVALUATED:", error, flush=True)
        return NOT_EVALUATED
    except (OSError, RuntimeError, subprocess.SubprocessError, KeyError, IndexError) as error:
        print("OS input check failed:", error, file=sys.stderr)
        return 1
    finally:
        checks.close()
        print("OS input artifacts:", checks.directory, flush=True)


if __name__ == "__main__":
    raise SystemExit(main())
