class_name ParkBuilder
extends Node3D
## Aims, snaps and previews building pieces. Placing is a wish to ParkWorld.

signal refused(code: StringName)
signal changed

var world: ParkWorld
var active := false
var piece: StringName = &"floor"
var yaw := 0
var target := Vector3.ZERO
var valid := false
var aimed := -1                      ## structure under the crosshair
var _ghost: Node3D
var _ghost_ok := true

func setup(p_world: ParkWorld) -> void:
	world = p_world

func toggle(on: bool) -> void:
	active = on
	world.hero.armed = not on
	world.camera.wheel_zoom = not on
	_refresh_ghost()
	changed.emit()

func select(id: StringName) -> void:
	piece = id
	_refresh_ghost()
	changed.emit()

func cycle(step: int) -> void:
	var ids := ParkRules.PIECES.keys()
	select(ids[posmod(ids.find(piece) + step, ids.size())])

func _refresh_ghost() -> void:
	if _ghost != null:
		_ghost.queue_free()
		_ghost = null
	if active and world.visuals:
		_ghost = ParkArt.model("build_" + piece, &"ghost")
		_ghost_ok = true
		add_child(_ghost)

func _unhandled_input(event: InputEvent) -> void:
	if not active or LocalInputContext.is_gameplay_blocked():
		return
	if event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_LEFT: place()
			MOUSE_BUTTON_RIGHT: toggle(false)
			MOUSE_BUTTON_WHEEL_UP: cycle(-1)
			MOUSE_BUTTON_WHEEL_DOWN: cycle(1)
			_: return
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"park_rotate"):
		yaw = (yaw + 1) % 4
	elif event.is_action_pressed(&"park_remove") and aimed >= 0:
		world.request(&"remove", [aimed])
	else:
		for i in mini(LocalInputContext.SKILL_ACTIONS.size(), ParkRules.PIECES.size()):
			if event.is_action_pressed(LocalInputContext.SKILL_ACTIONS[i]):
				select(ParkRules.PIECES.keys()[i])

func place() -> void:
	var result := world.state.can_place(piece, target, yaw)
	if result.success and not valid:
		result = CommandResult.make(false, "", [], &"park_bad_spot")
	if result.success:
		world.request(&"place", [piece, target, yaw])
	else:
		refused.emit(result.code)

func _physics_process(_delta: float) -> void:
	if active:
		aim()

func aim() -> void:
	var lens := world.camera.lens
	var from := lens.global_position
	var forward := -lens.global_basis.z
	var reach := world.camera.global_position.distance_to(from) + 11.0
	var query := PhysicsRayQueryParameters3D.create(from, from + forward * reach, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	aimed = -1
	var point := from + forward * reach
	if not hit.is_empty():
		point = hit.position
		aimed = (hit.collider as Node).get_meta(&"structure", -1)
	valid = not hit.is_empty()
	target = snap(world.state, piece, point, yaw)
	# A piece may also continue an existing one through empty air.
	if not valid and ParkRules.PIECES[piece].snap != "free":
		valid = world.state.structures.any(func(r: Dictionary) -> bool: return Vector2(r.at.x - target.x, r.at.z - target.z).length() < 4.6 and absf(r.at.y - target.y) < 3.3)
	var ok := valid and world.state.can_place(piece, target, yaw).success
	if _ghost != null:
		_ghost.transform = Transform3D(Basis(Vector3.UP, yaw * PI / 2), target)
		if ok != _ghost_ok:
			_ghost_ok = ok
			ParkArt.dress(_ghost, &"ghost" if ok else &"ghost_bad")

## Grid position for a piece aimed at point. Heights follow nearby floors, one
## storey up or down, so stacked rooms line up on uneven ground.
static func snap(state: ParkState, id: StringName, point: Vector3, turn: int) -> Vector3:
	var kind: String = ParkRules.PIECES[id].snap
	if kind == "free":
		return point
	var cell := Vector3(snappedf(point.x, ParkRules.CELL), 0, snappedf(point.z, ParkRules.CELL))
	var at := cell
	if kind == "edge":
		at += Vector3(0, 0, -ParkRules.CELL / 2).rotated(Vector3.UP, turn * PI / 2)
		at = at.snapped(Vector3(0.01, 0.01, 0.01))
	var floors: Array[float] = []
	for record in state.structures:
		if record.piece == &"floor" and maxf(absf(record.at.x - cell.x), absf(record.at.z - cell.z)) < ParkRules.CELL * 1.2:
			floors.append(record.at.y)
	var ground := snappedf(point.y, 0.25) + (0.25 if id == &"floor" else 0.0)
	if floors.is_empty():
		at.y = ground
		return at
	var best := INF
	for base in floors:
		for storey in ([1] if id == &"roof" else [-1, 0, 1]):
			var y: float = base + storey * ParkRules.LEVEL
			if absf(y - point.y) < absf(best - point.y):
				best = y
	at.y = best
	return at
