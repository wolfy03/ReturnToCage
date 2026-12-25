"""Read the first resting frame and transform of a Godot character without running game code."""

from dataclasses import dataclass
import re

from PySide6.QtCore import QRect, Qt
from PySide6.QtGui import QPixmap, QTransform
from PySide6.QtWidgets import QGraphicsPixmapItem

from objects import validate_texture
from preview_resource import external_refs, property_value, reference_id, resource_text, vector
from region_design import enemy_sources
from terrain_atlas import BUILTIN_ROOT


class MarkerSprite(QGraphicsPixmapItem):
    """A world-sized image with an independently selectable editor anchor."""

    def __init__(self, pixmap, key, z):
        super().__init__(pixmap)
        self.marker_id = key
        self.original_order = z
        self.setAcceptedMouseButtons(Qt.MouseButton.NoButton)
        self.setZValue(z)
        self.setOffset(-pixmap.width() / 2, -pixmap.height() / 2)


@dataclass(frozen=True)
class ActorFrame:
    image: QPixmap
    transform: QTransform
    smooth: bool

    def sprite(self, key):
        item = MarkerSprite(self.image, key, 100)
        item.setTransform(self.transform)
        if self.smooth:
            item.setTransformationMode(Qt.TransformationMode.SmoothTransformation)
        return item


def _idle_frame(frames, animation):
    for block in frames.split('"frames":')[1:]:
        name = re.search(r'"name":\s*&?"([^"]+)"', block)
        if name and name[1] == animation:
            frame = re.search(r'"texture":\s*SubResource\("([^"]+)"\)', block)
            if frame:
                break
    else:
        raise ValueError("No idle atlas frame")
    atlas = re.search(r'(?m)^\[sub_resource type="AtlasTexture" id="' + re.escape(frame[1]) +
                      r'"\]\s*([^\[]+)', frames)
    if not atlas:
        raise ValueError("Missing atlas")
    path = external_refs(frames)[reference_id(property_value(atlas[1], "atlas"))].removeprefix("res://")
    validate_texture(path)
    region = property_value(atlas[1], "region").removeprefix("Rect2(").removesuffix(")")
    x, y, w, h = (int(float(n)) for n in region.split(","))
    return path, QRect(x, y, w, h)


def _load_frame(root, textures, enemy_id):
    if enemy_id:
        if root not in textures.enemy_files:
            textures.enemy_files[root] = enemy_sources(root)
        definition = resource_text(root, textures.enemy_files[root][enemy_id], ".tres")
        scene_path = external_refs(definition)[reference_id(property_value(definition, "actor_scene"))]
        scene = resource_text(root, scene_path, ".tscn")
        profile_path = property_value(scene, "animation_profile_path").strip('"')
    else:
        profile_path = "presentation/player/player_animation_profile.tres"
    profile = resource_text(root, profile_path, ".tres")
    frames_path = external_refs(profile)[reference_id(property_value(profile, "sprite_frames"))]
    animation = property_value(profile, "idle_animation", "idle").lstrip("&").strip('"')
    path, region = _idle_frame(resource_text(root, frames_path, ".tres"), animation)
    image = textures.lookup(path)
    if not region.isValid() or not image.rect().contains(region):
        raise ValueError("Frame outside the texture")
    sx, sy = vector(profile, "visual_scale", (1, 1))
    if property_value(profile, "faces_right_by_default") == "false":
        sx = -sx
    transform = QTransform.fromScale(sx, sy)
    transform.translate(*vector(profile, "visual_offset", (0, 0)))
    smooth = not enemy_id or property_value(profile, "texture_filter", "1") == "2"
    return ActorFrame(image.copy(region), transform, smooth)


def actor_frame(textures, enemy_id=None):
    """None selects the playable hamster. Unknown actors keep their edit handles."""
    key = (textures.root, enemy_id)
    if key not in textures.frames:
        if len(textures.frames) >= 128:
            textures.frames.clear()
        textures.frames[key] = None
        for root in dict.fromkeys((textures.terrain_root, BUILTIN_ROOT)):
            try:
                textures.frames[key] = _load_frame(root, textures, enemy_id)
                break
            except (ValueError, OSError, KeyError, OverflowError, RuntimeError):
                continue
    return textures.frames[key]
