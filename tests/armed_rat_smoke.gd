extends "res://tests/visual_smoke.gd"
## Run with --fixed-fps 60 for frame-accurate captures.

var player: PlayerActor
var rats: Dictionary[StringName, EnemyAgent] = {}
var hits: Array[DamageContext] = []

func _ready() -> void:
	var boot: Node = load("res://core/boot.tscn").instantiate()
	add_child(boot)
	await frames(3)
	boot.get_node("%NewGameButton").pressed.emit()
	await frames(12)
	SceneRouter.go_to_adventure(GameSession.request_adventure_from_exit(&"sewer_gate", &"sewer_region"))
	await frames(10)
	player = get_tree().get_first_node_in_group(&"player")
	player.health.damaged.connect(func(hit: DamageContext) -> void: hits.append(hit))
	for enemy: EnemyAgent in get_tree().get_nodes_in_group(&"enemy"):
		enemy.set_physics_process(false)
		if enemy.definition.id in [&"sewer_rat_shield", &"sewer_rat_spear", &"sewer_rat_bow"]:
			rats[enemy.definition.id] = enemy
			check(enemy.states[&"attack"] is RatAttackState, "weapon uses common rat AI")
		else:
			enemy.queue_free()
	check(rats.size() == 3, "all three weapons spawn in the sewer")
	if rats.size() == 3:
		await _lineup()
		await _shield(rats[&"sewer_rat_shield"])
		await _spear(rats[&"sewer_rat_spear"])
		await _bow(rats[&"sewer_rat_bow"])
	SceneRouter.clear_presented_world()
	var until := Time.get_ticks_msec() + 250
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame
	print("ARMED RAT SMOKE %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)

func _lineup() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var camera := get_viewport().get_camera_2d()
	camera.zoom = Vector2.ONE * 3.0
	player.global_position.x = 740
	player.movement.depth = 0.0
	for id in rats:
		var rat := rats[id]
		rat.global_position.x = {&"sewer_rat_shield": 638, &"sewer_rat_spear": 842, &"sewer_rat_bow": 913}[id]
		rat.facing = signf(player.global_position.x - rat.global_position.x)
	await frames(198)
	await capture("armed_rats")
	for rat in rats.values():
		rat.global_position.x = rat.patrol_origin.x
	camera.zoom = Vector2.ONE * 2.55

func _start(rat: EnemyAgent, distance: float, depth := 0.0) -> void:
	rat.set_physics_process(false)
	hits.clear()
	player.global_position = Vector2(700, 518)
	player.velocity = Vector2.ZERO
	player.movement.depth = depth
	# Synchronize the player body before placing a rat near its previous position.
	await frames(3)
	player.health.invulnerable_remaining = 0.0
	rat.global_position = Vector2(700 + distance, 517)
	rat.depth = 0.0
	rat.velocity = Vector2.ZERO
	rat.change_state(&"idle")
	rat.set_physics_process(true)
	await frames(4)
	check(rat.current_state_id == &"attack", "%s enters attack from chase at %s, player %s, state %s" % [
		rat.definition.id, rat.ground_position(), rat.target_position(), rat.current_state_id])

func _shot(label: String) -> void:
	if DisplayServer.get_name() != "headless":
		await capture(label)

func _shield(rat: EnemyAgent) -> void:
	await _start(rat, 43)
	await frames(15)
	await _shot("guard")
	var swing := DamageContext.new(9.0, &"physical", player, &"player")
	check(not rat.hurtbox.receive_hit(swing) and rat.health.current_health == rat.health.max_health, "front guard blocks and preserves bash")
	await frames(20)
	await _shot("bash")
	check(hits.size() == 1 and hits[0].knockback.x < -200, "bash pushes player away")
	await frames(38)
	check(rat.current_state_id == &"retreat" and hits.size() == 1, "bash transitions to retreat")
	await _start(rat, 42)
	player.global_position.x = rat.global_position.x + 40
	check(rat.hurtbox.receive_hit(swing) and rat.current_state_id == &"hurt", "back attack breaks guard")
	rat.queue_free()
	await frames(3)

func _spear(rat: EnemyAgent) -> void:
	await _start(rat, 85)
	var start := rat.global_position.x
	await frames(28)
	await _shot("thrust")
	check(rat.global_position.x < start - 8.0 and hits.size() == 1, "spear steps in and hits beyond claw reach")
	await frames(36)
	check(hits.size() == 1 and rat.current_state_id == &"retreat", "one thrust per cycle")
	await _start(rat, 70)
	player.movement.depth = 25
	await frames(32)
	check(hits.is_empty(), "sidestep within normal melee depth beats a narrow thrust")
	rat.queue_free()
	await frames(3)

func _bow(rat: EnemyAgent) -> void:
	await _start(rat, 177, 70)
	await frames(30)
	await _shot("draw")
	check(get_tree().get_nodes_in_group(&"rat_arrows").is_empty(), "no arrow during wind-up")
	await frames(20)
	await _shot("flight")
	check(get_tree().get_nodes_in_group(&"rat_arrows").size() == 1 and hits.is_empty(), "arrow travels before impact")
	await frames(34)
	check(hits.size() == 1 and hits[0].source == rat, "one diagonal hit from the archer")
	await frames(18)
	check(rat.current_state_id == &"retreat" and rat.velocity.x > 0, "archer backs away")
	await _start(rat, 167)
	await frames(47)
	player.movement.depth = -72
	await frames(62)
	check(hits.is_empty() and get_tree().get_nodes_in_group(&"rat_arrows").is_empty(), "dodge a fired arrow and wait for expiry")
	await _start(rat, 160)
	rat.health.receive_damage(DamageContext.new(1, &"physical", player, &"player"))
	await frames(46)
	check(get_tree().get_nodes_in_group(&"rat_arrows").is_empty(), "interrupted draw never releases")
