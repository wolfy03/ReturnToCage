extends RatAttackState

func strike() -> void:
	if target_in_front():
		agent.perform_attack(Vector2(250.0, -85.0))
