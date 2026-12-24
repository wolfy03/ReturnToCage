extends "res://tests/visual_smoke.gd"
## Exercise real WASD input, the combo timeline, hit detection and casts off the center line.

var player: PlayerActor
var targets: Array[EnemyAgent] = []

func _ready() -> void:
	var boot: Node = load("res://core/boot.tscn").instantiate()
	add_child(boot)
	await frames(3)
	boot.get_node("%NewGameButton").pressed.emit()
	await frames(12)
	SceneRouter.go_to_adventure(GameSession.request_adventure_from_exit(&"forest_gate", &"forest_region"))
	await frames(10)
	player = get_tree().get_first_node_in_group(&"player")
	for enemy: EnemyAgent in get_tree().get_nodes_in_group(&"enemy"):
		if enemy is FrogAgent:
			enemy.queue_free()
			continue
		enemy.set_physics_process(false)
		enemy.collision_layer = 0
		enemy.collision_mask = 0
		enemy.health.max_health = 1000
		enemy.health.invulnerability_seconds = 0
		targets.append(enemy)
	for index in 8:
		var aim := Vector2.from_angle(index * PI / 4).round().normalized()
		await _strike(aim, index)
		await _cast(aim, index)
	SceneRouter.clear_presented_world()
	await frames(16)
	print("EIGHT WAY ATTACK %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)

func _arrange(aim: Vector2, distance: float) -> void:
	player.global_position = Vector2(230, 518)
	player.movement.depth = 18.0
	player.movement.depth_speed = 0
	player.velocity = Vector2.ZERO
	for i in 2:
		var enemy := targets[i]
		var offset := aim * (distance if i == 0 else -18.0)
		enemy.global_position = Vector2(230 + offset.x, 524)
		enemy.depth = 18.0 + offset.y
		enemy.set_ground_velocity(Vector2.ZERO)
		enemy.health.current_health = enemy.health.max_health
		enemy.change_state(&"idle")

func _keys(aim: Vector2, pressed: bool) -> void:
	for key: Key in [KEY_W, KEY_A, KEY_S, KEY_D]:
		var axis := {KEY_W: Vector2.UP, KEY_A: Vector2.LEFT, KEY_S: Vector2.DOWN, KEY_D: Vector2.RIGHT}
		if aim.dot(axis[key]) > 0:
			var event := InputEventKey.new()
			event.physical_keycode = key
			event.pressed = pressed
			Input.parse_input_event(event)

func _attack(pressed: bool) -> void:
	var event := InputEventAction.new()
	event.action = &"primary_attack"
	event.pressed = pressed
	Input.parse_input_event(event)

func _strike(aim: Vector2, index: int) -> void:
	_arrange(aim, 52.0)
	player.combat.combat_runtime.stamina = player.combat.max_stamina()
	await frames(3)
	_keys(aim, true)
	if index % 2 == 1:
		await frames(3)
		_keys(aim, false)
		await frames(4)
	_attack(true)
	await frames(1)
	_attack(false)
	if index % 2 == 0:
		_keys(aim, false)
	check(player.combat.current_attack_direction().is_equal_approx(aim), "strike direction %d" % index)
	_keys(-aim, true)
	await frames(3)
	_keys(-aim, false)
	await frames(5)
	check(player.combat.current_attack_direction().is_equal_approx(aim), "wind-up locks aim %d" % index)
	check(targets[0].health.current_health < 1000 and targets[1].health.current_health == 1000, "forward hit only %d" % index)
	check(targets[0].ground_velocity().is_equal_approx(aim * 120.0), "directed knockback %d" % index)
	if DisplayServer.get_name() != "headless":
		await capture("swing_%d" % index)
	await frames(29)

func _cast(aim: Vector2, index: int) -> void:
	_arrange(aim, 102.0)
	player.player_state().skills.tick(3.0)
	player.player_state().stats.set_base(&"mana", 100.0)
	_keys(aim, true)
	await frames(3)
	player.input.skill_requested.emit(3)
	_keys(aim, false)
	await frames(5)
	var shot := get_tree().get_first_node_in_group(&"fireballs") as Fireball
	check(shot != null and shot._direction.is_equal_approx(aim), "fireball direction %d" % index)
	if DisplayServer.get_name() != "headless" and index == 5:
		await capture("fireball_diagonal")
	await frames(22)
	check(targets[0].health.current_health == 970 and targets[1].health.current_health == 1000, "fireball hit %d" % index)
