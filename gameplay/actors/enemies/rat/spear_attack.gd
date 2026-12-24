extends RatAttackState

const THRUST_HALF_WIDTH := 13.0
const STEP_SECONDS := 0.12

func can_start() -> bool:
	return super.can_start() and absf(agent.global_position.y - agent.player.global_position.y) <= 28.0

func physics_tick(delta: float) -> StringName:
	# Step into the thrust without steering after the wind-up.
	var rat := agent as ArmedRat
	if not rat.behind_shield() and not attacked and remaining - recovery_seconds <= STEP_SECONDS:
		agent.set_ground_velocity(aim * agent.effect_stats.value(&"move_speed") * 1.6)
	return super.physics_tick(delta)

func strike() -> void:
	agent.set_ground_velocity(Vector2.ZERO)
	if not target_in_front():
		return
	var offset := agent.target_position() - agent.ground_position()
	if absf(aim.cross(offset)) <= THRUST_HALF_WIDTH and offset.length() <= agent.definition.attack_range \
			and absf(agent.global_position.y - victim.global_position.y) <= 28.0:
		agent.perform_attack()
