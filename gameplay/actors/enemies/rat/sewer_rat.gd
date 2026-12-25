class_name SewerRat
extends EnemyAgent
## Local, authority-only formation. The existing states still own attack timing,
## hit reactions, drops and snapshots. No orders survive a world transition.

enum Role { SHIELD, SPEAR, BOW, CLAW }

const SUPPORT_RADIUS := 310.0
const PASS_DEPTH := 62.0
const REAR_GAP := 36.0
const GUARD_WAIT := 1.7

@export var role: Role = Role.CLAW
var front: SewerRat
var _blocked_time := 0.0
var _lane := 0.0
var _wait_time := 0.0

func _ready() -> void:
	super._ready()
	if is_simulation_authority():
		add_to_group(&"sewer_rats")

func _can_support(other: SewerRat) -> bool:
	# Claws pair with a shield. They never take command of the spear or bow.
	if (role == Role.CLAW or other.role == Role.CLAW) and role != Role.SHIELD and other.role != Role.SHIELD:
		return false
	return other != self and other.role != role and other.get_parent() == get_parent() \
			and other.world_id == world_id and other.definition.faction == definition.faction \
			and other.is_physics_processing() and not other.is_queued_for_deletion() \
			and other.health.current_health > 0.0 and absf(other.global_position.y - global_position.y) < 48.0 \
			and ground_position().distance_squared_to(other.ground_position()) <= SUPPORT_RADIUS * SUPPORT_RADIUS

func _has_contact() -> bool:
	var reach := definition.chase_range
	if current_state_id not in [&"idle", &"patrol"]:
		reach *= TARGET_KEEP_RANGE_SCALE
	return _valid_target(player) and distance_to_player() <= reach

func _select_target() -> void:
	super._select_target()
	front = null
	var leader := self
	var scout: SewerRat = self if _has_contact() else null
	var supported := false
	for ally: SewerRat in get_tree().get_nodes_in_group(&"sewer_rats"):
		if not _can_support(ally):
			continue
		supported = true
		if ally.role < leader.role or (ally.role == leader.role and ally.network_entity_id < leader.network_entity_id):
			leader = ally
		if ally._has_contact() and (scout == null or ally.role < scout.role):
			scout = ally
	if not supported or scout == null:
		_blocked_time = 0.0
		_lane = 0.0
		_wait_time = 0.0
		return
	# Anyone in contact can alert the line. Prefer the front's target in co-op.
	front = leader
	player = scout.player
	if current_state_id in [&"idle", &"patrol"]:
		change_state(&"chase")

func in_formation() -> bool:
	return is_instance_valid(front) and front.health.current_health > 0.0 \
			and (front == self or _can_support(front))

## The unarmed rat approaches outside melee depth. Armed roles override this
## movement, sharing recruitment, targeting, pathing and normal attack states.
func formation_chase(delta: float, attack: RatAttackState) -> StringName:
	var target := target_position()
	var offset := ground_position() - target
	var side := signf(front.global_position.x - target.x)
	if is_zero_approx(side):
		side = player.facing
	if is_zero_approx(_lane):
		_lane = 1.0 if offset.y >= 0.0 else -1.0
	if target.y + _lane * PASS_DEPTH > GroundSpace.FRONT or target.y + _lane * PASS_DEPTH < GroundSpace.BACK:
		_lane *= -1.0

	# If the player turns away from the shield or backs against a wall,
	# come in from the side rather than charging their face.
	var rear_x := target.x - side * REAR_GAP
	var lateral := player.facing != side or absf(_ground.clip_x(target.x, rear_x, target.y) - target.x) < 30.0
	var slot := Vector2(rear_x, target.y + _lane * 12.0)
	var in_position := offset.x * side <= -28.0
	if lateral:
		slot = target + Vector2(-side * 8.0, _lane * 30.0)
		in_position = absf(offset.x) <= 16.0 and absf(offset.y) >= 25.0
	if in_position and attack.can_start():
		set_ground_velocity(Vector2.ZERO)
		if not is_zero_approx(offset.x):
			facing = -signf(offset.x)
		_wait_time += delta
		var guard := front.current_state as RatAttackState
		var braced := guard != null and guard.victim == player and guard.target_in_front() \
				and guard.remaining - guard.recovery_seconds >= attack.hit_seconds()
		# Don't wait forever if a stunned or obstructed shield cannot raise its guard.
		if braced or _wait_time >= GUARD_WAIT:
			_wait_time = 0.0
			_lane = 0.0
			return &"attack"
		return &""

	_wait_time = 0.0
	if offset.x * side > (14.0 if lateral else -30.0):
		# Cross the player's X only after clearing the front line in depth.
		slot.y = target.y + _lane * PASS_DEPTH
		if offset.y * _lane < 42.0 and offset.x * side > 36.0:
			slot.x = target.x + side * maxf(64.0, offset.x * side - 48.0)
	_move_to_slot(slot, delta)
	return &""

func _move_to_slot(slot: Vector2, delta: float) -> void:
	var offset := approach_offset(slot)
	if offset.length() <= 3.0:
		set_ground_velocity(Vector2.ZERO)
		_blocked_time = 0.0
		return
	# A player who crosses the line can invert the order. Pass a teammate
	# in depth instead of continually pushing against its collision shape.
	var blocker := target_position()
	var pass_in_front := false
	if not _in_path(blocker, offset):
		for ally: SewerRat in get_tree().get_nodes_in_group(&"sewer_rats"):
			if _can_support(ally) and _in_path(ally.ground_position(), offset):
				blocker = ally.ground_position()
				pass_in_front = ally.role > role
				break
	if _in_path(blocker, offset):
		offset.y = 48.0 if pass_in_front else -48.0
		if role == Role.CLAW:
			offset.y = _lane * 48.0
		elif blocker.y < GroundSpace.BACK + 50.0 or blocker.y > GroundSpace.FRONT - 50.0:
			offset.y = -signf(blocker.y) * 48.0
		offset.x = clampf(offset.x, -10.0, 10.0)
	var speed := effect_stats.value(&"move_speed")
	if ground_velocity().length() < speed * 0.1:
		_blocked_time += delta
	else:
		_blocked_time = 0.0
	set_ground_velocity(offset.normalized() * minf(speed, offset.length() / delta))

func _in_path(point: Vector2, offset: Vector2) -> bool:
	var gap := point - ground_position()
	return absf(gap.x) < 42.0 and absf(gap.y) < 31.0 \
			and gap.x * offset.x > 0.0 and absf(offset.x) > absf(gap.x)
