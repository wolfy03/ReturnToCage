extends "res://tests/visual_smoke.gd"
## --fixed-fps 60. Exercise the actual four-rat encounter, then a shield/claw pair.

var player: PlayerActor
var shield: ArmedRat
var claw: SewerRat
var hits := 0

func _ready() -> void:
	var boot: Node = load("res://core/boot.tscn").instantiate()
	add_child(boot)
	await frames(3)
	boot.get_node("%NewGameButton").pressed.emit()
	await frames(12)
	SceneRouter.go_to_adventure(GameSession.request_adventure_from_exit(&"sewer_gate", &"sewer_region"))
	await frames(10)
	player = get_tree().get_first_node_in_group(&"player")
	var spawn := player.get_parent().get_node("SpawnPoints/SewerRatFlanker") as Marker2D
	for enemy: EnemyAgent in get_tree().get_nodes_in_group(&"enemy"):
		if enemy.patrol_origin == spawn.global_position:
			claw = enemy
		elif enemy is ArmedRat:
			if enemy.role == SewerRat.Role.SHIELD:
				shield = enemy
		else:
			enemy.queue_free()
	check(shield != null and claw != null, "shield and flanker spawn in the sewer")
	if shield and claw:
		await _exercise()
	SceneRouter.clear_presented_world()
	var until := Time.get_ticks_msec() + 250
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame
	print("RAT AMBUSH SMOKE %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)

func _exercise() -> void:
	if DisplayServer.get_name() != "headless":
		get_viewport().get_camera_2d().zoom = Vector2.ONE * 2.45
	player.health.damaged.connect(func(hit: DamageContext) -> void:
		if hit.source == claw:
			hits += 1)
	player.global_position.x = 970
	player.movement.depth = 56
	# Keep the target still through the approach, then test a live hit.
	player.health.god_mode = true
	check(claw.distance_to_player() > claw.definition.chase_range, "flanker starts outside solo aggro")
	await frames(5)
	check(claw.front == shield and claw.player == player, "flanker answers shield alert")
	var passed := false
	for tick in 500:
		await get_tree().physics_frame
		var offset := claw.ground_position() - claw.target_position()
		if absf(offset.x) < 10.0 and absf(offset.y) > GroundSpace.MELEE_REACH and not passed:
			passed = true
			if DisplayServer.get_name() != "headless":
				await capture("circle")
		if claw.current_state_id == &"attack":
			break
		if tick % 90 == 0:
			print("claw ", claw.ground_position(), " shield ", shield.ground_position(), " ", shield.current_state_id)
	check(passed, "cross the player's X outside melee depth")
	check(claw.global_position.x < player.global_position.x and player.global_position.x < shield.global_position.x, "opposite ranks")
	check(_guarding() and claw.current_state_id == &"attack", "rear attack starts during guard")
	# Isolate the claw hit from the archer's earlier arrow and its damage immunity.
	await frames(16)
	player.health.god_mode = false
	await frames(4)
	check(hits == 1 and _guarding(), "claw lands once before bash")
	if DisplayServer.get_name() != "headless":
		await capture("ambush")
	player.health.god_mode = true
	await frames(26)
	check(claw.current_state_id == &"retreat" and claw.velocity.x < 0.0, "break away after the ambush")
	for rat: SewerRat in get_tree().get_nodes_in_group(&"sewer_rats"):
		if rat != claw and rat != shield:
			rat.queue_free()
	await frames(24)
	# The player turns to face the flanker near the forward boundary.
	player.facing = -1.0
	player.movement.depth = GroundSpace.FRONT - 4.0
	for tick in 340:
		await get_tree().physics_frame
		if claw.current_state_id == &"attack":
			break
	var flank := claw.ground_position() - claw.target_position()
	print("side ", flank, " shield ", shield.current_state_id, " claw ", claw.current_state_id)
	check(_guarding() and claw.current_state_id == &"attack" and absf(flank.x) <= 16 and flank.y <= -25, "attack from the open side")
	player.health.god_mode = false
	player.movement.depth -= 110.0
	await frames(25)
	check(hits == 1, "stepping away evades the committed swing")
	shield.health.receive_damage(DamageContext.new(9999))
	await frames(3)
	check(not claw.in_formation(), "dead shield releases the flanker")
	for tick in 220:
		await get_tree().physics_frame
		if hits > 1:
			break
	check(hits == 2, "claw resumes solo pursuit after shield death")

func _guarding() -> bool:
	var attack := shield.current_state as RatAttackState
	return attack != null and attack.victim == player and not attack.attacked
