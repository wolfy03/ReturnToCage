extends EnemyState
## Airborne part of a hop. Ends on landing; never starts another jump.

const MIN_AIR_SECONDS := 0.08
var elapsed := 0.0
var start := Vector2.ZERO

func snapshot_state() -> int:
	return EnemyRuntimeSnapshot.State.MOVING

func enter() -> void:
	elapsed = 0.0
	start = agent.ground_position()

func physics_tick(delta: float) -> StringName:
	var frog := agent as FrogAgent
	elapsed += delta
	if (elapsed >= MIN_AIR_SECONDS and frog.is_on_floor()) or elapsed >= frog.max_air_seconds:
		frog.set_ground_velocity(Vector2.ZERO)
		frog.last_hop_travel = frog.ground_position().distance_to(start)
		var resume := frog.hop_resume_state
		# The resumed state reads hop_resume_state to tell "after my own hop"
		# from a fresh entry, then clears it.
		return resume if frog.states.has(resume) else &"idle"
	return &""
