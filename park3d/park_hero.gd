class_name ParkHero
extends CharacterBody3D
## Third-person hamster: runs, jumps, climbs trunks, glides and paddles.
## All of it advances on the physics tick.

signal landed(impact: float)
signal glided(distance: float)

enum Mode { GROUND, AIR, CLIMB, GLIDE, SWIM }
const WALK := 6.0
const RUN := 10.5
const CLIMB_SPEED := 5.2
const GLIDE_SPEED := 10.5
const GLIDE_FALL := -2.1
const JUMP := 9.6
const GRAVITY := 24.0
const COYOTE := 0.12
const JUMP_BUFFER := 0.13
const GRIP := 0.40              ## body distance from the bark
const DRAIN := {"run": 9.0, "climb": 5.0, "glide": 7.0}
const REGEN := 26.0

var mode := Mode.AIR
var stamina := 100.0
var max_stamina := 100.0
var can_glide := false
var yaw := 0.0                  ## camera heading, set by the camera
var frozen := false             ## dialogue and menus
var rig: ParkRig
var _wall := Vector3.BACK
var _coyote := 0.0
var _buffer := 0.0
var _regrab := 0.0
var _tired := false
var _fall := 0.0
var _glide_from := Vector3.ZERO
var _facing := Vector3.FORWARD
var _safe := Vector3.ZERO

func _init() -> void:
	name = "Hero"
	collision_layer = 2
	collision_mask = 1
	floor_max_angle = deg_to_rad(52)
	floor_snap_length = 0.35
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.28
	capsule.height = 0.96
	shape.shape = capsule
	shape.position.y = 0.48
	add_child(shape)

func _ready() -> void:
	_safe = global_position
	if DisplayServer.get_name() != "headless":
		rig = ParkRig.create("hamster")
		rig.add_gear()
		add_child(rig)

func face(direction: Vector3) -> void:
	direction.y = 0
	if direction.length() > 0.01:
		_facing = direction.normalized()

func _blocked() -> bool:
	return frozen or LocalInputContext.is_gameplay_blocked()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"jump") and not _blocked():
		_buffer = JUMP_BUFFER

func _physics_process(delta: float) -> void:
	var stick := Vector2.ZERO
	var running := false
	var holding := false
	if not _blocked():
		stick = Input.get_vector(&"move_left", &"move_right", &"move_up", &"move_down")
		running = Input.is_action_pressed(&"dodge")
		holding = Input.is_action_pressed(&"jump")
	var wish := Vector3(stick.x, 0, stick.y).rotated(Vector3.UP, yaw)
	_buffer -= delta
	_coyote -= delta
	_regrab -= delta
	if stamina <= 0.0:
		_tired = true
	elif stamina >= max_stamina * 0.25:
		_tired = false
	match mode:
		Mode.CLIMB:
			_climb(delta, stick)
		Mode.SWIM:
			_swim(delta, wish)
		_:
			_move(delta, wish, running, holding)
	_present(delta, stick)

func _move(delta: float, wish: Vector3, running: bool, holding: bool) -> void:
	var on_floor := is_on_floor()
	var fast := running and not _tired and wish.length() > 0.1
	if on_floor:
		_coyote = COYOTE
		if mode != Mode.GROUND:
			_leave_glide()
			landed.emit(_fall)
			if rig != null:
				rig.land(_fall)
			mode = Mode.GROUND
		_fall = 0.0
		stamina = clampf(stamina + (-DRAIN.run if fast else REGEN) * delta, 0, max_stamina)
	elif mode == Mode.GROUND:
		mode = Mode.AIR
	if _buffer > 0.0 and _coyote > 0.0:
		velocity.y = JUMP
		_buffer = 0.0
		_coyote = 0.0
		mode = Mode.AIR
	var gliding := mode == Mode.GLIDE
	if mode == Mode.AIR and holding and can_glide and not _tired and velocity.y < -1.0 and _coyote <= 0.0:
		mode = Mode.GLIDE
		_glide_from = global_position
	elif gliding and (not holding or _tired):
		_leave_glide()
		mode = Mode.AIR
	if mode == Mode.GLIDE:
		stamina = maxf(0.0, stamina - DRAIN.glide * delta)
		var heading := wish if wish.length() > 0.1 else _facing * 0.55
		_steer(heading * GLIDE_SPEED, 9.0 * delta)
		velocity.y = move_toward(velocity.y, GLIDE_FALL, 40.0 * delta)
	else:
		_steer(wish * (RUN if fast else WALK), (75.0 if on_floor else 26.0) * delta)
		# Releasing early gives a short hop.
		var weight := 1.7 if velocity.y > 0.0 and not holding else 1.0
		velocity.y = maxf(velocity.y - GRAVITY * weight * delta, -28.0)
	_fall = maxf(_fall, -velocity.y)
	move_and_slide()
	if wish.length() > 0.1:
		face(wish)
	if is_on_floor() and global_position.y > ParkLayout.WATER:
		_safe = global_position
	if global_position.y < ParkLayout.WATER - 0.45:
		_leave_glide()
		mode = Mode.SWIM
	elif global_position.y < -30.0:
		global_position = _safe + Vector3.UP
		velocity = Vector3.ZERO
	elif _regrab <= 0.0 and not _tired and is_on_wall() and wish.length() > 0.3:
		_try_grab(wish.normalized())

func _steer(target: Vector3, step: float) -> void:
	var flat := Vector3(velocity.x, 0, velocity.z).move_toward(Vector3(target.x, 0, target.z), step)
	velocity.x = flat.x
	velocity.z = flat.z

func _leave_glide() -> void:
	if mode == Mode.GLIDE:
		var flown := global_position - _glide_from
		glided.emit(Vector2(flown.x, flown.z).length())

func _ray(from: Vector3, to: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(from, to, 1, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	return hit if not hit.is_empty() and (hit.collider as Node).is_in_group(&"climbable") else {}

func _try_grab(wish: Vector3) -> void:
	var chest := global_position + Vector3.UP * 0.55
	var hit := _ray(chest, chest + wish * 1.1)
	if hit.is_empty() or hit.normal.y > 0.68 or hit.normal.y < -0.6 or wish.dot(-hit.normal) < 0.45:
		return
	_leave_glide()
	_wall = hit.normal
	velocity = Vector3.ZERO
	mode = Mode.CLIMB

func _climb(delta: float, stick: Vector2) -> void:
	var into := -_wall
	var up := (Vector3.UP - _wall * _wall.y).normalized()
	var right := into.cross(up).normalized()
	var chest := global_position + Vector3.UP * 0.5
	var hit := _ray(chest + _wall * 0.3, chest + into * 1.5)
	if hit.is_empty():
		# Climbed past the edge: hop over it and stand on top.
		velocity = Vector3.UP * 5.5 + Vector3(into.x, 0, into.z).normalized() * 4.0 if stick.y < -0.1 else Vector3.ZERO
		_release(0.35)
		return
	if hit.normal.y > 0.78:
		velocity = Vector3.UP * 3.0 + into * 2.5
		_release(0.3)
		return
	_wall = _wall.slerp(hit.normal, 1.0 - exp(-14.0 * delta)).normalized()
	if _buffer > 0.0:
		_buffer = 0.0
		velocity = Vector3(_wall.x, 0, _wall.z).normalized() * 6.5 + Vector3.UP * 7.0
		face(_wall)
		_release(0.4)
		return
	var moving := stick.length() > 0.1
	if moving:
		stamina = maxf(0.0, stamina - DRAIN.climb * delta)
	var slide := Vector3.DOWN * 3.0 if _tired else Vector3.ZERO
	var gap := (chest - (hit.position as Vector3)).dot(_wall) - GRIP
	velocity = (up * -stick.y + right * stick.x) * (0.0 if _tired else CLIMB_SPEED) + slide + into * clampf(gap * 12.0, -5.0, 5.0)
	move_and_slide()
	face(into)
	if is_on_floor() and (stick.y > 0.1 or _tired):
		velocity = _wall * 1.5
		_release(0.3)

func _release(wait: float) -> void:
	mode = Mode.AIR
	_regrab = wait
	_fall = 0.0
	_coyote = 0.0

func _swim(delta: float, wish: Vector3) -> void:
	stamina = minf(max_stamina, stamina + REGEN * 0.4 * delta)
	_steer(wish * WALK * 0.8, 18.0 * delta)
	var depth := ParkLayout.WATER - 0.42 - global_position.y
	velocity.y = lerpf(velocity.y, clampf(depth * 5.0, -3.0, 3.5), 1.0 - exp(-7.0 * delta))
	if _buffer > 0.0 and depth < 0.4:
		_buffer = 0.0
		velocity.y = JUMP * 0.85
		mode = Mode.AIR
	move_and_slide()
	if wish.length() > 0.1:
		face(wish)
	if is_on_floor() and global_position.y > ParkLayout.WATER - 0.38:
		mode = Mode.GROUND

func _present(delta: float, stick: Vector2) -> void:
	if rig == null:
		return
	var basis_goal := Basis.looking_at(_facing, Vector3.UP)
	var offset := Vector3.ZERO
	if mode == Mode.CLIMB:
		var up := (Vector3.UP - _wall * _wall.y).normalized()
		basis_goal = Basis.looking_at(-_wall, up)
		offset = Vector3.UP * 0.12
	rig.basis = Basis(rig.basis.get_rotation_quaternion().slerp(basis_goal.get_rotation_quaternion(), 1.0 - exp(-13.0 * delta)))
	rig.position = rig.position.lerp(offset, 1.0 - exp(-13.0 * delta))
	rig.pose = [ParkRig.Pose.GROUND, ParkRig.Pose.AIR, ParkRig.Pose.CLIMB, ParkRig.Pose.GLIDE, ParkRig.Pose.SWIM][mode]
	rig.vertical = velocity.y
	rig.speed = stick.length() * 0.6 if mode == Mode.CLIMB else Vector2(velocity.x, velocity.z).length() / RUN
