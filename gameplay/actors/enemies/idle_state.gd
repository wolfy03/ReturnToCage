extends EnemyState

var remaining: float

func enter() -> void:
	remaining = 1.0
	agent.set_ground_velocity(Vector2.ZERO)

func physics_tick(delta: float) -> StringName:
	remaining -= delta
	if agent.distance_to_player() <= agent.definition.chase_range:
		return &"chase"
	return &"patrol" if remaining <= 0.0 else &""
