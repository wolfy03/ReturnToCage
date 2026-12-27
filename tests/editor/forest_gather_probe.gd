extends "res://tests/editor/field_runtime_probe.gd"
## Run with isolated APPDATA. Optional -- --screenshots <directory> in a window.

func _run() -> void:
	LocalizationManager.set_language("ko", false)
	var ok := true
	for id: StringName in [&"forest_region", &"forest_fern", &"forest_ridge", &"forest_brook", &"forest_orchard", &"forest_path_1", &"forest_path_2", &"forest_path_3"]:
		if not await _check_region(id):
			ok = false
	GameSession.start_new_game()
	await _settle(2)
	print("FOREST GATHER ", "PASS" if ok else "FAIL")
	get_tree().quit(0 if ok else 1)

func _check_region(region_id: StringName) -> bool:
	var region := ContentRegistry.get_definition(region_id) as RegionDefinition
	var context := _create_context(region)
	var layer := Node2D.new()
	add_child(layer)
	SceneRouter.register_world_layer(layer)
	if context == null or not SceneRouter.go_to_adventure(context):
		SceneRouter.register_world_layer(null)
		layer.queue_free()
		return false
	await _settle(12)
	var world := layer.get_child(0)
	var peer := GameSession.get_local_peer_id()
	var actor := (world.get_node("PlayerSpawnManager") as PlayerSpawnManager).get_actor(peer)
	if actor == null:
		SceneRouter.register_world_layer(null)
		layer.queue_free()
		return false
	actor.health.god_mode = true
	var bag := GameSession.adventure_session_for_peer(peer).get_player_adventure(peer).unsecured_loot
	var ok := true
	var labels := {&"tree_bark": "나무껍질", &"clean_pebble": "조약돌", &"berry": "야생 베리", &"moss_fiber": "이끼 섬유"}
	var counts := {&"tree_bark": 0, &"clean_pebble": 0, &"berry": 0, &"moss_fiber": 0}
	await _capture("trail" if region_id == &"forest_region" else String(region_id))
	for child in world.get_node("GatherPoints").get_children():
		var point := child as FieldGatherPoint
		if point == null or not point.enabled or not counts.has(point.item_id):
			continue
		var id := point.interaction_id
		var target := world.get_node_or_null(NodePath(String(id))) as InteractionTarget
		if target == null or not target.has_node("Harvest"):
			print("Missing visual: ", id)
			ok = false
			continue
		var before := bag.count(point.item_id)
		var bark := point.item_id == &"tree_bark"
		actor.global_position = point.global_position + Vector2(-32, -4)
		actor.movement.depth = point.depth
		actor.velocity = Vector2.ZERO
		await _settle(16)
		if bark:
			Input.action_press(&"move_right")
			await _settle(14)
			Input.action_release(&"move_right")
			await _settle(10)
		var valid := point.custom_depth and target.interaction_depth() == point.depth
		valid = valid and actor.is_on_floor() and actor.interaction.current_target == target
		valid = valid and target.display_prompt().contains(labels[point.item_id])
		await _capture(String(id))
		for pressed in [true, false]:
			var key := InputEventKey.new()
			key.physical_keycode = KEY_E
			key.pressed = pressed
			Input.parse_input_event(key)
			await _settle(3)
		valid = valid and not is_instance_valid(target) and not world._try_gather(peer, id)
		valid = valid and bag.count(point.item_id) == before + point.amount
		if bark:
			valid = valid and point.has_node("BarkSite/Grass") and actor.global_position.x >= point.global_position.x
		counts[point.item_id] += 1
		ok = ok and valid
		print("GATHER ", id, " ", valid, " bag=", bag.count(point.item_id))
		if counts[point.item_id] == 1:
			await _capture(String(id) + "_after")
	match region_id:
		&"forest_region":
			ok = ok and counts[&"berry"] >= 2 and counts[&"moss_fiber"] >= 1
			ok = ok and counts[&"tree_bark"] >= 4 and counts[&"clean_pebble"] >= 4
		&"forest_path_1":
			ok = ok and counts[&"berry"] == 1 and counts[&"moss_fiber"] == 1 and counts[&"tree_bark"] == 1
		&"forest_path_2":
			ok = ok and counts[&"berry"] == 1 and counts[&"moss_fiber"] == 1 and counts[&"clean_pebble"] == 1
		&"forest_path_3":
			ok = ok and counts[&"berry"] == 3 and counts[&"moss_fiber"] == 3
	if region_id in ForestRoute.SIDE_PATH:
		var monsters := _enemy_ids(world)
		if region_id == &"forest_path_3":
			ok = ok and region.enemy_ids == [&"caterpillar"] and monsters.size() == 4 and monsters.count(&"caterpillar") == 4
		else:
			ok = ok and monsters == region.enemy_ids
		GameSession.play_time_seconds = 240.0
		await _settle(5)
		if region_id != &"forest_path_3":
			monsters.append(&"bat")
		print("NIGHT ", region_id, " ", _enemy_ids(world))
		ok = ok and _enemy_ids(world) == monsters
	SceneRouter.clear_presented_world()
	SceneRouter.register_world_layer(null)
	layer.queue_free()
	await _settle(2)
	return ok

func _enemy_ids(world: Node) -> Array[StringName]:
	var ids: Array[StringName] = []
	for actor in world.get_children():
		if actor is EnemyAgent:
			ids.append(actor.definition.id)
	return ids

func _settle(frames: int) -> void:
	for frame in frames:
		await get_tree().physics_frame

func _capture(label: String) -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() == 2 and args[0] == "--screenshots" and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(args[1].path_join(label + ".png"))
