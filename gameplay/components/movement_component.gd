class_name MovementComponent
extends Node

signal landed(impact_speed: float)
signal mode_changed
signal climb_hint_changed

enum Mode { GROUND, AIR, CLIMB }

## Named owners of an input gate. Locks are additive and each source only ever
## clears its own: a dodge that ends inside hit-stun must not hand control back.
const CONTROL_LOCK_HURT: StringName = &"hurt"
const CONTROL_LOCK_DODGE: StringName = &"dodge"
@export var acceleration: float = 1300.0
@export var deceleration: float = 1700.0
@export var jump_velocity: float = -390.0
@export var gravity: float = 1100.0
var body: CharacterBody2D
var input: PlayerInputComponent
var stats: StatBlock
var speed: float = 190.0
var depth := 0.0
var depth_speed := 0.0
var _ground := GroundSpace.new()
var enabled: bool = true
var _control_locks: Dictionary[StringName, bool] = {}
## True while any combat action holds an input gate. Independent from the
## lifecycle/channel `enabled` flag, and read-only: callers use
## [method set_control_lock] so every lock keeps an owner.
var controls_locked: bool:
	get:
		return not _control_locks.is_empty()
var mode: Mode = Mode.AIR
var climb_area: ClimbableArea2D
var climb_areas: Array[ClimbableArea2D] = []
var _needs_release: bool = false
var _interaction_granted: bool = false

func configure(p_body: CharacterBody2D, p_input: PlayerInputComponent, p_stats: StatBlock) -> void:
	if stats != null and stats.stat_changed.is_connected(_on_stat_changed):
		stats.stat_changed.disconnect(_on_stat_changed)
	body = p_body
	if body.get_parent() != null:
		_ground.configure(body.get_parent())
	input = p_input
	stats = p_stats
	speed = stats.value(&"move_speed")
	stats.stat_changed.connect(_on_stat_changed)
	input.jump_requested.connect(request_jump)

func _on_stat_changed(stat_id: StringName, value: float) -> void:
	if stat_id == &"move_speed":
		speed = value

func add_climb_area(area: ClimbableArea2D) -> void:
	if not climb_areas.has(area):
		climb_areas.append(area)
	climb_hint_changed.emit()

func remove_climb_area(area: ClimbableArea2D) -> void:
	climb_areas.erase(area)
	_interaction_granted = false
	if climb_area == area:
		exit_climb()
	climb_hint_changed.emit()

func climb_candidate() -> ClimbableArea2D:
	if absf(depth) > GroundSpace.CLIMB_REACH:
		return null
	for area in climb_areas:
		if is_instance_valid(area) and area.definition != null and area.contains(body):
			return area
	return null

func grant_climb_interaction() -> bool:
	var area: ClimbableArea2D = climb_candidate()
	_interaction_granted = area != null and area.definition.requires_interaction
	return _interaction_granted

func physics_tick(delta: float) -> void:
	if body == null or delta <= 0.0:
		return
	if absf(input.vertical_axis) < 0.1:
		_needs_release = false
	if mode == Mode.CLIMB:
		if not enabled or not is_instance_valid(climb_area) or not climb_area.overlaps_body(body):
			exit_climb()
		else:
			_climb_tick(delta)
			return
	if enabled and not controls_locked and not _needs_release and absf(input.vertical_axis) >= 0.1:
		var candidate: ClimbableArea2D = climb_candidate()
		if candidate != null and (not candidate.definition.requires_interaction or _interaction_granted) \
				and (input.vertical_axis < 0.0 or body.global_position.y < candidate.bottom().y - 2.0):
			climb_area = candidate
			depth = 0.0
			depth_speed = 0.0
			_ground.sync_collisions(body, depth)
			mode = Mode.CLIMB
			body.velocity = Vector2.ZERO
			_interaction_granted = false
			mode_changed.emit()
			_climb_tick(delta)
			return
	mode = Mode.GROUND if body.is_on_floor() else Mode.AIR
	if mode == Mode.AIR:
		body.velocity.y += gravity * delta
	_walk(delta)

func _walk(delta: float) -> void:
	var intent := input.move_vector if enabled else Vector2.ZERO
	# Holding climb through the top exit must not walk off the landing.
	if _needs_release:
		intent.y = 0.0
	if controls_locked:
		depth_speed = 0.0
	else:
		var target := intent.limit_length() * speed
		var rate := deceleration if target.is_zero_approx() else acceleration
		var planar := Vector2(body.velocity.x, depth_speed).move_toward(target, rate * delta)
		body.velocity.x = planar.x
		depth_speed = planar.y
	var old_depth := depth
	# move_and_slide removes the vertical velocity on impact.
	var impact_speed := body.velocity.y
	depth = _ground.move_body(body, depth, depth_speed, delta, enabled and not controls_locked)
	if mode == Mode.AIR and body.is_on_floor() and impact_speed > 0.0:
		landed.emit(impact_speed)
	if is_equal_approx(depth, old_depth):
		depth_speed = 0.0
	if (absf(old_depth) <= GroundSpace.CLIMB_REACH) != (absf(depth) <= GroundSpace.CLIMB_REACH):
		climb_hint_changed.emit()

# Intersect the descending arc with each platform plane. Use the same
# acceleration and depth tolerance as walking, assuming input is held.
func predicted_landing(tops: Array[AABB], feet: Vector2) -> Vector3:
	if body.is_on_floor() or mode == Mode.CLIMB or gravity <= 0 or controls_locked:
		return Vector3.INF
	var velocity := Vector2(body.velocity.x, depth_speed)
	var target := input.move_vector.limit_length() * speed if enabled else Vector2.ZERO
	var rate := deceleration if target.is_zero_approx() else acceleration
	var change := target - velocity
	var ramp := change.length() / maxf(rate, 0.01)
	var best := Vector3.INF
	for top in tops:
		if top.position.y >= best.y:
			continue
		var discriminant := body.velocity.y * body.velocity.y + 2.0 * gravity * (top.position.y - feet.y)
		if discriminant < 0:
			continue
		var t := (sqrt(discriminant) - body.velocity.y) / gravity
		if t <= 0:
			continue
		var dt := minf(t, ramp)
		var travel := target * t - change * dt * (1.0 - 0.5 * dt / maxf(ramp, 0.0001))
		var z := _ground.clip_z(body, depth, depth + travel.y)
		var x := _ground.clip_x(feet.x, feet.x + travel.x, z)
		if x < top.position.x or x > top.end.x:
			continue
		if top.size.z == GroundSpace.LEDGE_FRONT - GroundSpace.LEDGE_BACK:
			var direction := velocity.move_toward(target, rate * t).y
			z = GroundSpace.landing_depth(z, top.position.z - GroundSpace.LEDGE_BACK, direction)
		if z >= top.position.z and z <= top.end.z:
			best = Vector3(x, top.position.y, z)
	return best

func _climb_tick(delta: float) -> void:
	var definition: ClimbableDefinition = climb_area.definition
	var vertical_axis := 0.0 if controls_locked else input.vertical_axis
	body.velocity.x = clampf((climb_area.global_position.x - body.global_position.x) / delta, -definition.alignment_speed, definition.alignment_speed)
	body.velocity.y = vertical_axis * speed * definition.speed_multiplier
	var next_y: float = body.global_position.y + body.velocity.y * delta
	var leave: bool = false
	if next_y <= climb_area.top().y and vertical_axis < 0.0:
		body.velocity.y = (climb_area.top().y - body.global_position.y) / delta
		leave = definition.allow_top_exit
	elif next_y >= climb_area.bottom().y and vertical_axis > 0.0:
		body.velocity.y = (climb_area.bottom().y - body.global_position.y) / delta
		leave = definition.allow_bottom_exit
	body.move_and_slide()
	if leave:
		exit_climb()

func exit_climb() -> void:
	climb_area = null
	mode = Mode.AIR
	_needs_release = true
	mode_changed.emit()

func on_damage(forced_knockback: bool = false) -> void:
	if mode == Mode.CLIMB and (forced_knockback or climb_area.definition.drop_on_damage):
		exit_climb()

## Adds or removes one named input gate. An unnamed source is rejected so a lock
## can never be left behind without an owner able to release it.
func set_control_lock(source: StringName, locked: bool) -> bool:
	if source.is_empty():
		return false
	if locked:
		_control_locks[source] = true
	else:
		_control_locks.erase(source)
	return true

func has_control_lock(source: StringName) -> bool:
	return _control_locks.has(source)

## Number of gates currently held. Exists so tests can prove that releasing one
## source does not silently drop another.
func control_lock_count() -> int:
	return _control_locks.size()

## Applies an authoritative, additive physics impulse without introducing a
## locomotion mode or timer. Invalid vectors never reach CharacterBody2D.
func apply_external_impulse(impulse: Vector2) -> bool:
	if body == null or not is_finite(impulse.x) or not is_finite(impulse.y):
		return false
	body.velocity += impulse
	return true

func request_jump() -> void:
	if not enabled or controls_locked or body == null:
		return
	if mode == Mode.CLIMB:
		if climb_area.definition.allow_jump_exit:
			exit_climb()
			body.velocity.y = jump_velocity
	elif body.is_on_floor():
		body.velocity.y = jump_velocity

func _exit_tree() -> void:
	if stats != null and stats.stat_changed.is_connected(_on_stat_changed):
		stats.stat_changed.disconnect(_on_stat_changed)
	climb_area = null
	climb_areas.clear()
	mode = Mode.AIR
	_control_locks.clear()
