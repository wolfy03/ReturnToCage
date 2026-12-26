extends "res://gameplay/actors/enemies/attack_state.gd"

@export var shove := Vector2(560, -115)
var victim: PlayerActor

func enter() -> void:
	super.enter()
	victim = agent.player
	if is_instance_valid(victim):
		var dx := victim.global_position.x - agent.global_position.x
		if not is_zero_approx(dx):
			agent.facing = signf(dx)

func strike() -> void:
	# The coil commits to one player and one side. Jumping or crossing
	# behind the caterpillar during the wind-up avoids the shove.
	if not is_instance_valid(victim) or agent.player != victim or not agent.is_on_floor():
		return
	if (victim.global_position.x - agent.global_position.x) * agent.facing >= 0.0:
		agent.perform_attack(shove)
