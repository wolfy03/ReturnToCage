class_name PlayerBody
extends CharacterBody3D
## Third-person hamster: runs, jumps, climbs trunks, glides, paddles and fights.
## Everything advances in [method step], one [PlayerCommand] per physics tick, so
## the owner's prediction and the host's copy run the same code.

signal landed(impact: float)
signal glided(distance: float)
signal stepped(command: PlayerCommand)     ## the local hero used this command
signal swinging                          ## one step with an active blow

enum Mode { GROUND, AIR, CLIMB, GLIDE, SWIM }
enum Role { LOCAL, GUEST, PUPPET }       ## GUEST: a remote player, simulated by the host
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
const PATIENCE := 15            ## ticks a silent guest may lag before it stands still
const VIEW_FIELDS := 18

var layout: MapLayout
var water_level: float:
	get:
		return layout.water_at(global_position.x, global_position.z) if layout != null else -INF
var role := Role.LOCAL
var slot := 0
var mode := Mode.AIR
var stamina := 100.0
var max_stamina := 100.0
var can_glide := false
var yaw := 0.0                  ## camera heading, set by the camera
var pitch := 0.0
var frozen := false             ## dialogue and menus
var armed := true               ## false while building
var weapon := 0
var arsenal: Array[bool] = [true, false, false]
var fight := CombatState.new()
var aim := Vector3.ZERO         ## where a shot of the running attack goes
var assist := Callable()        ## (hero) -> position of the foe it means, or null
var queue: Array[PlayerCommand] = []
var last_seq := 0
var rig: PlayerRig
var _wall := Vector3.BACK
var _coyote := 0.0
var _buffer := 0.0
var _regrab := 0.0
var _tired := false
var _fall := 0.0
var _glide_from := Vector3.ZERO
var _facing := Vector3.FORWARD
var _safe := Vector3.ZERO
var _seq := 0
var _edges := {}
var _credit := 0.0
var _silence := 0
var _shown := 0
var _goal := Vector3.ZERO
var _goal_age := 0.0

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
	_goal = global_position
	if DisplayServer.get_name() != "headless":
		rig = PlayerRig.create(slot)
		add_child(rig)

func face(direction: Vector3) -> void:
	direction.y = 0
	if direction.length() > 0.01:
		_facing = direction.normalized()

func facing() -> Vector3:
	return _facing

func chest() -> Vector3:
	return global_position + Vector3.UP * 0.55

func _blocked() -> bool:
	return frozen or LocalInputContext.is_gameplay_blocked()

func _unhandled_input(event: InputEvent) -> void:
	if role != Role.LOCAL or _blocked():
		return
	if event.is_action_pressed(&"jump"):
		_edges.jump = true
	elif event.is_action_pressed(&"game_roll") or event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT and armed:
		_edges.roll = true
	elif armed and (event.is_action_pressed(&"primary_attack") or event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
		_edges.attack = true
	elif armed:
		for i in arsenal.size():
			if event.is_action_pressed(LocalInputContext.SKILL_ACTIONS[i]) and arsenal[i]:
				weapon = i

func _read() -> PlayerCommand:
	var command := PlayerCommand.new()
	_seq += 1
	command.seq = _seq
	command.yaw = yaw
	command.pitch = pitch
	command.weapon = weapon
	if not _blocked():
		command.stick = Input.get_vector(&"move_left", &"move_right", &"move_up", &"move_down")
		command.run = Input.is_action_pressed(&"dodge")
		command.hold = Input.is_action_pressed(&"jump")
		command.jump = _edges.has("jump")
		command.attack = _edges.has("attack")
		command.roll = _edges.has("roll")
	_edges.clear()
	return command

func _physics_process(delta: float) -> void:
	match role:
		Role.LOCAL:
			var command := _read()
			step(delta, command)
			stepped.emit(command)
		Role.GUEST:
			# One command per tick on average; a burst after lag may catch up,
			# sending faster than time passes gains nothing.
			# A queue that stays long is only delay, so it is walked off a little faster.
			_credit = minf(_credit + (1.1 if queue.size() > 3 else 1.0), PATIENCE)
			_silence = _silence + 1 if queue.is_empty() else 0
			if _silence > PATIENCE:
				var idle := PlayerCommand.new()
				idle.yaw = yaw
				idle.weapon = weapon
				step(delta, idle)
				_credit = 0.0
			for i in 2 if queue.size() > 3 else 1:
				if not queue.is_empty() and _credit >= 1.0:
					var command: PlayerCommand = queue.pop_front()
					last_seq = command.seq
					_credit -= 1.0
					step(delta, command)
		Role.PUPPET:
			_goal_age += delta
			var lead := _goal + velocity * minf(_goal_age, 0.15)
			global_position = lead if global_position.distance_to(lead) > 4.0 else global_position.lerp(lead, 1.0 - exp(-16.0 * delta))
			if fight.action != CombatState.Action.IDLE:
				fight.elapsed += delta
	_present(delta)

## New commands of a guest, already checked. Repeats and old ones are skipped.
func receive(commands: Array[PlayerCommand]) -> void:
	var newest := queue[-1].seq if not queue.is_empty() else last_seq
	for command in commands:
		if command.seq > newest:
			newest = command.seq
			queue.append(command)
	while queue.size() > PATIENCE:
		queue.pop_front()

func step(delta: float, command: PlayerCommand) -> void:
	yaw = command.yaw
	pitch = command.pitch
	weapon = command.weapon
	if arsenal[weapon]:
		fight.draw_weapon(GameRules.WEAPONS.keys()[weapon])
	fight.tick(delta)
	var wish := Vector3(command.stick.x, 0, command.stick.y).rotated(Vector3.UP, yaw)
	if command.jump:
		_buffer = JUMP_BUFFER
	if command.roll:
		fight.remember(&"roll")
	elif command.attack:
		fight.remember(&"attack")
	if mode == Mode.GROUND or mode == Mode.AIR:
		match fight.take(mode == Mode.GROUND and is_on_floor(), stamina):
			&"roll":
				stamina -= GameRules.ROLL.cost
				if wish.length() > 0.1:
					face(wish)
				fight.roll()
			&"attack":
				_swing(wish)
	if fight.action == CombatState.Action.ACTIVE:
		swinging.emit()
	_buffer -= delta
	_coyote -= delta
	_regrab -= delta
	if stamina <= 0.0:
		_tired = true
	elif stamina >= max_stamina * 0.25:
		_tired = false
	match mode:
		Mode.CLIMB:
			_climb(delta, command.stick)
		Mode.SWIM:
			_swim(delta, wish)
		_:
			_move(delta, wish, command.run, command.hold)

func _swing(wish: Vector3) -> void:
	fight.attack()
	stamina -= fight.rule().cost
	aim = Vector3.FORWARD.rotated(Vector3.RIGHT, pitch + 0.10).rotated(Vector3.UP, yaw)
	if fight.rule().has("shot"):
		face(aim)
	elif wish.length() > 0.1:
		face(wish)
	if assist.is_valid():
		var at: Variant = assist.call(self)
		if at is Vector3:
			face(at - global_position)
			aim = (at - chest()).normalized()

## A blow the host has already decided on. Also run by the guest it hit.
func suffer(push: Vector3, slow: float) -> void:
	if mode == Mode.CLIMB or mode == Mode.GLIDE:
		_leave_glide()
		_release(0.5)
	velocity += push
	fight.slow = maxf(fight.slow, slow)
	fight.hurt()

func wake(at: Vector3) -> void:
	fight.wake()
	velocity = Vector3.ZERO
	global_position = at
	_goal = at
	_safe = at
	mode = Mode.AIR
	stamina = max_stamina

func _move(delta: float, wish: Vector3, running: bool, holding: bool) -> void:
	var on_floor := is_on_floor()
	var rolling := fight.action == CombatState.Action.ROLL
	var busy := fight.action in [CombatState.Action.HURT, CombatState.Action.FAINT, CombatState.Action.ROLL]
	if busy:
		wish = Vector3.ZERO
	var fast := running and not _tired and wish.length() > 0.1 and not fight.is_attacking()
	if on_floor:
		_coyote = COYOTE
		if mode != Mode.GROUND:
			_leave_glide()
			landed.emit(_fall)
			if rig != null and _fall > 5.0 and not busy:
				rig.act("land", 0.3)
			mode = Mode.GROUND
		_fall = 0.0
		stamina = clampf(stamina + (-DRAIN.run if fast else (REGEN if fight.action == CombatState.Action.IDLE else 0.0)) * delta, 0, max_stamina)
	elif mode == Mode.GROUND:
		mode = Mode.AIR
	if _buffer > 0.0 and _coyote > 0.0 and fight.is_free():
		velocity.y = JUMP
		_buffer = 0.0
		_coyote = 0.0
		mode = Mode.AIR
	var gliding := mode == Mode.GLIDE
	if mode == Mode.AIR and holding and can_glide and not _tired and velocity.y < -1.0 and _coyote <= 0.0 and fight.action == CombatState.Action.IDLE:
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
		if rolling:
			var left := 1.0 - fight.elapsed / float(GameRules.ROLL.seconds)
			_steer(_facing * GameRules.ROLL.speed * lerpf(0.55, 1.0, left), 200.0 * delta)
		else:
			var share := 0.45 if fight.slow > 0.0 else 1.0
			if fight.is_attacking():
				share *= 0.35
				if fight.action == CombatState.Action.ACTIVE and on_floor and not fight.rule().has("shot"):
					wish += _facing * 1.2       # the blow carries the body along
			_steer(wish * (RUN if fast else WALK) * share, (75.0 if on_floor and not busy else 26.0) * delta)
		# Releasing early gives a short hop.
		var weight := 1.7 if velocity.y > 0.0 and not holding else 1.0
		velocity.y = maxf(velocity.y - GRAVITY * weight * delta, -28.0)
	_fall = maxf(_fall, -velocity.y)
	move_and_slide()
	if wish.length() > 0.1 and not fight.is_attacking():
		face(wish)
	if is_on_floor() and global_position.y > water_level:
		_safe = global_position
	if global_position.y < water_level - 0.45:
		_leave_glide()
		mode = Mode.SWIM
	elif global_position.y < -30.0:
		global_position = _safe + Vector3.UP
		velocity = Vector3.ZERO
	elif _regrab <= 0.0 and not _tired and is_on_wall() and wish.length() > 0.3 and fight.action == CombatState.Action.IDLE:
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
	if water_level == -INF:
		mode = Mode.AIR
		_move(delta, wish, false, false)
		return
	stamina = minf(max_stamina, stamina + REGEN * 0.4 * delta)
	_steer(wish * WALK * 0.8, 18.0 * delta)
	var depth := water_level - 0.42 - global_position.y
	velocity.y = lerpf(velocity.y, clampf(depth * 5.0, -3.0, 3.5), 1.0 - exp(-7.0 * delta))
	if _buffer > 0.0 and depth < 0.4:
		_buffer = 0.0
		velocity.y = JUMP * 0.85
		mode = Mode.AIR
	move_and_slide()
	if wish.length() > 0.1:
		face(wish)
	if water_level == -INF:
		mode = Mode.GROUND if is_on_floor() else Mode.AIR
	elif is_on_floor() and global_position.y > water_level - 0.38:
		mode = Mode.GROUND

# ----------------------------------------------------------------- sharing

## What others need to draw this hero.
func view() -> PackedFloat32Array:
	return PackedFloat32Array([slot, global_position.x, global_position.y, global_position.z, velocity.x, velocity.y, velocity.z,
			atan2(-_facing.x, -_facing.z), mode, fight.action, GameRules.WEAPONS.keys().find(fight.weapon), fight.step, fight.serial, fight.health, stamina,
			_wall.x, _wall.y, _wall.z])

func follow_view(data: PackedFloat32Array, at: int) -> void:
	_goal = Vector3(data[at + 1], data[at + 2], data[at + 3])
	_goal_age = 0.0
	velocity = Vector3(data[at + 4], data[at + 5], data[at + 6])
	_facing = Vector3.FORWARD.rotated(Vector3.UP, data[at + 7])
	mode = clampi(int(data[at + 8]), 0, Mode.size() - 1) as Mode
	_wall = Vector3(data[at + 15], data[at + 16], data[at + 17]).normalized()
	fight.weapon = GameRules.WEAPONS.keys()[clampi(int(data[at + 10]), 0, GameRules.WEAPONS.size() - 1)]
	fight.step = clampi(int(data[at + 11]), 0, GameRules.WEAPONS[fight.weapon].size() - 1)
	if fight.serial != int(data[at + 12]):
		fight.serial = int(data[at + 12])
		fight.elapsed = 0.0
	fight.action = clampi(int(data[at + 9]), 0, CombatState.Action.size() - 1) as CombatState.Action
	fight.health = data[at + 13]

## A guest's own hero: the host's result for a command this copy already ran.
## Small drift is pulled in quietly; a real disagreement takes the host's word.
func agree(data: PackedFloat32Array, at: int, predicted: Vector3) -> Vector3:
	fight.health = data[at + 13]
	var truth := Vector3(data[at + 1], data[at + 2], data[at + 3])
	var error := truth - predicted
	if absf(stamina - data[at + 14]) > 15.0:
		stamina = data[at + 14]
	if error.length() < 0.03:
		return Vector3.ZERO
	if error.length() > 3.0:
		mode = clampi(int(data[at + 8]), 0, Mode.size() - 1) as Mode
		velocity = Vector3(data[at + 4], data[at + 5], data[at + 6])
		_wall = Vector3(data[at + 15], data[at + 16], data[at + 17]).normalized()
	else:
		error *= 0.2
	global_position += error
	return error

func _present(delta: float) -> void:
	if rig == null:
		return
	var basis_goal := Basis.looking_at(_facing, Vector3.UP)
	var offset := Vector3.ZERO
	if mode == Mode.CLIMB:
		var up := (Vector3.UP - _wall * _wall.y).normalized()
		basis_goal = Basis.looking_at(-_wall, up)
		offset = Vector3.UP * 0.12
	var ease_in := 1.0 - exp(-(24.0 if fight.is_attacking() else 13.0) * delta)
	rig.basis = Basis(rig.basis.get_rotation_quaternion().slerp(basis_goal.get_rotation_quaternion(), ease_in))
	rig.position = rig.position.lerp(offset, ease_in)
	if fight.serial != _shown:
		_shown = fight.serial
		match fight.action:
			CombatState.Action.IDLE: rig.stop()
			CombatState.Action.ROLL: rig.act("roll", fight.seconds())
			CombatState.Action.HURT: rig.act("hurt", 0.32)
			CombatState.Action.FAINT: rig.act("faint", 1.0, true)
			_: rig.act(fight.rule().clip, fight.seconds())
	rig.weapon(fight.weapon, fight.is_attacking())
	rig.webbed = fight.slow > 0.0
	rig.locomotion(mode, velocity, delta, armed and not frozen and fight.action == CombatState.Action.IDLE)
