class_name EnemyBody
extends CharacterBody3D
## One enemy. The host thinks and moves; a guest's copy only follows the views
## it receives. Every attack warns first (WINDUP), and only STRIKE can hurt.

enum State { IDLE, CHASE, WINDUP, STRIKE, RECOVER, HURT, GONE }
const LEASH := 26.0
const WAKE := 75.0               ## farther than this from every hero it rests
const VIEW_FIELDS := 8
const HOVER := 4.6               ## flying height of a pigeon

var id: StringName
var index := 0
var kind: StringName
var rule: Dictionary
var home := Vector3.ZERO
var health := 1.0
var max_health := 1.0
var damage := 0.0
var state := State.IDLE
var since := 0.0
var serial := 0
var heading := Vector3.FORWARD
var thinking := true             ## false on a guest
var wilds: Node                  ## CombatSystem
var rig: EnemyRig
var _prey: PlayerBody
var _cool := 0.0
var _hop := 0.0
var _stroll := Vector3.ZERO
var _stroll_left := 0.0
var _dodge_tree := 0.0
var _side := 1.0
var _lunge := Vector3.ZERO
var _landed_blow := false
var _homesick := false
var _goal := Vector3.ZERO
var _goal_age := 0.0
var _rng := RandomNumberGenerator.new()

func setup(p_id: StringName, p_index: int, plan: Dictionary) -> void:
	id = p_id
	index = p_index
	kind = plan.kind
	rule = GameRules.FOES[kind]
	home = plan.at
	name = String(id)
	max_health = rule.max_health
	damage = rule.attack_damage
	health = max_health
	_rng.seed = hash(id)
	collision_layer = 4
	collision_mask = 1
	floor_max_angle = deg_to_rad(55)
	floor_snap_length = 0.4
	var shape := CollisionShape3D.new()
	var ball := SphereShape3D.new()
	ball.radius = 0.36
	shape.shape = ball
	shape.position.y = 0.38
	add_child(shape)
	position = home + Vector3.UP * (HOVER if flies() else 0.2)
	_goal = position
	heading = Vector3.FORWARD.rotated(Vector3.UP, _rng.randf() * TAU)

func _ready() -> void:
	if DisplayServer.get_name() != "headless":
		rig = EnemyRig.create(kind)
		add_child(rig)

func flies() -> bool:
	return rule.style == "dive"

func middle() -> Vector3:
	return global_position + Vector3.UP * 0.45

func is_alive() -> bool:
	return state != State.GONE

func enter(next: State) -> void:
	state = next
	since = 0.0
	serial += 1

func _physics_process(delta: float) -> void:
	since += delta
	if thinking:
		_think(delta)
	else:
		_goal_age += delta
		var lead := _goal + velocity * minf(_goal_age, 0.15)
		global_position = lead if global_position.distance_to(lead) > 5.0 else global_position.lerp(lead, 1.0 - exp(-14.0 * delta))
	if rig != null:
		visible = is_alive() or since < 1.1
		rig.show_foe(self, delta)

func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0, v.z)

func _look(direction: Vector3, weight: float) -> void:
	direction = _flat(direction)
	if direction.length() > 0.05:
		heading = heading.slerp(direction.normalized(), clampf(weight, 0.0, 1.0)).normalized() if heading.dot(direction.normalized()) > -0.99 else heading.rotated(Vector3.UP, 0.3)

func _think(delta: float) -> void:
	_cool -= delta
	var near: PlayerBody = wilds.nearest_hero(global_position)
	var away := INF if near == null else global_position.distance_to(near.global_position)
	if state == State.GONE:
		if since > GameRules.FOE_RESPAWN and away > 28.0:
			health = max_health
			global_position = home + Vector3.UP * (HOVER if flies() else 0.2)
			velocity = Vector3.ZERO
			enter(State.IDLE)
		return
	if away > WAKE:
		return
	match state:
		State.IDLE: _idle(delta, near, away)
		State.CHASE: _chase(delta)
		State.WINDUP: _windup(delta)
		State.STRIKE: _strike(delta)
		State.RECOVER:
			_drive(Vector3.ZERO, delta)
			if since > rule.rest:
				enter(State.CHASE)
		State.HURT:
			_drive(velocity * 0.9, delta, 14.0)
			if since > 0.32:
				_cool = maxf(_cool, 0.25)
				enter(State.CHASE)

func _idle(delta: float, near: PlayerBody, away: float) -> void:
	var back := _flat(home - global_position)
	if _homesick:
		health = minf(max_health, health + max_health * 0.4 * delta)
		_homesick = back.length() > 2.0
		_walk(back, 1.0, delta)
		return
	if near != null and away < rule.notice and absf(near.global_position.y - home.y) < 7.0:
		_prey = near
		enter(State.CHASE)
		return
	_stroll_left -= delta
	if _stroll_left < 0.0:
		_stroll_left = _rng.randf_range(2.0, 5.0)
		_stroll = back if back.length() > 5.0 else (Vector3.FORWARD.rotated(Vector3.UP, _rng.randf() * TAU) if _rng.randf() < 0.6 else Vector3.ZERO)
	_walk(_stroll, 0.35, delta)

func _lose_prey() -> bool:
	if is_instance_valid(_prey) and _prey.is_inside_tree() and _prey.fight.action != CombatState.Action.FAINT \
			and _flat(global_position - home).length() < LEASH and _prey.global_position.y - home.y < 9.0:
		return false
	_prey = null
	_homesick = true
	enter(State.IDLE)
	return true

func _chase(delta: float) -> void:
	if _lose_prey():
		return
	var gap := _flat(_prey.global_position - global_position)
	var reach: float = rule.range
	if gap.length() < reach and _cool <= 0.0 and absf(_prey.global_position.y - global_position.y) < (12.0 if flies() else 2.6) and (flies() or is_on_floor()):
		velocity = Vector3(0, velocity.y, 0)
		enter(State.WINDUP)
		return
	# A web thrower keeps its distance; the others close in and wait there.
	var toward := gap
	if rule.style == "web" and gap.length() < reach * 0.55:
		toward = -gap
	elif gap.length() < minf(reach * 0.6, 3.0):
		toward = Vector3.ZERO
	_walk(toward, 1.0, delta)
	_look(gap, delta * 7.0)

func _windup(delta: float) -> void:
	if _lose_prey():
		return
	_drive(Vector3.ZERO, delta)
	# It stops turning shortly before the blow, which is the moment to dodge.
	if since < rule.windup * 0.75:
		_look(_prey.global_position - global_position, delta * 9.0)
	if since < rule.windup:
		return
	_landed_blow = false
	_lunge = heading * float(rule.rush)
	match rule.style:
		"leap":
			var gap := minf(_flat(_prey.global_position - global_position).length(), 7.0)
			_lunge = heading * gap / 0.55
			velocity = _lunge + Vector3.UP * 6.4
		"dive":
			_lunge = (_prey.chest() - global_position).normalized() * float(rule.rush)
		"web":
			var from := middle() + heading * 0.6
			var flight := from.distance_to(_prey.chest()) / float(rule.rush)
			var at := _prey.chest() + _flat(_prey.velocity) * flight * 0.5
			wilds.throw(&"web", from, (at - from).normalized() * float(rule.rush), self)
	enter(State.STRIKE)

func _strike(delta: float) -> void:
	match rule.style:
		"bite", "charge":
			_drive(_lunge, delta, 90.0)
			_touch(1.15 if rule.style == "bite" else 1.05)
			if rule.style == "charge" and is_on_wall():
				since = rule.strike
		"leap":
			velocity.y -= 24.0 * delta
			move_and_slide()
			_touch(1.15)
			if is_on_floor() and since > 0.15:
				since = rule.strike
		"dive":
			var climb := since / float(rule.strike)
			velocity = _lunge if climb < 0.55 else Vector3(_lunge.x * 0.6, lerpf(0.0, 9.0, climb), _lunge.z * 0.6)
			move_and_slide()
			if is_on_floor() or is_on_wall():
				_lunge = _flat(_lunge) * 0.5
				since = maxf(since, rule.strike * 0.55)
			_touch(1.25)
	if since >= rule.strike:
		_cool = 0.3
		enter(State.RECOVER)

## The blow lands once, on whoever the body reaches.
func _touch(reach: float) -> void:
	if _landed_blow:
		return
	for hero: PlayerBody in wilds.standing_heroes():
		if hero.chest().distance_to(middle() + heading * 0.35) < reach and wilds.hurt_hero(hero, damage, _flat(hero.global_position - global_position).normalized() * 6.5 + Vector3.UP * 3.5):
			_landed_blow = true
			return

func _walk(toward: Vector3, share: float, delta: float) -> void:
	var direction := toward.normalized() if toward.length() > 0.2 else Vector3.ZERO
	_dodge_tree -= delta
	if is_on_wall() and direction != Vector3.ZERO and _dodge_tree <= 0.0:
		_dodge_tree = 0.7
		_side = -_side
	if _dodge_tree > 0.0:
		direction = direction.rotated(Vector3.UP, 1.25 * _side)
	for other: EnemyBody in wilds.neighbours(self):
		var gap := _flat(global_position - other.global_position)
		direction += gap.normalized() * clampf(1.6 - gap.length(), 0.0, 1.0)
	if rule.style == "leap":
		# Frogs only travel by hopping.
		_hop -= delta
		if is_on_floor() and _hop <= 0.0 and direction != Vector3.ZERO and _dry(direction * 2.2):
			_hop = 0.75 / maxf(share, 0.4)
			velocity = direction.normalized() * float(rule.speed) * maxf(share, 0.5) + Vector3.UP * 4.6
			move_and_slide()
		else:
			_drive(_flat(velocity) if not is_on_floor() else Vector3.ZERO, delta)
	else:
		_drive(direction * float(rule.speed) * share, delta)
	_look(toward, delta * 6.0)

func _dry(step: Vector3) -> bool:
	var at := global_position + step
	var layout: MapLayout = wilds.world.layout
	return layout.height(at.x, at.z) > layout.water_at(at.x, at.z) + 0.15

func _drive(flat: Vector3, delta: float, grip: float = 30.0) -> void:
	if flies():
		var floor_y: float = maxf(wilds.world.layout.height(global_position.x, global_position.z), wilds.world.layout.water_at(global_position.x, global_position.z))
		var lift := clampf((floor_y + HOVER + sin(Time.get_ticks_msec() * 0.002 + index) * 0.3 - global_position.y) * 2.5, -4.0, 5.0)
		velocity = velocity.move_toward(Vector3(flat.x, lift, flat.z), 16.0 * delta)
	else:
		if flat.length() > 0.1 and is_on_floor() and not _dry(flat.normalized() * 1.2):
			flat = Vector3.ZERO
		var now := _flat(velocity).move_toward(_flat(flat), grip * delta)
		velocity = Vector3(now.x, maxf(velocity.y - 24.0 * delta, -25.0), now.z)
	move_and_slide()
	if global_position.y < wilds.world.layout.water_at(global_position.x, global_position.z) - 1.0:
		global_position = home + Vector3.UP * 0.3
		velocity = Vector3.ZERO

## True when this blow finished it.
func suffer(amount: float, push: Vector3, by: PlayerBody) -> bool:
	health = maxf(0.0, health - amount)
	_homesick = false
	_prey = by
	if health <= 0.0:
		velocity = Vector3.ZERO
		enter(State.GONE)
		return true
	if state != State.STRIKE:
		velocity = push
		enter(State.HURT)
	return false

func view() -> PackedFloat32Array:
	return PackedFloat32Array([index, global_position.x, global_position.y, global_position.z, atan2(-heading.x, -heading.z), state, serial, health])

func follow_view(data: PackedFloat32Array, at: int, gap: float) -> void:
	var to := Vector3(data[at + 1], data[at + 2], data[at + 3])
	velocity = (to - _goal) / gap if to.distance_to(_goal) < 3.0 else Vector3.ZERO
	_goal = to
	_goal_age = 0.0
	heading = Vector3.FORWARD.rotated(Vector3.UP, data[at + 4])
	state = clampi(int(data[at + 5]), 0, State.size() - 1) as State
	if serial != int(data[at + 6]):
		serial = int(data[at + 6])
		since = 0.0
	health = data[at + 7]
