extends CanvasLayer
## A personal room runs in its own viewport. The settlement stays loaded at
## the doorway so leaving never commits an adventure or changes the party.
const Layout := preload("res://world/cage/cage_layout.gd")
var layout := Layout.new()
var feet := Vector2(8,1.5)
var editing := false
var candidate := {}
var moving := -1
var cursor := Vector2i(8,4)
var _preview: Node3D
var _pad := MeshInstance3D.new()
var _grid: Node3D
var _models: Array[Node3D] = []
var _paused_here := false
var _closing := false
var _issue := ""
var _last_near := false
var _recipe_kind := ""
var _pending := false
var _service: SettlementReplicationService
@onready var screen: Control = $Screen
@onready var view: TextureRect = $Screen/View
@onready var stage: SubViewport = $Stage
@onready var camera: Camera3D = $Stage/Camera
@onready var avatar: AnimatedSprite3D = $Stage/Hamster
@onready var toolbar := $Screen/Toolbar

func _ready() -> void:
	LocalInputContext.acquire(self)
	_paused_here = not NetworkManager.is_multiplayer_active() and not get_tree().paused
	if _paused_here:
		get_tree().paused = true
	var id := NetworkManager.local_profile_player_id()
	layout.open("user://cage_%s.json" % id if not id.is_empty() else "")
	if not layout.writable:
		toolbar.notice("UI_CAGE_ERROR")
	view.texture = stage.get_texture()
	view.gui_input.connect(_on_pointer)
	toolbar.command.connect(_command)
	_service = get_tree().get_first_node_in_group(&"settlement_replication_service") as SettlementReplicationService
	if _service != null:
		_service.furniture_result.connect(_on_craft_result)
	GameSession.storage_changed.connect(_refresh_recipe)
	GameSession.crafting_rules_changed.connect(_refresh_recipe)
	toolbar.refresh_stock(layout)
	stage.add_child(CageModels.new().interior())
	_build_grid()
	_refresh_models()
	avatar.position = Vector3(feet.x,0.02,feet.y)
	# Keep the hamster readable when walking behind a wheel or a tall shelf.
	var outline := ShaderMaterial.new()
	outline.shader = preload("res://presentation/diorama/player_occlusion.gdshader")
	outline.set_shader_parameter("tint",Color(1,0.79,0.34,0.63))
	avatar.material_overlay = outline
	avatar.frame_changed.connect(_update_outline)
	avatar.animation_changed.connect(_update_outline)
	_update_outline()
	avatar.play(&"idle")
	get_viewport().size_changed.connect(_resize)
	_resize()
	_mode(false)

func _update_outline() -> void:
	var frame := avatar.sprite_frames.get_frame_texture(avatar.animation,avatar.frame)
	if frame != null:
		avatar.material_overlay.set_shader_parameter("sheet",frame.atlas if frame is AtlasTexture else frame)

func _resize() -> void:
	var area := get_viewport().get_visible_rect().size
	screen.scale = Vector2.ONE * minf(area.x/1280,area.y/720)
	screen.position = (area - screen.size*screen.scale)*0.5

func _exit_tree() -> void:
	LocalInputContext.release(self)
	if _paused_here:
		get_tree().paused = false

func _near_door() -> bool:
	return absf(feet.x-8) < 1.25 and feet.y < 1.95

func _leave() -> void:
	if not _closing and not editing and _near_door():
		_closing = true
		queue_free()

func _physics_process(delta: float) -> void:
	if editing or _closing:
		return
	var axis := Input.get_vector(&"move_left",&"move_right",&"move_up",&"move_down")
	var before := feet
	var step := axis * (4.5 * delta)
	if layout.can_walk(feet+Vector2(step.x,0)):
		feet.x += step.x
	if layout.can_walk(feet+Vector2(0,step.y)):
		feet.y += step.y
	avatar.position = Vector3(feet.x,0.09,feet.y)
	avatar.play(&"idle" if feet==before else &"run")
	if axis.x != 0:
		avatar.flip_h = axis.x<0
	var near := _near_door()
	if near != _last_near:
		toolbar.door(near)
		_last_near = near

func _mode(enabled: bool) -> void:
	editing = enabled
	avatar.play(&"idle")
	_grid.visible = enabled
	toolbar.set_mode(enabled)
	camera.rotation_degrees.x = -44 if enabled else -34
	camera.size = 21.5 if enabled else 19.0
	var center := Vector3(8,0,5.88) if enabled else Vector3(8,1.19,5)
	camera.position = center + camera.basis.z*22.0
	_cancel()
	if not editing:
		_last_near = _near_door()
		toolbar.door(_last_near)

func _build_grid() -> void:
	var grid := CageModels.new()
	for x in range(17):
		grid.box(x,0.012,5,0.018,0.012,10,"76422d")
	for z in range(11):
		grid.box(8,0.012,z,16,0.012,0.018,"76422d")
	_grid = grid.finish("Grid")
	stage.add_child(_grid)
	_pad.mesh = BoxMesh.new()
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.no_depth_test = true
	_pad.material_override = mat
	_pad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	stage.add_child(_pad)

func _refresh_models() -> void:
	for old in _models:
		old.free()
	_models.clear()
	for item in layout.items:
		var model := CageModels.new().furniture(item.kind,item.color)
		_position_model(model,item)
		$Stage/Furniture.add_child(model)
		_models.append(model)

func _position_model(model: Node3D, item: Dictionary) -> void:
	var center := Rect2(Layout.bounds(item)).get_center()
	model.position = Vector3(center.x,0,center.y)
	model.rotation.y = -item.turn*PI*0.5

func _cancel() -> void:
	_recipe_kind = ""
	if moving >= 0 and moving < _models.size():
		_models[moving].show()
	moving = -1
	candidate = {}
	_pad.hide()
	if is_instance_valid(_preview):
		_preview.free()
	_preview = null
	toolbar.select("",false,"")

func _show_piece() -> void:
	if is_instance_valid(_preview):
		_preview.free()
	_preview = CageModels.new().furniture(candidate.kind,candidate.color)
	for part: GeometryInstance3D in _preview.get_children():
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	stage.add_child(_preview)
	_update_preview()
	toolbar.select(candidate.kind,moving>=0,_issue)

func _update_preview() -> void:
	var size := Layout.bounds(candidate).size
	candidate.x = cursor.x - (size.x-1)/2
	candidate.z = cursor.y - (size.y-1)/2
	_position_model(_preview,candidate)
	_preview.position.y += 0.085
	_issue = layout.problem(candidate,moving,feet)
	_pad.position = Vector3(_preview.position.x,0.078,_preview.position.z)
	_pad.scale = Vector3(size.x,0.028,size.y)
	var mat := _pad.material_override as StandardMaterial3D
	mat.albedo_color = Color("5cffa859") if _issue.is_empty() else Color("ff42357a")
	_pad.show()
	toolbar.hint(candidate.kind,_issue)

func _pick(index: int) -> void:
	if index<0:
		return
	_cancel()
	moving = index
	candidate = layout.items[index].duplicate()
	var rect := Layout.bounds(candidate)
	cursor = rect.position + (rect.size-Vector2i.ONE)/2
	_models[index].hide()
	_show_piece()

func _commit() -> void:
	if candidate.is_empty():
		_pick(_at_cell(cursor))
	elif _issue.is_empty() and layout.place(candidate,moving,feet):
		_changed()

func _changed() -> void:
	_cancel()
	_refresh_models()
	toolbar.refresh_stock(layout)
	toolbar.notice("UI_CAGE_SAVE" if layout.save() else "UI_CAGE_ERROR")

func _refresh_recipe() -> void:
	if not _recipe_kind.is_empty():
		toolbar.recipe(_recipe_kind,layout,_pending)

func _craft() -> void:
	if _recipe_kind.is_empty() or _pending:
		return
	if not is_instance_valid(_service):
		toolbar.notice("UI_CAGE_FAILED")
		return
	# Verify the profile can still be written before spending shared materials.
	if not layout.save():
		toolbar.notice("UI_CAGE_ERROR")
		return
	_pending = true
	_refresh_recipe()
	_service.request_furniture(_recipe_kind)

func _on_craft_result(success: bool, message: String) -> void:
	if not _pending or (success and message != _recipe_kind):
		return
	_pending = false
	if success:
		layout.grant(_recipe_kind)
		toolbar.refresh_stock(layout)
		toolbar.notice("UI_CAGE_CRAFTED" if layout.save() else "UI_CAGE_ERROR")
	else:
		toolbar.notice("HUD_CRAFT_MISSING" if message == "Not enough resources" else "UI_CAGE_FAILED")
	_refresh_recipe()

func _command(action: String) -> void:
	if _pending:
		return
	if action == "mode":
		_mode(not editing)
	elif action == "exit":
		_leave()
	elif editing:
		match action:
			"pick","close": _cancel()
			"craft": _craft()
			"deploy":
				if not _recipe_kind.is_empty() and layout.available(_recipe_kind) > 0:
					var kind := _recipe_kind
					_cancel()
					candidate = Layout.piece(kind,0,0)
					_show_piece()
			"undo":
				_cancel()
				if layout.undo(feet):
					_changed()
			"remove":
				if moving>=0 and layout.remove(moving):
					_changed()
			"rotate","color":
				if not candidate.is_empty():
					if action=="rotate":
						candidate.turn = (candidate.turn+1)%4
					else:
						candidate.color = (candidate.color+1)%Layout.COLORS
					_show_piece()
			_:
				if Layout.ITEMS.has(action):
					_cancel()
					_recipe_kind = action
					_refresh_recipe()

func _at_cell(cell: Vector2i) -> int:
	var rug := -1
	for i in layout.items.size():
		var item := layout.items[i]
		if Layout.bounds(item).has_point(cell):
			if item.kind!="rug":
				return i
			rug = i
	return rug

func _pick_ray(pixel: Vector2) -> int:
	var origin := camera.project_ray_origin(pixel)
	var direction := camera.project_ray_normal(pixel)
	var best := -1
	var distance := INF
	for i in layout.items.size():
		var item := layout.items[i]
		var rect := Layout.bounds(item)
		var height: float = Layout.ITEMS[item.kind][2]
		var box := AABB(Vector3(rect.position.x,0,rect.position.y),Vector3(rect.size.x,height,rect.size.y))
		var hit: Variant = box.intersects_ray(origin,direction)
		if hit != null and origin.distance_squared_to(hit)<distance:
			distance = origin.distance_squared_to(hit)
			best = i
	return best

func _on_pointer(event: InputEvent) -> void:
	if not editing or not event is InputEventMouse:
		return
	if not _recipe_kind.is_empty():
		if not _pending and event is InputEventMouseButton and event.pressed:
			_cancel()
		return
	var pixel: Vector2 = event.position
	var origin := camera.project_ray_origin(pixel)
	var dir := camera.project_ray_normal(pixel)
	var p := origin - dir * (origin.y/dir.y)
	var cell := Vector2i(floori(p.x),floori(p.z))
	var over_floor := Rect2i(Vector2i.ZERO,Layout.SIZE).has_point(cell)
	if over_floor and not candidate.is_empty() and cursor!=cell:
		cursor = cell
		_update_preview()
	if event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				if candidate.is_empty():
					_pick(_pick_ray(pixel))
				elif over_floor:
					_commit()
			MOUSE_BUTTON_RIGHT: _cancel()

func _input(event: InputEvent) -> void:
	if _closing or not (event is InputEventKey or event is InputEventAction or event is InputEventJoypadButton):
		return
	if event.is_action(&"debug_panel"):
		return
	get_viewport().set_input_as_handled()
	if _pending or not event.is_pressed() or event.is_echo():
		return
	if event.is_action_pressed(&"interact") and not editing:
		_leave()
		return
	if not event is InputEventKey:
		return
	var key: Key = event.physical_keycode if event.physical_keycode else event.keycode
	match key:
		KEY_B: _command("mode")
		KEY_ESCAPE:
			if editing and (not candidate.is_empty() or not _recipe_kind.is_empty()):
				_cancel()
			elif editing:
				_mode(false)
			else:
				_closing = true
				queue_free()
		KEY_R: _command("rotate")
		KEY_C: _command("color")
		KEY_DELETE,KEY_BACKSPACE: _command("remove")
		KEY_Z: _command("undo")
		KEY_ENTER,KEY_KP_ENTER:
			if editing and _recipe_kind.is_empty(): _commit()
		KEY_LEFT,KEY_RIGHT,KEY_UP,KEY_DOWN:
			if editing and not candidate.is_empty():
				cursor += {KEY_LEFT:Vector2i.LEFT,KEY_RIGHT:Vector2i.RIGHT,KEY_UP:Vector2i.UP,KEY_DOWN:Vector2i.DOWN}[key]
				cursor = cursor.clamp(Vector2i.ZERO,Layout.SIZE-Vector2i.ONE)
				_update_preview()
