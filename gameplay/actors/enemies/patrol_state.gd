extends EnemyState

func enter() -> void:
	if is_zero_approx(agent.patrol_direction):
		agent.patrol_direction = 1.0

func physics_tick(_delta: float) -> StringName:
	if agent.distance_to_player() <= agent.definition.chase_range:
		return &"chase"
	# Stay on the narrow starting ledge while patrolling.
	var goal := agent.home_position() + Vector2(90.0 * agent.patrol_direction, -18.0 - 18.0 * agent.patrol_direction)
	var offset := agent.approach_offset(goal)
	if offset.length() < 2.0 or agent.is_on_wall():
		agent.patrol_direction *= -1.0
	agent.set_ground_velocity(offset.normalized() * agent.effect_stats.value(&"move_speed") * 0.55)
	return &""
