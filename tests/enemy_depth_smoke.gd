extends "res://tests/visual_smoke.gd"
## Exercise actual enemy states and damage with no input on a flat patch of the forest.

const Billboard := preload("res://presentation/diorama/billboard.gd")
var player: PlayerActor
var hits := 0

func _ready() -> void:
	var boot: Node = load("res://core/boot.tscn").instantiate()
	add_child(boot)
	await frames(3)
	boot.get_node("%NewGameButton").pressed.emit()
	await frames(12)
	SceneRouter.go_to_adventure(GameSession.request_adventure_from_exit(&"forest_gate", &"forest_region"))
	await frames(8)
	player = get_tree().get_first_node_in_group(&"player")
	player.health.damaged.connect(func(_context: DamageContext) -> void: hits += 1)
	var beetle: EnemyAgent
	var frog: FrogAgent
	for enemy: EnemyAgent in get_tree().get_nodes_in_group(&"enemy"):
		if enemy is FrogAgent and frog == null:
			frog = enemy
		elif not enemy is FrogAgent and beetle == null:
			beetle = enemy
		else:
			enemy.queue_free()
	# The oak covers X 365..475 and Z -138..-52. The shortest direct path is blocked.
	_place(beetle, 325, 524, -95, -95)
	player.global_position.x = 500
	var cleared_tree := false
	for tick in 310:
		await get_tree().physics_frame
		if beetle.global_position.x > 365 and beetle.global_position.x < 475:
			check(absf(beetle.depth + 95) >= 43, "oak footprint is solid")
			cleared_tree = true
		if beetle.current_state_id == &"attack":
			break
	check(cleared_tree and beetle.current_state_id == &"attack", "beetle walks around the oak")
	_place(beetle, 225, 524, -82, 108)
	await frames(75)
	check(absf(beetle.global_position.x - 225) < 1 and beetle.depth > -25 and hits == 0, "beetle walks straight forward")
	await _check_card(beetle, "beetle_approach")
	for tick in 150:
		await get_tree().physics_frame
		if beetle.current_state_id == &"attack":
			break
	check(beetle.current_state_id == &"attack" and beetle.depth > 70, "beetle reaches foreground")
	player.movement.depth = -110
	await frames(35)
	check(hits == 0, "stepping away during wind-up evades damage")
	player.global_position.x += 65
	await frames(32)
	check(beetle.velocity.x > 0 and beetle.depth_speed < 0, "beetle reverses and pursues diagonally")
	check(absf(beetle.ground_velocity().length() - beetle.definition.move_speed) < 0.1, "diagonal speed")
	await _wait_for_hit(beetle)
	var drop_z := beetle.depth
	# Same projected overlap, first at a different depth and then at the beetle.
	var hitbox := player.get_node("Hitbox") as HitboxComponent
	hitbox.configure_geometry(Vector2(42, 32), Vector2(20, 0), -1)
	var strike := DamageContext.new(9999, &"physical", player, &"player")
	player.movement.depth = 0.0
	hitbox.activate(strike)
	hitbox.deactivate()
	check(beetle.health.current_health == beetle.health.max_health, "melee misses at a different depth")
	player.movement.depth = drop_z
	hitbox.activate(strike)
	hitbox.deactivate()
	check(beetle.current_state_id == &"dead", "melee connects off the center line")
	await frames(45)
	var manager := player.get_parent().get_node("LootSpawnManager") as LootSpawnManager
	check(not manager.entity_ids().is_empty(), "beetle dropped loot")
	if not manager.entity_ids().is_empty():
		var loot := manager.get_loot(manager.entity_ids()[0])
		check(loot.depth == drop_z and loot.within_depth(player), "loot at death position")
		player.movement.depth = 110
		check(not loot.within_depth(player), "no pickup across depth")
		player.movement.depth = drop_z
		check(manager.server_try_pickup(player.peer_id, loot.network_entity_id).success, "pickup at matching depth")
	_place(frog, 1160, 564, 105, -110)
	await frames(80)
	check(frog.depth < 80 and absf(frog.global_position.x - 1160) < 1 and hits == 0, "frog hops straight back")
	await _check_card(frog, "frog_approach")
	await _wait_for_hit(frog)
	await _check_card(frog, "frog_attack")
	await frames(32)
	check(hits == 1, "one hit per leap")
	SceneRouter.clear_presented_world()
	# With --fixed-fps the mixer uses wall time even as physics advances faster.
	var until := Time.get_ticks_msec() + 250
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame
	print("ENEMY DEPTH SMOKE %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)

func _place(enemy: EnemyAgent, x: float, y: float, z: float, target_z: float) -> void:
	hits = 0
	enemy.global_position = Vector2(x, y)
	enemy.velocity = Vector2.ZERO
	enemy.patrol_origin = enemy.global_position
	enemy.depth = z
	enemy.patrol_depth = z
	enemy.change_state(&"idle")
	player.global_position = Vector2(x, y - 6)
	player.velocity = Vector2.ZERO
	player.movement.depth = target_z

func _wait_for_hit(enemy: EnemyAgent) -> void:
	for tick in 300:
		await get_tree().physics_frame
		if hits > 0:
			break
	print(enemy.definition.id, " hit count ", hits, " at ", enemy.ground_position(), " targeting ", enemy.target_position())
	check(hits == 1 and enemy.depth < -65 and absf(enemy.depth - player.movement.depth) <= GroundSpace.MELEE_REACH, "hit at matching depth")

func _check_card(enemy: EnemyAgent, label: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await capture(label)
	var stage := player.get_parent().get_node("Diorama/Stage/Set")
	for card in stage.get_children():
		if card is Billboard and card.source == enemy.animation_presenter.sprite:
			check(absf(card.position.z / card.pixel_size - enemy.depth) < 5, "billboard follows enemy depth")
			return
	check(false, "missing billboard")
