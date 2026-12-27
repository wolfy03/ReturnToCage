extends "res://gameplay/actors/enemies/attack_state.gd"
## A short peck, then a heavier sweep. Stepping behind the bird avoids both.
const SWEEP_SECONDS := 0.9

func enter() -> void:
	super.enter()
	if agent.player != null and agent.player.global_position.x != agent.global_position.x:
		agent.facing = signf(agent.player.global_position.x - agent.global_position.x)

func physics_tick(delta: float) -> StringName:
	var elapsed := duration_seconds - remaining
	var next := super.physics_tick(delta)
	if elapsed < SWEEP_SECONDS and elapsed + delta >= SWEEP_SECONDS and _in_front():
		agent.perform_attack(Vector2(225, -100))
	return next

func strike() -> void:
	if _in_front():
		agent.perform_attack(Vector2(40, -15))

func _in_front() -> bool:
	return is_instance_valid(agent.player) and (agent.player.global_position.x - agent.global_position.x) * agent.facing >= 0.0
