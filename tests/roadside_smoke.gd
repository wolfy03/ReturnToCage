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
		else:
			check(GameSession.get_local_player_world().region_id == ExpeditionRoute.SEWER, "arrive at sewer")
			check(session.get_player_adventure(GameSession.get_local_peer_id()).unsecured_loot.count(&"rusty_scrap") == 3, "carry all loot into sewer")
		check(GameSession.adventure.active_session == session, "one expedition")
		player = _actor()
		if returning:
			await _bypass(player)
		await _walk(player, 65)
		if returning:
			await _center(player)
		player.interaction.try_interact(player)
		await frames(24)
		check(GameSession.phase == GameSession.Phase.SETTLEMENT, "return to settlement")
	print("ROADSIDE SMOKE failures=", failures)
	get_tree().quit(0 if failures == 0 else 1)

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
