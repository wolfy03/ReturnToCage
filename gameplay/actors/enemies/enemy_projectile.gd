extends Node2D
## Shared swept collision in map X, elevation Y and ground depth Z.
const STEP := 5.0
var _point: Vector3
var _direction: Vector3
var _remaining: float
var _speed: float
var _initial_travel: float
var _authoritative: bool
var _query := PhysicsPointQueryParameters2D.new()

func _start(shooter: EnemyAgent, origin: Vector3, direction: Vector3, speed: float, reach: float, initial_travel := 0.0) -> void:
	_point = origin
	_direction = direction
	_speed = speed
	_remaining = reach
	_initial_travel = initial_travel
	_authoritative = shooter.is_simulation_authority()
	_query.collision_mask = 1
	visible = shooter.presentation_enabled
	z_index = 8
	shooter.get_parent().add_child(self)
	global_position = Vector2(origin.x, origin.y)

func _physics_process(delta: float) -> void:
	var travel := minf(_initial_travel + _speed * delta, _remaining)
	_initial_travel = 0.0
	while travel > 0.0:
		var step := minf(STEP, travel)
		_point += _direction * step
		_remaining -= step
		travel -= step
		global_position = Vector2(_point.x, _point.y)
		if _impact():
			queue_free()
			return
	if _remaining < 0.001:
		queue_free()
	queue_redraw()

func _impact() -> bool:
	_query.position = global_position
	for hit in get_world_2d().direct_space_state.intersect_point(_query):
		var body: Object = hit.collider
		if body is FieldPlatform and not body.supports_depth(_point.z):
			continue
		if body is StaticBody2D or body is TileMapLayer:
			return true
	for player: PlayerActor in get_tree().get_nodes_in_group(&"player"):
		if player.get_parent() != get_parent() or player.is_death_handled():
			continue
		var offset := Vector2(player.global_position.x - _point.x, player.movement.depth - _point.z)
		if offset.length_squared() > 15.0 * 15.0 or absf(player.global_position.y - _point.y) > 19.0:
			continue
		if _authoritative and player.is_simulation_authority() and player.has_current_life():
			_hit_player(player)
		return true
	return false

func _hit_player(_player: PlayerActor) -> void:
	pass
