"""Read the visual-only Sprite2D children of the game's gather scenes."""

import re

from PySide6.QtCore import QPointF, Qt
from PySide6.QtGui import QColor, QPainter, QPen, QPixmap, QPixmapCache, QPolygonF, QTransform
from PySide6.QtWidgets import QGraphicsPolygonItem

from actor_preview import MarkerSprite
from objects import validate_texture
from preview_resource import external_refs, property_value, reference_id, resource_text, vector
from region_design import GATHER_BASE_Y
from terrain_atlas import BUILTIN_ROOT

GATHER_ICONS = tuple(GATHER_BASE_Y)


def _read_scene(root, item):
    text = resource_text(root, f"world/adventure/gather/{item}.tscn", ".tscn")
    refs = external_refs(text)
    sprites = {}
    glint = None
    for header, body in re.findall(r"(?m)^\[node ([^\n]+)\]\s*([^\[]*)", text):
        attrs = dict(re.findall(r'(\w+)="([^"]*)"', header))
        if attrs.get("type") == "Sprite2D" and attrs.get("parent") == ".":
            path = refs[reference_id(property_value(body, "texture"))].removeprefix("res://")
            validate_texture(path)
            sprites[attrs["name"]] = path, body
        elif attrs.get("parent") == "Harvest" and attrs.get("name") == "Glint":
            glint = body
    if "Harvest" not in sprites:
        raise ValueError("Missing Harvest sprite")
    return sprites, glint


def _scene(item, textures):
    root = textures.terrain_root if textures else BUILTIN_ROOT
    key = (root, item)
    if textures and key in textures.gather_scenes:
        return textures.gather_scenes[key]
    result = {}, None
    for base in dict.fromkeys((root, BUILTIN_ROOT)):
        try:
            result = _read_scene(base, item)
            break
        except (ValueError, OSError, KeyError, RuntimeError):
            continue
    if textures:
        textures.gather_scenes[key] = result
    return result


def gather_icon(item, textures=None):
    sprites, _ = _scene(item, textures)
    if not sprites:
        return QPixmap()
    path, _ = sprites["Harvest"]
    return textures.lookup(path) if textures else QPixmap(str(BUILTIN_ROOT / path))


def _color(body, name):
    value = property_value(body, name, "Color(1, 1, 1, 1)")
    return QColor.fromRgbF(*map(float, value.removeprefix("Color(").removesuffix(")").split(",")))


def _tint(source, color):
    if color == QColor("white"):
        return source
    key = f"rtc-tinted-{source.cacheKey()}-{color.rgba()}"
    tinted = QPixmapCache.find(key)
    if tinted is None:
        tinted = source.copy()
        with QPainter(tinted) as painter:
            painter.setCompositionMode(QPainter.CompositionMode.CompositionMode_Multiply)
            painter.fillRect(tinted.rect(), color)
            painter.setCompositionMode(QPainter.CompositionMode.CompositionMode_DestinationIn)
            painter.drawPixmap(0, 0, source)
        QPixmapCache.insert(key, tinted)
    return tinted


def _add_glint(sprite, body):
    value = property_value(body, "polygon").removeprefix("PackedVector2Array(").removesuffix(")")
    coords = list(map(float, value.split(",")))
    polygon = QPolygonF([QPointF(x, y) for x, y in zip(coords[::2], coords[1::2])])
    glint = QGraphicsPolygonItem(polygon, sprite)
    glint.setPos(*vector(body, "position", (0, 0)))
    glint.setPen(QPen(Qt.PenStyle.NoPen))
    glint.setBrush(_color(body, "color"))
    glint.setAcceptedMouseButtons(Qt.MouseButton.NoButton)


def make_sprites(model, textures, basis):
    sprites, glint = _scene(model.item_id, textures)
    result = []
    try:
        for name, (path, body) in sprites.items():
            if name == "Oak" and path == "assets/decorations/forest/gather/oak.png":
                variant = int(model.position[0] // 540) % 4
                if variant:
                    path = f"assets/decorations/forest/gather/oak_{variant + 1}.png"
            image = textures.lookup(path)
            if image.isNull():
                return ()
            image = _tint(image, _color(body, "modulate"))
            item = MarkerSprite(image, model.id, int(property_value(body, "z_index", "0")))
            item.oak = name == "Oak"
            transform = QTransform(*basis, 0, 0)
            transform.translate(*vector(body, "position", (0, 0)))
            transform.scale(*vector(body, "scale", (1, 1)))
            item.setTransform(transform)
            if property_value(body, "texture_filter") != "1":
                item.setTransformationMode(Qt.TransformationMode.SmoothTransformation)
            if name == "Harvest" and glint:
                _add_glint(item, glint)
            result.append(item)
    except (ValueError, TypeError, OverflowError):
        return ()
    return tuple(result)
