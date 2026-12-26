extends "res://tests/visual_smoke.gd"

func _ready() -> void:
	var boot: Node = load("res://core/boot.tscn").instantiate()
	add_child(boot)
	await frames(3)
	boot.get_node("%NewGameButton").pressed.emit()
	await frames(12)
	SceneRouter.go_to_adventure(GameSession.request_adventure_from_exit(&"forest_gate", &"forest_region"))
	await frames(18)
	var region := boot.get_node("%WorldLayer").get_child(0)
	await wait_for_environment(region)
	var player := get_tree().get_first_node_in_group(&"player") as PlayerActor
	var health := player.get_node("Health") as HealthComponent
	check(_bat() == null, "no daytime bat")
	player.position.x = 80
	GameSession.play_time_seconds = 240.0
	await frames(14)
	var bat := _bat()
	if bat == null:
		check(false, "bat spawns after sunset")
		get_tree().quit(1)
		return
	var start := bat.position
	await frames(20)
	check(bat.current_state_id == &"idle" and bat.global_position.distance_to(start) > 10.0, "aerial patrol moves")
	await capture("bat_patrol")
	player.position.x = 370
	var before := health.current_health
	await _wait_for_dive(bat)
	await frames(8)
	await capture("bat_windup")
	var presenter := bat.animation_presenter
	for frame in 40:
		if presenter.sprite.animation == presenter.profile.attack_animation and presenter.sprite.frame == presenter.profile.attack_hit_frame:
			break
		await get_tree().process_frame
	check(presenter.sprite.animation == presenter.profile.attack_animation and presenter.sprite.frame == presenter.profile.attack_hit_frame,
			"claw marks appear on the attack frame")
	await capture("bat_slash")
	await frames(5)
	check(health.current_health < before, "stationary player takes a claw hit")
	var after := health.current_health
	await frames(20)
	check(health.current_health == after, "only one hit per dive")
	await _wait_for_dive(bat)
	player.position.x -= 130
	await frames(55)
	check(health.current_health == after, "leaving the aim point dodges the strike")
	GameSession.play_time_seconds = 280.0
	await frames(3)
	check(_bat() == bat, "no duplicate at midnight")
	GameSession.play_time_seconds = 410.0
	await frames(3)
	check(_bat() == null, "dawn retires bat")
	GameSession.play_time_seconds = 720.0
	await frames(5)
	bat = _bat()
	check(bat != null, "returns next night")
	if bat != null:
		bat.hurtbox.receive_hit(DamageContext.new(1000, &"physical", player, &"player", Vector2.ZERO))
		await frames(40)
		check(_bat() == null, "kill lasts through current night")
		var drops := region.find_children("*", "LootActor", true, false)
		check(not drops.is_empty() and drops[0].global_position.y >= 470.0, "airborne kill drops reachable loot")
	print("BAT SMOKE failures: ", failures)
	get_tree().quit(int(failures > 0))

func _bat() -> EnemyAgent:
	for enemy in get_tree().get_nodes_in_group(&"enemy"):
		if enemy.definition.id == &"bat":
			return enemy
	return null

func _wait_for_dive(bat: EnemyAgent) -> void:
	var left := false
	var right := false
	for i in 350:
		if bat.current_state_id == &"attack":
			check(left and right, "circles both sides before diving")
			return
		if bat.current_state_id == &"chase":
			left = left or bat.position.x < bat.player.position.x - 60
			right = right or bat.position.x > bat.player.position.x + 60
		await get_tree().physics_frame
	check(false, "bat dives after orbit")
