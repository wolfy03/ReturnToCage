extends "res://tests/visual_smoke.gd"
## Run with --fixed-fps 60. Exercise the sewer's authored group, including a side swap.

var player: PlayerActor
var shield: ArmedRat
var spear: ArmedRat
var bow: ArmedRat
var spear_hits := 0
var shots := 0

func _ready() -> void:
	var boot: Node = load("res://core/boot.tscn").instantiate()
	add_child(boot)
	await frames(3)
	boot.get_node("%NewGameButton").pressed.emit()
	await frames(12)
	SceneRouter.go_to_adventure(GameSession.request_adventure_from_exit(&"sewer_gate", &"sewer_region"))
	await frames(10)
	player = get_tree().get_first_node_in_group(&"player")
	for enemy: EnemyAgent in get_tree().get_nodes_in_group(&"enemy"):
		if not enemy is ArmedRat:
			enemy.queue_free()
			continue
		match enemy.role:
			ArmedRat.Role.SHIELD: shield = enemy
			ArmedRat.Role.SPEAR: spear = enemy
			ArmedRat.Role.BOW: bow = enemy
	check(shield != null and spear != null and bow != null, "all three armed rats spawn")
	if shield and spear and bow:
		await _exercise()
	SceneRouter.clear_presented_world()
	var until := Time.get_ticks_msec() + 250
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame
	print("RAT FORMATION SMOKE %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)

func _exercise() -> void:
	if DisplayServer.get_name() != "headless":
		get_viewport().get_camera_2d().zoom = Vector2.ONE * 2.7
	player.health.damaged.connect(func(hit: DamageContext) -> void:
		if hit.source == spear:
			spear_hits += 1)
	get_tree().node_added.connect(func(node: Node) -> void:
		if node is RatArrow:
			shots += 1)
	player.global_position.x = 970
	player.movement.depth = 56
	check(bow.distance_to_player() > bow.definition.chase_range, "bow starts outside personal aggro")
	await frames(6)
	check(bow.front == shield and spear.front == shield and bow.player == player, "shield calls both ranks to the same target")
	check(bow.current_state_id == &"chase", "archer answers a distant alert")
	var guard_checked := false
	var captured := false
	for frame in 400:
		await get_tree().physics_frame
		var guard := shield.current_state as RatAttackState
		var thrust := spear.current_state as RatAttackState
		if guard != null and not guard.attacked and thrust != null:
			if not guard_checked:
				var hit := DamageContext.new(4.0, &"physical", player, &"player")
				check(not spear.hurtbox.receive_hit(hit), "front shield intercepts a wide melee hit on the second rank")
				guard_checked = true
			if thrust.attacked and not captured:
				check(_ordered(1.0), "shield, spear, bow hold ranks at contact")
				captured = true
				if DisplayServer.get_name() != "headless":
					await capture("formation")
		if frame % 90 == 0:
			_trace()
		if captured and shots > 0 and spear_hits > 0:
			break
	check(guard_checked and captured and spear_hits > 0, "spear connects while shield is braced")
	check(shots > 0 and bow.distance_to_player() >= 150, "bow fires from the back")
	player.health.god_mode = true
	# Close on the archer from the far side, then let the line rotate.
	player.global_position.x = bow.global_position.x + 54.0
	player.movement.depth = -40.0
	var shots_before := shots
	for frame in 550:
		await get_tree().physics_frame
		if frame % 100 == 0:
			_trace()
		if _ordered(-1.0) and spear.current_state_id == &"attack" and shots > shots_before:
			break
	check(_ordered(-1.0) and spear.current_state_id == &"attack" and shots > shots_before, "line reforms and resumes combat on the other side")
	if DisplayServer.get_name() != "headless":
		await frames(29)
		await capture("reformed")
	# Get between the front and back while staying on the archer's depth.
	player.global_position.x = spear.global_position.x - 44.0
	player.movement.depth = bow.depth
	var crossed := false
	for frame in 420:
		await get_tree().physics_frame
		if _ordered(1.0) and bow.current_state_id == &"attack":
			crossed = true
			break
	check(crossed, "archer circles past a player who cuts into the back rank")
	shield.health.receive_damage(DamageContext.new(9999.0))
	await frames(5)
	check(not spear.behind_shield() and bow.front == spear, "dead shield is immediately excluded")
	await frames(110)
	check(spear.current_state_id != &"idle" and spear.distance_to_player() < 120.0, "spear can attack without a guard")
	spear.health.receive_damage(DamageContext.new(9999.0))
	await frames(5)
	check(not bow.in_formation(), "last archer returns to individual behavior")

func _ordered(side: float) -> bool:
	return (shield.global_position.x - player.global_position.x) * side > 0 \
			and (spear.global_position.x - shield.global_position.x) * side > 25 \
			and (bow.global_position.x - spear.global_position.x) * side > 42 \
			and bow.distance_to_player() >= 150 and bow.distance_to_player() <= bow.definition.attack_range

func _trace() -> void:
	print("formation ", player.global_position.x, " z=", player.movement.depth, " | ",
		shield.ground_position(), shield.current_state_id, " | ", spear.ground_position(), spear.current_state_id,
		" | ", bow.ground_position(), bow.current_state_id, " shots=", shots, " thrusts=", spear_hits)
