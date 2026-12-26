"""Backgrounds are presentation only. Check transforms, project assets and offline behavior."""
from pathlib import Path

import pytest

pytest.importorskip("PySide6")
from PySide6.QtCore import QRectF, QSettings
from PySide6.QtGui import QImage, QPainter
from PySide6.QtWidgets import QApplication

from document import MapDocument, encode
from environment_preview import EnvironmentPreview, PRESETS, environment_path
from region_design import RegionDesign, RegionEnvironment
from window import MainWindow


@pytest.fixture(scope="module")
def app():
    return QApplication.instance() or QApplication([])


def render(preview, x, y, width=1280, height=720):
    result = QImage(width, height, QImage.Format.Format_RGB32)
    camera = QRectF(x, y, width, height)
    with QPainter(result) as painter:
        painter.translate(-x, -y)
        preview.draw(painter, camera, QRectF(0, 0, 3120, 900), camera)
    return result


@pytest.mark.parametrize("region", ["forest_region", "forest_brook", "forest_ridge", "forest_orchard"])
def test_forest_scrolls_at_game_speed_and_repeats(app, region):
    preview = EnvironmentPreview()
    preview.configure(None, PRESETS[region])
    assert all(layer.image.size().toTuple() == (2560, 1440) for layer in preview.layers)
    assert [layer.fit_height for layer in preview.layers] == [False, True, True]
    assert [layer.z for layer in preview.layers] == [-1000, -600, -200]
    assert [layer.scroll for layer in preview.layers] == [(0, 0), (0.25, 0.85), (0.55, 1)]
    # At camera origin (560, 80) Godot scrolls the mid layer by (140, 68)
    # and the near layer by (308, 80). Include pixels beyond the first tile.
    for layer, dx, dy in zip(preview.layers, (0, 140, 308), (0, 68, 80)):
        preview.layers = [layer]
        original = render(preview, 0, 0)
        moved = render(preview, 560, 80)
        assert moved.copy(0, 0, 1280 - dx, 720 - dy) == original.copy(dx, dy, 1280 - dx, 720 - dy)
        if dx:
            assert moved.copy(1280 - dx, 0, dx, 720 - dy) == original.copy(0, dy, dx, 720 - dy)
            assert moved != original


def test_sewer_is_fixed_and_centered_at_zoom(app):
    preview = EnvironmentPreview()
    preview.configure(None, PRESETS["sewer_region"])
    wall, = preview.layers
    assert wall.cover and wall.image.size().toTuple() == (2560, 1440)
    image = render(preview, 0, 0)
    assert image == render(preview, 240, -80)
    expected = image.copy(320, 180, 640, 360)
    crop = render(preview, 320, 180, 640, 360)
    # Qt's bilinear sampling can round a channel differently at a clipped origin.
    assert max(abs(a - b) for a, b in zip(expected.constBits(), crop.constBits())) <= 1
    assert image.pixelColor(640, 60) != image.pixelColor(0, 0)


def test_project_preset_and_invalid_reference(app, tmp_path):
    preview = EnvironmentPreview()
    preset = PRESETS["forest_region"]
    relative = preset.removeprefix("res://")
    file = tmp_path / relative
    file.parent.mkdir(parents=True)
    original = (Path(__file__).resolve().parents[3] / relative).read_text(encoding="utf-8")
    file.write_text(original.replace("0.25, 0.85", "0.4, 0.85"), encoding="utf-8")
    preview.configure(tmp_path, preset)
    assert preview.layers[1].scroll == (0.4, 0.85)
    file.write_text(original.replace("forest_far.png", "../outside.png"), encoding="utf-8")
    preview.invalidate()
    preview.configure(tmp_path, preset)
    assert not preview.active
    assert environment_path(None, None, "forest_region") == preset
    assert environment_path(RegionDesign(), None, "forest_region") == ""


def test_changing_environment_undo_visibility_and_draft(app, tmp_path):
    window = MainWindow(QSettings(str(tmp_path / "view.ini"), QSettings.Format.IniFormat))
    document = MapDocument("trial", design=RegionDesign(environment=RegionEnvironment(PRESETS["forest_region"])))
    try:
        window._install_draft(document)
        scene = window.view.map_scene
        preview = scene.environment
        assert len(preview.layers) == 3 and not scene.items()
        window.background_action.trigger()
        assert not preview.active and not window.dirty and encode(window.draft) == encode(document)
        window.background_action.trigger()
        window.environment_path.setText(PRESETS["sewer_region"])
        window._save_environment()
        assert len(preview.layers) == 1
        window.undo.undo()
        assert len(preview.layers) == 3 and not window.dirty
        window.undo.redo()
        assert len(preview.layers) == 1
        window._install_draft(MapDocument())
        assert not preview.active
    finally:
        window.undo.clear()
        window.close()
        window.deleteLater()
        app.processEvents()
