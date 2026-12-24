extends EnemyState

func physics_tick(_delta: float) -> StringName:
	var distance := agent.distance_to_player()
	if distance > agent.definition.chase_range * EnemyAgent.TARGET_KEEP_RANGE_SCALE:
		return &"patrol"
	if distance <= agent.definition.attack_range and absf(agent.player.movement.depth - agent.depth) <= GroundSpace.MELEE_REACH:
		return &"attack"
	var offset := agent.approach_offset(agent.target_position())
	agent.set_ground_velocity(offset.normalized() * agent.effect_stats.value(&"move_speed"))
	return &""
