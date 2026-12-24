extends EnemyState

@export_range(0.0, 1.0) var flank_bias := 0.32
var flank := 1.0

func physics_tick(delta: float) -> StringName:
	var attack := agent.states[&"attack"] as RatAttackState
	var armed := agent as ArmedRat
	if armed != null and armed.in_formation():
		return armed.formation_chase(delta, attack)
	var distance := agent.distance_to_player()
	if distance > agent.definition.chase_range * EnemyAgent.TARGET_KEEP_RANGE_SCALE:
		return &"patrol"
	if attack.can_start():
		flank *= -1.0
		return &"attack"
	var target := agent.target_position()
	var offset := agent.approach_offset(target)
	# Only flank on clear ground. Follow the exact waypoint around obstacles.
	if distance > agent.definition.attack_range + 30.0 and offset.is_equal_approx(target - agent.ground_position()):
		offset += offset.orthogonal() * flank * flank_bias
	agent.set_ground_velocity(offset.normalized() * agent.effect_stats.value(&"move_speed"))
	return &""
