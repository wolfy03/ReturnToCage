extends "res://tests/visual_smoke.gd"
## Run with --fixed-fps 60. Exercise the actual gate, drain and escape triggers.

func _ready() -> void:
	var boot: Node = load("res://core/boot.tscn").instantiate()
	add_child(boot)
	await frames(3)
	LocalizationManager.set_language("ko", false)
	boot.get_node("%NewGameButton").pressed.emit()
	await frames(24)
	for id in ExpeditionRoute.ROADS:
		if not await _cross(id):
			get_tree().quit(1)
			return
	var player := _actor()
	var gate := player.get_parent().get_node("sewer_gate") as InteractionTarget
	await _walk(player, gate.position.x)
	player.interaction.try_interact(player)
	await frames(24)
	check(GameSession.get_local_player_world().region_id == ExpeditionRoute.ROADS.front(), "rotation wraps")
	player = _actor()
	await _walk(player, 54)
	player.interaction.try_interact(player)
	await frames(24)
	check(GameSession.phase == GameSession.Phase.SETTLEMENT, "return directly from roadside")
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

func _cross(id: StringName) -> bool:
	var player := _actor()
	var gate := player.get_parent().get_node("sewer_gate") as InteractionTarget
	await _walk(player, gate.position.x)
	if player.interaction.current_target != gate or not gate.interact(player):
		push_error("Gate unavailable at %s" % player.position)
		return false
	await frames(24)
	if GameSession.get_local_player_world().region_id != id:
		push_error("Expected %s, got %s" % [id, GameSession.get_local_player_world().region_id])
		return false
	player = _actor()
	player.health.god_mode = true
	var road := player.get_parent()
	# Keep the crossing test independent of combat and random enemy pursuit.
	for enemy in road.find_children("*", "EnemyAgent", true, false):
		enemy.set_physics_process(false)
	var session := GameSession.adventure.active_session
	check(not NetworkManager.request_enter_region(ExpeditionRoute.DRAIN, ExpeditionRoute.SEWER).success, "cannot skip the walk")
	check(GameSession.collect_adventure_loot(&"rusty_scrap", 1).changed == 1, "roadside loot")
	var drain := road.get_node("roadside_drain") as InteractionTarget
	Input.action_press(&"move_down")
	await frames(48)
	Input.action_release(&"move_down")
	await _walk(player, drain.position.x * 0.5)
	if DisplayServer.get_name() != "headless":
		await wait_for_environment(road)
		await capture(id)
	await _walk(player, drain.position.x)
	Input.action_press(&"move_up")
	for i in 70:
		if player.movement.depth < 13:
			break
		await get_tree().physics_frame
	Input.action_release(&"move_up")
	await frames(8)
	if player.interaction.current_target != drain:
		push_error("Unreachable drain %s at %s" % [id, player.position])
		return false
	player.interaction.try_interact(player)
	await frames(24)
	check(GameSession.get_local_player_world().region_id == ExpeditionRoute.SEWER, "arrive at sewer")
	check(GameSession.adventure.active_session == session and session.get_player_adventure(GameSession.get_local_peer_id()).unsecured_loot.count(&"rusty_scrap") == 1, "carry loot into sewer")
	player = _actor()
	await _walk(player, 70)
	player.interaction.try_interact(player)
	await frames(24)
	check(GameSession.phase == GameSession.Phase.SETTLEMENT, "return from sewer")
	print("Crossed ", id)
	return failures == 0
