"""Screen-sized markers drawn over world-space terrain."""

from PySide6.QtCore import QPointF, QRectF, Qt
from PySide6.QtGui import QColor, QPen, QPixmap, QPolygonF
from PySide6.QtWidgets import QGraphicsItem

from actor_preview import MarkerSprite, actor_frame
from region_design import EnemySpawn, GatherPoint, RegionPoint, SpawnPoint
from strings import tr
from gather_preview import gather_icon, make_sprites


class MarkerItem(QGraphicsItem):
    def __init__(self, model):
        super().__init__()
        self.sprites = ()
        self._art_key = None
        self.setFlag(QGraphicsItem.GraphicsItemFlag.ItemIgnoresTransformations)
        self.setFlag(QGraphicsItem.GraphicsItemFlag.ItemSendsGeometryChanges)
        self.setAcceptedMouseButtons(Qt.MouseButton.NoButton)
        self.setZValue(1000)
        self.badge_offset = 0
        self.active = False
        self.issue = False
        self.set_model(model)

    def set_model(self, model):
        self.model = model
        self.point = isinstance(model, RegionPoint)
        self.spawn = isinstance(model, SpawnPoint)
        self.enemy = isinstance(model, EnemySpawn)
        self.gather = isinstance(model, GatherPoint)
        if self.gather:
            name = tr("item_" + model.item_id, model.item_id)
            self.label = f"{name} ×{model.amount} · {model.interaction_id}"
        elif self.enemy:
            self.label = f"{model.enemy_id} · {model.spawn_id}"
        else:
            self.label = model.point_id if self.point else f"Slot {model.spawn_index + 1}"
        if getattr(model, "depth", None) is not None:
            self.label += f" · Z {model.depth:+g}"
        self.setToolTip(f"{model.kind} · {self.label}" if self.point else self.label)
        self.setPos(*model.position)
        self.update()

    def itemChange(self, change, value):
        if change == QGraphicsItem.GraphicsItemChange.ItemPositionHasChanged:
            for sprite in self.sprites:
                sprite.setPos(value)
        return super().itemChange(change, value)

    def clear_sprites(self):
        for sprite in self.sprites:
            self.scene().removeItem(sprite)
        self.sprites = ()
        self._art_key = None

    def sync_sprites(self, textures, basis):
        model = self.model
        visual = (model.item_id if self.gather else model.enemy_id if self.enemy else
                  model.kind if self.point else "player")
        key = (type(model), visual, basis, textures.root)
        if key != self._art_key:
            self.clear_sprites()
            self._art_key = key
            if self.gather:
                self.icon = gather_icon(model.item_id, textures)
                self.sprites = make_sprites(model, textures, basis)
                if not self.sprites and self.icon.isNull():
                    # WorldHelpers.add_interaction uses this polygon for items without artwork.
                    self._square(42, "#8b6f47")
            elif self.spawn or self.enemy:
                frame = actor_frame(textures, model.enemy_id if self.enemy else None)
                if frame is not None:
                    self.sprites = (frame.sprite(model.id),)
            elif model.kind == "ESCAPE":
                self._square(40, "#315b63")
            for sprite in self.sprites:
                sprite.setPos(self.pos())
                self.scene().addItem(sprite)
        for sprite in self.sprites:
            sprite.setOpacity(1.0 if getattr(model, "enabled", True) else 0.32)
            sprite.setToolTip(self.toolTip())
        self.update()

    def _square(self, size, color):
        image = QPixmap(size, size)
        image.fill(QColor(color))
        self.sprites = (MarkerSprite(image, self.model.id, 10),)

    def set_badge_offset(self, offset):
        if offset != self.badge_offset:
            self.prepareGeometryChange()
            self.badge_offset = offset
            self.update()

    def boundingRect(self):
        if self.gather:
            return QRectF(-14, -14, 28, 28)
        if self.enemy:
            return QRectF(-14, -24, 28, 28)
        rect = QRectF(-11, -24, 22, 26) if self.point else QRectF(-10, 1, 20, 22)
        return rect.translated(0, self.badge_offset)

    def paint(self, painter, option, widget=None):
        painter.translate(0, self.badge_offset)
        outline = "#ff626a" if self.issue else "#ffffff" if self.active else "#1c2430"
        painter.setPen(QPen(QColor(outline), 2))
        if self.sprites and not self.point and not self.spawn:
            # Keep the anchor clickable without painting over the game sprite.
            painter.translate(0, -10 if self.enemy else 0)
            if self.issue or self.active:
                painter.setPen(QPen(QColor(outline), 2))
                painter.setBrush(Qt.BrushStyle.NoBrush)
                painter.drawRoundedRect(QRectF(-12, -12, 24, 24), 4, 4)
            if not self.model.enabled:
                painter.setPen(QPen(QColor("#f38073"), 3))
                painter.drawLine(-8, 8, 8, -8)
        elif self.gather:
            painter.setPen(QPen(QColor(outline if self.active or self.issue else "#78d8af"), 2))
            painter.setBrush(QColor("#172e2c"))
            painter.drawEllipse(QRectF(-12, -12, 24, 24))
            if not self.icon.isNull():
                target = QRectF(-5, -10, 10, 20) if self.model.item_id == "tree_bark" else QRectF(-10, -4, 20, 8)
                painter.drawPixmap(target, self.icon, QRectF(self.icon.rect()))
            else:
                painter.setPen(QColor("#a0ebc8"))
                painter.drawText(self.boundingRect(), Qt.AlignmentFlag.AlignCenter, self.model.item_id[0].upper())
            if not self.model.enabled:
                painter.setPen(QPen(QColor("#f38073"), 3))
                painter.drawLine(-8, 8, 8, -8)
        elif self.enemy:
            # A diamond standing on the spawn position; hollow when the spawn is disabled.
            painter.setBrush(QColor("#e0625f") if self.model.enabled else Qt.BrushStyle.NoBrush)
            painter.drawPolygon(QPolygonF([QPointF(0, 0), QPointF(-9, -10), QPointF(0, -20), QPointF(9, -10)]))
        elif self.point:
            entry = self.model.kind == "ENTRY"
            painter.setBrush(QColor("#78d8af" if entry else "#ffc178"))
            tip = QPointF(0, 0)
            if entry:
                painter.drawPolygon(QPolygonF([tip, QPointF(-9, -18), QPointF(9, -18)]))
            else:
                painter.drawPolygon(QPolygonF([tip, QPointF(-9, -10), QPointF(0, -21), QPointF(9, -10)]))
        else:
            painter.setBrush(QColor("#90c9ff"))
            painter.drawEllipse(QRectF(-8, 3, 16, 16))
            painter.setPen(QColor("#132539"))
            painter.drawText(QRectF(-8, 3, 16, 16), Qt.AlignmentFlag.AlignCenter, str(self.model.spawn_index + 1))
