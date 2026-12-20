"""Game artwork should not add editable objects or change the serialized design."""

from dataclasses import replace
from types import SimpleNamespace

import pytest

pytest.importorskip("PySide6")
from PySide6.QtCore import QPointF, QSettings, Qt
from PySide6.QtGui import QPixmap
from PySide6.QtTest import QTest
from PySide6.QtWidgets import QApplication

from actor_preview import actor_frame
from climb_preview import fixed_climbs
from document import encode
from graphics import TextureCache
from region_design import EnemySpawn, GatherPoint, RegionEnvironment
from region_wizard import create_region
from terrain_atlas import BUILTIN_ROOT
from window import MainWindow


@pytest.fixture(scope="module")
def app():
    return QApplication.instance() or QApplication([])


@pytest.mark.parametrize("enemy, path, size, scale, offset", [
    (None, "player_hamster/source/hamster_idle.png", (256, 256), 0.35, (0, -25.2)),
    ("frog", "enemies/frog/idle.png", (64, 64), 1, (4, -19)),
    ("sewer_beetle", "enemies/sewer_beetle/idle.png", (64, 48), 1, (0, -13)),
])
def test_idle_frame_matches_original_atlas_and_game_offset(app, enemy, path, size, scale, offset):
    textures = TextureCache()
    frame = actor_frame(textures, enemy)
    image = QPixmap(str(BUILTIN_ROOT / "assets/characters" / path))
    assert frame.image.toImage() == image.copy(0, 0, *size).toImage()
    sprite = frame.sprite("test")
    assert sprite.sceneBoundingRect().center().toTuple() == pytest.approx(offset)
    assert sprite.sceneBoundingRect().width() == pytest.approx(size[0] * scale)
    assert actor_frame(textures, enemy) is frame
    assert actor_frame(textures, "missing_enemy") is None


def test_placed_decoration_uses_full_png_and_project_override(app, tmp_path):
    cache = TextureCache()
    path = "assets/decorations/forest/bush.png"
    assert not cache.lookup(path).isNull()
    sheet = "assets/characters/player_hamster/source/hamster_idle.png"
    assert cache.lookup(sheet).width() == 1024
    target = tmp_path / path
    target.parent.mkdir(parents=True)
    target.write_bytes((BUILTIN_ROOT / "assets/decorations/forest/mushroom.png").read_bytes())
    cache.root = tmp_path
    assert cache.lookup(path).toImage() == QPixmap(str(target)).toImage()
    assert cache.lookup("missing.png").isNull()


def test_actor_drag_over_gather_and_cleanup(app, tmp_path):
    window = MainWindow(QSettings(str(tmp_path / "ui.ini"), QSettings.Format.IniFormat))
    window.show()
    try:
        base = create_region("trial", "Trial", 1200, 600, "platform", 2, RegionEnvironment())
        enemy = EnemySpawn("bug", "guard", "sewer_beetle", (640, 477))
        berry = GatherPoint("fruit", "bush", "berry", (640, 457), 2)
        design = replace(base.design, enemy_spawns=(enemy,), gather_points=(berry,))
        doc = replace(base, design=design)
        window._install_draft(doc)
        app.processEvents()
        view = window.view
        assert (view.ladder.top, view.ladder.bottom) == (-37, 80)
        assert view.markers["initial_entry"].badge_offset < 0
        assert view.markers["slot_0"].badge_offset > 0
        view.set_zoom(1.5)
        view.centerOn(640, 440)
        app.processEvents()
        assert encode(window.draft) == encode(doc) and not window.dirty
        sprite, = view.markers["bug"].sprites
        start = view.mapFromScene(QPointF(640, 465))
        end = view.mapFromScene(QPointF(730, 445))
        QTest.mousePress(view.viewport(), Qt.MouseButton.LeftButton, pos=start)
        assert view.marker_id == "bug"
        QTest.mouseMove(view.viewport(), end, 10)
        assert sprite.pos() == view.markers["bug"].pos() and sprite.pos().x() != 640
        QTest.mouseRelease(view.viewport(), Qt.MouseButton.LeftButton, pos=end)
        assert window.draft.design.enemy_spawns[0].position != enemy.position
        assert window.draft.design.gather_points == (berry,)
        QTest.mouseClick(view.viewport(), Qt.MouseButton.LeftButton, pos=start)
        assert view.marker_id == "fruit"
        window.undo.undo()
        window._replace_marker("bug", enemy_id="frog", enabled=False)
        assert sprite.scene() is None
        frog, = view.markers["bug"].sprites
        assert frog.opacity() < 1 and frog.pixmap().height() == 64
        window.undo.undo()
        assert encode(window.draft) == encode(doc)
        window._install_draft(base)
        assert frog.scene() is None and "bug" not in view.markers
    finally:
        window.undo.setClean()
        window.close()
        app.processEvents()


def test_linked_sewer_climbs_are_world_sized(app):
    ladder, rope = fixed_climbs(BUILTIN_ROOT, SimpleNamespace(scene_path="world/adventure/sewer_region.tscn"))
    assert not ladder.rope and rope.rope
    assert ladder.pos().y() + ladder.top == 204
    assert rope.pos().y() + rope.bottom == 517
    assert not fixed_climbs(BUILTIN_ROOT, None)
