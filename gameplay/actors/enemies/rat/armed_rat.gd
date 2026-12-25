class_name ArmedRat
extends SewerRat

const FRONT_DISTANCE := 38.0
const SPEAR_DISTANCE := 80.0
const BOW_DISTANCE := 185.0
const MIN_BOW_DISTANCE := 155.0
const MAX_BOW_DISTANCE := 205.0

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
