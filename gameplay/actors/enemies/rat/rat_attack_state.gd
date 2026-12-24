class_name RatAttackState
extends "res://gameplay/actors/enemies/attack_state.gd"
## Weapon variants override can_start and strike, keeping a single wind-up and retreat.

var victim: PlayerActor
var aim: Vector2

func can_start() -> bool:
	return agent.distance_to_player() <= agent.definition.attack_range \
			and absf(agent.player.movement.depth - agent.depth) <= GroundSpace.MELEE_REACH

func enter() -> void:
	super.enter()
	victim = agent.player
	aim = Vector2(agent.facing, 0)
	if is_instance_valid(victim):
		var offset := agent.target_position() - agent.ground_position()
		if not offset.is_zero_approx():
			aim = offset.normalized()
		if not is_zero_approx(aim.x):
			agent.facing = signf(aim.x)

func strike() -> void:
	# Commit to the telegraphed swing even if targeting changes during wind-up.
	if is_instance_valid(victim) and victim == agent.player \
			and aim.dot(agent.target_position() - agent.ground_position()) >= 0.0:
		agent.perform_attack()

func physics_tick(delta: float) -> StringName:
	return &"retreat" if super.physics_tick(delta) == &"chase" else &""
