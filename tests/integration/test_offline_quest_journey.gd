extends RefCounted

func run(t: Node) -> void:
	var boot := preload("res://core/boot.tscn").instantiate() as AppRoot
	t.add_child(boot)
	boot.new_game_button.pressed.emit()
	await _interact(t, boot, &"milo")
	var state: QuestState = GameSession.get_shared_quest_states().get(&"sewer_supplies")
	t.assert_true(state != null, "Milo starts the shipped quest through interaction")
	await _interact(t, boot, &"sewer_gate")
	t.assert_equal(SceneRouter.current_world_id(), &"adventure:sewer_region", "offline sewer gate enters the authored field")
	if state != null and GameSession.adventure.active_session != null:
		var loot := GameSession.adventure.active_session.unsecured_loot
		var region := boot.world_layer.get_child(0)
		var first := region.get_node("scrap_cache_a") as InteractionTarget
		await _interact(t, boot, &"scrap_cache_a")
		t.assert_equal(loot.count(&"rusty_scrap"), 2, "offline cache A grants the actual two scrap")
		t.assert_true(not is_instance_valid(first) or not first.enabled, "positive offline gather consumes its marker")
		t.assert_equal(state.progress[0], 2, "offline gather advances the shipped quest")
		await _interact(t, boot, &"scrap_cache_b")
		t.assert_equal(loot.count(&"rusty_scrap"), 4, "two distinct caches grant four scrap")
		t.assert_equal(state.progress[0], 3, "shipped quest caps scrap at three")
		t.assert_true(NetworkManager.request_return_to_settlement(AdventureSession.Result.NORMAL_ESCAPE).success, "normal return secures gathered loot")
		await _interact(t, boot, &"workbench")
		t.assert_true(state.completed, "paid facility upgrade completes both objectives")
		var before := GameSession.settlement.storage.count(&"mushroom_stew")
		await _interact(t, boot, &"milo")
		await _interact(t, boot, &"milo")
		t.assert_true(state.reward_claimed, "Milo accepts completed report")
		t.assert_equal(GameSession.settlement.storage.count(&"mushroom_stew"), before + 1, "Milo pays one shared reward after two requests")
		var path := "user://offline_quest_journey.json"
		t.assert_true(SaveManager.save_game(path) and SaveManager.load_game(path), "offline quest save round trip")
		var restored: QuestState = GameSession.get_shared_quest_states()[&"sewer_supplies"]
		t.assert_true(restored.completed and restored.reward_claimed, "completed and claimed flags survive load")
	boot.queue_free()
	await t.get_tree().process_frame
	SceneRouter.register_world_layer(null)

func _interact(t: Node, boot: AppRoot, id: StringName) -> void:
	var target := boot.world_layer.get_child(0).get_node_or_null(NodePath(String(id))) as InteractionTarget
	var actor := NetworkManager.authoritative_actor(1)
	t.assert_true(target != null and actor != null, "journey has actor and target %s" % id)
	if target == null or actor == null:
		return
	actor.global_position = target.global_position
	actor.velocity = Vector2.ZERO
	for frame in 3:
		await t.get_tree().physics_frame
	t.assert_equal(actor.interaction.current_target, target, "actual physics selected %s" % id)
	var press := InputEventAction.new()
	press.action = &"interact"
	press.pressed = true
	t.get_viewport().push_input(press, true)
	press.pressed = false
	t.get_viewport().push_input(press, true)
	await t.get_tree().process_frame
