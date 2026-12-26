extends "res://gameplay/actors/enemies/attack_state.gd"
## Commit to the initial target and lane. GroundSpace resolves the rush against terrain.
@export_range(0.01, 1.0, 0.01) var lunge_seconds: float = 0.15
@export var bite_reach: float = 42.0

var victim: PlayerActor
var rush_velocity: Vector2

func enter() -> void:
	super.enter()
	victim = agent.player
	rush_velocity = Vector2.ZERO
	if not is_instance_valid(victim):
		return
	var dx := victim.global_position.x - agent.global_position.x
	if not is_zero_approx(dx):
		agent.facing = signf(dx)
	var travel := maxf(0.0, absf(dx) - bite_reach * 0.75)
	rush_velocity = Vector2(agent.facing * travel, victim.movement.depth - agent.depth) / lunge_seconds

func physics_tick(delta: float) -> StringName:
	if not attacked and remaining <= recovery_seconds + lunge_seconds:
		agent.set_ground_velocity(rush_velocity)
	return super.physics_tick(delta)

func strike() -> void:
	agent.set_ground_velocity(Vector2.ZERO)
	if not is_instance_valid(victim) or agent.player != victim:
		return
	var offset := agent.target_position() - agent.ground_position()
	if offset.x * agent.facing < 0.0 or absf(offset.y) > 18.0:
		return
	if agent.distance_to_player() <= bite_reach:
		agent.perform_attack(Vector2(120, -35))
