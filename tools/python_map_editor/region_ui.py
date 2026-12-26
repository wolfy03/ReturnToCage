"""Region design tools that operate entirely on the current Python document."""

from dataclasses import replace
from pathlib import Path

from PySide6.QtCore import Qt
from PySide6.QtGui import QIcon, QUndoCommand
from PySide6.QtWidgets import (
    QCheckBox, QComboBox, QDoubleSpinBox, QFileDialog, QFormLayout, QInputDialog, QLabel, QLineEdit,
    QListWidget, QPushButton, QSpinBox, QTabWidget, QVBoxLayout, QWidget,
)

from actor_preview import actor_frame
from environment_preview import PRESETS
from gather_preview import GATHER_ICONS, gather_icon
from ground_space import BACK, FRONT
from objects import MAX_GEOMETRY, DocumentError
from placement_presets import capture_preset, load_preset
from region_design import (
    SPAWN_SLOTS, Connection, EnemySpawn, GatherPoint, RegionDesign, RegionEnvironment, RegionPoint, SpawnPoint,
    enemy_sources, discover_items, gather_ground_position, unique_gather_id, unique_spawn_id,
)
from region_index import INDEXED, NOT_INDEXED, IndexedRegion
from strings import tr


class DesignEdit(QUndoCommand):
    def __init__(self, window, after, selection, label):
        super().__init__(tr(label))
        self.window = window
        self.before = window.draft.design, window.view.marker_id
        self.after = after, selection

    def redo(self):
        self.window._apply_design(*self.after)

    def undo(self):
        self.window._apply_design(*self.before)


def _button(label, callback):
    button = QPushButton(tr(label))
    button.clicked.connect(callback)
    return button


def _resource_combo():
    combo = QComboBox()
    combo.setEditable(True)
    combo.setInsertPolicy(QComboBox.InsertPolicy.NoInsert)
    combo.setSizeAdjustPolicy(QComboBox.SizeAdjustPolicy.AdjustToMinimumContentsLengthWithIcon)
    combo.setMinimumContentsLength(14)
    return combo


def _resource_id(combo):
    # A chosen label has a translated prefix. Typed values are raw project IDs.
    if combo.currentIndex() >= 0 and combo.currentText() == combo.itemText(combo.currentIndex()):
        return combo.currentData()
    return combo.currentText().strip()


def _choose_resource(combo, item):
    index = combo.findData(item)
    combo.setCurrentIndex(index)
    if index < 0:
        combo.setEditText(item)


class RegionMixin:
    def _build_region_dock(self):
        self.region_index = {}
        tabs = self.region_tabs = QTabWidget()
        panel = QWidget()
        marker_layout = QVBoxLayout(panel)
        # Placement setting for the "place enemy" tool. It is independent of the
        # selected marker: the form below edits an existing marker and is disabled
        # without a selection, so it cannot double as the placement choice.
        self.enemy_palette = QComboBox()
        self.enemy_palette.setEditable(True)
        self.enemy_palette.setInsertPolicy(QComboBox.InsertPolicy.NoInsert)
        self.enemy_palette.setObjectName("enemy_palette")
        self.enemy_palette.setToolTip(tr("enemy_palette_hint"))
        self.enemy_palette.lineEdit().setMaxLength(64)
        palette = QFormLayout()
        palette.addRow(tr("enemy_palette"), self.enemy_palette)
        self.gather_palette = _resource_combo()
        self.gather_palette.setToolTip(tr("gather_hint"))
        self.gather_palette.setObjectName("gather_palette")
        palette.addRow(tr("gather_palette"), self.gather_palette)
        self.gather_snap = QCheckBox(tr("gather_snap"))
        self.gather_snap.setToolTip(tr("gather_snap_tip"))
        self.gather_snap.setChecked(True)
        palette.addRow("", self.gather_snap)
        marker_layout.addLayout(palette)
        self.marker_list = QListWidget()
        self.marker_list.currentRowChanged.connect(self._marker_clicked)
        marker_layout.addWidget(self.marker_list)
        self.marker_form = QWidget()
        form = QFormLayout(self.marker_form)
        self.point_name = QLineEdit()
        self.point_name.setMaxLength(64)
        self.marker_x, self.marker_y = QDoubleSpinBox(), QDoubleSpinBox()
        self.marker_z = QDoubleSpinBox()
        self.marker_z.setDecimals(3)
        for field in (self.marker_x, self.marker_y):
            field.setRange(-MAX_GEOMETRY, MAX_GEOMETRY)
            field.setDecimals(6)
        self.landing = QCheckBox()
        self.slot = QSpinBox()
        self.slot.setRange(1, SPAWN_SLOTS)
        self.enemy_id = QComboBox()
        self.enemy_id.setEditable(True)
        self.enemy_id.setInsertPolicy(QComboBox.InsertPolicy.NoInsert)
        self.enemy_spawn_id = QLineEdit()
        self.enemy_spawn_id.setMaxLength(64)
        self.enemy_enabled = QCheckBox()
        self.gather_item = _resource_combo()
        self.gather_id = QLineEdit()
        self.gather_id.setMaxLength(64)
        self.gather_amount = QSpinBox()
        self.gather_amount.setRange(1, 2_147_483_647)
        self.gather_enabled = QCheckBox()
        for key, field in (("point_id", self.point_name), ("enemy_id", self.enemy_id),
                           ("enemy_spawn_id", self.enemy_spawn_id),
                           ("gather_item", self.gather_item), ("gather_id", self.gather_id),
                           ("gather_amount", self.gather_amount), ("gather_enabled", self.gather_enabled), ("x", self.marker_x), ("y", self.marker_y),
                           ("z", self.marker_z), ("requires_landing", self.landing), ("spawn_slot", self.slot),
                           ("enemy_enabled", self.enemy_enabled)):
            form.addRow(tr(key), field)
        form.addRow(_button("apply_region", self._save_marker), _button("delete", self._delete_marker))
        marker_layout.addWidget(self.marker_form)
        tabs.addTab(panel, tr("region_markers"))

        panel = QWidget()
        form = QFormLayout(panel)
        self.connection_list = QListWidget()
        self.exit_id = QComboBox()
        self.destination = QComboBox()
        self.destination.setEditable(True)
        self.entry_target = QComboBox()
        self.entry_target.setEditable(True)
        self.destination_status = QLabel()
        self.destination.currentTextChanged.connect(self._connection_destination_changed)
        form.addRow(self.connection_list)
        form.addRow(tr("exit_id"), self.exit_id)
        form.addRow(tr("destination_region"), self.destination)
        form.addRow(tr("destination_entry"), self.entry_target)
        form.addRow(tr("external_state"), self.destination_status)
        form.addRow(_button("add_connection", self._add_connection), _button("delete", self._remove_connection))
        form.addRow(_button("index_regions", self._index_region_files))
        tabs.addTab(panel, tr("connections"))

        panel = QWidget()
        form = QFormLayout(panel)
        self.environment_path, self.environment_uid, self.environment_color = QLineEdit(), QLineEdit(), QLineEdit()
        self.environment_preset = QComboBox()
        self.environment_preset.addItem(tr("custom_environment"), "")
        for region in ("forest_region", "forest_brook", "forest_ridge", "forest_orchard", "sewer_region"):
            self.environment_preset.addItem(tr("preset_" + region), PRESETS[region])
        self.environment_preset.activated.connect(self._choose_environment)
        self.environment_path.textChanged.connect(self._sync_environment_preset)
        form.addRow(tr("environment_preset"), self.environment_preset)
        for key, field in (("environment_path", self.environment_path), ("environment_uid", self.environment_uid),
                           ("environment_color", self.environment_color)):
            form.addRow(tr(key), field)
        form.addRow(_button("apply_region", self._save_environment))
        self.design_notice = QLabel()
        self.design_notice.setWordWrap(True)
        tabs.addTab(panel, tr("environment"))
        container = QWidget()
        layout = QVBoxLayout(container)
        layout.addWidget(self.design_notice)
        layout.addWidget(tabs)
        self.region_dock = self._dock("region_design", container, Qt.DockWidgetArea.RightDockWidgetArea)
        self.region_tabs.currentChanged.connect(self._connection_tab_changed)
        self.tabifyDockWidget(self.inspector_dock, self.region_dock)
        self.inspector_dock.raise_()
        self.view.marker_selected.connect(self._show_marker)
        self.view.marker_placed.connect(self._place_marker)
        self.view.marker_moved.connect(self._move_marker)

    def _region_actions(self):
        menu = self.menuBar().addMenu(tr("region"))
        menu.addAction(self.wizard_action)
        for key in ("place_entry", "place_escape", "place_spawn", "place_enemy", "place_gather"):
            action = self._action(key, lambda enabled, key=key: self._select_region_tool(key) if enabled else None,
                                  checked=False)
            self.tool_group.addAction(action)
            self.tool_actions[key] = action
            menu.addAction(action)
        presets = menu.addMenu(tr("placement_presets"))
        presets.addAction(self._action("capture_preset", self._capture_placement))
        presets.addAction(self._action("apply_preset", self._apply_placement))
        return menu

    def _select_region_tool(self, key):
        self._set_tool(key)
        if key in ("place_enemy", "place_gather"):
            # Show where the enemy kind is chosen; the choice stays put while placing.
            self.region_dock.show()
            self.region_dock.raise_()
            self.region_tabs.setCurrentIndex(0)
            palette = self.gather_palette if key == "place_gather" else self.enemy_palette
            if key == "place_gather":
                self._refresh_gather_choices()
                self.statusBar().showMessage(tr("gather_hint"), 7000)
            palette.setFocus(Qt.FocusReason.OtherFocusReason)

    def _capture_placement(self):
        models = sorted(self._selected_models(), key=lambda item: item.id)
        if not models:
            self._edit_error(tr("preset_selection_required"))
            return
        name, ok = QInputDialog.getText(self, tr("capture_preset"), tr("preset_name"))
        if ok:
            try:
                payload = capture_preset(name.strip(), models)
                self.settings.setValue(f"placement/{self._new_id('preset')}", payload)
            except DocumentError as error:
                self._edit_error(error)

    def _apply_placement(self):
        self.settings.beginGroup("placement")
        try:
            presets = [load_preset(self.settings.value(key, type=str)) for key in self.settings.childKeys()]
        except DocumentError as error:
            self._edit_error(error)
            return
        finally:
            self.settings.endGroup()
        if not presets:
            self._edit_error(tr("no_placement_presets"))
            return
        labels = [f"{index + 1} · {name}" for index, (name, _) in enumerate(presets)]
        label, ok = QInputDialog.getItem(self, tr("apply_preset"), tr("preset_name"), labels, editable=False)
        if not ok:
            return
        models = presets[labels.index(label)][1]
        anchor = self.view.snapped(self.view.mapToScene(self.view.viewport().rect().center()))
        allowed = self._editable_layers()
        try:
            if any(model.layer_id not in allowed for model in models):
                raise DocumentError(tr("locked_layer"))
            items = tuple(replace(model, id=self._new_id(model.type),
                                  position=(anchor.x() + model.position[0], anchor.y() + model.position[1]))
                          for model in models)
            self._commit("apply_preset", (*self.draft.objects, *items), selection=[item.id for item in items])
        except DocumentError as error:
            self._edit_error(error)

    def _design(self):
        return self.draft.design or RegionDesign()

    def _change_design(self, design, selection="", label="region_design"):
        if design != self._design():
            self.undo.push(DesignEdit(self, design, selection, label))

    def _apply_design(self, design, selection):
        self.draft = replace(self.draft, design=design)
        self._sync_region_design(selection)
        self._refresh_godot_actions()

    def _sync_region_design(self, selection=""):
        design = self._design()
        self.marker_rows = design.markers
        self.marker_list.blockSignals(True)
        self.marker_list.clear()
        for row in self.marker_rows:
            if isinstance(row, GatherPoint):
                label = tr("item_" + row.item_id, row.item_id)
                text = f"{tr('gather')} · {label} ×{row.amount} · {row.interaction_id}"
                if not row.enabled:
                    text += f" · {tr('enemy_disabled')}"
            elif isinstance(row, EnemySpawn):
                text = f"{tr('enemy_spawn')} · {row.enemy_id} · {row.spawn_id}" + ("" if row.enabled else f" · {tr('enemy_disabled')}")
            else:
                text = f"{row.kind} · {row.point_id}" if isinstance(row, RegionPoint) else f"{tr('spawn_slot')} {row.spawn_index + 1}"
            if isinstance(row, (EnemySpawn, GatherPoint)) and row.depth is not None:
                text += f" · Z {row.depth:+g}"
            self.marker_list.addItem(text)
        self._refresh_enemy_choices()
        self._refresh_gather_choices()
        self.marker_list.blockSignals(False)
        self._populate_connections()
        previous_exit = self.exit_id.currentText()
        self.exit_id.clear()
        self.exit_id.addItems(sorted({row.point_id for row in design.region_points if row.kind == "ESCAPE"}))
        if previous_exit:
            self.exit_id.setCurrentText(previous_exit)
        for field, value in ((self.environment_path, design.environment.path), (self.environment_uid, design.environment.uid),
                             (self.environment_color, design.environment.loading_color)):
            field.setText(value)
        self.design_notice.setText(tr("design_connections_unsupported" if design.connections else "design_export_ready")
                                   if self.draft.design is not None else tr("design_import_preserved") if self.draft.source else "")
        self.design_notice.setVisible(bool(self.design_notice.text()))
        self._refresh_region_choices()
        self.view.sync_markers(self.draft.design, selection, self.draft.source)
        if self.marker_list.currentItem() is not None:
            self.marker_list.scrollToItem(self.marker_list.currentItem())

    def _marker_clicked(self, index):
        if index >= 0:
            row = self.marker_rows[index]
            self.view.select_marker(row.id)
            self.view.centerOn(self.view.markers[row.id].pos())

    def _show_marker(self, key):
        index = next((i for i, row in enumerate(self.marker_rows) if row.id == key), -1)
        self.marker_list.blockSignals(True)
        self.marker_list.setCurrentRow(index)
        self.marker_list.blockSignals(False)
        self.marker_form.setEnabled(index >= 0)
        self.marker_form.setVisible(index >= 0)
        if index < 0:
            return
        row = self.marker_rows[index]
        point = isinstance(row, RegionPoint)
        enemy = isinstance(row, EnemySpawn)
        self.marker_form.layout().setRowVisible(self.point_name, point)
        self.marker_form.layout().setRowVisible(self.landing, point)
        gather = isinstance(row, GatherPoint)
        self.marker_form.layout().setRowVisible(self.marker_z, enemy or gather)
        if enemy or gather:
            self.marker_z.setRange(BACK - 1 if gather else BACK, FRONT)
            self.marker_z.setSpecialValueText(tr("z_auto") if gather else "")
            self.marker_z.setValue(row.depth if row.depth is not None else BACK - 1)
        self.marker_form.layout().setRowVisible(self.slot, isinstance(row, SpawnPoint))
        for field in (self.gather_item, self.gather_id, self.gather_amount, self.gather_enabled):
            self.marker_form.layout().setRowVisible(field, gather)
        for field in (self.enemy_id, self.enemy_spawn_id, self.enemy_enabled):
            self.marker_form.layout().setRowVisible(field, enemy)
        self.marker_x.setValue(row.position[0])
        self.marker_y.setValue(row.position[1])
        if gather:
            self.region_dock.show()
            self.region_dock.raise_()
            self.region_tabs.setCurrentIndex(0)
            _choose_resource(self.gather_item, row.item_id)
            self.gather_id.setText(row.interaction_id)
            self.gather_amount.setValue(row.amount)
            self.gather_enabled.setChecked(row.enabled)
            return
        if enemy:
            self.enemy_id.setCurrentText(row.enemy_id)
            self.enemy_spawn_id.setText(row.spawn_id)
            self.enemy_enabled.setChecked(row.enabled)
            return
        self.point_name.setText(row.point_id if point else "")
        self.landing.setChecked(point and row.requires_landing)
        self.slot.setValue(1 if point else row.spawn_index + 1)

    def _place_marker(self, mode, position):
        try:
            self._add_marker(mode, position)
        except DocumentError as error:
            self._edit_error(error)
            return
        self.region_dock.show()
        self.region_dock.raise_()
        self.region_tabs.setCurrentIndex(0)

    def _add_marker(self, mode, position):
        design = self._design()
        if mode == "place_gather":
            if design.gather_points is None and self.draft.source is not None:
                raise DocumentError(tr("gather_reimport"))
            item = _resource_id(self.gather_palette)
            if self.gather_snap.isChecked():
                position = gather_ground_position(position, item, self.draft.objects, depth=self.view.depth)
            row = GatherPoint(self._new_id("gather"), unique_gather_id(item, design), item, position, 2,
                              depth=self.view.depth)
            self._change_design(replace(design, gather_points=(*(design.gather_points or ()), row)), row.id)
            return
        if mode == "place_enemy":
            if design.enemy_spawns is None and self.draft.source is not None:
                # The linked Scene may already hold enemy markers this draft never read.
                raise DocumentError(tr("enemy_reimport_required"))
            enemy = self.enemy_palette.currentText().strip()
            if not enemy:
                raise DocumentError(tr("enemy_id_required"))
            try:
                spawn_id = unique_spawn_id(enemy, (row.spawn_id for row in design.enemy_spawns or ()))
            except DocumentError as error:
                raise DocumentError(tr("enemy_id_invalid")) from error
            row = EnemySpawn(self._new_id("enemy"), spawn_id, enemy, position, depth=self.view.depth or 0)
            self._change_design(replace(design, enemy_spawns=(*(design.enemy_spawns or ()), row)), row.id)
            return
        if mode == "place_spawn":
            slot = next((i for i in range(SPAWN_SLOTS) if all(row.spawn_index != i for row in design.spawn_points)), None)
            if slot is None:
                raise DocumentError(tr("no_spawn_slot"))
            row = SpawnPoint(self._new_id("spawn"), slot, position)
            design = replace(design, spawn_points=(*design.spawn_points, row))
        else:
            kind = "ENTRY" if mode == "place_entry" else "ESCAPE"
            key = self._new_id(kind.lower())
            row = RegionPoint(key, kind, key, position)
            design = replace(design, region_points=(*design.region_points, row))
        self._change_design(design, row.id)

    def _replace_marker(self, key, **values):
        row = next((row for row in self.marker_rows if row.id == key), None)
        if row is None:
            return
        field = ("gather_points" if isinstance(row, GatherPoint)
                 else "enemy_spawns" if isinstance(row, EnemySpawn)
                 else "region_points" if isinstance(row, RegionPoint) else "spawn_points")
        design = self._design()
        updated = tuple(replace(item, **values) if item.id == key else item for item in getattr(design, field))
        self._change_design(replace(design, **{field: updated}), key)

    def _move_marker(self, key, position):
        try:
            row = next((row for row in self.marker_rows if row.id == key), None)
            if isinstance(row, GatherPoint) and self.gather_snap.isChecked():
                bindings = self.draft.source.bindings if self.draft.source else ()
                scale_y = next((b.world_transform[3] for b in bindings if b.id == key), 1)
                position = gather_ground_position(position, row.item_id, self.draft.objects, scale_y, row.depth)
            self._replace_marker(key, position=position)
        except DocumentError as error:
            self._edit_error(error)

    def _save_marker(self):
        key = self.view.marker_id
        row = next((row for row in self.marker_rows if row.id == key), None)
        if row is None:
            return
        if isinstance(row, GatherPoint):
            change = {"item_id": _resource_id(self.gather_item), "interaction_id": self.gather_id.text().strip(),
                      "amount": self.gather_amount.value(), "enabled": self.gather_enabled.isChecked()}
        elif isinstance(row, EnemySpawn):
            change = {"enemy_id": self.enemy_id.currentText().strip(), "spawn_id": self.enemy_spawn_id.text().strip(),
                      "enabled": self.enemy_enabled.isChecked()}
        else:
            change = {"point_id": self.point_name.text().strip(), "requires_landing": self.landing.isChecked()} if isinstance(row, RegionPoint) else {"spawn_index": self.slot.value() - 1}
        try:
            # Spin boxes round for display. Preserve components the user did not edit.
            if isinstance(row, (EnemySpawn, GatherPoint)):
                z = self.marker_z.value()
                if row.depth is None or abs(z - row.depth) > 0.0005:
                    change["depth"] = None if z < BACK else z
            position = tuple(old if abs(field.value() - old) <= 0.0000005 else field.value()
                             for field, old in zip((self.marker_x, self.marker_y), row.position))
            self._replace_marker(key, position=position, **change)
        except DocumentError as error:
            self._edit_error(error)

    def _delete_marker(self):
        key = self.view.marker_id
        if key:
            design = self._design()
            enemies = design.enemy_spawns
            gathers = design.gather_points
            self._change_design(replace(design, region_points=tuple(row for row in design.region_points if row.id != key),
                                        spawn_points=tuple(row for row in design.spawn_points if row.id != key),
                                        gather_points=None if gathers is None else tuple(row for row in gathers if row.id != key),
                                        enemy_spawns=None if enemies is None else tuple(row for row in enemies if row.id != key)))

    def _refresh_gather_choices(self):
        placed = {row.item_id for row in self._design().gather_points or ()}
        known = set(discover_items(self.view.textures.terrain_root))
        first = tuple(GATHER_ICONS)
        choices = (*first, *sorted((placed | known) - set(first)))
        for combo in (self.gather_palette, self.gather_item):
            current = _resource_id(combo) or first[0]
            combo.blockSignals(True)
            combo.clear()
            for item in choices:
                name = tr("item_" + item, "")
                combo.addItem(QIcon(gather_icon(item, self.view.textures)), f"{name} · {item}" if name else item, item)
            _choose_resource(combo, current)
            combo.blockSignals(False)

    def _refresh_enemy_choices(self):
        """Offer the project's enemies and those already placed; any ID may still be typed."""
        placed = {row.enemy_id for row in self._design().enemy_spawns or ()}
        textures = self.view.textures
        files = enemy_sources(textures.terrain_root)
        textures.enemy_files[textures.terrain_root] = files
        known = set(files) | set(getattr(self, "_enemy_catalog", ()))
        choices = sorted(placed | known)
        for combo, fallback in ((self.enemy_palette, choices[0] if choices else ""), (self.enemy_id, "")):
            current = combo.currentText()
            combo.blockSignals(True)
            combo.clear()
            for enemy in choices:
                frame = actor_frame(self.view.textures, enemy)
                combo.addItem(QIcon(frame.image) if frame else QIcon(), enemy)
            # Keep the highlighted item in step with the text, so the arrow keys
            # continue from the kind that is actually shown.
            wanted = current or fallback
            index = combo.findText(wanted)
            if index >= 0:
                combo.setCurrentIndex(index)
            else:
                combo.setCurrentIndex(-1)
                combo.setEditText(wanted)
            combo.blockSignals(False)

    def _sync_environment_preset(self, path):
        self.environment_preset.setCurrentIndex(max(0, self.environment_preset.findData(path)))

    def _choose_environment(self, index):
        path = self.environment_preset.itemData(index)
        if not path:
            self.environment_path.setFocus()
            self.environment_path.selectAll()
        elif path != self.environment_path.text():
            self.environment_uid.clear()
            self.environment_path.setText(path)

    def _save_environment(self):
        try:
            environment = RegionEnvironment(*(field.text().strip() for field in
                                            (self.environment_path, self.environment_uid, self.environment_color)))
            self._change_design(replace(self._design(), environment=environment), self.view.marker_id)
        except DocumentError as error:
            self._edit_error(error)

    def _refresh_region_choices(self):
        previous = self.destination.currentText()
        regions = self.region_index.keys() | {item["id"] for item in self._regions or ()} | {self._values()[0]}
        self.destination.blockSignals(True)
        self.destination.clear()
        self.destination.addItems(sorted(regions))
        self.destination.setCurrentText(previous or self._values()[0])
        self.destination.blockSignals(False)
        self._refresh_entry_choices(self.destination.currentText())

    def _refresh_entry_choices(self, key):
        previous = self.entry_target.currentText()
        record = self.region_index.get(key)
        if key == self._values()[0]:
            entries = {point.point_id for point in self._design().region_points if point.kind == "ENTRY"}
            status = "local"
        else:
            entries = set(record.current_entries or ()) if record else set()
            status = record.state if record else NOT_INDEXED
            if record and status == INDEXED and record.entries is None:
                status = "entries_unavailable"
        self.destination_status.setText(tr(f"index_{status}"))
        self.destination_status.setToolTip(str(record.path) if record else "")
        self.entry_target.clear()
        self.entry_target.addItems(sorted(entries))
        if previous in entries:
            self.entry_target.setCurrentText(previous)

    def _connection_text(self, link):
        if link.region_id == self._values()[0]:
            state = "local"
        else:
            record = self.region_index.get(link.region_id)
            state = record.state if record else NOT_INDEXED
            if record and state == INDEXED and record.entries is None:
                state = "entries_unavailable"
        return f"{link.exit_id} → {link.region_id} / {link.entry_id} · {tr(f'index_{state}')}"

    def _refresh_index_labels(self):
        self._refresh_region_choices()
        self._populate_connections(self.connection_list.currentRow())

    def _populate_connections(self, selection=-1):
        self.connection_list.clear()
        for link in self._design().connections:
            self.connection_list.addItem(self._connection_text(link))
        self.connection_list.setCurrentRow(selection)

    def _connection_tab_changed(self, index):
        if index == 1:
            self._recheck_region_index()

    def _connection_destination_changed(self, destination):
        self._recheck_region_index(destination)
        self._refresh_entry_choices(destination)

    def _recheck_region_index(self, destination=None):
        checked = {key: row.recheck() if destination is None or key == destination else row
                   for key, row in self.region_index.items()}
        if checked != self.region_index:
            self.region_index = checked
            self._refresh_index_labels()
            self._invalidate_validation()

    def _index_region_files(self):
        names, _ = QFileDialog.getOpenFileNames(self, tr("index_regions"), self._last_folder(), tr("document_filter"))
        if not names:
            return
        index = {}
        try:
            for name in names:
                record = IndexedRegion.read(Path(name))
                if record.region_id in index:
                    raise DocumentError(f"중복 지역 ID · {record.region_id}")
                index[record.region_id] = record
        except (OSError, DocumentError) as error:
            self._edit_error(error)
            return
        self.region_index = index
        self._refresh_index_labels()
        self._invalidate_validation()

    def _add_connection(self):
        try:
            link = Connection(self.exit_id.currentText().strip(), self.destination.currentText().strip(),
                              self.entry_target.currentText().strip())
            design = self._design()
            self._change_design(replace(design, connections=(*design.connections, link)), self.view.marker_id)
        except DocumentError as error:
            self._edit_error(error)

    def _remove_connection(self):
        index = self.connection_list.currentRow()
        if index >= 0:
            design = self._design()
            self._change_design(replace(design, connections=design.connections[:index] + design.connections[index + 1:]),
                                self.view.marker_id)
