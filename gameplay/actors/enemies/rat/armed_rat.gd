class_name ArmedRat
extends EnemyAgent
## Local, authority-only formation. The existing states still own attack timing,
## hit reactions, drops and snapshots. No orders survive a world transition.

enum Role { SHIELD, SPEAR, BOW }

const SUPPORT_RADIUS := 310.0
const FRONT_DISTANCE := 38.0
const SPEAR_DISTANCE := 80.0
const BOW_DISTANCE := 185.0
const MIN_BOW_DISTANCE := 155.0
const MAX_BOW_DISTANCE := 205.0

@export var role: Role
var front: ArmedRat
var _blocked_time := 0.0

func _ready() -> void:
	super._ready()
	if is_simulation_authority():
		add_to_group(&"armed_rats")

func _can_support(other: ArmedRat) -> bool:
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
	var scout: ArmedRat = self if _has_contact() else null
	var supported := false
	for ally: ArmedRat in get_tree().get_nodes_in_group(&"armed_rats"):
		if not _can_support(ally):
			continue
		supported = true
		if ally.role < leader.role or (ally.role == leader.role and ally.network_entity_id < leader.network_entity_id):
			leader = ally
		if ally._has_contact() and (scout == null or ally.role < scout.role):
			scout = ally
	if not supported or scout == null:
		_blocked_time = 0.0
		return
	# Anyone in contact can alert the line. Prefer the front's target in co-op.
	front = leader
	player = scout.player
	if current_state_id in [&"idle", &"patrol"]:
		change_state(&"chase")

func in_formation() -> bool:
	return is_instance_valid(front) and front.health.current_health > 0.0 \
			and (front == self or _can_support(front))

func behind_shield() -> bool:
	return role == Role.SPEAR and in_formation() and front.role == Role.SHIELD

func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	# Backpedal while keeping the weapon pointed at the player.
	if in_formation() and current_state_id in [&"chase", &"retreat"] and is_instance_valid(player):
		var dx := player.global_position.x - global_position.x
		if absf(dx) > 1.0:
			facing = signf(dx)

func formation_chase(delta: float, attack: RatAttackState) -> StringName:
	var target := target_position()
	var to_front := front.ground_position() - target
	var side := -1.0 if to_front.x < 0.0 else 1.0
	var spacing := FRONT_DISTANCE
	var depth_offset := 0.0
	match role:
		Role.SHIELD:
			if attack.can_start() and absf(depth - target.y) < 14.0 and absf(to_front.x) <= FRONT_DISTANCE + 4.0:
				return &"attack"
		Role.SPEAR:
			spacing = SPEAR_DISTANCE
			if not behind_shield():
				# With only an archer left to protect, lead with the usual lunge.
				if attack.can_start():
					return &"attack"
			else:
				depth_offset = 12.0
				var gap := (global_position.x - front.global_position.x) * side
				var guard := front.current_state as RatAttackState
				# Start early enough for the point to land while the shield is up.
				if gap >= 29.0 and absf(depth - target.y) < 20.0 and attack.can_start() \
						and guard != null and guard.remaining - guard.recovery_seconds >= attack.hit_seconds():
					return &"attack"
		Role.BOW:
			spacing = BOW_DISTANCE
			depth_offset = -18.0
			var behind := (global_position.x - front.global_position.x) * side > 42.0
			var distance := distance_to_player()
			var ready := behind and distance >= MIN_BOW_DISTANCE and distance <= MAX_BOW_DISTANCE
			if attack.can_start() and (ready or _blocked_time > 0.6):
				_blocked_time = 0.0
				return &"attack"
	var slot := target + Vector2(side * spacing, depth_offset)
	slot.y = clampf(slot.y, GroundSpace.BACK, GroundSpace.FRONT)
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
		for ally: ArmedRat in get_tree().get_nodes_in_group(&"armed_rats"):
			if _can_support(ally) and _in_path(ally.ground_position(), offset):
				blocker = ally.ground_position()
				pass_in_front = ally.role > role
				break
	if _in_path(blocker, offset):
		offset.y = 48.0 if pass_in_front else -48.0
		if blocker.y < GroundSpace.BACK + 50.0 or blocker.y > GroundSpace.FRONT - 50.0:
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
