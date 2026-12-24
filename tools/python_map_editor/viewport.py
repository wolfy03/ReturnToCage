"""Godot-style 2D coordinates rendered by Qt Graphics View."""

from dataclasses import replace
import math

from PySide6.QtCore import QLineF, QPointF, QRectF, Qt, Signal
from PySide6.QtGui import QColor, QPainter, QPainterPath, QPainterPathStroker, QPen, QTransform
from PySide6.QtWidgets import QGraphicsItem, QGraphicsScene, QGraphicsView

from environment_preview import EnvironmentPreview, environment_path
from graphics import ObjectItem, TextureCache
from ground_space import OAK_Z, PROJECTION, depth_span, is_ledge
from actor_preview import MarkerSprite
from climb_preview import ClimbPreview, fixed_climbs
from marker_item import MarkerItem
from objects import HANDLES, MAX_OBJECTS, MIN_SIZE, rotate, snap


class MapScene(QGraphicsScene):
    grid_size = 32
    show_grid = True

    def __init__(self, parent=None):
        super().__init__(parent)
        self.bounds = QRectF()
        self.environment = EnvironmentPreview()

    def set_bounds(self, width, height):
        self.bounds = QRectF(0, 0, width, height)
        self.refresh_world_rect()
        self.invalidate()

    def refresh_world_rect(self):
        margin = max(self.bounds.width(), self.bounds.height(), 1024)
        surrounding = self.bounds.adjusted(-margin, -margin, margin, margin)
        self.setSceneRect(surrounding.united(self.itemsBoundingRect()))

    def drawBackground(self, painter, rect):
        painter.fillRect(rect, QColor("#171b24"))
        inside = rect.intersected(self.bounds)
        background = self.environment.active
        if background:
            # Use the whole camera, never the dirty rectangle from a dragged item.
            view = self.parent()
            visible = view.mapToScene(view.viewport().rect()).boundingRect() if view else rect
            self.environment.draw(painter, visible, self.bounds, rect)
        else:
            painter.fillRect(inside, QColor("#202631"))
        if self.show_grid:
            scale = painter.worldTransform().m11()
            stride = self.grid_size * (4 if scale < 0.45 else 1)
            x = math.floor(inside.left() / stride) * stride
            y = math.floor(inside.top() / stride) * stride
            vertical = [QLineF(x0, inside.top(), x0, inside.bottom())
                        for x0 in range(x, math.ceil(inside.right()), stride) if x0 >= inside.left()]
            horizontal = [QLineF(inside.left(), y0, inside.right(), y0)
                          for y0 in range(y, math.ceil(inside.bottom()), stride) if y0 >= inside.top()]
            painter.setPen(QPen(QColor(23, 32, 47, 55) if background else QColor("#323b4a"), 0))
            painter.drawLines(vertical + horizontal)
        painter.setPen(QPen(QColor("#66bda9"), 0))
        painter.drawRect(self.bounds)
        painter.setPen(QPen(QColor("#8ed7c6"), 0))
        painter.drawLine(QLineF(-12, 0, 12, 0))
        painter.drawLine(QLineF(0, -12, 0, 12))


class CanvasView(QGraphicsView):
    zoom_changed = Signal(float)
    world_position_changed = Signal(QPointF)
    MIN_ZOOM = 0.02
    MAX_ZOOM = 8.0

    def __init__(self, parent=None):
        super().__init__(parent)
        self.map_scene = MapScene(self)
        self.setScene(self.map_scene)
        self.setObjectName("mapViewport")
        self.setMouseTracking(True)
        self.setRenderHint(QPainter.RenderHint.Antialiasing)
        self.setTransformationAnchor(QGraphicsView.ViewportAnchor.NoAnchor)
        self._drag_button = None
        self._drag_pos = None
        self._pan_mode = False

    @property
    def zoom(self):
        return self.transform().m11()

    def set_bounds(self, width, height):
        self.map_scene.set_bounds(width, height)

    def set_grid_visible(self, visible):
        self.map_scene.show_grid = visible
        self.map_scene.invalidate()

    def set_pan_mode(self, enabled):
        self._pan_mode = enabled
        self.viewport().setCursor(Qt.CursorShape.OpenHandCursor if enabled else Qt.CursorShape.ArrowCursor)

    def set_zoom(self, value, anchor=None):
        value = min(self.MAX_ZOOM, max(self.MIN_ZOOM, value))
        if anchor is None:
            anchor = self.viewport().rect().center()
        previous = self.mapToScene(anchor)
        self.scale(value / self.zoom, value / self.zoom)
        offset = self.mapToScene(anchor) - previous
        self.translate(offset.x(), offset.y())
        self.zoom_changed.emit(self.zoom)

    def fit_map(self):
        area = self.map_scene.bounds
        if not area.isEmpty():
            available = self.viewport().rect().adjusted(30, 30, -30, -30)
            self.set_zoom(min(available.width() / area.width(), available.height() / area.height()))
            self.centerOn(area.center())

    def wheelEvent(self, event):
        delta = event.angleDelta().y()
        if delta:
            self.set_zoom(self.zoom * (1.15 ** (delta / 120)), event.position().toPoint())
            event.accept()
        else:
            super().wheelEvent(event)

    def mousePressEvent(self, event):
        if event.button() == Qt.MouseButton.MiddleButton or (
                self._pan_mode and event.button() == Qt.MouseButton.LeftButton):
            self._drag_button = event.button()
            self._drag_pos = event.position().toPoint()
            self.viewport().setCursor(Qt.CursorShape.ClosedHandCursor)
            event.accept()
        else:
            super().mousePressEvent(event)

    def mouseMoveEvent(self, event):
        position = event.position().toPoint()
        if self._drag_button is not None and event.buttons() & self._drag_button:
            delta = position - self._drag_pos
            horizontal, vertical = self.horizontalScrollBar(), self.verticalScrollBar()
            horizontal.setValue(horizontal.value() - delta.x())
            vertical.setValue(vertical.value() - delta.y())
            self._drag_pos = position
            event.accept()
        else:
            if self._drag_button is not None:
                self._drag_button = None
                self.set_pan_mode(self._pan_mode)
            super().mouseMoveEvent(event)
        self.world_position_changed.emit(self.mapToScene(position))

    def mouseReleaseEvent(self, event):
        if event.button() == self._drag_button:
            self._drag_button = None
            self.set_pan_mode(self._pan_mode)
            event.accept()
        else:
            super().mouseReleaseEvent(event)

LIBRARY_MIME = "application/x-rtc-library"


class MapView(CanvasView):
    gesture_finished = Signal(str, object)
    preview_changed = Signal()
    asset_dropped = Signal(object, QPointF)
    marker_selected = Signal(str)
    marker_placed = Signal(str, object)
    marker_moved = Signal(str, object)

    def __init__(self):
        super().__init__()
        self.textures = TextureCache()
        self.region_id = ""
        self.objects = {}
        self.markers = {}
        self.marker_id = ""
        self.ladder = None
        self.fixed_climbs = ()
        self.climb_key = None
        self.zoom_changed.connect(self._position_badges)
        self.issue_position = None
        self.depth = None
        self.tool = "select"
        self.snap_enabled = True
        self.brush_spacing = 32
        self.gesture = None
        self.setAcceptDrops(True)
        self.viewport().setAcceptDrops(True)
        self.map_scene.selectionChanged.connect(self.viewport().update)

    def _sync_environment(self, design, source):
        path = environment_path(design, source, self.region_id)
        if self.map_scene.environment.configure(self.textures.root, path):
            self.viewport().update()

    def set_background_visible(self, visible):
        self.map_scene.environment.visible = visible
        self.viewport().update()

    def scrollContentsBy(self, dx, dy):
        super().scrollContentsBy(dx, dy)
        # Repaint all parallax layers on camera moves, but keep partial updates for edits.
        if self.map_scene.environment.active:
            self.viewport().update()

    def resizeEvent(self, event):
        super().resizeEvent(event)
        if self.map_scene.environment.active:
            self.viewport().update()

    def sync_document(self, document, selection):
        self.cancel_gesture()
        self.region_id = document.region_id
        self._sync_environment(document.design, document.source)
        scene = self.map_scene
        old = scene.blockSignals(True)
        try:
            objects = {model.id: model for model in document.objects}
            layers = {layer.id: (index, layer) for index, layer in enumerate(document.layers)}
            for key in self.objects.keys() - objects.keys():
                scene.removeItem(self.objects.pop(key))
            for key, model in objects.items():
                item = self.objects.get(key)
                order, layer = layers[model.layer_id]
                if item is None:
                    item = self.objects[key] = ObjectItem(model, self.textures)
                    scene.addItem(item)
                item.set_model(model)
                item.set_layer(layer, order)
                self._project_object(item)
                item.setSelected(key in selection and layer.visible and not layer.locked)
        finally:
            scene.blockSignals(old)
        scene.refresh_world_rect()
        self.viewport().update()

    def selected_ids(self):
        return frozenset(item.model.id for item in self.map_scene.selectedItems() if isinstance(item, ObjectItem))

    def sync_markers(self, design, selection="", source=None):
        self.cancel_gesture()
        self._sync_environment(design, source)
        # Position comes from the edited marker. Only the basis is inherited.
        bases = {row.id: row.world_transform[:4] for row in source.bindings} if source else {}
        models = {row.id: row for row in design.markers} if design else {}
        for key in self.markers.keys() - models.keys():
            removed = self.markers.pop(key)
            removed.clear_sprites()
            self.map_scene.removeItem(removed)
        for key, model in models.items():
            if key not in self.markers:
                self.markers[key] = MarkerItem(model)
                self.map_scene.addItem(self.markers[key])
            self.markers[key].set_model(model)
            self.markers[key].sync_sprites(self.textures, bases.get(key, (1, 0, 0, 1)))
            self._project_marker(self.markers[key])
        self._position_badges(self.zoom)
        key = (self.textures.terrain_root, source.scene_hash if source else None)
        if key != self.climb_key:
            self.climb_key = key
            for item in self.fixed_climbs:
                self.map_scene.removeItem(item)
            self.fixed_climbs = fixed_climbs(self.textures.terrain_root, source)
            for item in self.fixed_climbs:
                self.map_scene.addItem(item)
        if self.ladder is not None:
            self.map_scene.removeItem(self.ladder)
            self.ladder = None
        if design and design.template_ladder:
            self.ladder = ClimbPreview(design.template_ladder, -37, 80)
            self.map_scene.addItem(self.ladder)
        self.select_marker(selection)

    def _position_badges(self, zoom):
        players = {m.model.position for m in self.markers.values() if m.spawn and m.sprites}
        for item in self.markers.values():
            if item.spawn:
                item.set_badge_offset(16 * zoom if item.sprites else 0)
            elif item.point and item.model.kind == "ENTRY":
                item.set_badge_offset(-34 * zoom if item.model.position in players else 0)

    def select_marker(self, key):
        if self.marker_id in self.markers:
            previous = self.markers[self.marker_id]
            previous.active = False
            previous.update()
        self.marker_id = key if key in self.markers else ""
        if self.marker_id:
            self.map_scene.clearSelection()
            item = self.markers[self.marker_id]
            item.active = True
            item.update()
        self.marker_selected.emit(self.marker_id)

    def set_tool(self, tool):
        self.cancel_gesture()
        self.tool = tool
        self.set_pan_mode(tool == "pan")

    def snapped(self, point, stride=None):
        stride = self.map_scene.grid_size if stride is None and self.snap_enabled else stride
        return QPointF(snap(point.x(), stride), snap(point.y(), stride))

    def hit_object(self, position):
        flag = QGraphicsItem.GraphicsItemFlag.ItemIsSelectable
        return next((item for item in self.items(position) if isinstance(item, ObjectItem)
                     and item.flags() & flag), None)

    def _handles(self):
        items = self.map_scene.selectedItems()
        if self.tool == "select" and len(items) == 1 and items[0].model.type == "platform":
            return items[0], HANDLES
        return None, ()

    def placement_point(self, point):
        # Convert the click back to the XY collision plane before snapping.
        return point - QPointF(0, (self.depth or 0) * PROJECTION)

    def _project_object(self, item):
        offset = item.model.depth * PROJECTION if self.depth is not None and item.model.depth_editable else 0
        item.setTransform(QTransform.fromTranslate(0, offset))
        if item.model.type == "decoration":
            item.setZValue(item.layer_order if self.depth is None else 400 + item.model.depth)

    def _project_marker(self, item, position=None):
        pos = QPointF(*item.model.position) if position is None else position
        z = getattr(item.model, "depth", None)
        if self.depth is not None and z is not None:
            pos += QPointF(0, z * PROJECTION)
        item.setPos(pos)
        for sprite in item.sprites:
            if self.depth is None:
                sprite.setZValue(sprite.original_order)
                sprite.setPos(pos)
            else:
                at = z or 0
                if z is None and item.gather:
                    at = OAK_Z if getattr(sprite, "oak", False) else -8
                # Put sprites above the 2D terrain but below the selection handles.
                sprite.setZValue(400 + at + sprite.original_order / 1000)
                sprite.setPos(pos if z is not None else pos + QPointF(0, at * PROJECTION))

    def set_depth(self, z):
        projection_changed = (self.depth is None) != (z is None)
        self.depth = z
        if projection_changed:
            self.cancel_gesture()
            for item in self.objects.values():
                self._project_object(item)
            for item in self.markers.values():
                self._project_marker(item)
            self.map_scene.refresh_world_rect()
        # The projected surface extends outside the edited item's dirty rectangle.
        mode = QGraphicsView.ViewportUpdateMode
        self.setViewportUpdateMode(mode.FullViewportUpdate if z is not None else mode.MinimalViewportUpdate)
        self.viewport().update()

    def _draw_depth(self, painter, rect):
        painter.save()
        painter.setBrush(Qt.BrushStyle.NoBrush)
        visible = rect.adjusted(-55, -80, 55, 80)
        for item in self.map_scene.items(visible, Qt.ItemSelectionMode.IntersectsItemBoundingRect):
            if isinstance(item, MarkerItem) and item.gather and item.model.enabled and item.model.item_id == "tree_bark":
                # GroundSpace blocks the trunk at every elevation.
                z = OAK_Z if item.model.depth is None else item.model.depth
                base_y = item.y() + (OAK_Z * PROJECTION if item.model.depth is None else 0)
                area = QRectF(item.x() - 55, base_y - 43 * PROJECTION, 110, 86 * PROJECTION)
                painter.fillRect(area, QColor(252, 91, 78, 88 if abs(self.depth - z) < 43 else 30))
                painter.setPen(QPen(QColor("#ff7369"), 0))
                painter.drawRect(area)
                continue
            if not isinstance(item, ObjectItem) or item.model.type != "platform":
                continue
            span = depth_span(item.model.size, item.model.depth)
            if span is None:
                continue
            back, front = span
            active = back <= self.depth <= front
            color = QColor("#ffbe62" if is_ledge(item.model.size) else "#59e5c0")
            if item.rotation() % 180:
                color = QColor("#ff7369")
            x, top = item.x() + item.rect().left(), item.y() + item.rect().top()
            area = QRectF(x, top + back * PROJECTION, item.rect().width(), (front - back) * PROJECTION)
            painter.setPen(QPen(color, 0))
            color.setAlpha(54 if active else 14)
            painter.fillRect(area, color)
            painter.drawRect(area)
            if active:
                y = top + self.depth * PROJECTION
                line = QLineF(area.left(), y, area.right(), y)
                for ink, width in (("#192332", 4), ("#ffffff", 2)):
                    pen = QPen(QColor(ink), width)
                    pen.setCosmetic(True)
                    painter.setPen(pen)
                    painter.drawLine(line)
        painter.restore()

    def drawForeground(self, painter, rect):
        if self.depth is not None:
            self._draw_depth(painter, rect)
        item, handles = self._handles()
        radius = 4 / self.zoom
        painter.setPen(QPen(QColor("#17232a"), 0))
        painter.setBrush(QColor("#a3f0df"))
        for direction in handles:
            point = item.handle_point(direction)
            painter.drawRect(QRectF(point.x() - radius, point.y() - radius, radius * 2, radius * 2))
        if self.gesture and self.gesture["mode"] in ("rectangle", "box"):
            g = self.gesture
            painter.setPen(QPen(QColor("#a3f0df"), 0, Qt.PenStyle.DashLine))
            painter.setBrush(QColor(99, 193, 171, 45))
            painter.drawRect(QRectF(g["anchor"], g["current"]).normalized())
        if self.gesture and self.gesture["mode"] == "paint":
            for x, y in self.gesture["points"]:
                painter.drawEllipse(QPointF(x, y + (self.depth or 0) * PROJECTION), radius, radius)
        if self.issue_position is not None:
            painter.setPen(QPen(QColor("#ff626a"), 0))
            painter.setBrush(Qt.BrushStyle.NoBrush)
            painter.drawEllipse(self.issue_position, 13 / self.zoom, 13 / self.zoom)

    def mousePressEvent(self, event):
        if event.button() != Qt.MouseButton.LeftButton or self.tool == "pan":
            if event.button() == Qt.MouseButton.MiddleButton:
                self.cancel_gesture()
            super().mousePressEvent(event)
            return
        self.setFocus()
        position = event.position().toPoint()
        point = self.mapToScene(position)
        mode = self.tool
        if mode in ("place_entry", "place_escape", "place_spawn", "place_enemy", "place_gather"):
            if mode in ("place_enemy", "place_gather"):
                point = self.placement_point(point)
            self.marker_placed.emit(mode, self.snapped(point).toTuple())
            event.accept()
            return
        if mode == "select":
            hits = self.items(position)
            marker = next((item for item in hits if isinstance(item, MarkerItem)), None)
            visible = next((item for item in hits if isinstance(item, (ObjectItem, MarkerSprite))), None)
            # An actor can stand on top of a gather site. Prefer the visible
            # actor to an invisible anchor, retaining explicit editor handles.
            if isinstance(visible, MarkerSprite) and (marker is None or marker.gather or marker.enemy):
                marker = self.markers[visible.marker_id]
            self.select_marker(marker.model.id if marker else "")
            if marker:
                self.gesture = {"mode": "marker", "start": position, "anchor": point,
                                "item": marker, "active": False, "removed": ()}
                event.accept()
                return
        data = {}
        if mode == "select":
            item, handles = self._handles()
            direction = None
            if item is not None:
                inner = item.rect().adjusted(item.rect().width() / 4, item.rect().height() / 4,
                                             -item.rect().width() / 4, -item.rect().height() / 4)
                if not inner.contains(item.mapFromScene(point)):
                    distances = [(self.mapFromScene(item.handle_point(handle)) - position).manhattanLength()
                                 for handle in handles]
                    closest = min(range(len(handles)), key=distances.__getitem__)
                    if distances[closest] <= 9:
                        direction = handles[closest]
            if direction:
                mode = "resize"
                data = {"before": {item.model.id: item.model}, "direction": direction,
                        "offset": item.handle_point(direction) - point - QPointF(0, item.transform().dy())}
            else:
                item = self.hit_object(position)
                extend = event.modifiers() & (Qt.KeyboardModifier.ControlModifier | Qt.KeyboardModifier.ShiftModifier)
                if item is None:
                    mode = "box"
                    if not extend:
                        self.map_scene.clearSelection()
                else:
                    if extend:
                        item.setSelected(not item.isSelected())
                    elif not item.isSelected():
                        self.map_scene.clearSelection()
                        item.setSelected(True)
                    if not item.isSelected():
                        event.accept()
                        return
                    mode = "move"
                    data = {"before": {key: self.objects[key].model for key in self.selected_ids()},
                            "primary": item.model.id}
        if mode == "paint":
            point = self.placement_point(point)
        anchor = self.snapped(point) if mode == "rectangle" else point
        self.gesture = {"mode": mode, "start": position, "anchor": anchor, "current": anchor,
                        "active": False, "points": {}, "removed": set(), **data}
        if mode in ("paint", "erase"):
            self._update_gesture(position)
        event.accept()

    def _update_gesture(self, position):
        g = self.gesture
        point = self.mapToScene(position)
        mode = g["mode"]
        if mode in ("move", "resize", "box", "marker") and not g["active"]:
            if (position - g["start"]).manhattanLength() < 4:
                return
            g["active"] = True
        if mode == "marker":
            item = g["item"]
            g["position"] = self.snapped(QPointF(*item.model.position) + point - g["anchor"])
            self._project_marker(item, QPointF(g["position"]))
        elif mode == "move":
            primary = QPointF(*g["before"][g["primary"]].position)
            delta = self.snapped(primary + point - g["anchor"]) - primary
            for key, obj in g["before"].items():
                self.objects[key].setPos(QPointF(*obj.position) + delta)
            self.preview_changed.emit()
        elif mode == "resize":
            obj, = g["before"].values()
            local = rotate(((point + g["offset"]) - QPointF(*obj.position)).toTuple(), -obj.rotation)
            size = list(obj.size)
            center = [0.0, 0.0]
            for axis, direction in enumerate(g["direction"]):
                if direction:
                    fixed = -direction * size[axis] / 2
                    stride = self.map_scene.grid_size if self.snap_enabled else None
                    size[axis] = max(obj.minimum_size[axis], snap(direction * (local[axis] - fixed), stride))
                    center[axis] = fixed + direction * size[axis] / 2
            dx, dy = rotate(center, obj.rotation)
            item = self.objects[obj.id]
            item.setRect(-size[0] / 2, -size[1] / 2, *size)
            item.setPos(obj.position[0] + dx, obj.position[1] + dy)
            self.preview_changed.emit()
        elif mode == "paint":
            # Fill cells along fast moves as well as discrete mouse events.
            point = self.placement_point(point)
            previous = g["current"]
            stride = self.map_scene.grid_size if self.snap_enabled else self.brush_spacing
            delta = point - previous
            count = max(1, math.ceil(math.hypot(delta.x(), delta.y()) / (stride / 2)))
            for index in range(1, count + 1):
                sample = previous + delta * (index / count)
                if len(g["points"]) < MAX_OBJECTS:
                    g["points"][self.snapped(sample, stride).toTuple()] = None
        elif mode == "erase":
            self._erase_segment(g["current"], point, position, g["removed"])
        g["current"] = self.snapped(point) if mode == "rectangle" else point
        self.viewport().update()

    def _erase_segment(self, start, end, screen_position, removed):
        if start == end:
            targets = (self.hit_object(screen_position),)
        else:
            path = QPainterPath(start)
            path.lineTo(end)
            stroke = QPainterPathStroker()
            stroke.setWidth(1 / self.zoom)
            targets = self.map_scene.items(stroke.createStroke(path), Qt.ItemSelectionMode.IntersectsItemShape)
        selectable = QGraphicsItem.GraphicsItemFlag.ItemIsSelectable
        for item in targets:
            if isinstance(item, ObjectItem) and item.flags() & selectable and item.model.id not in removed:
                removed.add(item.model.id)
                item.setOpacity(0.24)

    def mouseMoveEvent(self, event):
        if self.gesture and not self._drag_button:
            position = event.position().toPoint()
            if event.buttons() & Qt.MouseButton.LeftButton:
                self._update_gesture(position)
            self.world_position_changed.emit(self.mapToScene(position))
            event.accept()
        else:
            super().mouseMoveEvent(event)

    def mouseReleaseEvent(self, event):
        if not self.gesture or event.button() != Qt.MouseButton.LeftButton:
            super().mouseReleaseEvent(event)
            return
        self._update_gesture(event.position().toPoint())
        g = self.gesture
        mode = g["mode"]
        payload = None
        if mode == "marker" and g["active"]:
            item = g["item"]
            key, position = item.model.id, g["position"].toTuple()
            self.cancel_gesture()
            self.marker_moved.emit(key, position)
            event.accept()
            return
        if mode in ("move", "resize") and g["active"]:
            payload = {}
            for key in g["before"]:
                item = self.objects[key]
                payload[key] = (item.pos().toTuple(), (item.rect().width(), item.rect().height()))
        elif mode == "rectangle":
            rect = QRectF(g["anchor"], g["current"]).normalized()
            if (event.position().toPoint() - g["start"]).manhattanLength() >= 4:
                size = max(MIN_SIZE, rect.width()), max(MIN_SIZE, rect.height())
                center = self.placement_point(rect.center()) if is_ledge(size) else rect.center()
                payload = center.toTuple(), size
        elif mode == "paint":
            payload = tuple(g["points"])
        elif mode == "erase":
            payload = g["removed"]
        elif mode == "box" and g["active"]:
            path = QPainterPath()
            path.addRect(QRectF(g["anchor"], g["current"]).normalized())
            self.map_scene.setSelectionArea(path, Qt.ItemSelectionOperation.AddToSelection,
                                            Qt.ItemSelectionMode.IntersectsItemShape)
        self.cancel_gesture()
        if payload:
            self.gesture_finished.emit(mode, payload)
        event.accept()

    def cancel_gesture(self):
        if self.gesture is None:
            return
        g, self.gesture = self.gesture, None
        if g["mode"] == "marker":
            self._project_marker(g["item"])
        for key, model in g.get("before", {}).items():
            item = self.objects[key]
            item.model = None
            item.set_model(model)
        for key in g["removed"]:
            self.objects[key].setOpacity(1)
        self.preview_changed.emit()
        self.viewport().update()

    def keyPressEvent(self, event):
        if event.key() == Qt.Key.Key_Escape:
            if self.gesture:
                self.cancel_gesture()
            else:
                self.map_scene.clearSelection()
                self.select_marker("")
            event.accept()
        else:
            super().keyPressEvent(event)

    def dragEnterEvent(self, event):
        if event.mimeData().hasFormat(LIBRARY_MIME):
            event.acceptProposedAction()

    def dragMoveEvent(self, event):
        if event.mimeData().hasFormat(LIBRARY_MIME):
            event.acceptProposedAction()

    def dropEvent(self, event):
        if event.mimeData().hasFormat(LIBRARY_MIME):
            self.asset_dropped.emit(bytes(event.mimeData().data(LIBRARY_MIME)),
                                    self.snapped(self.placement_point(self.mapToScene(event.position().toPoint()))))
            event.acceptProposedAction()
