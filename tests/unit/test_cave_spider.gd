extends RefCounted

func run(t: Node) -> void:
	GameSession.start_new_game()
	var layer := Node.new()
	t.add_child(layer)
	SceneRouter.register_world_layer(layer)
	var context := GameSession.request_adventure_from_exit(&"sewer_gate", &"sewer_region")
	t.assert_true(SceneRouter.go_to_adventure(context), "enter the drainage route")
	await _frames(t, 8)
	var player := t.get_tree().get_first_node_in_group(&"player") as PlayerActor
	var spider: EnemyAgent
	for enemy: EnemyAgent in t.get_tree().get_nodes_in_group(&"enemy"):
		if enemy.definition.id == &"cave_spider":
			spider = enemy
		else:
			enemy.queue_free()
	t.assert_true(player != null and spider != null, "the sewer spawns a cave spider")
	if spider != null and player != null:
		await _exercise(t, player, spider)
	layer.queue_free()
	await t.get_tree().process_frame
	await t.get_tree().process_frame
	GameSession.start_new_game()

func _exercise(t: Node, player: PlayerActor, spider: EnemyAgent) -> void:
	var hits: Array[int] = [0]
	player.health.invulnerability_seconds = 0.0
	player.health.damaged.connect(func(_damage: DamageContext) -> void: hits[0] += 1)
	await _frames(t, 210)
	t.assert_true(spider.current_state_id == &"patrol" and absf(spider.position.y - 328.0) < 1.0,
		"spider patrols on the middle ledge while the player is below")
	# Approach from the left and slightly behind the spider on the depth axis.
	spider.position = spider.patrol_origin + Vector2(45, 0)
	spider.depth = -6.0
	player.position = Vector2(700, 321)
	player.movement.depth = -30.0
	player.velocity = Vector2.ZERO
	for tick in 90:
		if spider.current_state_id == &"attack":
			break
		await _frames(t, 1)
	t.assert_true(spider.current_state_id == &"attack" and spider.facing < 0, "spider closes in and aims left")
	var speed := player.movement.speed
	var web_start := spider.ground_position()
	await _frames(t, 18)
	t.assert_true(t.get_tree().get_nodes_in_group(&"spider_webs").is_empty(), "web waits for wind-up")
	await _frames(t, 12)
	t.assert_true(spider.ground_position().is_equal_approx(web_start), "ranged attack does not pounce")
	t.assert_equal(t.get_tree().get_nodes_in_group(&"spider_webs").size(), 1, "web travels before slowing")
	t.assert_equal(player.movement.speed, speed, "no slow before impact")
	await _frames(t, 26)
	t.assert_true(is_equal_approx(player.movement.speed, speed * 0.6) and hits[0] == 0, "web slows without damage")
	t.assert_true(not spider.states[&"attack"].can_shoot_web(), "web has a cooldown")
	spider.set_physics_process(false)
	await _frames(t, 60)
	# Simulate a second spider hitting during the first slow.
	var origin := Vector3(player.global_position.x + 24.0, player.global_position.y, player.movement.depth)
	var web := preload("res://gameplay/actors/enemies/spider_web.gd")
	web.new().launch(spider, origin, Vector3.LEFT)
	await _frames(t, 100)
	t.assert_true(is_equal_approx(player.movement.speed, speed * 0.6), "second web refreshes without stacking")
	await _frames(t, 60)
	t.assert_true(is_equal_approx(player.movement.speed, speed), "movement recovers after the web expires")
	player.health.set_evasion_invulnerable(true)
	web.new().launch(spider, origin, Vector3.LEFT)
	await _frames(t, 10)
	player.health.set_evasion_invulnerable(false)
	t.assert_true(not player.effects.active_effects.has(&"webbed"), "dodge invulnerability blocks the web")
	spider.set_physics_process(true)
	spider.change_state(&"chase")
	await _frames(t, 30)
	t.assert_equal(t.get_tree().get_nodes_in_group(&"spider_webs").size(), 1, "web becomes available again")
	player.movement.depth = 0.0
	await _frames(t, 29)
	t.assert_true(not player.effects.active_effects.has(&"webbed"), "sidestepping the locked aim avoids the slow")

	# Enter melee range while the second web is on cooldown.
	player.position = Vector2(745, 321)
	player.movement.depth = -10.0
	spider.change_state(&"chase")
	await _frames(t, 2)
	var start := spider.ground_position()
	await _frames(t, 12)
	t.assert_true(spider.ground_position().is_equal_approx(start) and hits[0] == 0, "wind-up is stationary and harmless")
	await _frames(t, 20)
	t.assert_true(spider.position.x < start.x - 15.0 and hits[0] == 1, "lunge closes the gap and bites once")
	await _frames(t, 22)
	t.assert_equal(hits[0], 1, "no repeat damage during recovery")

	for dodge in [true, false]:
		spider.position = Vector2(785, 328)
		spider.depth = -10.0
		player.position = Vector2(725, 321)
		player.movement.depth = -10.0
		player.velocity = Vector2.ZERO
		spider.change_state(&"attack")
		if dodge:
			player.movement.depth = -36.0
		else:
			spider.health.receive_damage(DamageContext.new(1.0, &"physical", player, &"player"))
			t.assert_equal(spider.current_state_id, &"hurt", "damage interrupts the pounce")
		await _frames(t, 30)
		t.assert_equal(hits[0], 1, "a sidestepped or interrupted bite misses")

	var loot := player.get_parent().get_node("LootSpawnManager") as LootSpawnManager
	spider.health.invulnerable_remaining = 0.0
	spider.health.receive_damage(DamageContext.new(9999.0, &"physical", player, &"player"))
	t.assert_equal(spider.current_state_id, &"dead", "spider dies")
	await _frames(t, 42)
	t.assert_true(not is_instance_valid(spider) and not loot.entity_ids().is_empty(), "the spider drops loot and despawns")

func _frames(t: Node, count: int) -> void:
	for tick in count:
		await t.get_tree().physics_frame
