extends RefCounted

func run(t: Node) -> void:
	var probe := preload("res://tests/editor/field_runtime_probe.gd").new()
	var context := probe._create_context(ContentRegistry.get_definition(&"forest_path_3"))
	probe.free()
	var layer := Node2D.new()
	t.add_child(layer)
	SceneRouter.register_world_layer(layer)
	t.assert_true(SceneRouter.go_to_adventure(context), "enter the oak climb")
	await _frames(t, 75)
	var player := NetworkManager.authoritative_actor(GameSession.get_local_peer_id())
	var first: EnemyAgent
	var count := 0
	for enemy: EnemyAgent in t.get_tree().get_nodes_in_group(&"enemy"):
		if enemy.definition.id != &"caterpillar":
			continue
		count += 1
		t.assert_true(enemy.is_on_floor() and absf(enemy.position.x - enemy.patrol_origin.x) < 24.0,
				"each caterpillar stays on its own branch")
		if first == null or first.position.y < enemy.position.y:
			first = enemy
	t.assert_equal(count, 4, "four caterpillars guard the climb")
	t.assert_true(player != null and first != null, "the oak has a player and a caterpillar")
	if player != null and first != null:
		await _exercise(t, player, first)
	SceneRouter.clear_presented_world()
	SceneRouter.register_world_layer(null)
	layer.queue_free()
	await t.get_tree().process_frame
	GameSession.start_new_game()

func _exercise(t: Node, player: PlayerActor, enemy: EnemyAgent) -> void:
	var hits: Array[StringName] = []
	player.health.damaged.connect(func(context: DamageContext) -> void: hits.append(context.damage_type))
	player.position = enemy.position + Vector2(-31, -6)
	player.movement.depth = 0.0
	player.velocity = Vector2.ZERO
	await _frames(t, 12)
	t.assert_true(enemy.current_state_id == &"attack" and enemy.facing < 0 and hits.is_empty(),
			"the caterpillar faces the player and coils before hitting")
	player.movement.request_jump()
	await _frames(t, 48)
	t.assert_true(player.is_on_floor() and hits.is_empty(), "jump clears the strike and lands safely")
	for tick in 60:
		if not hits.is_empty():
			break
		await t.get_tree().physics_frame
	t.assert_true(hits == [&"physical"] and player.velocity.x < -400.0, "the next strike shoves left once")
	await _frames(t, 20)
	t.assert_true(not player.is_on_floor() and player.position.x < enemy.patrol_origin.x - 80.0,
			"the shove carries the player off the branch")
	await _frames(t, 50)
	t.assert_true(player.is_on_floor() and hits == [&"physical", &"fall"], "a hard landing adds one fall hit")

	# Drop clear of the branches so only the floor stops the descent.
	var losses: Array[float] = []
	for height in [104, 208, 416]:
		var before := player.health.current_health
		player.position = Vector2(950, 518 - height)
		player.velocity = Vector2.ZERO
		await _frames(t, 62)
		t.assert_true(player.is_on_floor(), "drop reaches the root floor")
		t.assert_true(not player.movement.controls_locked, "landing does not add a combat stun")
		losses.append(before - player.health.current_health)
	t.assert_true(losses[0] == 0 and losses[1] > 0 and losses[2] > losses[1],
			"fall damage increases with impact speed above the safe threshold: %s" % [losses])
	t.assert_equal(GameSession.get_player(player.peer_id).health, player.health.current_health,
			"landing damage reaches persistent health")

func _frames(t: Node, count: int) -> void:
	for tick in count:
		await t.get_tree().physics_frame
