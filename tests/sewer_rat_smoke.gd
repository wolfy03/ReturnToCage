extends "res://tests/visual_smoke.gd"
## Run with --fixed-fps 60. A rendered run also saves the two combat poses.

var hits := 0
var rat: EnemyAgent

func _ready() -> void:
	var boot: Node = load("res://core/boot.tscn").instantiate()
	add_child(boot)
	await frames(3)
	boot.get_node("%NewGameButton").pressed.emit()
	await frames(12)
	SceneRouter.go_to_adventure(GameSession.request_adventure_from_exit(&"sewer_gate", &"sewer_region"))
	await frames(10)
	var player := get_tree().get_first_node_in_group(&"player") as PlayerActor
	var spawn := player.get_parent().get_node("SpawnPoints/SewerRat") as Marker2D
	for enemy: EnemyAgent in get_tree().get_nodes_in_group(&"enemy"):
		if enemy.definition.id == &"sewer_rat" and enemy.patrol_origin == spawn.global_position:
			rat = enemy
	check(rat != null and player != null, "sewer spawns the rat and the player")
	if rat != null and player != null:
		await _exercise(player)
	SceneRouter.clear_presented_world()
	var until := Time.get_ticks_msec() + 250
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame
	print("SEWER RAT SMOKE %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)

func _exercise(player: PlayerActor) -> void:
	player.health.damaged.connect(func(_context: DamageContext) -> void: hits += 1)
	await frames(180)
	check(rat.current_state_id == &"patrol", "patrol outside aggro range")
	var sprite := rat.animation_presenter.sprite
	var foot_y := sprite.to_global(Vector2(0, 206 - 128)).y
	check(absf(foot_y - 535.0) < 1.0, "walk baseline meets the sewer floor")
	var origin := rat.ground_position()
	player.global_position.x = origin.x - 170
	player.movement.depth = 65
	await frames(58)
	check(rat.current_state_id == &"chase" and rat.global_position.x < origin.x and rat.depth > origin.y, "flank across both ground axes")
	check(rat.animation_presenter.current_animation == &"move", "walking sprite during chase")
	if DisplayServer.get_name() != "headless":
		await capture("rat_walk")
	await _wait_state(&"attack")
	check(hits == 0 and rat.facing < 0, "face the player and telegraph before the strike")
	await frames(21)
	check(hits == 1, "first swing connects")
	if DisplayServer.get_name() != "headless":
		await capture("rat_strike")
	await _wait_state(&"retreat")
	var before := rat.distance_to_player()
	await frames(10)
	check(hits == 1 and rat.distance_to_player() > before, "withdraw after one hit")
	await _wait_state(&"attack")
	player.movement.depth = -100
	await _wait_state(&"retreat")
	check(hits == 1, "depth dodge during wind-up avoids the second strike")
	await _wait_state(&"attack")
	var attack := rat.current_state as RatAttackState
	var behind := rat.ground_position() - attack.aim * 36.0
	player.global_position.x = behind.x
	player.movement.depth = behind.y
	await _wait_state(&"retreat")
	check(hits == 1, "moving behind the rat avoids the committed swing within reach")
	await _wait_state(&"attack")
	rat.health.receive_damage(DamageContext.new(1.0, &"physical", player, &"player"))
	check(rat.current_state_id == &"hurt", "hurt interrupts the wind-up")
	await frames(22)
	check(hits == 1, "the interrupted attack does not land")
	rat.health.receive_damage(DamageContext.new(9999.0, &"physical", player, &"player"))
	check(rat.current_state_id == &"dead", "rat dies")
	await frames(40)
	var manager := player.get_parent().get_node("LootSpawnManager") as LootSpawnManager
	check(not is_instance_valid(rat) and not manager.entity_ids().is_empty(), "death removes the rat and drops loot")

func _wait_state(state: StringName) -> void:
	for tick in 220:
		if rat.current_state_id == state:
			return
		await get_tree().physics_frame
	check(false, "timed out waiting for %s, got %s" % [state, rat.current_state_id])
