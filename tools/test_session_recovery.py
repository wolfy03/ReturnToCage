"""Repeat GUI/session/world transitions in unchanged Editor or release processes."""
from __future__ import annotations

import argparse
import json
import os
import re
from pathlib import Path
from types import SimpleNamespace
import subprocess
import sys
import tempfile
import time

import loopback_policy
from test_multiplayer_roster import Probe as RosterController, publish_command
from test_windows_export import ERRORS

ROOT = Path(__file__).resolve().parents[1]

# A buff's remaining time and the Host's tick counter are read in the same frame, but the buff is
# advanced once per rendered frame and the counter once per physics tick: they can be a frame apart.
BUFF_CLOCK_TOLERANCE_SECONDS = 0.5
INJECTIONS = ("buff-delay", "stall-observer", "hold-result", "hold-item", "max-fps", "focus-out", "steal-focus",
              "click-interrupt", "real-cursor", "real-mouse", "loop-x", "rest-only", "delivery-seconds", "delivery-stall", "overlap")


class RealCursor:
    """Reproduction aid (Windows): keep the desktop's real cursor moving over a game window for a while."""

    def __init__(self, pid: int, seconds: float) -> None:
        import ctypes
        from ctypes import wintypes
        import threading
        self.user32 = ctypes.WinDLL("user32")
        self.wintypes, self.ctypes = wintypes, ctypes
        self.pid, self.until = pid, time.monotonic() + seconds
        self.moves = 0
        self.saved = wintypes.POINT()
        self.user32.GetCursorPos(ctypes.byref(self.saved))
        self.thread = threading.Thread(target=self.run, daemon=True)
        self.thread.start()

    def window_rect(self):
        found = []
        owner = self.wintypes.DWORD(0)

        def visit(window, _):
            self.user32.GetWindowThreadProcessId(window, self.ctypes.byref(owner))
            if owner.value == self.pid and self.user32.IsWindowVisible(window):
                found.append(window)
            return True

        self.user32.EnumWindows(self.ctypes.WINFUNCTYPE(self.wintypes.BOOL, self.wintypes.HWND, self.wintypes.LPARAM)(visit), 0)
        if not found:
            return None
        rect = self.wintypes.RECT()
        self.user32.GetWindowRect(found[0], self.ctypes.byref(rect))
        return rect

    def run(self) -> None:
        while time.monotonic() < self.until:
            rect = self.window_rect()
            if rect is not None:
                # In and out of the window's left edge: enter, motion and exit events for that window.
                inside = self.moves % 2 == 0
                self.user32.SetCursorPos(rect.left + (120 if inside else -40) + self.moves % 7, (rect.top + rect.bottom) // 2)
                self.moves += 1
            time.sleep(0.03)
        self.user32.SetCursorPos(self.saved.x, self.saved.y)

    def finish(self) -> int:
        self.until = 0.0
        self.thread.join(timeout=5)
        return self.moves
FOCUS_KINDS = ("application_focus_out", "window_focus_out")
MOVE_SECONDS = 0.6            # how long the probe's "move" holds its key (session_recovery_probe.gd)
# On loopback nothing is lost on the wire: what does not arrive was dropped by the transport's own throttle.
# A window that stalls loses the packets of the stall itself (the newest snapshot replaces older ones, and a
# stalled process sends nothing), so the bar is not 100%.
UNRELIABLE_DELIVERY_MINIMUM = 0.6


def input_verdict(trace: list[dict], action: str) -> dict:
    """Why a key the probe pressed did not move its player, from the pressing process's own trace.

    ``trace`` is that process's ``input_trace``; ``action`` is ``move_left`` or ``move_right``. The answer
    names a class and the evidence for it. It is ``FIXTURE_FAIL`` only when the trace shows the key was
    taken away by something outside the game's input handling; anything it cannot show stays ``UNKNOWN``,
    and a key that stayed pressed while the player did not move is ``FUNCTIONAL_FAIL``.
    """
    direction = 1.0 if action == "move_right" else -1.0
    presses = [index for index, event in enumerate(trace)
               if event.get("kind") == "action_pressed" and event.get("action") == action]
    if not presses:
        return {"class": "UNKNOWN", "reason": f"the trace has no {action} press: the key event never became a pressed action"}
    press = presses[-1]
    later = trace[press + 1:]
    release = next((event for event in later if event.get("kind") == "action_released" and event.get("action") == action), None)
    if release is not None:
        held = release["unix"] - trace[press]["unix"]
        if release.get("by") != "not the probe":
            return {"class": "UNKNOWN", "reason": f"{action} was released by the probe's own key event {release.get('by')} "
                                                  f"{held:.2f} s after the press"}
        focus = next((event for event in later if event.get("kind") in FOCUS_KINDS
                      and event["unix"] <= release["unix"] + 0.1), None)
        if focus is not None:
            return {"class": "FIXTURE_FAIL", "reason":
                    f"{action} was released {held:.2f} s after the press without a key-up: the process received "
                    f"{focus['kind']} {release['unix'] - focus['unix']:.3f} s earlier, and the engine releases every "
                    f"pressed key and action when the application loses focus"}
        return {"class": "UNKNOWN", "reason": f"{action} was released {held:.2f} s after the press with neither a probe key-up "
                                              f"nor a focus change in the trace"}
    sent = [event for event in later if event.get("kind") == "sent_axis"]
    last = sent[-1] if sent else next((event for event in reversed(trace[:press + 1]) if event.get("kind") == "sent_axis"), None)
    if last is not None and last.get("axis", 0.0) * direction > 0.5:
        return {"class": "FUNCTIONAL_FAIL", "reason": f"{action} stayed pressed and this client sent axis {last['axis']} from move "
                                                      f"sequence {last['move_sequence']} on; the Host did not turn it into movement"}
    blocked = trace[press].get("gameplay_blocked")
    return {"class": "FUNCTIONAL_FAIL", "reason": f"{action} stayed pressed but this client's actor never took the axis "
                                                  f"(last sent axis {last.get('axis') if last else None}; gameplay_blocked at the "
                                                  f"press: {blocked})"}


def publication_state(folder: Path) -> dict:
    """The OS side of a result that was not published: what is on disk and whether it can be opened."""
    state: dict = {}
    for name in ("result.json", "result.json.tmp", "result.json.publication_failure.json"):
        path = folder / name
        entry: dict = {"exists": path.exists()}
        if path.exists():
            entry["bytes"] = path.stat().st_size
            try:
                data = json.loads(path.read_text(encoding="utf-8"))
                entry["valid_json"] = True
                entry["sequence"] = data.get("sequence")
                if name.endswith("publication_failure.json"):
                    entry["report"] = data
            except (OSError, ValueError) as error:
                entry["valid_json"] = False
                entry["read_error"] = repr(error)
            try:
                with path.open("r+b"):
                    entry["open_read_write"] = "ok"
            except OSError as error:
                entry["open_read_write"] = f"errno={error.errno} winerror={getattr(error, 'winerror', None)} {error.strerror}"
        state[name] = entry
    return state


def blocked_tick_problem(before: dict, after: dict) -> str:
    """Why two authoritative samples of one player do *not* show a simulation that kept running.

    Returns "" when they do. ``before`` and ``after`` are ``input_sample`` dictionaries taken while that
    player's own UI blocked its input. Each quantity is judged by what it can show:

    - snapshots: the sequence must have advanced.
    - hunger, thirst: must have gone down - unless the value was already at its minimum, which says
      nothing either way and is reported as such instead of being read as "stopped".
    - the buff: its remaining time must have gone down by the *game time* that passed on the Host. A
      buff that is gone is fine exactly when more game time passed than it had left (it ran out); gone
      earlier than that, or unchanged, or draining at another rate, is a failure.

    Game time is the Host's physics tick counter, not its wall clock. The engine limits how much time one
    long frame may advance (``max_physics_steps_per_frame``), so on a starved machine game time runs
    slower than the wall clock - for the buff, for survival and for physics alike. Run 46112525461
    measured it: 22.19 s on the wall, 1002 ticks (16.70 s), and the buff had lost exactly 16.70 s.
    """
    for key in ("actor_instance", "world", "world_revision", "player_id"):
        if before.get(key) != after.get(key):
            return f"the two samples are not of the same actor in the same world ({key}: {before.get(key)} -> {after.get(key)})"
    if not after["snapshot"] > before["snapshot"]:
        return f"no transform snapshot was produced (sequence {before['snapshot']} -> {after['snapshot']})"
    for need in ("hunger", "thirst"):
        if before[need] <= 0.0:
            return f"{need} was already at its minimum; this window cannot show whether survival ticks ran"
        if not after[need] < before[need]:
            return f"{need} did not go down ({before[need]} -> {after[need]}): survival ticks stopped"
    if any(key not in sample for sample in (before, after) for key in ("physics_tick", "physics_hz")):
        return "the samples carry no Host clock, so a buff that ran out cannot be told from one that vanished"
    elapsed = (after["physics_tick"] - before["physics_tick"]) / float(after["physics_hz"])
    if elapsed <= 0.0:
        return f"the Host's physics did not advance ({before['physics_tick']} -> {after['physics_tick']})"
    had, has = before["quick_paws"], after["quick_paws"]
    if had <= 0.0:
        return "the buff was not active at the first sample; this window cannot show whether its time ran"
    if has < 0.0:                                     # the effect is gone
        if elapsed + BUFF_CLOCK_TOLERANCE_SECONDS >= had:
            return ""                                 # it ran out: {had} s were left and {elapsed} s passed
        return f"the buff disappeared with {had:.2f} s left after only {elapsed:.2f} s of game time"
    if not 0.0 < has < had:
        return f"the buff's time did not go down ({had} -> {has} in {elapsed:.2f} s of game time): buff ticks stopped"
    drained = had - has
    if abs(drained - elapsed) > BUFF_CLOCK_TOLERANCE_SECONDS:
        return f"the buff lost {drained:.2f} s while {elapsed:.2f} s of game time passed on the Host"
    return ""


class LifecycleChecks(RosterController):
    def __init__(self, godot: str, executable: Path | None, artifacts: Path,
                 rendered: bool = False, rendering_method: str | None = None,
                 address: str = loopback_policy.IPV4_LOOPBACK, ipv6_mode: str = "auto",
                 inject: dict[str, float] | None = None) -> None:
        super().__init__(SimpleNamespace(godot=godot, artifacts=artifacts, rendered=rendered))
        self.loopback = loopback_policy.resolve(address, ipv6_mode)
        print("LOOPBACK", self.loopback.describe(), flush=True)
        self.executable = executable.resolve() if executable else None
        self.rendering_method = rendering_method
        self.worlds: dict[str, str] = {}
        self.active_step: dict = {}
        # Reproduction aids (``--inject``). None of them changes what is asserted.
        self.inject = dict(inject or {})
        self.moving: dict | None = None
        self.jump_baseline: int | None = None
        self.real_mouse = False                      # tools/test_os_input.py sends real mouse input
        self.max_fps = int(self.inject.pop("max-fps", 0))
        self.tick_checks: list[dict] = []

    def launch(self, role: str) -> None:
        if role in self.roles:
            raise RuntimeError("A lifecycle role must never restart its process")
        folder = self.directory / role
        folder.mkdir()
        env = os.environ.copy()
        env.update(APPDATA=str(folder / "appdata"), XDG_DATA_HOME=str(folder / "xdg"),
                   RTC_TEST_USER_ROOT=str(folder))
        command = [str(self.executable)] if self.executable else [self.args.godot, "--path", str(ROOT)]
        if not self.args.rendered:
            command.append("--headless")
        elif self.rendering_method:
            command += ["--rendering-method", self.rendering_method]
        if self.max_fps:
            command += ["--max-fps", str(self.max_fps)]   # reproduction aid: a slow-rendering machine
        if os.environ.get("RTC_VALIDATION_AUDIO_DRIVER"):
            command += ["--audio-driver", os.environ["RTC_VALIDATION_AUDIO_DRIVER"]]
        extra = ["--real-mouse"] if self.inject.get("real-mouse") or self.real_mouse else []
        command += ["--log-file", str(folder / "engine.log"), "--", "--export-validation=lifecycle", *extra,
                    f"--export-result={folder / 'bootstrap.json'}",
                    f"--role={role}", f"--port={self.port}",
                    f"--command={folder / 'command.json'}", f"--result={folder / 'result.json'}"]
        capture = (folder / "process.log").open("wb")
        startup = None
        if sys.platform == "win32":
            startup = subprocess.STARTUPINFO()
            startup.dwFlags |= subprocess.STARTF_USESHOWWINDOW
            startup.wShowWindow = subprocess.SW_HIDE
        process = subprocess.Popen(command, cwd=folder, env=env, stdout=capture,
                                   stderr=subprocess.STDOUT, startupinfo=startup)
        self.roles[role] = {"process": process, "folder": folder, "log_file": capture, "sequence": 0}
        data = self.wait(role, 0, "ready")
        context = data["export_context"]
        if not context.get("content_valid") or "default_game_start" not in context["content_ids"] or not context["difficulty_ids"]:
            raise RuntimeError("Lifecycle process did not validate all mandatory content")
        if self.executable and (context["editor"] or context["debug"]):
            raise RuntimeError("Lifecycle verification requires the actual release EXE")
        if self.args.rendered and data["display_server"] == "headless":
            raise RuntimeError("GUI lifecycle verification ran headless")
        self.roles[role].update(player_id=data["profile_id"], game_pid=data["process_id"],
                                initial_frames=data.get("rendered_frames", 0))
        if len({item["player_id"] for item in self.roles.values()}) != len(self.roles):
            raise RuntimeError("Lifecycle test roles share a persistent identity")

    def call(self, role: str, action: str, **values) -> dict:
        self.active_step = {"role": role, "action": action, **values}
        data = super().call(role, action, **values)
        if data["process_id"] != self.roles[role]["game_pid"]:
            raise RuntimeError("Game process changed during the lifecycle sequence")
        if self.args.rendered and action == "assert_motion" and data.get("rendered_frames", 0) <= self.roles[role]["initial_frames"]:
            raise RuntimeError("Movement/animation checks did not advance GUI rendering frames")
        return data

    def hold_result(self, role: str, seconds: float) -> None:
        """Reproduction aid: keep ``result.json`` open the way a reader or a scanner would. That used to stop
        the next publication (it replaced this file); results now have their own names and it does not."""
        with (self.roles[role]["folder"] / "result.json").open("rb"):
            time.sleep(seconds)

    def hold_item_reply(self, role: str, **values) -> dict:
        """``role`` uses an item and the Host's reply is held where it arrives (the request stays pending)."""
        data = self.call(role, "item_ui", hold_response=True, **values)
        if self.inject.get("hold-item"):
            time.sleep(self.inject["hold-item"])      # a slow runner: the reply stays held this long
        return data

    def check(self, label: str) -> None:
        for role, world in self.worlds.items():
            expected = [self.roles[r]["player_id"] for r, w in self.worlds.items() if w == world]
            self.call(role, "inspect", expected=expected, world=world, label=label)

    def movement(self, role: str, *, left: bool = False) -> None:
        observers = [r for r, w in self.worlds.items() if w == self.worlds.get(role)] if role in self.worlds else [role]
        for observer in observers:
            self.call(observer, "watch", player=self.roles[role]["player_id"], left=left)
        if self.inject.get("stall-observer"):
            # A starved observer: it runs no frame while the other player moves.
            for observer in observers:
                if observer != role:
                    self.call(observer, "stall", msec=int(self.inject["stall-observer"]))
        self.call(role, "move", left=left)
        for observer in observers:
            self.call(observer, "assert_motion")

    def authority_input(self, role: str, axis: int = 0, **requirements) -> dict:
        player = self.roles[role]["player_id"]
        return self.call("A", "input_authority", player=player, axis=axis, **requirements)["input_sample"]

    def input_windows(self, role: str, *, bag: bool = False, gear: bool = False, escape: bool = False) -> None:
        self.call(role, "input_windows", bag=bag, gear=gear, escape=escape)

    def input_key(self, role: str, key: str, pressed: bool | None = None, **values) -> None:
        if pressed is not None:
            values["pressed"] = pressed
        self.call(role, "input_key", key=key, **values)

    def start_input_movement(self, role: str, *, left: bool = False) -> dict:
        origin = self.authority_input(role)
        self.input_key(role, "left" if left else "right", True)
        self.moving = {"role": role, "action": "move_left" if left else "move_right"}
        if self.inject.get("focus-out") and role == "D":
            self.call(role, "app_focus_out")          # what the engine is told when another app takes the foreground
        if self.inject.get("steal-focus") and role == "D":
            self.call("A", "grab_focus")              # another window really takes the foreground
        sample = self.authority_input(role, -1 if left else 1, after=origin["sequence"], from_x=origin["x"])
        self.moving = None
        return sample

    def verify_input_isolation(self, *, third: bool) -> None:
        self.input_windows("B")
        self.input_windows("A", gear=True)
        for role, position in (("A", 1100), ("B", 800), ("D", 180)):
            if role in self.worlds:
                self.call("A", "input_place", player=self.roles[role]["player_id"], x=position,
                          effect=role == "B" and third)
        self.input_key("A", "left", True)
        host_blocked = self.authority_input("A")
        moving = self.start_input_movement("B")
        self.authority_input("A", after=host_blocked["sequence"])
        if third:
            self.start_input_movement("D")
            self.input_key("D", "right", False)
            self.authority_input("D")
        self.input_key("A", "left", False)

        self.input_windows("B", bag=True)
        if third:
            # The buff's clock starts here, next to the sample it is compared with, instead of
            # several steps earlier: how long those steps take is the runner's business.
            self.call("A", "input_effect", player=self.roles["B"]["player_id"])
        neutral = self.authority_input("B", after=moving["sequence"])
        self.call("B", "input_blocked_edges")
        self.input_windows("A", escape=True)
        self.start_input_movement("A")
        self.input_key("A", "right", False)
        self.authority_input("A")
        if third:
            self.call("A", "input_place", player=self.roles["D"]["player_id"], x=670)
            self.start_input_movement("D", left=True)
            self.input_key("D", "left", False)
            self.authority_input("D")
            self.call("A", "item_seed", player=self.roles["B"]["player_id"], instance="input-isolation-vest")
            self.call("B", "item_ui", operation="equip")
            self.call("B", "input_storage")
            self.call("D", "slot_privacy")
            self.input_key("D", "interact", expect_interact=True)
            self.input_key("D", "attack")
            self.authority_input("D", attack=0, attack_executed=1, ready_action=True)
            self.input_key("D", "dodge")
            self.authority_input("D", dodge=0, dodge_executed=1, ready_action=True)

        self.input_windows("B", bag=True, gear=True)
        self.input_windows("B", gear=True)
        if third and self.inject.get("buff-delay"):
            time.sleep(self.inject["buff-delay"])     # a slow runner: the blocked window outlasts the buff
        still_neutral = self.authority_input("B", after=neutral["sequence"])
        if any(still_neutral[edge] != moving[edge] for edge in ("jump", "attack", "dodge")):
            raise RuntimeError("Blocked B reached an authoritative action receiver")
        if third:
            problem = blocked_tick_problem(neutral, still_neutral)
            self.tick_checks.append({"before": neutral, "after": still_neutral, "problem": problem})
            (self.directory / "tick_checks.json").write_text(json.dumps(self.tick_checks, indent=2), encoding="utf-8")
            if problem:
                raise RuntimeError("B's blocked UI stopped authority, survival, or buff ticks: " + problem)
        self.input_windows("B", escape=True)
        self.authority_input("B", after=still_neutral["sequence"])
        if third:
            self.jump_baseline = self.authority_input("B").get("jump_flags_received")
            self.input_key("B", "jump")
            self.authority_input("B", jump=still_neutral["jump"] + 1)
            self.jump_baseline = None
        self.input_key("B", "right", False)
        self.start_input_movement("B", left=True)
        self.input_key("B", "left", False)
        self.authority_input("B")
        if third:
            self.authority_input("B", ready_action=True)
            self.input_key("B", "attack")
            self.authority_input("B", attack=still_neutral["attack"] + 1, attack_executed=1, ready_action=True)
            self.input_key("B", "dodge")
            self.authority_input("B", dodge=still_neutral["dodge"] + 1, dodge_executed=1, ready_action=True)
        self.input_windows("A", bag=True, gear=True)
        self.input_windows("B", bag=True, gear=True)

    def verify_quest_privacy(self) -> None:
        """STEP 5-5: B talks to Milo; only B's window shows the result and B's records."""
        self.call("A", "input_place", player=self.roles["B"]["player_id"], x=300)
        self.call("B", "quest_talk")
        self.call("D", "quest_privacy")
        self.call("A", "quest_privacy")
        self.check("quest conversation privacy")

    def travel(self, role: str, action: str, **values) -> None:
        self.call("A", "place", player=self.roles[role]["player_id"], destination=action)
        self.call(role, action, **values)
        self.worlds[role] = "adventure:sewer_region" if action == "enter" else "settlement"
        self.check(role + " " + action)

    def _run_opening(self) -> None:
        """Only the first GUI steps of the sequence: a fresh process, its menu, the first bag and slot clicks."""
        self.launch("A")
        self.call("A", "new_game")
        self.call("A", "item_windows")
        self.call("A", "slot_ui")
        self._finish_processes()

    def _delivery(self, before: dict, after: dict, sender: str, receiver: str) -> dict:
        """How much of the unreliable traffic one role produced in a window the other applied.

        Transform snapshots: produced by the Host for a player, applied by the client that shows that player.
        Move commands: numbered by the client, accepted by the Host. Both are unreliable by design; what is
        measured is how much the transport let through."""
        a_peer = str(before["A"]["clock_peer"])
        b_peer = str(before["B"]["clock_peer"])
        produced = after["A"]["actors"][a_peer]["snapshots_produced"] - before["A"]["actors"][a_peer]["snapshots_produced"]
        applied = after["B"]["actors"][a_peer]["snapshots_applied"] - before["B"]["actors"][a_peer]["snapshots_applied"]
        sent = after["B"]["actors"][b_peer]["local_move_sequence"] - before["B"]["actors"][b_peer]["local_move_sequence"]
        accepted = after["A"]["actors"][b_peer]["move_commands_received"] - before["A"]["actors"][b_peer]["move_commands_received"]
        return {"snapshots_produced": produced, "snapshots_applied": applied,
                "snapshot_delivery": round(applied / produced, 3) if produced else None,
                "moves_sent": sent, "moves_accepted": accepted,
                "move_delivery": round(accepted / sent, 3) if sent else None,
                "host_throttle_for_client": after["A"]["peers"][b_peer]["throttle"],
                "client_throttle_for_host": after["B"]["peers"]["1"]["throttle"],
                "host_round_trip_msec": after["A"]["peers"][b_peer]["round_trip_msec"],
                "host_round_trip_variance": after["A"]["peers"][b_peer]["round_trip_variance"],
                "client_round_trip_msec": after["B"]["peers"]["1"]["round_trip_msec"],
                "sender_stalled": sender, "receiver": receiver}

    def _net_sample(self) -> dict:
        sample = {}
        for role in ("A", "B"):
            data = self.call(role, "net_stats")
            sample[role] = {**data["net_stats"], "clock_peer": data["peer_id"]}
        return sample

    def _run_unreliable_delivery(self, seconds: float, stall_msec: int) -> None:
        """A Host and a client; how much unreliable traffic arrives while one of them runs unevenly.

        A process that stalls for a moment acknowledges late, and the other side measures a round trip that
        jumps. ENet's packet throttle answers a rising round trip by dropping unreliable packets. This
        measures what gets through: steady, then with the Host stalling, then with the client stalling."""
        self.launch("A")
        self.call("A", "host")
        self.worlds["A"] = "settlement"
        self.launch("B")
        self.call("B", "join", address=self.loopback.primary)
        self.worlds["B"] = "settlement"
        self.check("unreliable delivery")
        report = []
        for phase, staller in (("steady", None), ("host stalls", "A"), ("client stalls", "B"), ("steady again", None)):
            before = self._net_sample()
            until = time.monotonic() + seconds
            while time.monotonic() < until:
                if staller:
                    self.call(staller, "stall", msec=stall_msec)
                    time.sleep(stall_msec / 1000.0 + 0.25)
                else:
                    time.sleep(0.25)
            after = self._net_sample()
            entry = {"phase": phase, **self._delivery(before, after, staller or "-", "B" if staller != "B" else "A")}
            report.append(entry)
            print("UNRELIABLE DELIVERY", json.dumps(entry), flush=True)
        (self.directory / "unreliable_delivery.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
        worst = min(value for entry in report for value in (entry["snapshot_delivery"], entry["move_delivery"]) if value is not None)
        self.call("A", "disconnect")
        self.worlds.clear()
        self.call("B", "check_menu")
        self._finish_processes()
        if worst < UNRELIABLE_DELIVERY_MINIMUM:
            raise RuntimeError(f"unreliable traffic was dropped: the worst window delivered {worst:.0%} "
                               f"(minimum {UNRELIABLE_DELIVERY_MINIMUM:.0%}); see unreliable_delivery.json")
        print(f"UNRELIABLE DELIVERY PASS (worst window {worst:.0%})", flush=True)

    def _run_action_loop(self, count: int) -> None:
        """A Host and one client; the client attacks and dodges ``count`` times, each checked on the Host as
        the full sequence checks it (executed once, then idle, grounded and at rest)."""
        self.launch("A")
        self.call("A", "host")
        self.worlds["A"] = "settlement"
        self.launch("B")
        self.call("B", "join", address=self.loopback.primary)
        self.worlds["B"] = "settlement"
        self.check("action loop")
        self.call("A", "input_place", player=self.roles["B"]["player_id"], x=int(self.inject.get("loop-x", 700)))
        if self.inject.get("overlap"):
            # Reproduction aid: the Host's own player is put this many pixels from the client's.
            self.call("A", "input_place", player=self.roles["A"]["player_id"],
                      x=int(self.inject.get("loop-x", 700)) + int(self.inject["overlap"]))
        base = self.authority_input("B")
        if self.inject.get("rest-only"):
            # Reproduction aid: the client only stands where it was placed; each check is the usual "at rest".
            for _ in range(count):
                self.authority_input("B")
                time.sleep(0.5)
            count = 0
        for index in range(count):
            self.authority_input("B", ready_action=True)
            self.input_key("B", "attack")
            self.authority_input("B", attack=base["attack"] + 1 + index, attack_executed=index + 1, ready_action=True)
            self.input_key("B", "dodge")
            self.authority_input("B", dodge=base["dodge"] + 1 + index, dodge_executed=index + 1, ready_action=True)
            if index % 2:
                self.call("A", "input_place", player=self.roles["B"]["player_id"], x=int(self.inject.get("loop-x", 700)))
            time.sleep(1.2)                          # stamina for the next pair
        self.call("A", "disconnect")
        self.worlds.clear()
        self.call("B", "check_menu")
        self._finish_processes()

    def run(self, world_drop_only: bool = False, opening_only: bool = False, action_loop: int = 0,
            unreliable_delivery: bool = False) -> None:
        try:
            if unreliable_delivery:
                self._run_unreliable_delivery(float(self.inject.get("delivery-seconds", 8)), int(self.inject.get("delivery-stall", 250)))
            elif action_loop:
                self._run_action_loop(action_loop)
            elif opening_only:
                self._run_opening()
            elif world_drop_only:
                self._run_world_drop()
            else:
                self._run_sequence()
        except (OSError, RuntimeError, subprocess.SubprocessError) as error:
            failed_step = dict(self.active_step)
            self.flush_steps()
            states = {}
            for role, item in self.roles.items():
                if not item["log_file"].closed:
                    item["log_file"].flush()
                # A role's last report: its failure file if it left one, else what the controller last read.
                failed = sorted(item["folder"].glob("result.*.fail.json"))
                try:
                    states[role] = json.loads(failed[-1].read_text(encoding="utf-8")) if failed else dict(item["last_result"])
                except (OSError, ValueError, KeyError):
                    states[role] = {"exit": item["process"].poll()}
            failure = {"failed_step": failed_step, "error": str(error)[:2000], "last_reports": states,
                       "exit_codes": {role: item["process"].poll() for role, item in self.roles.items()},
                       "publication": {role: publication_state(item["folder"]) for role, item in self.roles.items()}}
            # last_reports are each role's last answer, not its state now. Ask the roles that are still
            # running once more, so the traces cover the moment of the failure too.
            final = {}
            for role, item in self.roles.items():
                if item["process"].poll() is None and states[role].get("status") != "fail":
                    try:
                        final[role] = super().call(role, "net_stats")   # the usual report plus the transport's own numbers
                    except (OSError, RuntimeError, subprocess.SubprocessError) as late:
                        final[role] = {"unavailable": str(late)[:300]}
            failure["reports_after_failure"] = final
            verdict = self.classify_failure(failed_step, str(error), final, failure["publication"])
            failure["verdict"] = verdict
            print(f"LIFECYCLE FAILURE CLASS: {verdict['class']} - {verdict['reason']}", flush=True)
            (self.directory / "failure.json").write_text(json.dumps(failure, indent=2), encoding="utf-8")
            print("SESSION LIFECYCLE FAILURE STATES", json.dumps(failure), flush=True)
            raise

    def classify_failure(self, step: dict, error: str, final: dict, publication: dict) -> dict:
        """FIXTURE_FAIL only with evidence that the test's own means failed; otherwise FUNCTIONAL_FAIL or UNKNOWN."""
        if "publication failed" in error or any(entry["result.json.publication_failure.json"]["exists"]
                                                for entry in publication.values()):
            return {"class": "FIXTURE_FAIL", "reason": "a probe could not publish its result file (see publication)"}
        if step.get("action") == "input_authority" and step.get("jump") and self.jump_baseline is not None:
            # Was the jump flag ever delivered? Move commands are unreliable; the flag rides on a few of them.
            now = re.search(r'"jump_flags_received": (\d+)', error)
            if now and int(now.group(1)) == self.jump_baseline:
                return {"class": "FUNCTIONAL_FAIL", "reason":
                        "no move command with the jump flag reached the Host after the key press "
                        f"(jump_flags_received stayed {self.jump_baseline}): the press was lost in transit"}
            return {"class": "FUNCTIONAL_FAIL", "reason": "the jump flag reached the Host and no jump was requested"}
        if step.get("action") == "input_authority" and step.get("axis") and self.moving:
            trace = final.get(self.moving["role"], {}).get("input_trace")
            if trace is None:
                return {"class": "UNKNOWN", "reason": f"{self.moving['role']} could not be asked for its input trace"}
            return input_verdict(trace, self.moving["action"])
        if re.search(r"window_events_during_click=\[[^\]]*(?:window_focus_out|window_mouse_exit|application_focus_out)", error):
            return {"class": "FIXTURE_FAIL", "reason": "a synthetic click was interrupted by a window focus or mouse-exit event"}
        if step.get("action") == "assert_motion":
            # The mover holds its key for MOVE_SECONDS. An observer that rendered no frame for longer than
            # that had no frame in which to see the run animation; the probe reports its largest gap.
            gap = re.search(r"max_frame_gap_msec=(\d+)", error)
            if gap and int(gap.group(1)) >= MOVE_SECONDS * 1000:
                return {"class": "FIXTURE_FAIL", "reason": f"the observer rendered no frame for {gap.group(1)} ms, longer "
                                                           f"than the {MOVE_SECONDS} s the move lasted"}
            moving = re.search(r"moving_frames=(\d+)", error)
            arrived = re.search(r"moving_snapshots_applied=(-?\d+)", error)
            if moving and int(moving.group(1)) == 0:
                # Transform snapshots are unreliable and the newest one wins: in none of the observer's frames
                # was a snapshot with a horizontal speed the newest. There was no run for its presenter to show.
                return {"class": "FIXTURE_FAIL", "reason":
                        f"the watched actor had no horizontal speed in any of the observer's frames "
                        f"({arrived.group(1) if arrived else '?'} snapshots that carried one were applied; "
                        f"largest frame gap {gap.group(1) if gap else '?'} ms)"}
            return {"class": "FUNCTIONAL_FAIL", "reason": "the observer had frames in which the actor was moving"
                    + (f" ({moving.group(1)} of them)" if moving else "") + " and did not show the run animation"}
        if "the pointer never reached the control" in error:
            return {"class": "FIXTURE_FAIL", "reason": "the synthetic pointer never reached the control it was sent to"}
        return {"class": "FUNCTIONAL_FAIL", "reason": "no evidence that the failure was the fixture's own"}

    def race_field_gear(self) -> str:
        for role in ("B", "D"):
            self.call(role, "field_gear_ready")
        self.active_step = {"action": "field_gear_race", "roles": ["B", "D"]}
        # Publish both commands before waiting for either reply.
        for role in ("B", "D"):
            item = self.roles[role]
            item["sequence"] += 1
            publish_command(item["folder"], {"sequence": item["sequence"], "action": "field_gear_race"})
        winners = []
        for role in ("B", "D"):
            item = self.roles[role]
            result = self.wait(role, item["sequence"])
            if result["process_id"] != item["game_pid"] or result["profile_id"] != item["player_id"] or (
                result["protocol"], result["save"], result["profile"]
            ) != (21, 6, 1):
                raise RuntimeError("Craft race changed process, profile or version contract")
            if result["field_gear_won"]:
                winners.append(role)
            self.steps.append({"role": role, "action": "field_gear_race", "result": result})
            print(role, "field_gear_race PASS", flush=True)
        (self.directory / "steps.json").write_text(json.dumps(self.steps, indent=2), encoding="utf-8")
        if len(winners) != 1:
            raise RuntimeError(f"Exactly one request may spend the shared field gear inputs: {winners}")
        return winners[0]

    def _check_world_drop(self) -> None:
        self.call("A", "slot_seed", player=self.roles["B"]["player_id"])
        self.call("B", "slot_ready")
        self.call("B", "slot_ui", world_drop=True)
        self.call("A", "slot_drop_observe", player=self.roles["B"]["player_id"])

    def _run_world_drop(self) -> None:
        self.launch("A")
        self.call("A", "host")
        self.worlds["A"] = "settlement"
        self.launch("B")
        self.call("B", "join", address=self.loopback.primary)
        self.worlds["B"] = "settlement"
        self.check("two-player drop fixture")
        self._check_world_drop()
        self.call("A", "disconnect")
        self.worlds.clear()
        self.call("B", "check_menu")
        self._finish_processes()

    def _run_sequence(self) -> None:
        self.launch("A")
        self.call("A", "new_game")
        cursor = RealCursor(self.roles["A"]["game_pid"], 20) if self.inject.get("real-cursor") and sys.platform == "win32" else None
        try:
            self.call("A", "item_windows")
            self.call("A", "slot_ui")
        finally:
            if cursor is not None:
                print("real cursor moves over A's window:", cursor.finish(), flush=True)
        self.call("A", "item_seed", player=self.roles["A"]["player_id"], instance="offline-demo-vest")
        self.call("A", "item_ui", operation="equip")
        self.call("A", "field_gear_materials")
        self.call("A", "field_gear_craft")
        for item, stat, value, durability in (("leaf_hat", "defense", 3.0, 30),
                                              ("acorn_necklace", "max_health", 110.0, 40),
                                              ("seed_ring", "stamina_regen", 20.0, 35)):
            self.call("A", "item_ui", operation="equip", item=item, stat=stat, value=value, durability=durability)
        self.movement("A")
        self.call("A", "save_fixture", require_input_block=True)
        self.call("A", "to_menu")
        self.call("A", "load_game")
        self.call("A", "item_display")
        self.launch("B")
        first_host = self.call("A", "host")  # Loaded single-player -> Host in the same process.
        self.worlds["A"] = "settlement"
        self.call("B", "join", address=self.loopback.primary)
        self.worlds["B"] = "settlement"
        self.check("two-player join")
        if self.inject.get("hold-result"):
            # B answers the next command while its previous result file is held open.
            item = self.roles["B"]
            item["sequence"] += 1
            publish_command(item["folder"], {"sequence": item["sequence"], "action": "noop"})
            self.hold_result("B", self.inject["hold-result"])
            self.wait("B", item["sequence"])
        self.call("A", "item_windows")
        self.call("B", "item_windows")
        self.call("B", "slot_rpc", to=4)
        self.call("B", "slot_rpc", **{"from": 4, "to": 0})
        self.call("A", "slot_transition_fixture", player=self.roles["B"]["player_id"], block=True)
        if self.inject.get("click-interrupt"):
            self.call("B", "click_interrupt", by="window_focus_out")
        self.call("B", "slot_ui", reject=True)
        self.call("A", "slot_transition_fixture", player=self.roles["B"]["player_id"], block=False)
        self.call("B", "slot_ui")
        self.call("B", "slot_ui", **{"from": 4, "to": 0})
        self.call("A", "item_seed", player=self.roles["A"]["player_id"], instance="ui-host-vest")
        self.call("A", "item_seed", player=self.roles["B"]["player_id"])
        self.call("B", "item_foreign", instance="ui-host-vest")
        self.call("A", "item_ui", operation="equip")
        self.call("A", "slot_transition_fixture", player=self.roles["B"]["player_id"], block=True)
        self.call("B", "item_ui", operation="equip", reject=True)
        self.call("A", "slot_transition_fixture", player=self.roles["B"]["player_id"], block=False)
        self.call("B", "item_ui", operation="equip", delay_response=True)
        self.call("B", "item_ui", operation="use")
        # Settlement puts the joining client directly to the Host's right.
        # Walk away from each other so both peers can observe a sustained run.
        self.movement("A", left=True)
        self.movement("B")
        self.verify_input_isolation(third=False)
        self.launch("D")
        self.call("D", "join", address=self.loopback.primary)
        self.worlds["D"] = "settlement"
        self.check("three-player late join")
        self.verify_input_isolation(third=True)
        self.verify_quest_privacy()
        self.call("A", "field_gear_materials")
        if self.race_field_gear() != "B":
            self.call("A", "field_gear_materials")
            self.call("B", "field_gear_craft")
        self.call("A", "field_gear_save")
        self.call("B", "slot_remember")
        self.call("A", "field_gear_materials")
        self.call("B", "field_gear_replay")
        self.call("B", "field_gear_replay", sequence_offset=-1)
        self.call("B", "disconnect")
        del self.worlds["B"]
        self.call("A", "disconnect")
        self.worlds.clear()
        self.call("D", "check_menu")
        self.call("A", "field_gear_rehost")
        self.worlds["A"] = "settlement"
        for role in ("B", "D"):
            self.call(role, "join", address=self.loopback.primary)
            self.worlds[role] = "settlement"
        self.check("craft save and rehost")
        self.call("B", "slot_check")
        for item, stat, value, durability in (("leaf_hat", "defense", 3.0, 30),
                                              ("acorn_necklace", "max_health", 110.0, 40),
                                              ("seed_ring", "stamina_regen", 20.0, 35)):
            self.call("B", "item_ui", operation="equip", item=item, stat=stat, value=value, durability=durability)
        self.call("D", "slot_privacy")
        self.hold_item_reply("B", operation="use")
        self.travel("B", "enter")
        self.input_windows("A", gear=True)
        self.call("A", "input_world_tick", player=self.roles["B"]["player_id"])
        self.input_windows("A", escape=True)
        self.call("B", "item_display")
        self.call("B", "slot_remember")
        self.travel("B", "return")
        self.call("B", "disconnect")
        del self.worlds["B"]
        self.call("B", "join", address=self.loopback.primary)
        self.worlds["B"] = "settlement"
        self.check("equipped client reconnects")
        self.call("B", "slot_check")
        self.call("B", "item_display")
        self.call("A", "field_gear_save")
        self.call("A", "disconnect")
        self.worlds.clear()
        for role in ("B", "D"):
            self.call(role, "check_menu")
        self.call("A", "field_gear_rehost")
        self.worlds["A"] = "settlement"
        for role in ("B", "D"):
            self.call(role, "join", address=self.loopback.primary)
            self.worlds[role] = "settlement"
        self.check("equipped client restored from Host Save")
        self.call("B", "slot_check")
        self.call("B", "item_display")
        self.call("D", "slot_privacy")
        self.call("D", "slot_remember")
        self.call("A", "slot_seed", player=self.roles["B"]["player_id"])
        self.call("B", "slot_ready")
        self.call("B", "slot_rpc", reject="owner", player=self.roles["D"]["player_id"])
        self.call("B", "slot_rpc", reject="session")
        self.call("B", "slot_rpc", reject="revision")
        self.call("B", "slot_rpc", reject="index", to=999)
        self.call("B", "slot_rpc", reject="instance", **{"from": 5, "to": 12})
        self.call("B", "slot_rpc", reject="quantity", slot_action=3, amount=99)
        self.call("B", "slot_rpc", slot_action=3, amount=2, to=7)
        self.call("B", "slot_rpc", reject="replay")
        self.call("B", "slot_rpc", **{"from": 5, "to": 12})
        self.call("B", "slot_rpc", slot_action=1, **{"from": 2, "to": 12})
        self.call("B", "slot_rpc", slot_action=2, **{"from": 7, "to": 0})
        self.call("B", "slot_rpc", slot_action=4, **{"from": -1, "to": -1})
        self.call("B", "slot_rpc", **{"from": 2, "to": 15})
        self.call("A", "slot_canonical", player=self.roles["B"]["player_id"])
        self.call("D", "slot_privacy")
        self.call("D", "slot_check")
        self.call("B", "slot_remember")
        self.call("B", "slot_prepare")
        self.travel("B", "enter")
        self.call("B", "slot_check")
        self.call("B", "slot_rpc", reject="world")
        self.call("B", "slot_ui")
        self.call("B", "slot_ui", **{"from": 4, "to": 0})
        self.travel("A", "enter")
        self.movement("A")
        self.movement("B")
        # The layout remembered before the first entry has survived it; the next step spends a berry.
        self.call("B", "slot_check")
        # A reply that is still held when the world (and its revision) changes, released afterwards.
        self.hold_item_reply("B", operation="use")
        self.travel("B", "return", late_item_reply=True)
        self.call("B", "slot_remember")
        self.travel("B", "enter")
        self.check("Sewer re-entry")
        self.call("B", "slot_check")
        self.call("A", "disconnect")
        self.worlds.clear()
        for role in self.roles:
            self.call(role, "check_menu")
        self.call("A", "new_game")
        self.movement("A")
        self.call("A", "to_menu")
        self.call("A", "load_game")
        self.call("A", "item_windows")
        # Confirm both waiting clients stay in their menus while A loads and plays offline.
        for role in ("B", "D"):
            self.call(role, "check_menu")
        self.movement("A")
        self.call("A", "host_saved")
        self.worlds["A"] = "settlement"
        self.call("B", "join", address=self.loopback.primary)
        self.worlds["B"] = "settlement"
        self.check("restored host and returning client")
        # D remains disconnected while A and B exercise the saved session.
        self.call("D", "check_menu")
        self.call("A", "slot_seed", player=self.roles["B"]["player_id"])
        self.call("B", "slot_ready")
        self.call("B", "slot_rpc", **{"from": 5, "to": 15})
        self.call("A", "item_seed", player=self.roles["B"]["player_id"])
        self.call("B", "item_ui", operation="equip")
        self.call("B", "slot_remember")
        self.call("A", "slot_transition_fixture", player=self.roles["B"]["player_id"], block=True)
        self.hold_item_reply("B", operation="use")
        self.input_key("B", "right", True)
        self.call("B", "disconnect")
        del self.worlds["B"]
        self.check("manual client leave")
        self.call("D", "check_menu")
        self.call("B", "new_game")
        self.call("B", "input_authority", held_right=True)
        self.input_key("B", "right", False)
        self.call("B", "item_windows")
        self.movement("B")
        self.call("B", "to_menu")
        self.call("D", "check_menu")
        self.call("B", "join", address=self.loopback.primary)
        self.worlds["B"] = "settlement"
        self.check("same-process client rejoin")
        self.start_input_movement("B")
        self.input_key("B", "right", False)
        self.authority_input("B")
        self.call("B", "slot_check")
        self.call("B", "slot_ui")
        self.call("B", "item_ui", operation="unequip")
        self.call("A", "disconnect")
        self.worlds.clear()
        self.call("B", "check_menu")
        replacement = self.call("D", "host")
        if first_host["session_id"] == replacement["session_id"]:
            raise RuntimeError("Replacement Host reused the old Host session")
        self.worlds["D"] = "settlement"
        # Second address form: IPv6 loopback where available (loopback_policy).
        self.call("B", "join", address=self.loopback.alternate)
        self.worlds["B"] = "settlement"
        self.check("join another Host address")
        # Adjacent Settlement spawns put B directly to D's right. Walk away
        # from B so collision cannot truncate the replicated run to a few ticks.
        self.movement("D", left=True)
        self.movement("B")
        self.call("A", "check_menu")
        self.call("B", "remember", player=self.roles["B"]["player_id"])
        self.hold_item_reply("B", operation="use")
        self.call("D", "kill", player=self.roles["B"]["player_id"])
        self.call("B", "item_resume")
        self.call("B", "assert_replaced", player=self.roles["B"]["player_id"])
        self.call("B", "disconnect")
        del self.worlds["B"]
        self.check("replacement Host keeps its own roster")
        self.call("D", "disconnect")
        self.worlds.clear()
        self.call("A", "new_game")
        self.call("A", "item_windows")
        rehost = self.call("A", "host")
        if rehost["session_id"] == first_host["session_id"]:
            raise RuntimeError("New Game followed by rehost retained the previous session")
        self.worlds["A"] = "settlement"
        self.call("B", "join", address=self.loopback.primary)
        self.worlds["B"] = "settlement"
        self.check("original host rehosts after offline New Game")
        self._check_world_drop()
        self.call("A", "disconnect")
        self.worlds.clear()
        self._finish_processes()

    def _finish_processes(self) -> None:
        for role in self.roles:
            self.call(role, "quit")
        for role, item in self.roles.items():
            code = item["process"].wait(timeout=10)
            item["log_file"].close()
            output = (item["folder"] / "engine.log").read_text(encoding="utf-8", errors="replace")
            if code or ERRORS.search(output) or "SESSION LIFECYCLE PROBE PASS" not in output:
                raise RuntimeError(f"{role} exit={code}\n{output}")
        summary = {"status": "pass", "release_exe": bool(self.executable), "rendered": self.args.rendered,
                   "steps": len(self.steps), "process_ids": {r: i["game_pid"] for r, i in self.roles.items()},
                   "manual_two_pc_test": False, "audio_playback_verified": False,
                   "loopback": self.loopback.to_summary()}
        (self.directory / "summary.json").write_text(json.dumps(summary, indent=2), encoding="utf-8")
        print(f"SESSION LIFECYCLE RECOVERY PASS ({len(self.roles)} unchanged processes; {self.loopback.describe()})", flush=True)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--godot", default=os.environ.get("GODOT", "godot"))
    parser.add_argument("--exe", type=Path)
    parser.add_argument("--artifacts", type=Path)
    parser.add_argument("--rendered", action="store_true")
    parser.add_argument("--world-drop-only", action="store_true", help="Exercise a Client GUI drop and the Host replica.")
    parser.add_argument("--unreliable-delivery", action="store_true",
                        help="Only a Host and a client: how much unreliable traffic (transform snapshots, move "
                             "commands) arrives while the Host, then the client, runs unevenly.")
    parser.add_argument("--action-loop", type=int, default=0, metavar="N",
                        help="Only a Host and a client that attacks and dodges N times, each checked on the Host.")
    parser.add_argument("--opening-only", action="store_true",
                        help="Only the first GUI steps (New Game, item windows, slot drag) of one fresh process.")
    parser.add_argument("--rendering-method", choices=("gl_compatibility", "forward_plus"))
    parser.add_argument("--inject", action="append", default=[], metavar="NAME=VALUE",
                        help="Reproduction aid, repeatable: buff-delay=<seconds> (wait before the second blocked-UI "
                             "sample), stall-observer=<msec> (the watching process runs no frame while the other "
                             "player moves), hold-result=<seconds> (hold B's result file open while B publishes), "
                             "hold-item=<seconds> (keep each held item reply held this long), max-fps=<n> (every process "
                             "renders at most n frames per second), focus-out=1 (D's application loses focus right "
                             "after D presses its move key), steal-focus=1 (A's window takes the foreground then), "
                             "click-interrupt=1 (B's bag-tab click is interrupted between press and release), "
                             "real-cursor=1 (the desktop's real cursor moves over A's window during A's first GUI "
                             "steps), real-mouse=1 (the game windows receive the real mouse, as before this fixture "
                             "isolated them).")
    loopback_policy.add_arguments(parser)
    args = parser.parse_args()
    if args.exe and sys.platform != "win32":
        parser.error("Actual Windows EXE execution requires Windows")
    inject = {}
    for entry in args.inject:
        name, _, value = entry.partition("=")
        if name not in INJECTIONS or not value:
            parser.error(f"--inject takes one of {', '.join(INJECTIONS)} as NAME=VALUE")
        inject[name] = float(value)
    artifacts = args.artifacts or Path(tempfile.mkdtemp(prefix="rtc_lifecycle_")) / "checks"
    try:
        checks = LifecycleChecks(args.godot, args.exe, artifacts, args.rendered, args.rendering_method,
                                 args.address, args.ipv6, inject)
    except (RuntimeError, ValueError) as error:
        print("Session lifecycle validation failed:", error, file=sys.stderr)
        return 1
    try:
        checks.run(world_drop_only=args.world_drop_only, opening_only=args.opening_only, action_loop=args.action_loop,
                   unreliable_delivery=args.unreliable_delivery)
        return 0
    except (OSError, RuntimeError, subprocess.SubprocessError) as error:
        print("Session lifecycle validation failed:", error, file=sys.stderr)
        return 1
    finally:
        checks.close()


if __name__ == "__main__":
    raise SystemExit(main())
