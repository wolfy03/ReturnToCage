extends EnemyState
## Stay on the short section of branch around the spawn even during pursuit.
const PATROL_RADIUS := 22.0
const STRIDE_SECONDS := 0.5

var phase := 0.0

func physics_tick(delta: float) -> StringName:
	if not agent.is_on_floor():
		return &""
	if agent.distance_to_player() <= agent.definition.attack_range:
		return &"attack"
	var offset := agent.global_position.x - agent.patrol_origin.x
	if absf(offset) >= PATROL_RADIUS:
		agent.patrol_direction = -signf(offset)
	phase = fmod(phase + delta, STRIDE_SECONDS)
	var stride := 0.75 + 0.25 * cos(TAU * phase / STRIDE_SECONDS)
	var speed := agent.effect_stats.value(&"move_speed") * stride
	agent.set_ground_velocity(Vector2(agent.patrol_direction * speed, 0.0))
	return &""
