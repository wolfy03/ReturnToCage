class_name RatArrow
extends Node2D
## Travel in (map X, elevation Y, ground depth Z). Project only for drawing.

const SPEED := 285.0
const STEP := 5.0
var _point: Vector3
var _direction: Vector3
var _remaining: float
# Head of the nocked arrow relative to the body. Sweep this distance too.
var _nocked_length := 30.0
var _archer: EnemyAgent
var _damage := 0.0
var _query := PhysicsPointQueryParameters2D.new()

static func launch(archer: EnemyAgent, origin: Vector3, direction: Vector3) -> RatArrow:
	var shot := RatArrow.new()
	shot._archer = archer
	shot._point = origin
	shot._direction = direction
	shot._remaining = archer.definition.attack_range + 40.0
	shot._query.collision_mask = 1
	if archer.is_simulation_authority():
		shot._damage = archer.effect_stats.value(&"attack_power")
	shot.visible = archer.presentation_enabled
	shot.z_index = 8
	archer.get_parent().add_child(shot)
	shot.global_position = Vector2(origin.x, origin.y)
	shot.add_to_group(&"rat_arrows")
	return shot

func _physics_process(delta: float) -> void:
	var travel := minf(_nocked_length + SPEED * delta, _remaining)
	_nocked_length = 0.0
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
		if body is FieldPlatform and body.size.x >= body.size.y and not GroundSpace.is_ground(body.size) \
				and not GroundSpace.on_ledge(_point.z):
			continue
		if body is StaticBody2D or body is TileMapLayer:
			return true
	for player: PlayerActor in get_tree().get_nodes_in_group(&"player"):
		if player.get_parent() != get_parent() or player.is_death_handled():
			continue
		var offset := Vector2(player.global_position.x - _point.x, player.movement.depth - _point.z)
		if offset.length_squared() > 15.0 * 15.0 or absf(player.global_position.y - _point.y) > 19.0:
			continue
		if _damage > 0.0 and player.is_simulation_authority() and player.has_current_life():
			var source := _archer if is_instance_valid(_archer) else null
			player.health.receive_damage(DamageContext.new(_damage, &"physical", source, &"hostile", Vector2(_direction.x * 80, -20)))
		return true
	return false

func _draw() -> void:
	var angle := Vector2(_direction.x, _direction.y + _direction.z * sin(GroundSpace.PITCH)).angle()
	draw_set_transform(Vector2(0, _point.z * sin(GroundSpace.PITCH)), angle)
	draw_line(Vector2(-42, 0), Vector2.ZERO, Color(1, 0.78, 0.38, 0.33), 2.0, true)
	draw_line(Vector2(-25, 0), Vector2.ZERO, Color("321d17"), 3.0, true)
	draw_line(Vector2(-25, 0), Vector2.ZERO, Color("efbc70"), 1.2, true)
	var head := PackedVector2Array([Vector2(-8, -3), Vector2(2, 0), Vector2(-8, 3), Vector2(-6, 0), Vector2(-8, -3)])
	draw_colored_polygon(head.slice(0, 4), Color("eee7d6"))
	draw_polyline(head, Color("352725"), 0.8, true)
	for side in [-1, 1]:
		draw_line(Vector2(-25, side * 3), Vector2(-18, 0), Color("b84a24"), 2.5, true)
