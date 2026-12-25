extends "res://tests/editor/field_runtime_probe.gd"
## Exercise the five connected fields with normal movement, or render selected views.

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
	var world := layer.get_child(0)
	var player := (world.get_node("PlayerSpawnManager") as PlayerSpawnManager).get_actor(GameSession.get_local_peer_id())
	player.health.god_mode = true
	var args := OS.get_cmdline_user_args()
	var valid := world.has_node("Diorama/Stage/Set/Mill/Sails")
	if args.size() == 2 and args[0] == "--screenshots":
		DirAccess.make_dir_recursive_absolute(args[1])
		for x: int in [8370, 8730, 9360, 2530, 4450, 5900, 7060]:
			player.global_position = Vector2(x, 470)
			player.velocity = Vector2.ZERO
			await _settle(45)
			get_viewport().get_camera_2d().reset_smoothing()
			await _settle(3)
			await RenderingServer.frame_post_draw
			var file := args[1].path_join("trail_%d.png" % x)
			valid = get_viewport().get_texture().get_image().save_png(file) == OK and valid
	else:
		valid = await _walk(player) and valid
	SceneRouter.clear_presented_world()
	SceneRouter.register_world_layer(null)
	layer.queue_free()
	GameSession.start_new_game()
	# Fixed-fps headless runs can finish before the audio thread releases the forest ambience.
	var deadline := Time.get_ticks_msec() + 250
	while Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	_finish(valid)

func _walk(player: PlayerActor) -> bool:
	Input.action_press(&"move_down")
	await _settle(55)
	Input.action_release(&"move_down")
	Input.action_press(&"move_right")
	var steps := [1300, 4740, 5640]
	for i in 6000:
		var x := player.global_position.x
		if x >= 9615:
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
	var target := player.interaction.current_target as EscapePoint2D
	print("Village arrival ", player.global_position, " Z=", player.movement.depth)
	if target == null or target.interaction_id != &"mouse_village" or not target.can_interact(player):
		return false
	target.activated.emit(player)
	await _settle(12)
	return not GameSession.is_peer_in_adventure(GameSession.get_local_peer_id())

func _settle(count: int) -> void:
	for i in count:
		await get_tree().physics_frame
