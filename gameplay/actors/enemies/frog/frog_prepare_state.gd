extends EnemyState
## Crouch before a hop. Launching happens here, on the ground, exactly once.

var remaining := 0.0

func snapshot_state() -> int:
	return EnemyRuntimeSnapshot.State.MOVING

func enter() -> void:
	var frog := agent as FrogAgent
	remaining = frog.prepare_seconds
	frog.set_ground_velocity(Vector2.ZERO)
	frog.face(frog.hop_direction.x)

func physics_tick(delta: float) -> StringName:
	var frog := agent as FrogAgent
	remaining -= delta
	if remaining > 0.0:
		return &""
	if not frog.is_grounded():
		# Knocked off the ground while crouching: no launch from mid-air.
		return frog.hop_resume_state
	frog.set_ground_velocity(frog.hop_direction * frog.hop_speed)
	frog.velocity.y = -frog.hop_lift
	return &"hop"
