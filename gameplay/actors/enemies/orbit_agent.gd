extends EnemyAgent
## Flight uses X, elevation (positive down), and the same depth lane as the player.
@export_range(1.0, 6.0) var orbit_seconds: float = 2.65
const RADIUS := 103.0
const ALTITUDE := 134.0
const LEASH := 620.0

var _flight_time := 0.0
var _orbit_time := 0.0
var _angle := 0.0
var _circling := false
var _returning := false

func _on_damaged(context: DamageContext) -> void:
	# Interrupt the dive before applying knockback, so its speed cannot carry
	# the wounded flier through the ground.
	if is_simulation_authority() and not _death_resolved and context.stun == DamageContext.Reaction.NONE:
		velocity = Vector2.ZERO
	super._on_damaged(context)

func _physics_process(delta: float) -> void:
	if not is_simulation_authority():
		return
	if _death_resolved:
		_fall(delta)
		return
	if _tick_refuge(delta, 615.0):
		_circling = false
		_returning = false
		if stun_remaining > 0.0:
			velocity.y = move_toward(velocity.y, 0.0, 1100.0 * delta)
		else:
			velocity.y = clampf((patrol_origin.y - global_position.y) / delta, -260.0, 260.0)
		global_position += velocity * delta
		return
	_flight_time += delta
	if current_state_id == &"hurt":
		_circling = false
		velocity = velocity.move_toward(Vector2.ZERO, 900.0 * delta)
		global_position += velocity * delta
		if not current_state.physics_tick(delta).is_empty():
			change_state(&"idle")
		return
	if current_state_id == &"attack":
		# Never transfer a committed attack to another player.
		if not _valid_target(player) or not current_state.physics_tick(delta).is_empty():
			change_state(&"idle")
		return
	var previous := player
	_select_target()
	if previous != player:
		_circling = false
	if _returning and global_position.distance_to(patrol_origin) < 105.0:
		_returning = false
	if refuge_bounds != Vector2.ZERO:
		_returning = false
	elif player != null and absf(player.global_position.x - patrol_origin.x) > LEASH:
		_returning = true
	var reach := definition.chase_range * (TARGET_KEEP_RANGE_SCALE if _circling else 1.0)
	if _returning or player == null or (refuge_bounds == Vector2.ZERO and distance_to_player() > reach):
		_circling = false
		if current_state_id != &"idle":
			change_state(&"idle")
		var patrol := Vector3(home_position().x + 134.0 * sin(_flight_time * 1.23),
				patrol_origin.y + 19.0 * sin(_flight_time * 2.46), patrol_depth + 42.0 * cos(_flight_time * 1.23))
		_fly_to(patrol, delta, 0.61)
		return
	var centre := player.global_position
	if not _circling:
		_circling = true
		_orbit_time = 0.0
		_angle = atan2(depth - player.movement.depth, global_position.x - centre.x)
		change_state(&"chase")
	var goal := Vector3(bounded_x(centre.x + RADIUS * cos(_angle)),
			centre.y - ALTITUDE + 22.0 * sin(2.0 * _angle),
			clampf(player.movement.depth + 76.0 * sin(_angle), GroundSpace.BACK, GroundSpace.FRONT))
	_fly_to(goal, delta, 1.0)
	if global_position.distance_to(Vector2(goal.x, goal.y)) < 44.0 and absf(depth - goal.z) < 38.0:
		_orbit_time += delta
		_angle += TAU * delta / orbit_seconds
	if _orbit_time >= orbit_seconds:
		_circling = false
		velocity = Vector2.ZERO
		depth_speed = 0.0
		facing = 1.0 if centre.x >= global_position.x else -1.0
		change_state(&"attack")

func _fly_to(goal: Vector3, delta: float, speed_scale: float) -> void:
	var start := Vector3(global_position.x, global_position.y, depth)
	var step := (goal - start).limit_length(effect_stats.value(&"move_speed") * speed_scale * delta)
	velocity = Vector2(step.x, step.y) / delta
	depth_speed = step.z / delta
	global_position += Vector2(step.x, step.y)
	depth = clampf(depth + step.z, GroundSpace.BACK, GroundSpace.FRONT)
	if absf(velocity.x) > 5.0:
		facing = signf(velocity.x)

# A flier killed at altitude must leave reachable loot.
func _fall(delta: float) -> void:
	velocity.y += 4000.0 * delta
	var end := global_position + Vector2.DOWN * velocity.y * delta
	var query := PhysicsRayQueryParameters2D.create(global_position, end + Vector2.DOWN * 10.0,
			1, _ground.ray_exclusions(self, depth))
	var hit := get_world_2d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		global_position = end
	else:
		global_position = hit.position - Vector2.DOWN * 10.0
		velocity.y = 0.0
