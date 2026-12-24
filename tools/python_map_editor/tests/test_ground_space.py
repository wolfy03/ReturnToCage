from dataclasses import replace
from math import asin, degrees
from pathlib import Path
import re

import pytest

import ground_space as ground
from region_design import RegionEnvironment, gather_ground_position
from region_validation import validate_region
from region_wizard import create_region


def test_ground_constants_match_godot():
    script = Path(__file__).resolve().parents[3] / "gameplay/components/ground_space.gd"
    source = script.read_text(encoding="utf-8")
    for name in ("MIN_GROUND_HEIGHT", "BACK", "FRONT", "LEDGE_BACK", "LEDGE_FRONT", "OAK_Z"):
        value = re.search(rf"^const {name} := ([-.\d]+)", source, re.M)
        assert float(value[1]) == getattr(ground, name)
    angle = re.search(r"const PITCH := deg_to_rad\(([.\d]+)\)", source)
    assert degrees(asin(ground.PROJECTION)) == pytest.approx(float(angle[1]))


def test_wizard_and_validation_respect_depth_limits():
    draft = create_region("plain", "Plain", 1200, 600, "platform", 4, RegionEnvironment())
    base, ledge, _ = draft.objects
    assert base.position[1] - base.size[1] / 2 == 535
    assert ground.depth_span(base.size) == (-164, 128)
    assert ground.depth_span(ledge.size) == (-46, 6)
    assert ground.depth_span((63, 64)) is None
    old = replace(base, size=(1200, 60), rotation=20)
    issues = {f.code for f in validate_region(replace(draft, objects=(old,)))}
    assert {"missing_full_ground", "rotated_ground"} <= issues


def test_oak_snaps_only_to_surfaces_reaching_the_trunk():
    draft = create_region("plain", "Plain", 1200, 600, "platform", 4, RegionEnvironment())
    assert gather_ground_position((490, 434), "tree_bark", draft.objects) == (490, 434)
    assert gather_ground_position((490, 434), "berry", draft.objects) == (490, 404)
    assert gather_ground_position((490, 535), "tree_bark", draft.objects) == (490, 505)


def test_depth_preview_never_moves_the_authored_objects(tmp_path):
    pytest.importorskip("PySide6")
    from PySide6.QtCore import QSettings
    from PySide6.QtWidgets import QApplication
    from window import MainWindow

    app = QApplication.instance() or QApplication([])
    window = MainWindow(QSettings(str(tmp_path / "qt.ini"), QSettings.Format.IniFormat))
    draft = create_region("plain", "Plain", 1200, 600, "platform", 4, RegionEnvironment())
    window._install_draft(draft)
    window.show()
    app.processEvents()
    try:
        window.depth_action.trigger()
        view = window.view
        assert view.depth == 0
        on = view.viewport().grab().toImage()
        window.depth_slider.setValue(7)
        assert view.depth == 7 and on != view.viewport().grab().toImage()
        window.depth_action.trigger()
        assert view.depth is None and window.draft == draft and not window.dirty
    finally:
        window.close()
