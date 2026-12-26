extends "res://tests/editor/field_runtime_probe.gd"
## Exercise the six separate maps with normal movement, or render selected views.

const VillageLife := preload("res://presentation/diorama/village_life.gd")

func _run() -> void:
	LocalizationManager.set_language("ko", false)
	var layer := Node2D.new()
	add_child(layer)
	SceneRouter.register_world_layer(layer)
	var context := _create_context(ContentRegistry.get_definition(&"forest_region"))
	if context == null or not SceneRouter.go_to_adventure(context):
		_finish(false)
		return
	await _settle(24)
	var args := OS.get_cmdline_user_args()
	var capture := args.size() == 2 and args[0] in ["--screenshots", "--residents"]
	for i in 5:
		var current := layer.get_child(0)
		var visitor := (current.get_node("PlayerSpawnManager") as PlayerSpawnManager).get_actor(GameSession.get_local_peer_id())
		visitor.health.god_mode = true
		var passage := current.get_node("forest_east") as InteractionTarget
		if capture:
			if args[0] == "--screenshots":
				DirAccess.make_dir_recursive_absolute(args[1])
				var x: int = [900, 2530, 4450, 5900, 7060][i]
				visitor.global_position = Vector2(x, 470)
				await _settle(45)
				get_viewport().get_camera_2d().reset_smoothing()
				await _settle(3)
				await RenderingServer.frame_post_draw
				if get_viewport().get_texture().get_image().save_png(args[1].path_join("trail_%d.png" % x)) != OK:
					_finish(false)
					return
			visitor.global_position = passage.global_position
			visitor.movement.depth = 0.0
		elif not await _walk(visitor, passage.global_position.x, ForestRoute.EAST):
			_finish(false)
			return
		if not passage.interact(visitor):
			_finish(false)
			return
		await _settle(24)
	var world := layer.get_child(0)
	var player := (world.get_node("PlayerSpawnManager") as PlayerSpawnManager).get_actor(GameSession.get_local_peer_id())
	player.health.god_mode = true
	var valid := world.has_node("Diorama/Stage/Set/Mill/Sails")
	var life := world.get_node("Diorama/Stage/Set/VillageLife") as VillageLife
	valid = _check_residents(life) and valid
	if args.size() == 2 and args[0] == "--residents":
		DirAccess.make_dir_recursive_absolute(args[1])
		life.set_process(false)
		for shot in [[8500, 1.25], [8590, 4.7], [8690, 12.4], [9150, 11.0], [8460, 22.0], [9360, 25.0], [9300, 0.8]]:
			player.global_position = Vector2(shot[0], 505)
			player.velocity = Vector2.ZERO
			await _settle(23)
			get_viewport().get_camera_2d().reset_smoothing()
			life.present(shot[1], 0)
			await _settle(3)
			await RenderingServer.frame_post_draw
			var file := args[1].path_join("trail_%d.png" % shot[0])
			valid = get_viewport().get_texture().get_image().save_png(file) == OK and valid
	elif args.size() == 2 and args[0] == "--screenshots":
		DirAccess.make_dir_recursive_absolute(args[1])
		for x: int in [8370, 8730, 9360]:
			player.global_position = Vector2(x, 470)
			player.velocity = Vector2.ZERO
			await _settle(45)
			get_viewport().get_camera_2d().reset_smoothing()
			await _settle(3)
			await RenderingServer.frame_post_draw
			var file := args[1].path_join("trail_%d.png" % x)
			valid = get_viewport().get_texture().get_image().save_png(file) == OK and valid
	else:
		valid = await _walk(player, 9630, &"mouse_village") and valid
		if valid:
			player.interaction.try_interact(player)
			await _settle(12)
			valid = not GameSession.is_peer_in_adventure(GameSession.get_local_peer_id())
	SceneRouter.clear_presented_world()
	SceneRouter.register_world_layer(null)
	layer.queue_free()
	GameSession.start_new_game()
	# Fixed-fps headless runs can finish before the audio thread releases the forest ambience.
	var deadline := Time.get_ticks_msec() + 250
	while Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	_finish(valid)

func _check_residents(life: VillageLife) -> bool:
	if life == null or life.residents.size() != 5:
		return false
	for mouse in life.residents.values():
		if mouse.shadow == null or not mouse.shadow.is_visible_in_tree():
			return false
	var bubble := life.village.get_node("Chatter") as Label
	var farmer := life.residents[&"Greeter"]
	life.present(1.25, 0)
	var valid := farmer.activity == &"water" and farmer.effort > 0.9
	valid = valid and life.get_node("water").visible and life.get_node("sickle").visible
	valid = valid and life.get_node("butterfly").visible
	for start in [0, 10, 20]:
		life.present(start + 1.0, 0)
		var opening := bubble.text
		var left := bubble.position.x + bubble.size.x / 2
		valid = valid and bubble.visible
		life.present(start + 4.5, 0)
		valid = valid and bubble.visible and bubble.text != opening and bubble.position.x + bubble.size.x / 2 > left
		life.present(start + 1.0, 1)
		valid = valid and bubble.text != opening
	life.present(5.5, 0)
	var first := farmer.ground
	life.present(6.0, 0)
	valid = valid and farmer.ground.x > first.x and farmer.source.animation == &"walk"
	life.present(12.0, 0)
	valid = valid and life.get_node("sweep").visible and life.get_node("basket").visible
	life.present(25.0, 0)
	valid = valid and life.get_node("sack").visible and not life.get_node("water").visible
	life.present(35.0, 0)
	valid = valid and not bubble.visible
	life.present(0.0, 0)
	print("VILLAGE ACTIVITIES ", "PASS" if valid else "FAIL")
	return valid

func _walk(player: PlayerActor, end: float, expected: StringName) -> bool:
	Input.action_press(&"move_down")
	await _settle(55)
	Input.action_release(&"move_down")
	Input.action_press(&"move_right")
	var steps := [1300, 4740, 5640].filter(func(x: int) -> bool: return x > player.global_position.x)
	for i in 6000:
		var x := player.global_position.x
		if x >= end - 15:
			break
		if not steps.is_empty() and x > steps.front() - 57 and player.is_on_floor():
			for pressed in [true, false]:
				var jump := InputEventAction.new()
				jump.action = &"jump"
				jump.pressed = pressed
				Input.parse_input_event(jump)
			steps.pop_front()
		await get_tree().physics_frame
	Input.action_release(&"move_right")
	Input.action_press(&"move_up")
	await _settle(40)
	Input.action_release(&"move_up")
	await _settle(10)
	var target := player.interaction.current_target
	print("Arrival ", expected, " ", player.global_position, " Z=", player.movement.depth)
	return target != null and target.interaction_id == expected and target.can_interact(player)

func _settle(count: int) -> void:
	for i in count:
		await get_tree().physics_frame
