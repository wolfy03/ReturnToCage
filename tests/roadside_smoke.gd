extends "res://tests/visual_smoke.gd"
## Run with --fixed-fps 60. Exercise the actual gate, drain and escape triggers.

func _ready() -> void:
	var boot: Node = load("res://core/boot.tscn").instantiate()
	add_child(boot)
	await frames(3)
	LocalizationManager.set_language("ko", false)
	boot.get_node("%NewGameButton").pressed.emit()
	await frames(24)
	for returning in [false, true]:
		var player := _actor()
		var gate := player.get_parent().get_node("sewer_gate") as InteractionTarget
		await _walk(player, gate.position.x)
		check(player.interaction.current_target == gate, "gate reachable")
		player.interaction.try_interact(player)
		await frames(24)
		var session := GameSession.adventure.active_session
		for id in ExpeditionRoute.ROADS:
			if returning and id == &"roadside_3":
				break
			if not await _cross(id):
				get_tree().quit(1)
				return
		if returning:
			for id: StringName in [&"roadside_3", &"roadside_2"]:
				player = _actor()
				check(GameSession.get_local_player_world().region_id == id, "west from " + id)
				if id == &"roadside_2":
					await _bypass(player)
				await _walk(player, 54)
				await _center(player)
				player.interaction.try_interact(player)
				await frames(24)
				check(_actor().position.x > 1100, "return at the east end")
			check(GameSession.get_local_player_world().region_id == &"roadside_1", "back at crossing")
			check(GameSession.adventure.active_session == session, "one roadside expedition")
			player = _actor()
			await _bypass(player)
			await _walk(player, 65)
			await _center(player)
			player.interaction.try_interact(player)
		else:
			await _sewer_exits(session)
		await frames(24)
		check(GameSession.phase == GameSession.Phase.SETTLEMENT, "return to settlement")
		if not returning:
			check(GameSession.settlement.storage.count(&"rusty_scrap") == 5, "ladder secures all carried scrap")
	print("ROADSIDE SMOKE failures=", failures)
	get_tree().quit(0 if failures == 0 else 1)

func _sewer_exits(session: AdventureSession) -> void:
	var player := _actor()
	var sewer := player.get_parent()
	var loot := session.get_player_adventure(player.peer_id).unsecured_loot
	check(GameSession.get_local_player_world().region_id == ExpeditionRoute.SEWER, "arrive at sewer")
	check(loot.count(&"rusty_scrap") == 3, "carry all loot into sewer")
	var cache := sewer.get_node("scrap_cache_a") as InteractionTarget
	player.global_position = cache.global_position
	player.movement.depth = cache.interaction_depth()
	cache.interact(player)
	check(loot.count(&"rusty_scrap") == 5, "collect sewer scrap")
	player.global_position = sewer.get_node("Entry").global_position
	player.movement.depth = 0
	player.velocity = Vector2.ZERO
	var enemies := sewer.get_node("EnemySpawnManager") as EnemySpawnManager
	for enemy: EnemyAgent in enemies._enemies.values():
		if enemy.definition.id == &"sewer_beetle":
			enemy.health.receive_periodic_damage(9999.0)
			break
	await frames(120)
	check(session.defeated_spawns.has(&"sewer_beetle_a"), "remember defeated beetle")
	await _walk(player, 70)
	check(not NetworkManager.request_escape_at_point(&"sewer_entrance").success, "entrance cannot end expedition")
	if DisplayServer.get_name() != "headless":
		await capture("sewer_exit")
	player.interaction.try_interact(player)
	await frames(24)
	player = _actor()
	check(GameSession.get_local_player_world().region_id == &"roadside_3" and player.position.x > 1300, "return beside gutter drain")
	check(GameSession.adventure.active_session == session and loot.count(&"rusty_scrap") == 5, "retain unsecured loot")
	await _walk(player, 1552)
	player.interaction.try_interact(player)
	await frames(24)
	player = _actor()
	sewer = player.get_parent()
	check(not sewer.has_node("scrap_cache_a"), "reentry keeps the cache empty")
	enemies = sewer.get_node("EnemySpawnManager") as EnemySpawnManager
	for enemy: EnemyAgent in enemies._enemies.values():
		check(enemy.definition.id != &"sewer_beetle", "defeated beetle stays gone")
	var ladder := sewer.get_node("EmergencyLadder") as ClimbableArea2D
	player.global_position = ladder.bottom()
	player.velocity = Vector2.ZERO
	player.movement.depth = 0
	await frames(4)
	Input.action_press(&"move_up")
	for i in 200:
		await get_tree().physics_frame
		if player.global_position.y <= ladder.top().y + 3 and player.movement.mode != MovementComponent.Mode.CLIMB:
			break
	Input.action_release(&"move_up")
	await frames(8)
	check(player.interaction.current_target is EscapePoint2D, "ladder landing is an escape")
	if DisplayServer.get_name() != "headless":
		await capture("ladder_exit")
	player._on_interact()

func _actor() -> PlayerActor:
	return NetworkManager.authoritative_actor(GameSession.get_local_peer_id())

func _walk(actor: PlayerActor, x: float) -> void:
	var direction := signf(x - actor.position.x)
	var action := &"move_right" if direction > 0 else &"move_left"
	Input.action_press(action)
	for i in 630:
		if (x - actor.position.x) * direction <= 8:
			break
		await get_tree().physics_frame
	Input.action_release(action)
	await frames(8)

func _bypass(player: PlayerActor) -> void:
	for enemy in player.get_parent().find_children("*", "EnemyAgent", true, false):
		enemy.set_physics_process(false)
	Input.action_press(&"move_down")
	await frames(48)
	Input.action_release(&"move_down")

func _center(player: PlayerActor) -> void:
	Input.action_press(&"move_up")
	for i in 70:
		if player.movement.depth < 13:
			break
		await get_tree().physics_frame
	Input.action_release(&"move_up")
	await frames(8)

func _cross(id: StringName) -> bool:
	if GameSession.get_local_player_world().region_id != id:
		push_error("Expected %s, got %s" % [id, GameSession.get_local_player_world().region_id])
		return false
	var player := _actor()
	player.health.god_mode = true
	var road := player.get_parent()
	check(not NetworkManager.request_enter_region(ExpeditionRoute.DRAIN, ExpeditionRoute.SEWER).success, "cannot skip the walk")
	check(GameSession.collect_adventure_loot(&"rusty_scrap", 1).changed == 1, "roadside loot")
	var target := road.get_node(NodePath(ExpeditionRoute.forward_passage(id))) as InteractionTarget
	await _bypass(player)
	await _walk(player, target.position.x * 0.5)
	if DisplayServer.get_name() != "headless":
		await wait_for_environment(road)
		await capture(id)
	await _walk(player, target.position.x)
	await _center(player)
	if player.interaction.current_target != target:
		push_error("Unreachable exit %s at %s" % [id, player.position])
		return false
	player.interaction.try_interact(player)
	await frames(24)
	print("Crossed ", id)
	return failures == 0
