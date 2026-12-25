@tool
extends EditorPlugin

const Catalog := preload("catalog.gd")
const Placement := preload("placement.gd")
const PaletteTree := preload("palette_tree.gd")
const ExportFilter := preload("export_filter.gd")
const Layers := preload("field_layers.gd")
const Stroke := preload("terrain_stroke.gd")
const TerrainCommands := preload("terrain_commands.gd")
const Resize := preload("platform_resize.gd")
const DecorationStroke := preload("decoration_stroke.gd")
const Maintenance := preload("field_maintenance.gd")
const Wizard := preload("region_wizard.gd")
const Presets := preload("preset_tools.gd")
const Visualization := preload("field_visualization.gd")
const RegionDesignDialog := preload("level_design_dialog.gd")
const RegionDesign := preload("level_design.gd")
const Traversal := preload("traversal_controller.gd")

var _catalog := Catalog.new()
var _export_filter := ExportFilter.new()
var _dock: VBoxContainer
var _tree: Tree
var _search: LineEdit
var _scene_label: Label
var _status: RichTextLabel
var _enabled: CheckButton
var _snap: CheckButton
var _interval: SpinBox
var _use_depth: CheckButton
var _placement_depth: SpinBox
var _nested: CheckButton
var _drop_surface: Control
var _drag: Dictionary = {}
var _drag_preset: Resource
var _drag_root: Node2D
var _filesystem: EditorFileSystem
var _layers := Layers.new()
var _mode: OptionButton
var _layer_menu: OptionButton
var _layer_visible: CheckBox
var _layer_locked: CheckBox
var _preview_pending := false
var _stroke: Stroke
var _stroke_root: Node2D
var _stroke_parent: Node2D
var _stroke_transform: Transform2D
var _stroke_history: UndoRedo
var _stroke_version: int
var _stroke_obstacle: bool
var _canvas_overlay: Control
var _tool_surface: Control
var _resize: Resize
var _decoration: DecorationStroke
var _decoration_path: String
var _brush_controls: VBoxContainer
var _spacing: SpinBox
var _rotation: SpinBox
var _scale_min: SpinBox
var _scale_max: SpinBox
var _seed: SpinBox
var _flip: CheckBox
var _avoid: CheckBox
var _maintenance := Maintenance.new()
var _wizard: Wizard
var _region_design: RegionDesignDialog
var _traversal: Traversal
var _overlay_region: RegionDefinition
var _visualization := Visualization.new()
var _preset_dialog: ConfirmationDialog
var _preset_name: LineEdit
var _created_region_path := ""
var _maintenance_dialog: ConfirmationDialog
var _conflicts: ItemList
var _conflict_nodes: Array[Node] = []
var _confirm_action: Callable

func _enter_tree() -> void:
	_dock = VBoxContainer.new()
	_dock.name = "Field Editor"
	_dock.custom_minimum_size.x = 220
	_enabled = _toggle("Placement enabled", true)
	_enabled.toggled.connect(func(_value: bool) -> void:
		_cancel_drag()
		_cancel_stroke()
		_sync_tool_surface())
	_scene_label = Label.new()
	_scene_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_dock.add_child(_scene_label)
	_search = LineEdit.new()
	_search.placeholder_text = "Search name, ID, path or category"
	_dock.add_child(_search)
	_tree = PaletteTree.new()
	_tree.hide_root = true
	_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tree.custom_minimum_size.y = 120
	_tree.drag_started.connect(_start_drag)
	_dock.add_child(_tree)
	_snap = _toggle("Grid snap (Alt bypass)", true)
	_interval = SpinBox.new()
	_interval.min_value = 1
	_interval.max_value = 1024
	_interval.value = 32
	_interval.suffix = "px"
	_dock.add_child(_interval)
	_use_depth = _toggle("Set placement Z", false)
	_placement_depth = SpinBox.new()
	_placement_depth.min_value = GroundSpace.BACK
	_placement_depth.max_value = GroundSpace.FRONT
	_placement_depth.suffix = "px"
	_placement_depth.hide()
	_use_depth.toggled.connect(_placement_depth.set_visible)
	_dock.add_child(_placement_depth)
	_nested = _toggle("Use selected Node2D group", false)
	_add_terrain_controls()
	_add_maintenance_controls()
	_add_creation_controls()
	_traversal = Traversal.new()
	add_child(_traversal)
	_region_design = RegionDesignDialog.new()
	_region_design.traversal = _traversal
	_region_design.traversal_edge_selected.connect(func(index: int) -> void:
		_visualization.selected_edge = index
		update_overlays())
	_region_design.editor = self
	_region_design.catalog = _catalog
	_region_design.maintenance = _maintenance
	_region_design.analyze_requested = _show_spawn_results
	_dock.add_child(_region_design)
	_traversal.changed.connect(func() -> void:
		_visualization.traversal = _traversal.report
		update_overlays()
		if _region_design.visible and _region_design.page.selected == 5:
			_region_design._refresh(5))
	get_undo_redo().version_changed.connect(_traversal.invalidate)
	EditorInterface.get_inspector().property_edited.connect(_traversal_property_edited)
	var design := Button.new()
	design.text = "Region Design"
	design.pressed.connect(func() -> void: _region_design.show_region(_field_root()))
	_dock.add_child(design)
	var validate := Button.new()
	validate.text = "Validate field"
	validate.pressed.connect(_validate)
	_dock.add_child(validate)
	_status = RichTextLabel.new()
	_status.custom_minimum_size.y = 68
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.text = "Drag an asset into the 2D viewport."
	_dock.add_child(_status)
	add_control_to_dock(DOCK_SLOT_LEFT_BR, _dock)
	add_export_plugin(_export_filter)
	_search.text_changed.connect(func(_value: String) -> void: _populate())
	_filesystem = EditorInterface.get_resource_filesystem()
	_filesystem.filesystem_changed.connect(_rebuild)
	scene_changed.connect(_scene_changed)
	EditorInterface.get_selection().selection_changed.connect(_selection_changed)
	get_tree().node_added.connect(_layer_tree_changed)
	get_tree().node_removed.connect(_layer_tree_changed)
	set_input_event_forwarding_always_enabled()
	set_force_draw_over_forwarding_enabled()
	_scene_changed(EditorInterface.get_edited_scene_root())
	_rebuild.call_deferred()

func _exit_tree() -> void:
	get_undo_redo().version_changed.disconnect(_traversal.invalidate)
	EditorInterface.get_inspector().property_edited.disconnect(_traversal_property_edited)
	_traversal.clear()
	_traversal.queue_free()
	_cancel_drag()
	_cancel_stroke()
	_layers.restore()
	if is_instance_valid(_tool_surface):
		_tool_surface.queue_free()
	get_tree().node_added.disconnect(_layer_tree_changed)
	get_tree().node_removed.disconnect(_layer_tree_changed)
	_filesystem.filesystem_changed.disconnect(_rebuild)
	scene_changed.disconnect(_scene_changed)
	EditorInterface.get_selection().selection_changed.disconnect(_selection_changed)
	remove_export_plugin(_export_filter)
	remove_control_from_docks(_dock)
	_dock.queue_free()
	_dock = null

func _toggle(label: String, initial: bool) -> CheckButton:
	var button := CheckButton.new()
	button.text = label
	button.button_pressed = initial
	_dock.add_child(button)
	return button

func _rebuild() -> void:
	_traversal.invalidate()
	if not is_instance_valid(_dock):
		return
	_catalog.rebuild(_filesystem.get_filesystem())
	_overlay_region = RegionDesign.region_for(_field_root(), _catalog)
	_populate()
	_validate_created_region.call_deferred()

func _populate() -> void:
	_tree.clear()
	var root := _tree.create_item()
	var groups: Dictionary[String, TreeItem] = {}
	var icons := {"Terrain": "StaticBody2D", "Enemy": "Marker2D", "Gather": "Marker2D",
		"Region Points": "Marker2D", "Spawns": "Marker2D", "Climbables": "Area2D", "Decorations": "Sprite2D", "Presets": "PackedScene"}
	for entry in _catalog.search(_search.text):
		var category: String = entry.category
		if not groups.has(category):
			groups[category] = _tree.create_item(root)
			groups[category].set_text(0, category)
			groups[category].set_selectable(0, false)
		var item := _tree.create_item(groups[category])
		item.set_text(0, entry.label if entry.id.is_empty() else "%s [%s]" % [entry.label, entry.id])
		item.set_icon(0, _tree.get_theme_icon(icons[category], "EditorIcons"))
		item.set_tooltip_text(0, "%s\n%s" % [entry.kind, entry.path])
		item.set_metadata(0, entry)

func _scene_changed(root: Node) -> void:
	_traversal.clear()
	_region_design.hide()
	_region_design.root = null
	_visualization.spawn_results.clear()
	_overlay_region = RegionDesign.region_for(root as Node2D, _catalog)
	_cancel_drag()
	_cancel_stroke()
	_maintenance_dialog.hide()
	_confirm_action = Callable()
	_conflict_nodes.clear()
	_layers.restore()
	_layers.hidden.clear()
	_layers.locked.clear()
	_layer_menu.select(0)
	_layer_selected(0)
	_sync_tool_surface()
	_scene_label.text = root.scene_file_path.get_file() if root != null else "No scene"
	_scene_label.tooltip_text = root.scene_file_path if root != null else ""
	_validate_created_region.call_deferred()
	_status.text = "Drag an asset into the 2D viewport." if _field_root() != null else "Open an AdventureRegion scene."

func _field_root() -> Node2D:
	var root := EditorInterface.get_edited_scene_root() as Node2D
	if root != null and root.get_script() != null and root.get_script().resource_path == "res://world/adventure/adventure_region.gd":
		return root
	return null

func _start_drag(entry: Dictionary) -> void:
	_cancel_stroke()
	_cancel_drag()
	_drag_root = _field_root()
	if _drag_root == null or not _enabled.button_pressed:
		_status.text = "Open a field scene and enable placement."
		return
	_drag = entry
	if entry.kind == "preset" and ResourceLoader.exists(entry.path):
		_drag_preset = ResourceLoader.load(entry.path) as Presets.Preset
	_sync_tool_surface()
	set_process(true)
	update_overlays()

func _process(_delta: float) -> void:
	if _drag.is_empty() or not _tree.get_viewport().gui_is_dragging() or _field_root() != _drag_root:
		_cancel_drag()
	else:
		update_overlays()

func _cancel_drag() -> void:
	_drag = {}
	_drag_preset = null
	_drag_root = null
	set_process(false)
	if is_instance_valid(_drop_surface):
		_drop_surface.hide()
		_drop_surface.queue_free()
	_drop_surface = null
	_sync_tool_surface()
	update_overlays()

func _forward_canvas_gui_input(event: InputEvent) -> bool:
	if not _drag.is_empty() and event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		_cancel_drag()
		return true
	return false

func _terrain_input(event: InputEvent) -> bool:
	if _mode.selected == Stroke.Mode.SELECT and _enabled.button_pressed:
		return _resize_input(event)
	if _mode.selected == Stroke.Mode.SELECT or not _enabled.button_pressed:
		return false
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.ctrl_pressed and not event.meta_pressed:
		if event.pressed:
			if _field_root() == null:
				return false
			_begin_stroke(_stroke_world(event.position, event.alt_pressed))
			return true
		if _stroke != null:
			if is_instance_valid(_canvas_overlay) and not Rect2(Vector2.ZERO, _canvas_overlay.size).has_point(event.position):
				_cancel_stroke()
			else:
				_end_stroke(_stroke_world(event.position, event.alt_pressed))
			return true
	if event is InputEventMouseMotion and _stroke != null:
		if event.button_mask & MOUSE_BUTTON_MASK_LEFT == 0:
			_cancel_stroke()
		else:
			_extend_stroke(_stroke_world(event.position, event.alt_pressed))
		return true
	return false

func _input(event: InputEvent) -> void:
	if _stroke == null and _resize == null:
		return
	if event is InputEventKey and event.pressed:
		if event.keycode == KEY_ESCAPE:
			_cancel_stroke()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_Z and (event.ctrl_pressed or event.meta_pressed):
			_cancel_stroke()
	elif event is InputEventMouseButton and not event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		# Canvas forwarding commits in the same input dispatch. A release
		# anywhere else only reaches this deferred cancellation.
		if _stroke != null:
			_cancel_if_current.call_deferred(_stroke)
		elif _resize != null:
			_cancel_resize_if_current.call_deferred(_resize)

func _cancel_if_current(stroke: Stroke) -> void:
	if _stroke == stroke:
		_cancel_stroke()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and (_stroke != null or _resize != null):
		_cancel_stroke()

func _traversal_property_edited(_property: String) -> void:
	_traversal.invalidate()

func _show_spawn_results(results: Array[Dictionary]) -> void:
	_visualization.spawn_results = results
	update_overlays()

func _forward_canvas_force_draw_over_viewport(overlay: Control) -> void:
	_canvas_overlay = overlay
	_visualization.draw(_field_root(), overlay, EditorInterface.get_editor_viewport_2d().global_canvas_transform, _layers.hidden, _overlay_region)
	if not is_instance_valid(_tool_surface):
		_install_tool_surface.call_deferred(overlay)
	if _drag.is_empty():
		_draw_stroke(overlay)
		_draw_resize(overlay)
		return
	if not is_instance_valid(_drop_surface) or _drop_surface.get_parent() != overlay:
		_install_drop_surface.call_deferred(overlay)
	var mouse := overlay.get_local_mouse_position()
	if not Rect2(Vector2.ZERO, overlay.size).has_point(mouse):
		return
	var canvas := EditorInterface.get_editor_viewport_2d().global_canvas_transform
	var world := _world_position(mouse)
	if not world.is_finite():
		return
	var snapped := canvas * world
	var color := Color("8ee8ce")
	overlay.draw_circle(snapped, 7, color, false, 2)
	overlay.draw_line(snapped - Vector2(12, 0), snapped + Vector2(12, 0), color)
	overlay.draw_line(snapped - Vector2(0, 12), snapped + Vector2(0, 12), color)
	overlay.draw_string(_tree.get_theme_default_font(), snapped + Vector2(14, -8), _drag.label)
	if _drag.kind == "preset":
		var preset := _drag_preset as Presets.Preset
		if preset != null:
			for entry in preset.objects:
				if entry.get("transform") is Transform2D and entry.transform.is_finite():
					overlay.draw_circle(canvas * (world + entry.transform.origin), 4, color)

func _install_drop_surface(overlay: Control) -> void:
	if _drag.is_empty() or not is_instance_valid(overlay) or is_instance_valid(_drop_surface):
		return
	_drop_surface = Control.new()
	overlay.add_child(_drop_surface)
	_drop_surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_drop_surface.set_drag_forwarding(Callable(), _can_drop, _drop)

func _can_drop(_position: Vector2, data: Variant) -> bool:
	return not _drag.is_empty() and data == _drag and _enabled.button_pressed and _field_root() == _drag_root

func _world_position(cursor: Vector2) -> Vector2:
	var interval := _interval.value if _snap.button_pressed and not Input.is_key_pressed(KEY_ALT) else 0.0
	var canvas := EditorInterface.get_editor_viewport_2d().global_canvas_transform
	return Placement.world_position(canvas, cursor, interval) if _invertible(canvas) else Vector2.INF

func _drop(position: Vector2, data: Variant) -> void:
	if not _can_drop(position, data):
		return
	_place(data, _world_position(position))
	_cancel_drag()

func _place(entry: Dictionary, world: Vector2) -> bool:
	var root := _field_root()
	if root == null or not _enabled.button_pressed or not world.is_finite():
		return false
	if entry.kind == "preset":
		return _place_preset(root, entry.path, world)
	var group_name := Placement.group_for(entry.kind)
	var issue := _layers.issue("SpawnPoints" if entry.kind == "player" else group_name)
	if not issue.is_empty():
		_status.text = issue
		return false
	var parent := root
	var new_group: Node2D
	if _nested.button_pressed and entry.kind != "player":
		var selected := EditorInterface.get_selection().get_selected_nodes()
		if selected.size() == 1 and _editable_group(selected[0], root):
			var parent_layer := Layers.for_node(selected[0], root)
			var target_layer := "SpawnPoints" if entry.kind == "player" else group_name
			if not parent_layer.is_empty() and parent_layer != target_layer:
				_status.text = "Selected group belongs to %s." % parent_layer
				return false
			parent = selected[0]
	if parent == root and not group_name.is_empty():
		var existing := root.get_node_or_null(group_name)
		if existing == null:
			new_group = Node2D.new()
			new_group.name = group_name
		elif not _editable_group(existing, root):
			_status.text = "%s must be an editable Node2D group." % group_name
			return false
		else:
			parent = existing
	if not _invertible(parent.global_transform):
		_status.text = "Placement parent has a singular transform."
		if new_group != null:
			new_group.free()
		return false
	var child := Placement.make_node(entry, root, _catalog)
	if child == null:
		if new_group != null:
			new_group.free()
		_status.text = "Invalid asset, duplicate content ID, or all player slots are occupied."
		return false
	child.position = parent.to_local(world)
	if _use_depth.button_pressed and (child is FieldEnemySpawnPoint or child is FieldGatherPoint or child is FieldDecoration or child is FieldPlatform):
		child.depth = _placement_depth.value
	var undo := get_undo_redo()
	var selection := EditorInterface.get_selection()
	var previous := selection.get_selected_nodes()
	undo.create_action("Place %s" % entry.label, UndoRedo.MERGE_DISABLE, root)
	if new_group != null:
		undo.add_do_method(root, "add_child", new_group, true)
		undo.add_do_method(new_group, "set_owner", root)
		undo.add_do_reference(new_group)
		parent = new_group
	undo.add_do_method(parent, "add_child", child, true)
	undo.add_do_method(child, "set_owner", root)
	if child is ClimbableArea2D:
		for part in child.get_children():
			undo.add_do_method(part, "set_owner", root)
	undo.add_do_reference(child)
	undo.add_do_method(self, "_select_nodes", [child])
	undo.add_undo_method(parent, "remove_child", child)
	if new_group != null:
		undo.add_undo_method(root, "remove_child", new_group)
	undo.add_undo_method(self, "_select_nodes", previous)
	undo.commit_action()
	_status.text = "Placed %s at %s. Edit exact Position in Inspector." % [entry.label, child.position]
	if child is RegionPoint:
		_status.text += " Check RegionDefinition ID declarations."
	return true

func _select_nodes(nodes: Array) -> void:
	var selection := EditorInterface.get_selection()
	selection.clear()
	for node in nodes:
		if is_instance_valid(node) and node.is_inside_tree():
			selection.add_node(node)
	if nodes.size() == 1 and is_instance_valid(nodes[0]) and nodes[0].is_inside_tree():
		EditorInterface.inspect_object(nodes[0])

func _validate() -> void:
	var root := _field_root()
	if root == null:
		_status.text = "Open an AdventureRegion scene."
		return
	var matches: Array[RegionDefinition] = []
	for definition in _catalog.regions:
		if definition.scene_path == root.scene_file_path:
			matches.append(definition)
	var region: RegionDefinition = matches[0] if matches.size() == 1 else null
	var issues := RegionDefinition.validate_field_nodes(region, root, _catalog)
	if matches.size() > 1:
		var paths := PackedStringArray()
		for match_region in matches:
			paths.append(match_region.resource_path)
		paths.sort()
		issues.insert(0, "Multiple RegionDefinitions point to this scene: " + ", ".join(paths))
	elif region == null:
		issues.insert(0, "No RegionDefinition points to this scene. Save it and set scene_path and point IDs explicitly.")
	elif _catalog.duplicates.has(region.id):
		issues.insert(0, "Duplicate content ID: " + String(region.id))
	else:
		if not region.environment_path.is_empty() and (not ResourceLoader.exists(region.environment_path) or not ResourceLoader.load(region.environment_path) is EnvironmentDefinition):
			issues.append("Invalid EnvironmentDefinition: " + region.environment_path)
		if issues.is_empty():
			issues.append("Field structure and content links passed.")
		var connected := false
		for definition in _catalog.definitions.values():
			if definition is SettlementExitDefinition and region.id in definition.connected_region_ids and definition.entry_point_id in region.entry_point_ids and not definition.development_locked:
				connected = true
		issues.append("Check unlock rules in game." if connected else "No usable settlement exit references this region. Link an exit and configure unlocks before play.")
	issues.append_array(RegionDefinition.FieldSceneChecks.spawn_warnings(root))
	if root.find_children("*", "StaticBody2D", true, false).is_empty():
		issues.append("No static terrain found. Add a safe spawn surface before play.")
	var spawn_results := RegionDesign.analyze(root)
	for item in spawn_results:
		if item.severity != "Info":
			issues.append("%s | %s | %s" % [item.severity, root.get_path_to(item.node), item.message])
	_show_spawn_results(spawn_results)
	issues.append("Editor preview does not run gameplay. Reachability: Not evaluated.")
	_status.text = "\n".join(issues)

# Canvas input forwarding depends on the editor's current object selection.
# An overlay control routes tool gestures even when the selection is empty.
func _install_tool_surface(overlay: Control) -> void:
	if not is_inside_tree() or not is_instance_valid(overlay) or is_instance_valid(_tool_surface):
		return
	_tool_surface = Control.new()
	_tool_surface.mouse_force_pass_scroll_events = true
	overlay.add_child(_tool_surface)
	_tool_surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_tool_surface.gui_input.connect(func(event: InputEvent) -> void:
		if _terrain_input(event):
			_tool_surface.accept_event())
	_sync_tool_surface()

func _sync_tool_surface() -> void:
	if is_instance_valid(_tool_surface):
		var active := _enabled.button_pressed and _drag.is_empty() and _field_root() != null and (_mode.selected != Stroke.Mode.SELECT or _selected_platform() != null)
		_tool_surface.mouse_filter = Control.MOUSE_FILTER_PASS if active else Control.MOUSE_FILTER_IGNORE

func _add_terrain_controls() -> void:
	var tools := HBoxContainer.new()
	_dock.add_child(tools)
	var tools_label := Label.new()
	tools_label.text = "Tool"
	tools.add_child(tools_label)
	_mode = OptionButton.new()
	for label in ["Select", "Rectangle", "Paint", "Erase", "Decoration Brush"]:
		_mode.add_item(label)
	_mode.item_selected.connect(func(_index: int) -> void:
		_cancel_stroke()
		_sync_tool_surface()
		_brush_controls.visible = _mode.selected == Stroke.Mode.DECORATION
		update_overlays())
	tools.add_child(_mode)
	_add_brush_controls()

	_layer_menu = OptionButton.new()
	_layer_menu.add_item("Layer: Auto")
	for layer in Layers.NAMES:
		_layer_menu.add_item(layer)
	_layer_menu.item_selected.connect(_layer_selected)
	_dock.add_child(_layer_menu)
	var flags := HBoxContainer.new()
	_dock.add_child(flags)
	_layer_visible = CheckBox.new()
	_layer_visible.text = "Visible"
	_layer_visible.tooltip_text = "Viewport preview only. Saved visibility and collision stay intact."
	_layer_visible.toggled.connect(_set_layer_visible)
	flags.add_child(_layer_visible)
	_layer_locked = CheckBox.new()
	_layer_locked.text = "Tool lock"
	_layer_locked.tooltip_text = "Blocks Field Editor tools. Godot's Select and Inspector remain available."
	_layer_locked.toggled.connect(_set_layer_locked)
	flags.add_child(_layer_locked)

func _layer_selected(index: int) -> void:
	_cancel_stroke()
	_layers.active = "" if index == 0 else Layers.NAMES[index - 1]
	_layer_visible.disabled = index == 0
	_layer_locked.disabled = index == 0
	_layer_visible.set_pressed_no_signal(not _layers.hidden.get(_layers.active, false))
	_layer_locked.set_pressed_no_signal(_layers.locked.get(_layers.active, false))

func _set_layer_visible(visible: bool) -> void:
	if _layers.active.is_empty():
		return
	_cancel_stroke()
	_layers.hidden[_layers.active] = not visible
	_layers.set_preview(_field_root())
	update_overlays()

func _set_layer_locked(locked: bool) -> void:
	if _layers.active.is_empty():
		return
	_cancel_stroke()
	_layers.locked[_layers.active] = locked

func _layer_tree_changed(_node: Node) -> void:
	if is_instance_valid(_traversal) and is_instance_valid(_traversal.root) and _node is Node2D and _node.owner == _traversal.root:
		_traversal.invalidate()
	if not _preview_pending and _layers.hidden.values().has(true):
		_preview_pending = true
		_refresh_layers.call_deferred()

func _refresh_layers() -> void:
	_preview_pending = false
	if is_inside_tree() and is_instance_valid(_dock):
		_layers.set_preview(_field_root())

static func _invertible(transform: Transform2D) -> bool:
	return transform.is_finite() and not is_zero_approx(transform.determinant())

func _stroke_world(position: Vector2, bypass_snap: bool) -> Vector2:
	var canvas := EditorInterface.get_editor_viewport_2d().global_canvas_transform
	if not _invertible(canvas):
		return Vector2.INF
	var interval := _interval.value if _mode.selected == Stroke.Mode.RECTANGLE and _snap.button_pressed and not bypass_snap else 0.0
	return Placement.world_position(canvas, position, interval)

func _terrain_parent(root: Node2D, layer: String = "Terrain") -> Node2D:
	if _nested.button_pressed:
		var selected := EditorInterface.get_selection().get_selected_nodes()
		if selected.size() == 1 and _editable_group(selected[0], root):
			var parent_layer := Layers.for_node(selected[0], root)
			if parent_layer.is_empty() or parent_layer == layer:
				return selected[0] as Node2D
			return null
	var group := root.get_node_or_null(layer)
	if group == null:
		return root
	return group as Node2D if _editable_group(group, root) else null

static func _editable_group(node: Node, root: Node2D) -> bool:
	if node.get_class() != "Node2D" or node.owner != root or not node.scene_file_path.is_empty():
		return false
	# Both shipped regions attach the presentation script to their editable gather group.
	return node.get_script() == null or (node == root.get_node_or_null("GatherPoints")
		and node.get_script() == preload("res://world/adventure/gather/gather_visuals.gd"))

func _begin_stroke(world: Vector2) -> void:
	_cancel_stroke()
	var root := _field_root()
	var layer := "Decorations" if _mode.selected == Stroke.Mode.DECORATION else "Terrain"
	var issue := _layers.issue(layer)
	if not issue.is_empty():
		_status.text = issue
		return
	if root == null or not world.is_finite():
		_status.text = "Terrain stroke requires a finite canvas position."
		return
	var parent := root if _mode.selected == Stroke.Mode.ERASE else _terrain_parent(root, layer)
	if parent == null or not _invertible(parent.global_transform):
		_status.text = "Terrain parent must be editable and have an invertible transform."
		return
	var platforms: Array[FieldPlatform] = []
	if _mode.selected != Stroke.Mode.RECTANGLE:
		for node in root.find_children("*", "StaticBody2D", true, false):
			if node is FieldPlatform and node.owner == root and not node.get_meta(&"terrain_stroke_protected", false):
				platforms.append(node)
	if _mode.selected == Stroke.Mode.DECORATION:
		if not _prepare_decoration(root, world):
			return
	_stroke_root = root
	_stroke_parent = parent
	_stroke_transform = parent.global_transform
	var undo := get_undo_redo()
	_stroke_history = undo.get_history_undo_redo(undo.get_object_history_id(root))
	_stroke_version = _stroke_history.get_version() if _stroke_history != null else -1
	var selected := _tree.get_selected()
	var entry: Variant = selected.get_metadata(0) if selected != null else null
	_stroke_obstacle = entry is Dictionary and entry.kind == "obstacle"
	_stroke = Stroke.new()
	_stroke.begin(_mode.selected, world, _interval.value, platforms)
	update_overlays()

func _extend_stroke(world: Vector2) -> void:
	if not world.is_finite() or _field_root() != _stroke_root or not is_instance_valid(_stroke_parent) or not _stroke_parent.is_inside_tree() or _stroke_parent.global_transform != _stroke_transform:
		_cancel_stroke()
		_status.text = "Terrain stroke cancelled because the field or transform changed."
		return
	if _stroke_history != null and _stroke_history.get_version() != _stroke_version:
		_cancel_stroke()
		return
	_stroke.extend(world)
	if _decoration != null:
		_decoration.extend(world)
	update_overlays()

func _end_stroke(world: Vector2) -> void:
	_extend_stroke(world)
	if _stroke == null:
		return
	if _decoration != null:
		if not _decoration.transforms.is_empty():
			var group: Node2D
			if _stroke_parent == _stroke_root:
				group = Node2D.new()
				group.name = "Decorations"
			TerrainCommands.decorate(get_undo_redo(), _stroke_root, _stroke_parent, group, _decoration_path, _decoration.transforms,
				_placement_depth.value if _use_depth.button_pressed else -36.0)
			_status.text = "Placed %d decorations." % _decoration.transforms.size()
	elif _stroke.mode == Stroke.Mode.ERASE:
		var targets: Array[FieldPlatform] = []
		for platform in _stroke.erased:
			if is_instance_valid(platform) and platform.is_inside_tree() and platform.owner == _stroke_root:
				targets.append(platform)
		if not targets.is_empty():
			TerrainCommands.erase(get_undo_redo(), _stroke_root, targets)
			_status.text = "Erased %d terrain objects." % targets.size()
	else:
		var rectangles: Array[Rect2] = []
		if _stroke.mode == Stroke.Mode.RECTANGLE:
			var rectangle := _stroke.rectangle()
			if rectangle.size.is_finite() and rectangle.size.x >= Stroke.MIN_SIZE and rectangle.size.y >= Stroke.MIN_SIZE:
				rectangles.append(rectangle)
			else:
				_status.text = "Rectangle must be at least %d × %d world units." % [Stroke.MIN_SIZE, Stroke.MIN_SIZE]
		else:
			for cell in _stroke.cells:
				rectangles.append(_stroke.cell_rect(cell))
		if not rectangles.is_empty():
			var group: Node2D
			if _stroke_parent == _stroke_root:
				group = Node2D.new()
				group.name = "Terrain"
			TerrainCommands.add(get_undo_redo(), _stroke_root, _stroke_parent, group, rectangles, _stroke_obstacle, _select_nodes,
				_placement_depth.value if _use_depth.button_pressed else 0.0)
			_status.text = "Created %d terrain objects." % rectangles.size()
	_cancel_stroke()

func _cancel_stroke() -> void:
	if _resize != null:
		_resize = null
		update_overlays()
	_decoration = null
	if _stroke != null:
		_stroke = null
		update_overlays()
	_stroke_root = null
	_stroke_parent = null
	_stroke_history = null

func _draw_stroke(overlay: Control) -> void:
	if _stroke == null:
		return
	var canvas := EditorInterface.get_editor_viewport_2d().global_canvas_transform
	if not _invertible(canvas):
		return
	var tint := Color(0.30, 0.85, 0.70, 0.36)
	if _decoration != null:
		for transform in _decoration.transforms:
			overlay.draw_circle(canvas * transform.origin, 4.0, tint)
		return
	match _stroke.mode:
		Stroke.Mode.RECTANGLE:
			overlay.draw_rect(canvas * _stroke.rectangle(), tint)
		Stroke.Mode.PAINT:
			for cell in _stroke.cells:
				overlay.draw_rect(canvas * _stroke.cell_rect(cell), tint)
		Stroke.Mode.ERASE:
			var red := Color(0.95, 0.35, 0.35, 0.75)
			overlay.draw_circle(canvas * _stroke.cursor, Stroke.ERASE_RADIUS * canvas.x.length(), red, false, 2)
			for platform in _stroke.erased:
				if is_instance_valid(platform):
					var half: Vector2 = platform.size * 0.5
					var transform: Transform2D = canvas * platform.global_transform
					overlay.draw_polyline(PackedVector2Array([transform * -half, transform * Vector2(half.x, -half.y),
						transform * half, transform * Vector2(-half.x, half.y), transform * -half]), red, 2)

func _selection_changed() -> void:
	if _resize != null:
		_cancel_stroke()
	_sync_tool_surface()
	update_overlays()

func _selected_platform() -> FieldPlatform:
	var root := _field_root()
	var selection := EditorInterface.get_selection().get_selected_nodes()
	if root == null or selection.size() != 1 or not selection[0] is FieldPlatform:
		return null
	var platform := selection[0] as FieldPlatform
	return platform if platform.owner == root and root.is_ancestor_of(platform) else null

func _resize_input(event: InputEvent) -> bool:
	var canvas := EditorInterface.get_editor_viewport_2d().global_canvas_transform
	if _resize != null:
		if not _resize.valid() or not _invertible(canvas):
			_cancel_stroke()
			return false
		if event is InputEventMouseMotion or (event is InputEventMouseButton and not event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
			if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT == 0:
				_cancel_stroke()
				return true
			var interval := _interval.value if _snap.button_pressed and not event.alt_pressed else 0.0
			var world := Placement.world_position(canvas, event.position, interval)
			if not world.is_finite():
				_cancel_stroke()
				return true
			_resize.preview(world)
			if event is InputEventMouseButton:
				if event.position.distance_to(_resize.pointer_start) > 2.0 and is_instance_valid(_canvas_overlay) and Rect2(Vector2.ZERO, _canvas_overlay.size).has_point(event.position):
					_resize.commit(get_undo_redo(), _field_root())
				_cancel_stroke()
			update_overlays()
			return true
		return false
	if not event is InputEventMouseButton or not event.pressed or event.button_index != MOUSE_BUTTON_LEFT or event.ctrl_pressed or event.meta_pressed:
		return false
	var platform := _selected_platform()
	if platform == null or not _layers.issue("Terrain").is_empty() or not _invertible(canvas):
		return false
	for direction in Resize.HANDLES:
		var screen: Vector2 = canvas * (platform.global_transform * (direction * platform.size * 0.5))
		if screen.distance_to(event.position) <= Resize.RADIUS:
			if not _invertible(platform.global_transform) or not platform.get_parent() is Node2D or not _invertible(platform.get_parent().global_transform):
				_status.text = "Resize requires an invertible platform and parent transform."
				return true
			_resize = Resize.new()
			_resize.begin(platform, direction)
			_resize.pointer_start = event.position
			return true
	return false

func _cancel_resize_if_current(resize: Resize) -> void:
	if _resize == resize:
		_cancel_stroke()

func _draw_resize(overlay: Control) -> void:
	if not _enabled.button_pressed or _mode.selected != Stroke.Mode.SELECT or not _layers.issue("Terrain").is_empty():
		return
	var platform := _selected_platform()
	if platform == null:
		return
	var canvas := EditorInterface.get_editor_viewport_2d().global_canvas_transform
	var transform := platform.global_transform
	var size := platform.size
	if _resize != null and _resize.valid():
		transform.origin = _resize.parent.to_global(_resize.position)
		size = _resize.size
	if not _invertible(canvas) or not transform.is_finite():
		return
	transform = canvas * transform
	var outline := PackedVector2Array()
	for direction in [Resize.HANDLES[0], Resize.HANDLES[2], Resize.HANDLES[4], Resize.HANDLES[6], Resize.HANDLES[0]]:
		outline.append(transform * (direction * size * 0.5))
	var color := Color("82e8ce")
	overlay.draw_polyline(outline, color, 2.0)
	for direction in Resize.HANDLES:
		overlay.draw_circle(transform * (direction * size * 0.5), Resize.RADIUS - 1.0, color)

func _add_brush_controls() -> void:
	_brush_controls = VBoxContainer.new()
	_dock.add_child(_brush_controls)
	_spacing = _brush_number("Spacing", 1, 1024, 48)
	_rotation = _brush_number("Rotation ±°", 0, 180, 0)
	_scale_min = _brush_number("Min scale", 0.05, 8, 1, 0.05)
	_scale_max = _brush_number("Max scale", 0.05, 8, 1, 0.05)
	_seed = _brush_number("Seed", 0, 2147483647, 1)
	_flip = CheckBox.new()
	_flip.text = "Random horizontal flip"
	_brush_controls.add_child(_flip)
	_avoid = CheckBox.new()
	_avoid.text = "Avoid duplicate positions"
	_avoid.button_pressed = true
	_brush_controls.add_child(_avoid)
	_brush_controls.hide()

func _brush_number(label: String, minimum: float, maximum: float, initial: float, step: float = 1) -> SpinBox:
	var row := HBoxContainer.new()
	_brush_controls.add_child(row)
	var caption := Label.new()
	caption.text = label
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(caption)
	var number := SpinBox.new()
	number.min_value = minimum
	number.max_value = maximum
	number.step = step
	number.value = initial
	row.add_child(number)
	return number

func _prepare_decoration(root: Node2D, world: Vector2) -> bool:
	var selected := _tree.get_selected()
	var entry: Variant = selected.get_metadata(0) if selected != null else null
	if not entry is Dictionary or not entry.kind in ["texture", "scene"]:
		_status.text = "Select a Decorations palette entry first."
		return false
	var issue := FieldDecoration.asset_issue(entry.path)
	if not issue.is_empty():
		_status.text = issue
		return false
	var existing: Array[Vector2] = []
	for node in root.find_children("*", "Marker2D", true, false):
		if node is FieldDecoration:
			existing.append(node.global_position)
	_decoration = DecorationStroke.new()
	_decoration_path = entry.path
	_decoration.begin(world, _spacing.value, _rotation.value, Vector2(_scale_min.value, _scale_max.value),
		int(_seed.value), _flip.button_pressed, _avoid.button_pressed, existing)
	return true

func _add_maintenance_controls() -> void:
	var row := HBoxContainer.new()
	_dock.add_child(row)
	var ids := Button.new()
	ids.text = "Duplicate IDs"
	ids.pressed.connect(_review_ids)
	row.add_child(ids)
	var sync := Button.new()
	sync.text = "Sync Region Points"
	sync.pressed.connect(_review_sync)
	row.add_child(sync)
	_maintenance_dialog = ConfirmationDialog.new()
	_maintenance_dialog.confirmed.connect(func() -> void:
		if _confirm_action.is_valid():
			_confirm_action.call()
		_confirm_action = Callable())
	_dock.add_child(_maintenance_dialog)
	_conflicts = ItemList.new()
	_conflicts.custom_minimum_size = Vector2(520, 125)
	_conflicts.item_selected.connect(func(index: int) -> void:
		if index < _conflict_nodes.size() and is_instance_valid(_conflict_nodes[index]):
			_select_nodes([_conflict_nodes[index]]))
	_maintenance_dialog.add_child(_conflicts)

func _review_ids() -> void:
	var root := _field_root()
	if root == null:
		return
	var conflicts := Maintenance.duplicates(root)
	_conflicts.clear()
	_conflict_nodes.clear()
	var repairable := false
	for conflict in conflicts:
		_conflicts.add_item("%s   %s ↔ %s" % [conflict.id, root.get_path_to(conflict.first), root.get_path_to(conflict.node)])
		_conflict_nodes.append(conflict.node)
		repairable = repairable or (conflict.node.owner == root and (conflict.node is FieldEnemySpawnPoint or conflict.node is FieldGatherPoint))
	if conflicts.is_empty():
		_status.text = "No duplicate placement IDs."
		return
	_maintenance_dialog.title = "Duplicate placement IDs"
	_maintenance_dialog.dialog_text = "Select a row to inspect its duplicate. Repair reissues duplicate enemy/gather IDs only. Save the scene afterward and deploy matching maps to peers."
	_maintenance_dialog.get_ok_button().text = "Reissue duplicates"
	_maintenance_dialog.get_ok_button().disabled = not repairable
	_conflicts.show()
	_confirm_action = func() -> void:
		if _field_root() == root:
			var count := Maintenance.repair(root, get_undo_redo())
			_validate()
			_status.text = "Reissued %d duplicate IDs.\n%s" % [count, _status.text]
	_maintenance_dialog.popup_centered(Vector2i(660, 280))

func _region_sync_plan(root: Node2D) -> Dictionary:
	var matches: Array[RegionDefinition] = []
	for region in _catalog.regions:
		if region.scene_path == root.scene_file_path:
			matches.append(region)
	var plan := Maintenance.sync_plan(root, matches, _catalog)
	if not plan.has("error"):
		if not Maintenance.disk_matches(plan.region):
			return {"error": "RegionDefinition cache differs from disk. Reload the resource and review again."}
		plan.disk_hash = FileAccess.get_sha256(plan.region.resource_path)
	return plan

func _review_sync() -> void:
	var root := _field_root()
	if root == null:
		return
	var plan := _region_sync_plan(root)
	if plan.has("error"):
		_status.text = plan.error
		return
	if plan.changes.is_empty():
		_status.text = "Region declarations already match."
		return
	_conflicts.hide()
	_maintenance_dialog.title = "Sync Region Points"
	_maintenance_dialog.dialog_text = "\n".join(plan.changes) + "\n\nSave the scene and update %s? Removed escape IDs may still exist in player saves." % plan.region.resource_path
	_maintenance_dialog.get_ok_button().text = "Save and sync"
	_maintenance_dialog.get_ok_button().disabled = false
	_confirm_action = func() -> void:
		if _field_root() != root:
			return
		var fresh := _region_sync_plan(root)
		if fresh.has("error") or fresh.changes != plan.changes or fresh.region != plan.region or fresh.disk_hash != plan.disk_hash:
			_status.text = "Region points changed. Review the sync again."
			return
		_apply_region_plan(root, fresh, EditorInterface.save_scene)
	_maintenance_dialog.popup_centered(Vector2i(590, 240))

func _apply_region_plan(root: Node2D, plan: Dictionary, save_scene: Callable = Callable()) -> bool:
	if _maintenance.recovery_pending:
		_status.text = "Wait for the previous sync history recovery."
		return false
	var region: RegionDefinition = plan.region
	if FileAccess.file_exists(region.resource_path) and not Maintenance.disk_matches(region):
		_status.text = "RegionDefinition cache differs from disk. Reload and review before syncing."
		return false
	var old_entries := region.entry_point_ids.duplicate()
	var old_escapes := region.escape_point_ids.duplicate()
	var prepared := _maintenance.prepare_points(region, plan.entries, plan.escapes)
	if prepared.error != OK:
		_status.text = "RegionDefinition save failed: %s" % error_string(prepared.error)
		return false
	var scene_path := root.scene_file_path
	var backup := ""
	if save_scene.is_valid():
		backup = _backup_sync_scene(scene_path)
		if backup.is_empty():
			Maintenance.discard(prepared.path)
			_status.text = "Cannot back up the scene for sync. No files changed."
			return false
		var scene_error: Error = save_scene.call()
		if scene_error != OK:
			Maintenance.discard(prepared.path)
			_rollback_sync_scene(scene_path, backup, "Scene save failed.")
			return false
	var error := _maintenance.publish_points(region, plan.entries, plan.escapes, prepared.path, prepared.hash)
	if error != OK:
		_rollback_sync_scene(scene_path, backup, "RegionDefinition save failed: %s." % error_string(error))
		return false
	Maintenance.discard(backup)
	var undo := get_undo_redo()
	var history_id := undo.get_object_history_id(root)
	var state := {
		"before": {"hash": prepared.hash, "entries": old_entries, "escapes": old_escapes},
		"after": {"hash": FileAccess.get_sha256(region.resource_path), "entries": plan.entries.duplicate(), "escapes": plan.escapes.duplicate()}
	}
	undo.create_action("Sync region point declarations", UndoRedo.MERGE_DISABLE, root)
	undo.add_do_method(_maintenance, "write_history", region, plan.entries, plan.escapes, undo, history_id, false, _sync_notice, state)
	undo.add_undo_method(_maintenance, "write_history", region, old_entries, old_escapes, undo, history_id, true, _sync_notice, state)
	undo.commit_action(false)
	_status.text = "Saved %s." % region.resource_path
	return true

func _backup_sync_scene(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var backup := Maintenance.stage_path(path.get_extension())
	if backup.is_empty():
		return ""
	var error := DirAccess.copy_absolute(ProjectSettings.globalize_path(path), ProjectSettings.globalize_path(backup))
	if error != OK:
		Maintenance.discard(backup)
		return ""
	return backup

func _rollback_sync_scene(path: String, backup: String, message: String) -> void:
	if backup.is_empty():
		_status.text = message
		return
	if FileAccess.get_sha256(path) == FileAccess.get_sha256(backup):
		Maintenance.discard(backup)
		_status.text = message + " Scene file unchanged."
	elif Maintenance.replace_file(backup, path) == OK:
		_status.text = message + " Previous scene file restored; edits remain unsaved."
		EditorInterface.mark_scene_as_unsaved()
	else:
		_status.text = message + " Scene restore failed. Recover the original from " + backup
		EditorInterface.mark_scene_as_unsaved()

func _sync_notice(message: String) -> void:
	if is_instance_valid(_status):
		_status.text = message

func _add_creation_controls() -> void:
	var row := HBoxContainer.new()
	_dock.add_child(row)
	var create := Button.new()
	create.text = "New Region"
	row.add_child(create)
	_wizard = Wizard.new()
	_wizard.catalog = _catalog
	_dock.add_child(_wizard)
	create.pressed.connect(func() -> void: _wizard.popup_centered(Vector2i(720, 460)))
	_wizard.region_created.connect(func(path: String) -> void:
		_created_region_path = path
		_filesystem.scan()
		_rebuild()
		EditorInterface.open_scene_from_path(path)
		_validate_created_region.call_deferred())

	var recover := Button.new()
	recover.text = "Recover Region Creation"
	_dock.add_child(recover)
	recover.pressed.connect(_show_region_recovery)
	if not Wizard.Recovery.journal_paths().is_empty() or Wizard.Recovery.lock_state() != "none":
		_announce_pending_region.call_deferred()

	var preset := Button.new()
	preset.text = "Save Preset"
	row.add_child(preset)
	_preset_dialog = ConfirmationDialog.new()
	_preset_dialog.title = "Save selected objects as a placement preset"
	_preset_dialog.dialog_hide_on_ok = false
	_dock.add_child(_preset_dialog)
	_preset_name = LineEdit.new()
	_preset_name.placeholder_text = "Preset name"
	_preset_dialog.add_child(_preset_name)
	preset.pressed.connect(func() -> void: _preset_dialog.popup_centered(Vector2i(480, 140)))
	_preset_dialog.confirmed.connect(_save_preset)

	var options := MenuButton.new()
	options.text = "Visualize"
	row.add_child(options)
	var menu := options.get_popup()
	menu.hide_on_checkable_item_selection = false
	for index in Visualization.LABELS.size():
		menu.add_check_item("Show " + Visualization.LABELS[index], index)
		menu.set_item_checked(index, _visualization.enabled[index])
	menu.id_pressed.connect(func(index: int) -> void:
		_visualization.enabled[index] = not _visualization.enabled[index]
		menu.set_item_checked(index, _visualization.enabled[index])
		update_overlays())

func _announce_pending_region() -> void:
	if is_instance_valid(_status):
		_status.text = "Region publication needs review. Open Recover Region Creation."

func _show_region_recovery() -> void:
	var dialog := ConfirmationDialog.new()
	dialog.title = "Recover Region Creation"
	dialog.ok_button_text = "Apply reviewed recovery"
	dialog.dialog_hide_on_ok = false
	_dock.add_child(dialog)
	var body := VBoxContainer.new()
	dialog.add_child(body)
	var options := OptionButton.new()
	body.add_child(options)
	var details := Label.new()
	details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(details)
	var records := Wizard.Recovery.journal_paths()
	for path in records:
		options.add_item(path.get_base_dir().get_file() if path.get_file() == Wizard.Recovery.JOURNAL else path.get_file())
	var reviewed: Dictionary = {}
	var refresh := func(index: int) -> void:
		reviewed["lock"] = Wizard.Recovery.lock_state()
		var record := Wizard.Recovery.inspect(records[index], Wizard.valid_path) if index >= 0 else {}
		reviewed["record"] = record
		details.text = record.get("detail", "No region creation records found.")
		if record.has("scene"):
			details.text += "\nScene: %s\nRegionDefinition: %s\nStaging: %s" % [record.scene, record.resource, record.path.get_base_dir()]
		var applicable: bool = record.get("state", "") in ["before", "partial", "complete"]
		if reviewed.lock == "stale":
			details.text += "\nThe recorded owner stopped. Confirm only after checking that no other editor is publishing."
			applicable = applicable or index < 0
		elif reviewed.lock != "none":
			details.text += "\nAnother editor may hold the publication lock. Verify its owner first."
			applicable = false
		dialog.get_ok_button().disabled = not applicable
	options.item_selected.connect(refresh)
	refresh.call(options.selected)
	dialog.canceled.connect(func() -> void:
		dialog.hide()
		dialog.queue_free())
	dialog.confirmed.connect(func() -> void:
		if dialog.get_ok_button().disabled:
			return
		var record: Dictionary = reviewed.record
		if Wizard.Recovery.lock_state() != reviewed.lock or (not record.is_empty() and Wizard.Recovery.inspect(record.path, Wizard.valid_path) != record):
			refresh.call(options.selected)
			details.text += "\nFiles changed. Review the updated state before applying."
			return
		var issue := ""
		if not record.is_empty():
			issue = Wizard.recover(record.path, _catalog, reviewed.lock == "stale", record)
		elif Wizard.Recovery.claim(true):
			Wizard.Recovery.release()
		else:
			issue = "Could not clear the stale lock."
		if not issue.is_empty():
			details.text += "\n" + issue
			return
		dialog.hide()
		dialog.queue_free()
		_filesystem.scan()
		_status.text = "Region creation recovery completed.")
	if DisplayServer.get_name() != "headless":
		dialog.popup_centered(Vector2i(750, 340))

func _save_preset() -> void:
	var root := _field_root()
	if root == null:
		return
	var label := _preset_name.text.strip_edges()
	var filename := label.to_snake_case().replace(" ", "_")
	var preset := Presets.capture(EditorInterface.get_selection().get_selected_nodes(), root, label)
	if preset == null or not Wizard.valid_id(filename):
		_preset_dialog.dialog_text = "Select supported field objects and enter a name that converts to snake_case."
		return
	var path := Presets.FOLDER.path_join(filename + ".tres")
	if Wizard.occupied(path):
		_preset_dialog.dialog_text = "Preset already exists. Choose another name."
		return
	var error := DirAccess.make_dir_recursive_absolute(Presets.FOLDER)
	if error == OK:
		error = ResourceSaver.save(preset, path)
	if error != OK:
		_preset_dialog.dialog_text = error_string(error)
		return
	_preset_dialog.hide()
	_filesystem.scan()
	_rebuild()
	_status.text = "Saved placement preset " + label

func _place_preset(root: Node2D, path: String, world: Vector2) -> bool:
	if not ResourceLoader.exists(path):
		_status.text = "Preset no longer exists."
		return false
	var preset := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as Presets.Preset
	if preset == null or preset.objects.is_empty() or preset.objects.size() > Presets.MAX_OBJECTS:
		_status.text = "Invalid placement preset."
		return false
	var parents: Dictionary[String, Node2D] = {}
	var groups: Dictionary[String, Node2D] = {}
	for entry in preset.objects:
		var kind: Variant = entry.get("kind")
		if not kind is String:
			_status.text = "Invalid preset object kind."
			return false
		var layer := Placement.group_for(kind)
		var issue := _layers.issue(layer)
		var existing := root.get_node_or_null(layer) if not layer.is_empty() else null
		if not issue.is_empty() or layer.is_empty() or (existing != null and not _editable_group(existing, root)):
			_status.text = issue if not issue.is_empty() else "Invalid preset layer or destination group."
			return false
		var parent := root if existing == null else existing as Node2D
		if not Presets.valid_transform(parent.global_transform):
			_status.text = "Preset parent has a singular transform."
			return false
		parents[layer] = parent
	var nodes := Presets.build(preset, root, _catalog)
	if nodes.is_empty():
		_status.text = "Preset contains invalid objects or missing content."
		return false
	var local_transforms: Array[Transform2D] = []
	for index in nodes.size():
		var transform := nodes[index].transform
		transform.origin += world
		var layer := Placement.group_for(preset.objects[index].kind)
		var local := parents[layer].global_transform.affine_inverse() * transform
		if not Presets.valid_world(nodes[index], transform) or not Presets.valid_transform(local):
			for detached in nodes:
				detached.free()
			_status.text = "Preset transform or climbable geometry is invalid at this destination."
			return false
		local_transforms.append(local)
	var undo := get_undo_redo()
	undo.create_action("Place field preset", UndoRedo.MERGE_DISABLE, root)
	for layer in parents:
		if parents[layer] == root:
			var group := Node2D.new()
			group.name = layer
			groups[layer] = group
			undo.add_do_method(root, "add_child", group, true)
			undo.add_do_method(group, "set_owner", root)
			undo.add_do_reference(group)
	for index in nodes.size():
		var node := nodes[index]
		var layer := Placement.group_for(preset.objects[index].kind)
		var parent: Node2D = groups.get(layer, parents[layer])
		node.transform = local_transforms[index]
		undo.add_do_method(parent, "add_child", node, true)
		undo.add_do_method(node, "set_owner", root)
		if node is ClimbableArea2D:
			for child in node.get_children():
				undo.add_do_method(child, "set_owner", root)
		undo.add_do_reference(node)
		undo.add_undo_method(parent, "remove_child", node)
	for group in groups.values():
		undo.add_undo_method(root, "remove_child", group)
	undo.commit_action()
	_status.text = "Placed %d preset objects." % nodes.size()
	return true

func _validate_created_region() -> void:
	if _created_region_path.is_empty() or not is_instance_valid(_dock):
		return
	var root := _field_root()
	if root == null or root.scene_file_path != _created_region_path:
		return
	for region in _catalog.regions:
		if region.scene_path == _created_region_path:
			_created_region_path = ""
			_validate()
			return
