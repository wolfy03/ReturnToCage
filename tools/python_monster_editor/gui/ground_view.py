"""Interactive ground-plane inspection. The target and height are local view state."""

from math import hypot, isfinite

from PySide6.QtCore import QPointF, QRectF, Qt, Signal
from PySide6.QtGui import QColor, QPainter, QPainterPath, QPen
from PySide6.QtWidgets import (QCheckBox, QComboBox, QDoubleSpinBox, QHBoxLayout, QLabel,
                               QVBoxLayout, QWidget)

from rtcmonster.ground import MELEE_DEPTH, rat_weapon, sections


class GroundPlot(QWidget):
    target_changed = Signal(float, float)
    colors = ("#73b7ff", "#68e5be", "#ffae65")

    def __init__(self):
        super().__init__()
        self.setMinimumSize(180, 150)
        self.setCursor(Qt.CursorShape.CrossCursor)
        self.areas = ()
        self.extent = 100
        self.target = (0, 0)

    def scale_factor(self):
        return (min(self.width(), self.height()) - 48) / (2 * self.extent)

    def mousePressEvent(self, event):
        if event.buttons() & Qt.MouseButton.LeftButton:
            offset = event.position() - QPointF(self.width() / 2, self.height() / 2)
            self.target_changed.emit(offset.x() / self.scale_factor(), offset.y() / self.scale_factor())

    def mouseMoveEvent(self, event):
        self.mousePressEvent(event)

    def paintEvent(self, event):
        with QPainter(self) as painter:
            painter.fillRect(self.rect(), QColor("#171f2a"))
            painter.setRenderHint(QPainter.RenderHint.Antialiasing)
            scale = self.scale_factor()
            painter.translate(self.width() / 2, self.height() / 2)
            w, h = self.width() / 2, self.height() / 2
            painter.setPen(QPen(QColor("#455469"), 1))
            painter.drawLine(QPointF(-w, 0), QPointF(w, 0))
            painter.drawLine(QPointF(0, -h), QPointF(0, h))
            painter.setPen(QColor("#c0d0e4"))
            painter.drawText(QPointF(w - 28, -6), "+X")
            painter.drawText(QPointF(6, h - 6), "+Z")
            painter.drawText(QPointF(6, 16 - h), "−Z")
            for area, color in zip(self.areas, self.colors):
                if area is None or area.radius <= area.inner:
                    continue
                radius = area.radius * scale
                path = QPainterPath()
                path.addEllipse(QPointF(), radius, radius)
                if area.inner:
                    path.addEllipse(QPointF(), area.inner * scale, area.inner * scale)
                if isfinite(area.depth) and area.depth < area.radius:
                    band = QPainterPath()
                    half = area.depth * scale
                    band.addRect(QRectF(-radius, -half, 2 * radius, 2 * half))
                    path = path.intersected(band)
                fill = QColor(color)
                fill.setAlpha(38)
                painter.setBrush(fill)
                painter.setPen(QPen(QColor(color), 1.6))
                painter.drawPath(path)
            painter.setBrush(QColor("#eef5ff"))
            painter.setPen(QPen(QColor("#132030"), 2))
            painter.drawEllipse(QPointF(), 5, 5)
            x, z = self.target
            point = QPointF(x * scale, z * scale)
            painter.setPen(QPen(QColor("#ffffff"), 1.5, Qt.PenStyle.DashLine))
            painter.drawLine(QPointF(), point)
            painter.setPen(QPen(QColor("#ffffff"), 2))
            painter.setBrush(QColor("#d64067"))
            painter.drawEllipse(point, 6, 6)


class GroundView(QWidget):
    def __init__(self):
        super().__init__()
        self.data = None
        layout = QVBoxLayout(self)
        header = QHBoxLayout()
        self.patterns = QComboBox()
        self.patterns.setSizeAdjustPolicy(QComboBox.SizeAdjustPolicy.AdjustToMinimumContentsLengthWithIcon)
        self.full = QCheckBox("추격 범위까지 보기")
        header.addWidget(self.patterns, 1)
        header.addWidget(self.full)
        layout.addLayout(header)
        self.plot = GroundPlot()
        layout.addWidget(self.plot, 1)
        inputs = QHBoxLayout()
        self.x, self.z, self.y = (QDoubleSpinBox() for _ in range(3))
        self.x.setValue(32)
        for field, label in zip((self.x, self.z, self.y), ("ΔX", "ΔZ", "ΔY")):
            field.setRange(-5000, 5000)
            field.setDecimals(1)
            field.setToolTip("몬스터 기준 대상의 위치 (px)")
            inputs.addWidget(QLabel(label))
            inputs.addWidget(field)
            field.valueChanged.connect(self.refresh)
        layout.addLayout(inputs)
        self.status = QLabel()
        self.status.setWordWrap(True)
        layout.addWidget(self.status)
        note = QLabel(f"클릭하거나 끌어 대상 이동 · ΔY는 높이 차이 · 근접 타격 |ΔZ| ≤ {MELEE_DEPTH} px\n"
                      "현재 거리만 비교합니다. 도약 중 이동, 지형, 재사용 대기시간은 제외합니다.")
        note.setWordWrap(True)
        layout.addWidget(note)
        self.plot.target_changed.connect(self.set_target)
        self.patterns.currentIndexChanged.connect(self.refresh)
        self.full.toggled.connect(self.refresh)
        self.set_session(None)

    def set_session(self, session):
        self.data = session.document.data if session else None
        self.setEnabled(self.data is not None)
        previous = self.patterns.currentData()
        self.patterns.blockSignals(True)
        self.patterns.clear()
        self.patterns.setPlaceholderText("공격 패턴 없음")
        if self.data:
            weapon = rat_weapon(self.data)
            if weapon:
                self.patterns.setPlaceholderText({"bow": "활 · 단독 발사 거리만 표시", "shield": "방패 · 단독 정면 기준",
                                                 "melee": "근접 · 정면 기준", "spear": "창 · 단독 조준선 위 기준"}[weapon])
            for pattern in self.data["attack_patterns"]:
                self.patterns.addItem(pattern["display_name"] or pattern["id"], pattern["id"])
            self.patterns.setCurrentIndex(max(0, self.patterns.findData(previous)))
        self.patterns.blockSignals(False)
        self.refresh()

    def set_target(self, x, z):
        self.x.setValue(x)
        self.z.setValue(z)

    def refresh(self):
        if self.data is None:
            self.plot.areas = ()
            self.plot.update()
            self.status.setText("몬스터 문서를 열어 거리 판정을 확인하세요.")
            return
        index = self.patterns.currentIndex()
        pattern = self.data["attack_patterns"][index] if index >= 0 else None
        x, z, y = self.x.value(), self.z.value(), self.y.value()
        areas = sections(self.data, pattern, y)
        self.plot.areas = areas
        self.plot.target = x, z
        visible = areas if self.full.isChecked() or areas[1] is None else areas[1:]
        self.plot.extent = max(MELEE_DEPTH, max(a.radius for a in visible if a)) * 1.15
        self.plot.update()
        labels = []
        for name, area, color in zip(("추격", "공격 시작", "타격"), areas, self.plot.colors):
            result = "미지원" if area is None else "안" if area.contains(x, z) else "밖"
            labels.append(f'<span style="color:{color}">{name} 범위 {result}</span>')
        status = " &nbsp; ".join(labels) + f"<br>지면 {hypot(x, z):.1f} px · 공간 {hypot(x, z, y):.1f} px"
        if rat_weapon(self.data) in ("shield", "spear", "bow"):
            status += "<br>단독 행동 기준입니다. 대형을 이룰 때의 위치와 연계 공격 조건은 제외합니다."
        self.status.setText(status)
