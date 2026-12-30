extends "res://gameplay/actors/enemies/chase_state.gd"

func physics_tick(delta: float) -> StringName:
	if agent.states[&"attack"].can_shoot_web():
		return &"attack"
	return super.physics_tick(delta)
