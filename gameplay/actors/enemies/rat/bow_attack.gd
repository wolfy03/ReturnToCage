extends RatAttackState

var _direction: Vector3

func setup(p_agent: EnemyAgent) -> void:
	super.setup(p_agent)
	if not agent.is_simulation_authority() and agent.presentation_enabled:
		NetworkManager.enemy_projectile_received.connect(_on_arrow)

func can_start() -> bool:
	return agent.distance_to_player() <= agent.definition.attack_range

func enter() -> void:
	super.enter()
	_direction = Vector3(aim.x, 0, aim.y)
	if is_instance_valid(victim):
		var target := Vector3(victim.global_position.x, victim.global_position.y, victim.movement.depth)
		var offset := target - _origin()
		if not offset.is_zero_approx():
			_direction = offset.normalized()

func _origin() -> Vector3:
	return Vector3(agent.global_position.x, agent.global_position.y - 13.0, agent.depth)

func strike() -> void:
	if not agent.is_simulation_authority():
		return
	var origin := _origin()
	RatArrow.launch(agent, origin, _direction)
	if NetworkManager.is_server():
		NetworkManager.broadcast_enemy_projectile(agent.world_id, agent.network_entity_id, origin, _direction)

func _on_arrow(world: StringName, entity_id: int, origin: Vector3, direction: Vector3) -> void:
	if agent.world_id == world and agent.network_entity_id == entity_id:
		RatArrow.launch(agent, origin, direction)
