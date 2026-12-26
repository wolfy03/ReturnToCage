"""Preview the single-texture layers used by Godot's forest and sewer presets."""

from dataclasses import dataclass
from math import ceil, floor, isfinite
import re

from PySide6.QtCore import QRectF, Qt
from PySide6.QtGui import QColor, QImageReader, QPainter, QPixmap

from objects import validate_texture
from terrain_atlas import BUILTIN_ROOT, project_file

PRESETS = {f"{name}_region": f"res://world/environment/presets/{name}_environment.tres"
           for name in ("forest", "sewer")}
PRESETS.update({
    "forest_fern": PRESETS["forest_region"],
    "forest_brook": "res://world/environment/presets/forest_environment_2.tres",
    "forest_ridge": "res://world/environment/presets/forest_environment_3.tres",
    "forest_orchard": "res://world/environment/presets/forest_environment_4.tres",
    "mouse_village_region": PRESETS["forest_region"],
})
WIDTH, HEIGHT = 1280, 720


def environment_path(design, source, region_id):
    if design is not None:
        return design.environment.path
    # Older terrain-only imports have no RegionEnvironment.
    if source is not None:
        region_id = source.region_path.rsplit("/", 1)[-1].removesuffix(".tres")
    return PRESETS.get(region_id, "")


def _file(root, relative):
    if root is not None:
        try:
            return project_file(root, relative)
        except (OSError, ValueError, RuntimeError):
            pass
    return project_file(BUILTIN_ROOT, relative)


def _vector(value):
    x, y = map(float, value.removeprefix("Vector2(").removesuffix(")").split(","))
    if not all(isfinite(v) and abs(v) <= 100000 for v in (x, y)):
        raise ValueError("Invalid background vector")
    return x, y


@dataclass(frozen=True)
class Layer:
    image: QPixmap
    cover: bool
    scroll: tuple
    repeat: float
    z: int
    fit_height: bool = False


def _load_preset(root, path):
    # Only read data from the shipped texture-only presets. Never execute scripts.
    with _file(root, path.removeprefix("res://")).open("rb") as stream:
        text = stream.read(65537)
    if len(text) > 65536:
        raise ValueError("Oversized environment")
    textures, layers = {}, {}
    sections = re.split(r"(?m)^\[", text.decode("utf-8-sig"))
    for section in sections:
        header, _, body = section.partition("]")
        attrs = dict(re.findall(r'(\w+)="([^"]*)"', header))
        if header.startswith("ext_resource ") and attrs.get("type") == "Texture2D":
            textures[attrs["id"]] = attrs["path"].removeprefix("res://")
        elif header.startswith("sub_resource "):
            layers[attrs["id"]] = dict(re.findall(r"(?m)^(\w+) = (.*)$", body))
        elif header == "resource":
            order = re.findall(r'SubResource\("([^"]+)"\)', body)
            color = re.search(r"fallback_color = Color\(([^)]+)\)", body)
            backdrop = QColor.fromRgbF(*map(float, color[1].split(","))) if color else QColor("#162133")
            break
    else:
        raise ValueError("Missing environment definition")

    if len(order) > 8:
        raise ValueError("Too many preview layers")
    result = []
    for key in order:
        data = layers[key]
        if data.get("enabled", "").strip() == "false":
            continue
        ref = data["texture"].strip().removeprefix('ExtResource("').removesuffix('")')
        relative = textures[ref]
        validate_texture(relative)
        if not relative.startswith("assets/backgrounds/"):
            raise ValueError("Invalid background texture")
        reader = QImageReader(str(_file(root, relative)), b"PNG")
        if not reader.size().isValid() or max(reader.size().toTuple()) > 4096:
            raise ValueError("Invalid background dimensions")
        image = QPixmap.fromImage(reader.read())
        if image.isNull():
            raise ValueError("Unreadable background")
        scroll = _vector(data.get("scroll_scale", "Vector2(0, 0)").strip())
        repeat, _ = _vector(data.get("repeat_size", "Vector2(0, 0)").strip())
        result.append(Layer(image, int(data.get("fit_mode", 0)) == 1, scroll, repeat,
                            int(data.get("z_index", -1000)), int(data.get("fit_mode", 0)) == 3))
    return backdrop, sorted(result, key=lambda layer: layer.z)


class EnvironmentPreview:
    def __init__(self):
        self.key = None
        self.layers = []
        self.visible = True

    def invalidate(self):
        self.key = None

    def configure(self, root, path):
        if self.key == (root, path):
            return False
        self.key = (root, path)
        self.layers = []
        if path in PRESETS.values():
            try:
                self.color, self.layers = _load_preset(root, path)
            except (KeyError, ValueError, TypeError, OverflowError, OSError, RuntimeError):
                # A missing or incomplete preset must not prevent editing the map.
                pass
        return True

    @property
    def active(self):
        return self.visible and bool(self.layers)

    def draw(self, painter, visible, bounds, exposed):
        # At high zoom we see a crop of the game's 1280 x 720 camera. For an
        # overview, expand the camera to cover the visible portion of the map.
        camera = QRectF(visible)
        # When the whole map fits along an axis, leave the surrounding
        # workspace clear. At game scale the camera can extend past the map.
        if visible.width() > max(bounds.width(), WIDTH):
            camera.setLeft(max(visible.left(), bounds.left()))
            camera.setRight(min(visible.right(), bounds.right()))
        if visible.height() > max(bounds.height(), HEIGHT):
            camera.setTop(max(visible.top(), bounds.top()))
            camera.setBottom(min(visible.bottom(), bounds.bottom()))
        exposed = exposed.intersected(camera)
        if exposed.isEmpty():
            return
        width, height = max(WIDTH, camera.width()), max(HEIGHT, camera.height())
        center = camera.center()
        left, top = center.x() - width / 2, center.y() - height / 2
        painter.save()
        painter.setRenderHint(QPainter.RenderHint.Antialiasing, False)
        painter.setRenderHint(QPainter.RenderHint.SmoothPixmapTransform)
        painter.setClipRect(exposed, Qt.ClipOperation.IntersectClip)
        painter.fillRect(exposed, self.color)
        for layer in self.layers:
            image = layer.image
            scale = height / HEIGHT
            if layer.cover:
                scale = max(width / image.width(), height / image.height())
            elif layer.fit_height:
                scale = height / image.height()
            w, h = image.width() * scale, image.height() * scale
            x = center.x() - left * layer.scroll[0] - w / 2
            y = center.y() - top * layer.scroll[1] - h / 2
            step = layer.repeat * height / HEIGHT
            if step >= 1:
                x += floor((exposed.left() - x) / step) * step
                count = min(ceil((exposed.right() - x) / step), 64)
            else:
                count = 1
            for i in range(count):
                painter.drawPixmap(QRectF(x + i * step, y, w, h), image, QRectF(image.rect()))
        painter.restore()
