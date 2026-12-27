extends "res://tests/visual_smoke.gd"
## Run with --fixed-fps 60. Exercise the actual gate, drain and escape triggers.

const Traffic := preload("res://presentation/diorama/crossing_traffic.gd")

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
				await _walk(player, 54)
				await _center(player)
				player.interaction.try_interact(player)
				await frames(24)
				check(_actor().position.x > 1100, "return at the east end")
			check(GameSession.get_local_player_world().region_id == &"roadside_1", "back at crossing")
			check(GameSession.adventure.active_session == session, "one roadside expedition")
			player = _actor()
			check(player.get_parent().get_node("EnemySpawnManager")._enemies.is_empty(), "pigeons stay defeated on return")
			player.health.god_mode = true
			await _walk(player, 65)
			await _center(player)
			player.interaction.try_interact(player)
		else:
			await _sewer_exits(session)
		await frames(24)
		check(GameSession.phase == GameSession.Phase.SETTLEMENT, "return to settlement")
		if not returning:
			check(GameSession.settlement.storage.count(&"rusty_scrap") == 5, "ladder secures all carried scrap")
	# Let the audio server release the final park playback before quitting.
	for audio_player in boot.find_children("*", "AudioStreamPlayer", true, false):
		audio_player.stop()
	await frames(30)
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
	if DisplayServer.get_name() != "headless":
		await capture("drain_outlet")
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
	for i in 1600:
		if (x - actor.position.x) * direction <= 8:
			break
		await get_tree().physics_frame
	Input.action_release(action)
	await frames(8)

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
	check(road.get_node("Terrain").get_child_count() == 1, "continuous clear floor")
	for group in ["Decorations", "GatherPoints"]:
		check(road.get_node(group).get_child_count() == 0, "no obstacles on route")
	if id == &"roadside_1":
		var kinds: Array[StringName] = []
		for enemy: EnemyAgent in road.get_node("EnemySpawnManager")._enemies.values():
			kinds.append(enemy.definition.id)
		check(kinds.size() == 2 and &"pigeon_diver" in kinds and &"pigeon_bruiser" in kinds, "both crossing pigeons spawn")
		await _traffic(road)
		# Clear the crossing before the straight-line route check.
		for enemy: EnemyAgent in road.get_node("EnemySpawnManager")._enemies.values():
			enemy.health.receive_periodic_damage(9999.0)
		await frames(60)
		var defeated := GameSession.adventure.active_session.defeated_spawns
		check(defeated.has(&"crossing_diver") and defeated.has(&"crossing_bruiser"), "remember both pigeon defeats")
	else:
		check(road.get_node("SpawnPoints").get_child_count() == 0, "other roads stay empty")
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

func _traffic(road: Node) -> void:
	var traffic := road.get_node("Diorama/Stage/Set/CrossingTraffic") as Traffic
	traffic.set_process(false)
	traffic.show_phase(0)
	var first := traffic.cars[0]
	var opposite := traffic.cars[Traffic.Flow.COUNT]
	var start := Vector2(first.position.z, opposite.position.z)
	check(traffic.remaining_seconds == 40, "blue timer starts at 40")
	traffic.show_phase(Traffic.Flow.WALK - 5.25)
	check(traffic.walk.visible and traffic.remaining_seconds == 6, "steady until final five seconds")
	for second in range(5, 0, -1):
		traffic.show_phase(Traffic.Flow.WALK - second)
		check(not traffic.walk.visible and not traffic.wait.visible, "blue blinks off without red")
		check(traffic.remaining_seconds == second, "timer stays on during blink")
		check(start == Vector2(first.position.z, opposite.position.z), "cars stay stopped while blue is dark")
		traffic.show_phase(Traffic.Flow.WALK - second + 0.75)
		check(traffic.walk.visible and traffic.remaining_seconds == second, "blue blinks on")
	traffic.show_phase(Traffic.Flow.WALK - 0.01)
	check(traffic.walk.visible and not traffic.wait.visible, "walking signal")
	check(start == Vector2(first.position.z, opposite.position.z), "both lanes stopped throughout blue")
	if DisplayServer.get_name() != "headless":
		await wait_for_environment(road)
		await frames(360)
		traffic.show_phase(Traffic.Flow.WALK - 4.75)
		await capture("crossing_blink")
		traffic.show_phase(Traffic.Flow.WALK - 4.25)
		await capture("crossing_start")
	traffic.show_phase(Traffic.Flow.WALK)
	check(traffic.wait.visible and traffic.remaining_seconds == 20, "red timer starts at 20")
	traffic.show_phase(Traffic.Flow.WALK + 1.5)
	check(not traffic.walk.visible and traffic.wait.visible, "red signal")
	check(first.position.z > start.x and opposite.position.z < start.y, "opposing traffic on red")
	if DisplayServer.get_name() != "headless":
		await frames(4)
		await capture("crossing_red")
	traffic.show_phase(Traffic.Flow.PERIOD - 0.001)
	check(traffic.wait.visible and traffic.remaining_seconds == 1, "red stays lit through last second")
	check(start.distance_to(Vector2(first.position.z, opposite.position.z)) < 0.1, "brake at stop lines")
	await _impact(traffic, road.get_node("CrossingFlow"))
	traffic.set_process(true)

func _impact(traffic: Traffic, flow: Traffic.Flow) -> void:
	var actor := _actor()
	var origin := actor.position
	flow.set_physics_process(false)
	actor.health.god_mode = false
	for lane in 2:
		var direction := -1 if lane == 0 else 1
		var x := Traffic.Flow.lane_x(flow.width, lane) + 300 * direction
		var before := actor.health.current_health
		var contact := Traffic.Flow.WALK + 2.4
		flow.resolve(0)
		flow.resolve(contact)
		check(actor.health.current_health == before, "sidewalk is safe")
		actor.position.x = x
		flow.resolve(0)
		check(actor.health.current_health == before, "no damage while stopped")
		traffic.show_phase(contact)
		flow.resolve(contact)
		var after := actor.health.current_health
		check(after < before and actor.hurt.is_active(), "vehicle damage on lane %d" % lane)
		check(actor.velocity.x * direction > 0 and actor.velocity.y < 0, "upward and outward impact")
		actor.health.invulnerable_remaining = 0
		flow.resolve(contact + 0.05)
		check(actor.health.current_health == after, "one impact per vehicle")
		await frames(16)
		check((actor.position.x - x) * direction > 100 and actor.position.y < origin.y - 20, "airborne after contact")
		if DisplayServer.get_name() != "headless" and lane == 0:
			await capture("impact")
		check(actor.hurt.stun in [DamageContext.Reaction.STARS, DamageContext.Reaction.CHICKS], "vehicle stun icon")
		await frames(94)
		check(actor.hurt.is_active() and actor.movement.controls_locked, "still stunned before two seconds")
		await frames(15)
		check(not actor.hurt.is_active() and not actor.movement.controls_locked, "two-second stun releases control")
		actor.position = origin
		actor.velocity = Vector2.ZERO
		actor.health.heal(before - after)
	actor.health.god_mode = true
	flow.set_physics_process(true)
