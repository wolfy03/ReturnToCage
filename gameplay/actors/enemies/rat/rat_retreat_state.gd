extends EnemyState

@export_range(0.0, 2.0, 0.01) var retreat_seconds := 0.27
var remaining := 0.0

func enter() -> void:
	remaining = retreat_seconds
	var armed := agent as ArmedRat
	if armed != null and armed.in_formation() and (armed.role != ArmedRat.Role.SPEAR or armed.behind_shield()):
		# Keep the same recovery time without walking into the next rank.
		agent.set_ground_velocity(Vector2.ZERO)
		return
	var attack := agent.states[&"attack"] as RatAttackState
	var away := -attack.aim
	agent.set_ground_velocity(away * agent.effect_stats.value(&"move_speed"))

func physics_tick(delta: float) -> StringName:
	remaining -= delta
	if remaining <= 0.0 or agent.is_on_wall():
		agent.set_ground_velocity(Vector2.ZERO)
		return &"chase"
	return &""

func snapshot_state() -> int:
	return EnemyRuntimeSnapshot.State.MOVING
