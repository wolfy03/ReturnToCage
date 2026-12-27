extends "res://tests/roadside_smoke.gd"
## Run with --fixed-fps 60. Isolate enemy damage from the traffic cycle.

func _ready() -> void:
	var boot: Node = load("res://core/boot.tscn").instantiate()
	add_child(boot)
	await frames(3)
	boot.get_node("%NewGameButton").pressed.emit()
	await frames(24)
	var actor := _actor()
	var gate := actor.get_parent().get_node("sewer_gate") as InteractionTarget
	await _walk(actor, gate.position.x)
	actor.interaction.try_interact(actor)
	await frames(24)
	actor = _actor()
	var road := actor.get_parent()
	road.get_node("CrossingFlow").set_physics_process(false)
	var enemies := road.get_node("EnemySpawnManager") as EnemySpawnManager
	var birds: Dictionary[StringName, EnemyAgent] = {}
	for enemy: EnemyAgent in enemies._enemies.values():
		birds[enemy.definition.id] = enemy
	if DisplayServer.get_name() != "headless":
		await wait_for_environment(road)
		var traffic := road.get_node("Diorama/Stage/Set/CrossingTraffic") as Traffic
		traffic.set_process(false)
		traffic.show_phase(0)
	var diver := birds[&"pigeon_diver"]
	actor.position.x = diver.patrol_origin.x - 120
	var before := actor.health.current_health
	var left := false
	var right := false
	for frame in 300:
		left = left or diver.position.x < actor.position.x - 60
		right = right or diver.position.x > actor.position.x + 60
		if diver.current_state_id == &"attack":
			break
		await get_tree().physics_frame
	check(left and right and diver.current_state_id == &"attack", "circles both sides before diving")
	await frames(9)
	if DisplayServer.get_name() != "headless":
		await capture("pigeon_orbit")
	await frames(27)
	check(actor.health.current_health < before, "dive connects")
	await frames(24)
	await _wait_for_attack(diver)
	before = actor.health.current_health
	actor.position.x -= 140
	await frames(50)
	check(actor.health.current_health == before, "moving away avoids locked dive")
	var bruiser := birds[&"pigeon_bruiser"]
	actor.position.x = bruiser.position.x - 140
	actor.movement.depth = bruiser.depth
	await _wait_for_attack(bruiser)
	check(bruiser.is_on_floor(), "bruiser approaches on foot")
	await frames(21)
	if DisplayServer.get_name() != "headless":
		await capture("pigeon_peck")
	check(actor.health.current_health < before, "peck connects")
	before = actor.health.current_health
	await frames(36)
	if DisplayServer.get_name() != "headless":
		await capture("pigeon_sweep")
	check(bruiser.is_on_floor() and actor.health.current_health < before, "grounded wing sweep connects")
	for audio_player in boot.find_children("*", "AudioStreamPlayer", true, false):
		audio_player.stop()
	await frames(30)
	print("PIGEON SMOKE failures: ", failures)
	get_tree().quit(1 if failures else 0)

func _wait_for_attack(bird: EnemyAgent) -> void:
	for frame in 360:
		if bird.current_state_id == &"attack":
			return
		await get_tree().physics_frame
	check(false, "expected attack from " + bird.definition.id)
