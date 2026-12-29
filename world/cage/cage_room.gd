extends CanvasLayer
## A personal room runs in its own viewport. The settlement stays loaded at
## the doorway so leaving never commits an adventure or changes the party.
const Layout := preload("res://world/cage/cage_layout.gd")
const DOOR := -1
const ROOM_CENTER := Vector3(8,1.19,5)
var layout := Layout.new()
var feet := Vector2(8,1.5)
var editing := false
var candidate := {}
var moving := -1
var cursor := Vector2i(8,4)
var _preview: Node3D
var _shadow := preload("res://presentation/diorama/contact_shadow.gd").new()
var _pad := MeshInstance3D.new()
var _grid: Node3D
var _models: Array[Node3D] = []
var _paused_here := false
var _closing := false
var _issue := ""
var _nearby: Array[int] = []
var _selected := 0
var _facing := Vector2.DOWN
var _marker := Label3D.new()
var _activity: CageActivity
var _release_move := false
var _focus := ROOM_CENTER
var _yaw := 0.0
var _dim := 0.0
var _floor: Node3D
var _walls: Node3D
var _order := ""
var _foreground: Array[GeometryInstance3D] = []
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
	layout.open(Layout.profile_path())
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
	_build_room()
	_marker.text = "▼"
	_marker.font_size = 42
	_marker.pixel_size = 0.0085
	_marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_marker.modulate = Color("ffcf63")
	_marker.outline_modulate = Color("462f24")
	_marker.outline_size = 10
	_marker.no_depth_test = true
	stage.add_child(_marker)
	_refresh_models()
	avatar.add_child(_shadow)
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
	# The toolbar and mouse events stay in the authored 16:9 canvas.
	screen.scale = Vector2.ONE * minf(area.x / screen.size.x, area.y / screen.size.y)
	screen.position = (area - screen.size * screen.scale) * 0.5
	var drawing := view.size * screen.scale
	var pixels := Vector2i(get_viewport().get_stretch_transform().basis_xform(drawing).round())
	if pixels.x >= 2 and pixels.y >= 2 and stage.size != pixels:
		stage.size = pixels

func _exit_tree() -> void:
	LocalInputContext.release(self)
	if _paused_here:
		get_tree().paused = false

func _near_door() -> bool:
	return absf(feet.x-8) < 1.25 and feet.y < 1.95

func _find_targets() -> void:
	_nearby = layout.nearby(feet,_facing)
	if _near_door():
		_nearby.push_front(DOOR)
	_selected = 0
	_prompt()

func _prompt() -> void:
	var action := ""
	_marker.hide()
	if not _nearby.is_empty():
		var index := _nearby[_selected]
		if index == DOOR:
			action = "UI_CAGE_RETURN"
		else:
			var item := layout.items[index]
			action = CageActivity.verb(item)
			_marker.position = _models[index].position + Vector3.UP*(Layout.ITEMS[item.kind][2]+0.34)
			_marker.show()
	toolbar.prompt(action,_nearby.size()>1)

func _interact() -> void:
	if editing or _closing:
		return
	if _activity != null:
		_stop_activity()
		return
	if _nearby.is_empty():
		return
	var index := _nearby[_selected]
	if index == DOOR and _near_door():
		_closing = true
		queue_free()
		return
	if index < 0:
		return
	if layout.items[index].kind in Layout.SWITCHES:
		if not layout.switch(index,feet):
			toolbar.notice("UI_CAGE_STEP_AWAY")
			return
		if not layout.save():
			toolbar.notice("UI_CAGE_ERROR")
	_activity = CageActivity.new(layout.items[index],_models[index],avatar,layout)
	if _activity.kind in ["dish","waterer"] and is_instance_valid(_service):
		_service.request_cage_status(_activity.kind)
	_release_move = not Input.get_vector(&"move_left",&"move_right",&"move_up",&"move_down").is_zero_approx()
	_cutaway()
	_marker.hide()
	toolbar.prompt("UI_CAGE_WAKE" if _activity.kind=="bed" else "UI_CAGE_STOP",false)
	toolbar.activity(_activity)

func _stop_activity() -> void:
	for part in _foreground:
		part.transparency = 0.0
	_foreground.clear()
	_activity.finish()
	_activity = null
	_prompt()

## Fade nearby tall objects crossing the final camera's sight line. Use the
## rotated footprint so that the same check works from all four sides.
func _cutaway() -> void:
	if _activity.kind in ["lamp","fence"]:
		return
	var side := Vector3.RIGHT.rotated(Vector3.UP,_activity.yaw)
	var front := Vector3.BACK.rotated(Vector3.UP,_activity.yaw)
	for i in _models.size():
		var other := _models[i]
		if other == _activity.model:
			continue
		var item := layout.items[i]
		var rect := Layout.bounds(item)
		var size := Vector3(rect.size.x,0,rect.size.y)
		var offset := other.position - _activity.center
		var depth := front.dot(offset)
		if depth < 0.25 or absf(side.dot(offset)) > 0.85 + absf(side.dot(size))*0.5:
			continue
		var top: float = Layout.ITEMS[item.kind][2] - (depth-absf(front.dot(size))*0.5)*0.67
		if top < (-0.38 if _activity.kind=="house" else 0.05):
			continue
		for part: GeometryInstance3D in other.find_children("*","GeometryInstance3D",true,false):
			part.transparency = 0.83
			_foreground.append(part)

func _walk_center() -> Vector3:
	return Vector3(clampf(feet.x, 8, layout.size.x-8), 1.19, clampf(feet.y, 5, layout.size.y-5))

func _camera_step(delta: float) -> void:
	var blend := 1.0-exp(-delta*6.8)
	var close := _activity != null and _activity.kind not in ["lamp","fence"]
	_focus = _focus.lerp(_activity.center if close else _walk_center(), blend)
	_yaw = rotate_toward(_yaw,_activity.yaw if close else 0.0,delta*5.2)
	camera.size = lerpf(camera.size,8.0 if close else 19.0,blend)
	camera.rotation = Vector3(deg_to_rad(-34),_yaw,0)
	camera.position = _focus + camera.basis.z*22.0
	# Cut away the rails when looking in from behind a rotated piece.
	_walls.visible = cos(_yaw)>0.35
	_dim = lerpf(_dim,1.0 if close and _activity.kind=="bed" else 0.0,blend)
	view.modulate = Color.WHITE.lerp(Color("96aceb"),_dim)

func _process(_delta: float) -> void:
	var point := avatar.global_position
	_shadow.place(Vector3(point.x, 0, point.z), 1.14, maxf(0, point.y - 0.09), avatar.modulate.a)

func _physics_process(delta: float) -> void:
	if editing or _closing:
		return
	var axis := Input.get_vector(&"move_left",&"move_right",&"move_up",&"move_down")
	_camera_step(delta)
	if _activity != null:
		if axis.is_zero_approx():
			_release_move = false
		if not _release_move and not axis.is_zero_approx():
			_stop_activity()
			return
		var before_tick := _activity.recovery_ticks()
		var finished := _activity.tick(delta)
		if _activity.recovery_ticks() > before_tick and is_instance_valid(_service):
			_service.request_cage_recovery(_activity.kind)
		if finished:
			_stop_activity()
		else:
			toolbar.activity(_activity)
		return
	var before := feet
	var turned := not axis.is_zero_approx() and not _facing.is_equal_approx(axis)
	if turned:
		_facing = axis
	var step := axis * (4.5 * delta)
	if layout.can_walk(feet+Vector2(step.x,0)):
		feet.x += step.x
	if layout.can_walk(feet+Vector2(0,step.y)):
		feet.y += step.y
	avatar.position = Vector3(feet.x,0.09,feet.y)
	avatar.play(&"idle" if feet==before else &"run")
	if axis.x != 0:
		avatar.flip_h = axis.x<0
	if before != feet or turned:
		_find_targets()

func _mode(enabled: bool) -> void:
	if _activity != null:
		_stop_activity()
	_marker.hide()
	_focus = _walk_center()
	_yaw = 0.0
	_dim = 0.0
	view.modulate = Color.WHITE
	camera.rotation.y = 0
	_walls.show()
	editing = enabled
	avatar.play(&"idle")
	_grid.visible = enabled
	toolbar.set_mode(enabled)
	camera.rotation_degrees.x = -44 if enabled else -34
	toolbar.restoration(layout, _pending)
	camera.size = maxf(layout.size.x+5.5,layout.size.y*2.15) if enabled else 19.0
	var center := Vector3(layout.size.x*0.5,0,layout.size.y*0.5+layout.size.y*0.11) if enabled else _focus
	camera.position = center + camera.basis.z*22.0
	_cancel()
	if not editing:
		_find_targets()

func _build_room() -> void:
	if is_instance_valid(_floor):
		_floor.free()
		_grid.free()
	_floor = CageModels.new().interior(layout.size, layout.repaired)
	_walls = _floor.get_node("Walls")
	stage.add_child(_floor)
	_floor.add_child(CageModels.new().wreckage(layout))
	_build_grid()

func _build_grid() -> void:
	var grid := CageModels.new()
	for x in range(layout.size.x+1):
		grid.box(x,0.012,layout.size.y*0.5,0.018,0.012,layout.size.y,"76422d")
	for z in range(layout.size.y+1):
		grid.box(layout.size.x*0.5,0.012,z,layout.size.x,0.012,0.018,"76422d")
	_grid = grid.finish("Grid")
	stage.add_child(_grid)
	if _pad.is_inside_tree():
		return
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
		var model := CageModels.placed(item)
		$Stage/Furniture.add_child(model)
		_models.append(model)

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
	for part: GeometryInstance3D in _preview.find_children("*","GeometryInstance3D",true,false):
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if candidate.get("active",false):
		CageModels.apply_switch(_preview,candidate.kind,1.0)
	stage.add_child(_preview)
	_update_preview()
	toolbar.select(candidate.kind,moving>=0,_issue)

func _update_preview() -> void:
	var size := Layout.bounds(candidate).size
	candidate.x = cursor.x - (size.x-1)/2
	candidate.z = cursor.y - (size.y-1)/2
	CageModels.position_piece(_preview,candidate)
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

func _restore_space(repairing: bool) -> void:
	var orders := Layout.REPAIRS if repairing else Layout.ORDERS
	var level := layout.repaired if repairing else layout.cleared
	if editing or _activity != null or _pending or level >= orders.size():
		return
	if not layout.save():
		toolbar.notice("UI_CAGE_ERROR")
		return
	if not repairing and layout.cleared == 1:
		if layout.has_pen:
			_finish_restore()
		return
	if not is_instance_valid(_service):
		toolbar.notice("UI_CAGE_FAILED")
		return
	_order = orders[level]
	_pending = true
	_refresh_recipe()
	_service.request_furniture(_order)

func _finish_restore(repairing := false) -> void:
	var saved := layout.repair() if repairing else layout.expand()
	if not saved:
		toolbar.notice("UI_CAGE_ERROR")
		return
	_build_room()
	_mode(false)
	toolbar.notice("UI_CAGE_CLEARED")

func _refresh_recipe() -> void:
	toolbar.restoration(layout, _pending)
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
	if not _order.is_empty():
		if success and message != _order:
			return
		var repairing := _order in Layout.REPAIRS
		_order = ""
		_pending = false
		if success:
			_finish_restore(repairing)
		else:
			toolbar.notice("HUD_CRAFT_MISSING" if message == "Not enough resources" else "UI_CAGE_FAILED")
		_refresh_recipe()
		return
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
	if action in ["restore","repair"]:
		_restore_space(action == "repair")
	elif action == "mode":
		_mode(not editing)
	elif action == "interact":
		_interact()
	elif action == "next" and not editing and _activity == null and _nearby.size()>1:
		_selected = (_selected+1)%_nearby.size()
		_prompt()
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
	# TextureRect delivers local canvas units, Camera3D expects stage pixels.
	var pixel: Vector2 = event.position * Vector2(stage.size) / view.size
	var origin := camera.project_ray_origin(pixel)
	var dir := camera.project_ray_normal(pixel)
	var p := origin - dir * (origin.y/dir.y)
	var cell := Vector2i(floori(p.x),floori(p.z))
	var over_floor := Rect2i(Vector2i.ZERO,layout.size).has_point(cell)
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
		_interact()
		return
	if not event is InputEventKey:
		return
	var key: Key = event.physical_keycode if event.physical_keycode else event.keycode
	match key:
		KEY_TAB: _command("next")
		KEY_F, KEY_G:
			var action := "repair" if key == KEY_G else "restore"
			if toolbar.can_restore(action):
				_command(action)
		KEY_B: _command("mode")
		KEY_ESCAPE:
			if _activity != null:
				_stop_activity()
			elif editing and (not candidate.is_empty() or not _recipe_kind.is_empty()):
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
				cursor = cursor.clamp(Vector2i.ZERO,layout.size-Vector2i.ONE)
				_update_preview()
