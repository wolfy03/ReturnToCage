from dataclasses import replace
from math import asin, degrees
from pathlib import Path
import re

import pytest

import ground_space as ground
from region_design import RegionEnvironment, gather_ground_position
from region_validation import validate_region
from region_wizard import create_region


def test_depth_draft_keeps_marker_ownership_and_rejects_invalid_numbers():
    import json
    from document import MapDocument, decode, encode
    from objects import DocumentError, MapObject
    from region_design import EnemySpawn, GatherPoint, RegionDesign

    enemy = EnemySpawn("bug", "bug_site", "sewer_beetle", (360, 510), depth=128)
    site = GatherPoint("tree", "bark_site", "tree_bark", (700, 505), depth=0)
    decor = MapObject("leaf", "decoration", "decorations", (400, 500), (40, 48), depth=-164)
    for design in (None, RegionDesign(enemy_spawns=(enemy,)), RegionDesign(gather_points=(site,))):
        doc = MapDocument(objects=(decor,), design=design)
        payload = encode(doc)
        assert decode(payload) == doc and json.loads(payload)["schema_version"] == 8
    for invalid in (True, "30", -165, 129, float("inf"), float("nan")):
        for obj in (enemy, site, decor):
            with pytest.raises(DocumentError):
                replace(obj, depth=invalid)
    legacy = replace(site, depth=None)
    assert decode(encode(MapDocument(design=RegionDesign(gather_points=(legacy,))))).design.gather_points == (legacy,)
    assert ground.supports_depth((100, 20), 100, 100)
    assert not ground.supports_depth((100, 20), 0, 100)


def test_depth_placement_edit_undo_and_save(tmp_path):
    pytest.importorskip("PySide6")
    from PySide6.QtCore import QPointF, QSettings, Qt
    from PySide6.QtTest import QTest
    from PySide6.QtWidgets import QApplication
    from panels import Asset
    from window import MainWindow

    app = QApplication.instance() or QApplication([])
    window = MainWindow(QSettings(str(tmp_path / "depth.ini"), QSettings.Format.IniFormat))
    window.show()
    view = window.view
    try:
        window._install_draft(create_region("trial", "Trial", 1200, 600, "flat", 4, RegionEnvironment()))
        window.depth_action.trigger()
        window.depth_input.setValue(72)
        window.tool_actions["place_enemy"].trigger()
        window.enemy_palette.setCurrentText("frog")
        app.processEvents()
        view.fit_map()
        view.snap_enabled = False
        click = view.mapFromScene(QPointF(600, 500))
        QTest.mouseClick(view.viewport(), Qt.MouseButton.LeftButton, pos=click)
        enemy, = window.draft.design.enemy_spawns
        assert enemy.depth == 72
        assert view.markers[enemy.id].y() == pytest.approx(enemy.position[1] + 72 * ground.PROJECTION)
        assert view.mapFromScene(view.markers[enemy.id].pos()) == click
        window.marker_z.setValue(-55)
        window._save_marker()
        assert window.draft.design.enemy_spawns == (replace(enemy, depth=-55),)
        window.undo.undo()
        assert window.draft.design.enemy_spawns == (enemy,)
        window.undo.redo()
        window.tool_actions["select"].trigger()
        start = view.mapFromScene(view.markers[enemy.id].pos())
        end = start + view.mapFromScene(QPointF(80, 0)) - view.mapFromScene(QPointF())
        QTest.mousePress(view.viewport(), Qt.MouseButton.LeftButton, pos=start)
        QTest.mouseMove(view.viewport(), end, 15)
        QTest.mouseRelease(view.viewport(), Qt.MouseButton.LeftButton, pos=end)
        moved, = window.draft.design.enemy_spawns
        assert moved.depth == -55 and moved.position[1] == pytest.approx(enemy.position[1])
        assert moved.position[0] > enemy.position[0]
        window.undo.undo()
        window.depth_input.setValue(0)
        window._add_marker("place_gather", (350, 535))
        assert window.draft.design.gather_points[0].depth == 0
        window.depth_slider.setValue(81)
        window.layer_panel.select_layer("decorations")
        window._place(Asset("decoration"), ((640, 420),))
        leaf = window.draft.objects[-1]
        assert leaf.depth == 81 and window.object_inspector.fields["z"].text() == "81"
        window._edit_property("z", "-82")
        assert window.draft.objects[-1].depth == -82
        window.layer_panel.select_layer("terrain")
        window._place(Asset("platform"), ((800, 370),))
        assert window.draft.objects[-1].depth == 81
        saved = window.draft
        window.depth_action.trigger()
        assert view.markers[enemy.id].pos().toTuple() == enemy.position
        path = tmp_path / "depth.rtcmap"
        window.save_document(path)
        window.open_document(path)
        assert window.draft == saved
    finally:
        window.undo.setClean()
        window.close()
        app.processEvents()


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
