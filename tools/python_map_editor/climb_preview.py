"""Non-interactive climbing geometry matching ClimbableArea2D._draw()."""

import re

from PySide6.QtCore import QPointF, QRectF, Qt
from PySide6.QtGui import QColor, QPen
from PySide6.QtWidgets import QGraphicsItem

from preview_resource import external_refs, property_value, reference_id, resource_text, vector
from terrain_atlas import BUILTIN_ROOT


class ClimbPreview(QGraphicsItem):
    def __init__(self, position, top, bottom, rope=False):
        super().__init__()
        self.setAcceptedMouseButtons(Qt.MouseButton.NoButton)
        self.setPos(*position)
        self.setZValue(-1)
        self.top, self.bottom, self.rope = top, bottom, rope

    def boundingRect(self):
        edge = 3 if self.rope else 18
        return QRectF(-edge, self.top - 2, edge * 2, self.bottom - self.top + 4)

    def paint(self, painter, option, widget=None):
        if self.rope:
            painter.setPen(QPen(QColor("#cbb98d"), 5, Qt.PenStyle.SolidLine, Qt.PenCapStyle.FlatCap))
            painter.drawLine(QPointF(0, self.top), QPointF(0, self.bottom))
            return
        painter.setPen(QPen(QColor("#c89f54"), 4, Qt.PenStyle.SolidLine, Qt.PenCapStyle.FlatCap))
        for x in (-16, 16):
            painter.drawLine(QPointF(x, self.top), QPointF(x, self.bottom))
        painter.setPen(QPen(QColor("#c89f54"), 3, Qt.PenStyle.SolidLine, Qt.PenCapStyle.FlatCap))
        y = self.top
        while y <= self.bottom:
            painter.drawLine(QPointF(-16, y), QPointF(16, y))
            y += 22


def fixed_climbs(root, source):
    """Read the sewer's root-level ladder and rope without adding them to the draft."""
    if not source or source.scene_path != "world/adventure/sewer_region.tscn":
        return ()
    for base in dict.fromkeys((root, BUILTIN_ROOT)):
        try:
            text = resource_text(base, source.scene_path, ".tscn")
            break
        except (ValueError, OSError, RuntimeError):
            continue
    else:
        return ()
    refs = external_refs(text)
    nodes = {}
    for header, body in re.findall(r"(?m)^\[node ([^\n]+)\]\s*([^\[]*)", text):
        attrs = dict(re.findall(r'(\w+)="([^"]*)"', header))
        nodes[attrs.get("parent"), attrs.get("name")] = body
    result = []
    for (parent, name), body in nodes.items():
        if parent != "." or not property_value(body, "top_marker"):
            continue
        try:
            path = refs[reference_id(property_value(body, "definition"))]
            if path not in ("res://data/content/climbing/ladder.tres", "res://data/content/climbing/rope.tres"):
                continue
            pos = vector(body, "position", (0, 0))
            top = vector(nodes[name, "Top"], "position", (0, 0))[1]
            bottom = vector(nodes[name, "Bottom"], "position", (0, 0))[1]
            if top < bottom:
                result.append(ClimbPreview(pos, top, bottom, path.endswith("/rope.tres")))
        except (ValueError, KeyError):
            continue
    return result
