extends "res://tests/editor/field_runtime_probe.gd"
## Run at --fixed-fps 60. Jump under normal gravity, with no position or velocity overrides.

var _player: PlayerActor
var _directory := ""

func _run() -> void:
	LocalizationManager.set_language("ko", false)
	var args := OS.get_cmdline_user_args()
	if args.size() == 2 and args[0] == "--screenshots":
		_directory = args[1]
		DirAccess.make_dir_recursive_absolute(_directory)
	var layer := Node2D.new()
	add_child(layer)
	SceneRouter.register_world_layer(layer)
	var context := _create_context(ContentRegistry.get_definition(&"forest_orchard"))
	var valid := context != null and SceneRouter.go_to_adventure(context)
	if valid:
		valid = await _follow_path()
	SceneRouter.clear_presented_world()
	SceneRouter.register_world_layer(null)
	layer.queue_free()
	GameSession.start_new_game()
	var deadline := Time.get_ticks_msec() + 250
	while Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	_finish(valid)

func _follow_path() -> bool:
	for id: StringName in [&"forest_orchard", &"forest_path_1", &"forest_path_2", &"forest_path_3", &"forest_treetop"]:
		await _settle(24)
		_player = NetworkManager.authoritative_actor(GameSession.get_local_peer_id())
		if _player == null or GameSession.get_local_player_world().region_id != id:
			print("Missing arrival ", id)
			return false
		_player.health.god_mode = true
		if id == &"forest_treetop":
			await _walk_to(505)
			await _shot(id)
			return absf(_player.position.x - 505.0) < 20.0
		var passage := ForestRoute.FORK if id == &"forest_orchard" else ForestRoute.EAST
		var target := _player.get_parent().get_node(NodePath(passage)) as InteractionTarget
		if id == &"forest_path_3":
			await _shot("roots")
			if not await _climb():
				return false
		elif id == &"forest_path_2":
			# Take the upper logs over the frog in the creek.
			await _walk_to(408)
			_jump()
			await _walk_to(513)
			_jump()
			await _walk_to(716)
			await _shot(id)
			_jump()
			await _walk_to(935)
			_jump()
		elif id == &"forest_path_1":
			# The beetle can block a straight walk along the ground.
			await _walk_to(334)
			_jump()
			await _walk_to(420)
			_jump()
			await _walk_to(587)
			_jump()
			await _walk_to(691)
			await _shot(id)
		await _walk_to(target.global_position.x)
		await _shot(passage if passage == ForestRoute.FORK else StringName(id + "_exit"))
		if _player.interaction.current_target != target:
			print("Unreachable passage ", id, " ", _player.global_position)
			return false
		_player.interaction.try_interact(_player)
	return false

func _climb() -> bool:
	var count := 0
	for branch: FieldPlatform in _player.get_parent().get_node("Terrain").get_children():
		if not branch.one_way:
			continue
		var direction := signf(branch.position.x - _player.position.x)
		var edge := branch.position.x - direction * branch.size.x * 0.5
		await _walk_to(edge - direction * 57.0)
		_jump()
		await _walk_to(edge + direction * 29.0)
		await _settle(12)
		if not _player.is_on_floor() or absf(_player.position.y + 17.0 - (branch.position.y - branch.size.y * 0.5)) > 2:
			print("Missed ", branch.name, " at ", _player.position)
			return false
		count += 1
		if count == 6:
			await _shot("caterpillar")
		if count == 12:
			await _shot("trunk")
		if count % 4 == 0 and not await _harvest(branch):
			return false
	print("Branches climbed: ", count)
	return count == 26

func _harvest(branch: FieldPlatform) -> bool:
	var target := _player.interaction.current_target
	if target == null or not target.is_in_group(&"world_gather") or not target.has_node("Harvest"):
		print("No harvest within reach on ", branch.name)
		return false
	var item: StringName = target.prompt_args.item
	var peer := _player.peer_id
	var loot := GameSession.adventure_session_for_peer(peer).get_player_adventure(peer).unsecured_loot
	var before := loot.count(item)
	for pressed in [true, false]:
		var key := InputEventKey.new()
		key.physical_keycode = KEY_E
		key.pressed = pressed
		Input.parse_input_event(key)
		await _settle(3)
	print("Harvest ", branch.name, " ", item)
	return _player.is_on_floor() and not is_instance_valid(target) and loot.count(item) == before + 1

func _walk_to(x: float) -> void:
	var direction := signf(x - _player.position.x)
	var action := &"move_right" if direction > 0 else &"move_left"
	Input.action_press(action)
	for tick in 480:
		if (x - _player.position.x) * direction < 12.0:
			break
		await get_tree().physics_frame
	Input.action_release(action)
	await _settle(10)

func _jump() -> void:
	for pressed in [true, false]:
		var jump := InputEventAction.new()
		jump.action = &"jump"
		jump.pressed = pressed
		Input.parse_input_event(jump)

func _settle(count: int) -> void:
	for tick in count:
		await get_tree().physics_frame

func _shot(label: String) -> void:
	if _directory.is_empty() or DisplayServer.get_name() == "headless":
		return
	get_viewport().get_camera_2d().reset_smoothing()
	await _settle(5)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_directory.path_join(label + ".png"))
