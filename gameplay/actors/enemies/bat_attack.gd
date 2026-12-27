extends "res://gameplay/actors/enemies/attack_state.gd"

const WINDUP := 0.25
var _start: Vector3
var _aim: Vector3

func enter() -> void:
	super.enter()
	_start = Vector3(agent.global_position.x, agent.global_position.y, agent.depth)
	var target := agent.player
	_aim = Vector3(agent.bounded_x(target.global_position.x - agent.facing * 22.0),
			target.global_position.y - 10.0, target.movement.depth)

func physics_tick(delta: float) -> StringName:
	var elapsed := duration_seconds - remaining + delta
	# Hold the aim through the tell. Accelerate into a single strike, then
	# linger at melee height briefly to give the player a counterattack window.
	var t := clampf((elapsed - WINDUP) / (hit_seconds() - WINDUP), 0.0, 1.0)
	var pos := _start.lerp(_aim, t * t)
	var next := Vector2(pos.x, pos.y)
	agent.velocity = (next - agent.global_position) / delta
	agent.depth_speed = (pos.z - agent.depth) / delta
	agent.global_position = next
	agent.depth = pos.z
	return super.physics_tick(delta)

func strike() -> void:
	agent.perform_attack(Vector2(115, -65))
