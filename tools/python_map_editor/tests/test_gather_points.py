"""V7 gather ownership, geometry, editor actions, and bridge checks."""
from dataclasses import replace
import json
from pathlib import Path

import pytest

from document import MapDocument, decode, encode
from godot_bridge import BridgeError, _verify_design, excluded
from objects import DocumentError
from region_design import GatherPoint, RegionDesign, RegionEnvironment, RegionPoint, discover_items, unique_gather_id
from region_validation import FAIL, validate_region
from region_wizard import create_region
from source_region import GodotSource

PROJECT = Path(__file__).resolve().parents[3]
BARK = GatherPoint("oak", "tree_bark_gather_1", "tree_bark", (400, 505), 2)


def test_snapshot_keeps_runtime_validators():
    assert not excluded(Path("core/validation/quest_achievement_graph_validator.gd"))
    assert not excluded(Path("core/validation/content_overlay_registry.gd"))
    assert excluded(Path("validation/report.json"))


def test_gather_ownership_and_reload():
    for enemies in (None, ()):
        base = RegionDesign(enemy_spawns=enemies)
        assert "gather_points" not in json.loads(encode(MapDocument(design=base)))["design"]
        for markers in ((), (BARK,)):
            design = replace(base, gather_points=markers)
            doc = MapDocument(design=design)
            data = encode(doc)
            assert decode(data) == doc and json.loads(data)["schema_version"] == 7
            with pytest.raises(BridgeError):
                _verify_design(design, base)
            for bad in (None, {}, [None]):
                fields = json.loads(data)
                fields["design"]["gather_points"] = bad
                with pytest.raises(DocumentError):
                    decode(json.dumps(fields).encode())
    with pytest.raises(BridgeError):
        _verify_design(design, replace(design, gather_points=(replace(BARK, amount=8),)))


@pytest.mark.parametrize("change", [
    {"interaction_id": ""}, {"item_id": "../item"}, {"amount": 0}, {"amount": True},
    {"enabled": 1}, {"amount": 1.5}, {"amount": 2**31}, {"position": (float("inf"), 0)},
])
def test_gather_data_contract(change):
    with pytest.raises(DocumentError):
        replace(BARK, **change)


def test_gather_id_and_item_checks():
    assert {"tree_bark", "clean_pebble", "berry"} <= set(discover_items(PROJECT))
    escape = RegionPoint("exit", "ESCAPE", "tree_bark_gather_2", (10, 10))
    design = RegionDesign(region_points=(escape,), gather_points=(BARK,))
    assert unique_gather_id("tree_bark", design) == "tree_bark_gather_3"
    assert len(unique_gather_id("a" * 64, design)) == 64
    bad = replace(BARK, id="bad", item_id="unknown", enabled=False, position=(-1, 50))
    overlap = replace(BARK, id="other", interaction_id=escape.point_id)
    doc = MapDocument(design=replace(design, gather_points=(bad, BARK, overlap)))
    findings = validate_region(doc, project=PROJECT)
    failures = [(row.code, row.target) for row in findings if row.status == FAIL]
    assert ("gather_reference", "marker:bad") in failures
    assert ("outside_bounds", "marker:bad") in failures
    assert failures.count(("duplicate_gather_id", "marker:other")) == 1
    assert ("duplicate_gather_id", "marker:oak") in failures


def test_gather_mouse_edit_move_undo_delete_and_save(tmp_path):
    pytest.importorskip("PySide6")
    from PySide6.QtCore import QPointF, QSettings, Qt
    from PySide6.QtTest import QTest
    from PySide6.QtWidgets import QApplication
    from window import MainWindow

    app = QApplication.instance() or QApplication([])
    window = MainWindow(QSettings(str(tmp_path / "ui.ini"), QSettings.Format.IniFormat))
    window.show()
    draft = create_region("trial", "Test", 1200, 600, "flat", 4, RegionEnvironment())
    try:
        window._install_draft(draft)
        window.tool_actions["place_gather"].trigger()
        app.processEvents()
        window.view.fit_map()
        canvas = window.view.viewport()
        for x, item in [(410, "tree_bark"), (780, "clean_pebble")]:
            window.gather_palette.setCurrentIndex(window.gather_palette.findData(item))
            QTest.mouseClick(canvas, Qt.MouseButton.LeftButton, pos=window.view.mapFromScene(QPointF(x, 530)))
            app.processEvents()
        bark, stone = window.draft.design.gather_points
        assert (bark.item_id, bark.position[1]) == ("tree_bark", 505)
        assert (stone.item_id, stone.position[1]) == ("clean_pebble", 515)
        tree, strip = window.view.markers[bark.id].sprites
        pile, = window.view.markers[stone.id].sprites
        assert tree.sceneBoundingRect().size().toTuple() == (112, 144)
        assert strip.sceneBoundingRect().size().toTuple() == (23, 44)
        assert pile.sceneBoundingRect().size().toTuple() == (56, 20)
        assert tree.sceneBoundingRect().bottom() == 539  # Four transparent rows below the roots.
        assert pile.sceneBoundingRect().bottom() == 535
        assert tree.zValue() < strip.zValue() == pile.zValue() < window.view.objects["flat_ground"].zValue()
        assert strip.childItems() and pile.childItems()
        window.tool_actions["select"].trigger()
        # Grab the grass far outside the screen-sized handle.
        start = window.view.mapFromScene(QPointF(bark.position[0] + 24, 509))
        end = window.view.mapFromScene(QPointF(550, 509))
        QTest.mousePress(canvas, Qt.MouseButton.LeftButton, pos=start)
        QTest.mouseMove(canvas, end, 15)
        assert tree.pos() == strip.pos() == window.view.markers[bark.id].pos()
        assert tree.pos().x() != bark.position[0]
        QTest.mouseRelease(canvas, Qt.MouseButton.LeftButton, pos=end)
        assert window.draft.design.gather_points[0].position[0] != bark.position[0]
        assert window.view.marker_id == bark.id
        window.gather_item.setCurrentIndex(window.gather_item.findData("clean_pebble"))
        window.gather_id.setText("pebbles_east")
        window.gather_amount.setValue(5)
        window.gather_enabled.setChecked(False)
        window.marker_x.setValue(542.5)
        window.marker_y.setValue(515)
        window._save_marker()
        expected = GatherPoint(bark.id, "pebbles_east", "clean_pebble", (542.5, 515), 5, False)
        assert window.draft.design.gather_points == (expected, stone)
        assert tree.scene() is None and strip.scene() is None
        edited, = window.view.markers[bark.id].sprites
        assert edited.opacity() < 1 and edited.sceneBoundingRect().bottom() == 535
        window._delete_marker()
        assert edited.scene() is None
        assert window.draft.design.gather_points == (stone,)
        window.undo.undo()
        window.undo.redo()
        window.undo.undo()
        path = tmp_path / "채집.rtcmap"
        window.save_document(path)
        window.open_document(path)
        assert window.draft.design.gather_points == (expected, stone)
        assert len(window.view.markers[bark.id].sprites) == 1
        source = GodotSource("0" * 64, "1" * 64, "world/adventure/trial.tscn",
                             "data/content/regions/trial.tres", "2" * 64, "3" * 64, "uid://scene", "", ())
        window._install_draft(replace(draft, source=source))
        with pytest.raises(DocumentError):
            window._add_marker("place_gather", (100, 100))
        assert window.draft.design.gather_points is None
    finally:
        window.undo.clear()
        window.hide()
        window.deleteLater()
        app.processEvents()


@pytest.mark.parametrize("item, texture, base_y", [
    ("berry", "forest/gather/berry_bush.png", 30),
    ("moss_fiber", "forest/gather/moss_fiber.png", 30),
    ("rusty_scrap", "sewer/gather/rusty_scrap.png", 34),
])
def test_gather_matches_game_sprite_and_glint(item, texture, base_y):
    pytest.importorskip("PySide6")
    from PySide6.QtGui import QPixmap
    from PySide6.QtWidgets import QApplication
    from gather_preview import gather_icon
    from region_design import gather_ground_position
    from viewport import MapView

    app = QApplication.instance() or QApplication([])
    view = MapView()
    draft = create_region("trial", "Test", 1200, 600, "flat", 4, RegionEnvironment())
    pos = gather_ground_position((400, 530), item, draft.objects)
    point = replace(BARK, item_id=item, position=pos)
    view.sync_markers(RegionDesign(gather_points=(point,)))
    sprite, = view.markers[point.id].sprites
    path = f"assets/decorations/{texture}"
    scene = (PROJECT / "world/adventure/gather" / f"{item}.tscn").read_text(encoding="utf-8")
    assert f'path="res://{path}"' in scene
    assert sprite.pixmap().toImage() == gather_icon(item).toImage() == QPixmap(str(PROJECT / path)).toImage()
    assert sprite.sceneBoundingRect().bottom() == 535
    offset = sprite.sceneBoundingRect().center().y() - pos[1]
    glint, = sprite.childItems()
    assert f"position = Vector2(0, {offset:g})" in scene
    assert f"position = Vector2({glint.x():g}, {glint.y():g})" in scene
    assert pos == (400, 535 - base_y)
    assert gather_ground_position((400, 530), item, draft.objects, 34 / 30) == pytest.approx((400, 535 - base_y * 34 / 30))
    view.deleteLater()
    app.processEvents()


def test_gather_preview_preserves_mirror_scale_and_edited_position():
    pytest.importorskip("PySide6")
    from PySide6.QtWidgets import QApplication
    from source_region import NodeBinding
    from viewport import MapView

    app = QApplication.instance() or QApplication([])
    view = MapView()
    # The HollowOak basis in forest_region.tscn. The old translation is stale after a move.
    affine = (-0.88, 0, 0, 1.12, 1046, 545)
    binding = NodeBinding(BARK.id, "GatherPoints/HollowOak", "GatherPoints", affine, affine)
    source = GodotSource("0" * 64, "1" * 64, "world/adventure/forest_region.tscn",
                         "data/content/regions/forest_region.tres", "2" * 64, "3" * 64, "", "", (binding,))
    draft = MapDocument(source=source, design=RegionDesign(gather_points=(BARK,)))
    original = encode(draft)
    view.sync_markers(draft.design, source=source)
    tree, bark = view.markers[BARK.id].sprites
    assert tree.sceneTransform().m11() == pytest.approx(-0.88)
    assert tree.sceneTransform().m22() == pytest.approx(1.12)
    assert tree.sceneBoundingRect().center().toTuple() == pytest.approx((400, 505 - 38 * 1.12))
    assert bark.childItems()[0].scenePos().toTuple() == pytest.approx((400 - 11 * 0.88, 505 - 19 * 1.12))
    view.set_zoom(2)
    assert tree.deviceTransform(view.viewportTransform()).m11() == pytest.approx(-0.88 * 2)
    assert encode(draft) == original
    view.sync_markers(None)
    assert tree.scene() is None and bark.scene() is None
    view.deleteLater()
    app.processEvents()
