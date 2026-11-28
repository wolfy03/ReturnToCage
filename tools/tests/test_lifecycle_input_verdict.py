"""The lifecycle controller's reading of an input trace: which class a "held key did not move the player" is."""
from __future__ import annotations

import json
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from test_session_recovery import input_verdict, publication_state  # noqa: E402


def event(unix: float, kind: str, **detail) -> dict:
    return {"unix": unix, "kind": kind, **detail}


PRESS = event(100.0, "action_pressed", action="move_right", by="D:12:D:down", gameplay_blocked=False)


class InputVerdictTests(unittest.TestCase):
    def test_a_key_taken_away_by_a_focus_change_is_the_fixtures_failure(self) -> None:
        trace = [PRESS, event(100.02, "sent_axis", axis=1.0, move_sequence=640),
                 event(100.05, "application_focus_out"),
                 event(100.06, "action_released", action="move_right", by="not the probe"),
                 event(100.07, "sent_axis", axis=0.0, move_sequence=643)]
        verdict = input_verdict(trace, "move_right")
        self.assertEqual(verdict["class"], "FIXTURE_FAIL")
        self.assertIn("application_focus_out", verdict["reason"])

    def test_a_window_focus_change_counts_too(self) -> None:
        trace = [PRESS, event(100.5, "window_focus_out"), event(100.5, "action_released", action="move_right", by="not the probe")]
        self.assertEqual(input_verdict(trace, "move_right")["class"], "FIXTURE_FAIL")

    def test_a_focus_change_before_the_press_explains_nothing(self) -> None:
        trace = [event(99.0, "application_focus_out"), PRESS,
                 event(100.3, "action_released", action="move_right", by="not the probe")]
        verdict = input_verdict(trace, "move_right")
        self.assertEqual(verdict["class"], "UNKNOWN")
        self.assertIn("neither", verdict["reason"])

    def test_a_release_by_the_probes_own_key_up_is_not_blamed_on_focus(self) -> None:
        trace = [PRESS, event(100.1, "application_focus_out"),
                 event(100.2, "action_released", action="move_right", by="D:13:D:up")]
        self.assertEqual(input_verdict(trace, "move_right")["class"], "UNKNOWN")

    def test_a_key_that_stayed_pressed_and_was_sent_is_a_functional_failure(self) -> None:
        trace = [PRESS, event(100.02, "sent_axis", axis=1.0, move_sequence=640)]
        verdict = input_verdict(trace, "move_right")
        self.assertEqual(verdict["class"], "FUNCTIONAL_FAIL")
        self.assertIn("the Host did not turn it into movement", verdict["reason"])

    def test_a_key_that_stayed_pressed_but_was_never_sent_is_a_functional_failure_of_the_client(self) -> None:
        trace = [event(99.0, "sent_axis", axis=0.0, move_sequence=600), PRESS]
        verdict = input_verdict(trace, "move_right")
        self.assertEqual(verdict["class"], "FUNCTIONAL_FAIL")
        self.assertIn("never took the axis", verdict["reason"])

    def test_no_press_in_the_trace_is_unknown(self) -> None:
        self.assertEqual(input_verdict([event(1.0, "window_focus_in")], "move_right")["class"], "UNKNOWN")

    def test_the_other_direction_is_judged_by_its_own_events(self) -> None:
        trace = [event(100.0, "action_pressed", action="move_left", by="D:20:A:down"),
                 event(100.1, "sent_axis", axis=-1.0, move_sequence=700),
                 event(100.2, "action_released", action="move_right", by="not the probe")]
        self.assertEqual(input_verdict(trace, "move_left")["class"], "FUNCTIONAL_FAIL")


class PublicationStateTests(unittest.TestCase):
    def test_what_is_on_disk_is_reported_without_reading_a_partial_file_as_a_result(self) -> None:
        with tempfile.TemporaryDirectory() as name:
            folder = Path(name)
            (folder / "result.json").write_text(json.dumps({"sequence": 7, "status": "pass"}), encoding="utf-8")
            (folder / "result.json.tmp").write_text('{"sequence": 8, "status": "pa', encoding="utf-8")
            state = publication_state(folder)
            self.assertEqual((state["result.json"]["valid_json"], state["result.json"]["sequence"]), (True, 7))
            self.assertFalse(state["result.json.tmp"]["valid_json"])
            self.assertEqual(state["result.json"]["open_read_write"], "ok")
            self.assertFalse(state["result.json.publication_failure.json"]["exists"])


if __name__ == "__main__":
    unittest.main()
