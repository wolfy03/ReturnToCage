extends RefCounted

const WindowInput = preload("res://tests/integration/test_inventory_windows.gd")

func run(t: Node) -> void:
	var boot := preload("res://core/boot.tscn").instantiate() as AppRoot
	t.add_child(boot)
	await t.get_tree().process_frame
	await t.get_tree().process_frame
	await WindowInput.click(t, boot.new_game_button)
	t.assert_true(SceneRouter.current_world_id() == &"settlement", "New Game button opens Settlement")
	if boot.world_layer.get_child_count() == 0:
		boot.queue_free()
		await t.get_tree().process_frame
		return
	var events: Array[GameplayEvent] = []
	var observe := func(event: GameplayEvent) -> void: events.append(event)
	GameSession.subscribe_gameplay_events(observe)
	await _interact(t, boot, &"milo")
	var state: QuestState = GameSession.get_shared_quest_states().get(&"sewer_supplies")
	t.assert_true(state != null, "Milo starts the shipped quest through interaction")
	await _interact(t, boot, &"sewer_gate")
	t.assert_equal(SceneRouter.current_world_id(), &"adventure:sewer_region", "offline sewer gate enters the authored field")
	if state != null and GameSession.adventure.active_session != null:
		var loot := GameSession.adventure.active_session.unsecured_loot
		var region := boot.world_layer.get_child(0)
		var first := region.get_node("scrap_cache_a") as InteractionTarget
		var reentries: Array[bool] = []
		var retry := func() -> void: reentries.append(region._try_gather(1, &"scrap_cache_a"))
		loot.changed.connect(retry, CONNECT_ONE_SHOT)
		await _interact(t, boot, &"scrap_cache_a")
		t.assert_equal(reentries, [false], "inventory reentry cannot claim the reserved node")
		t.assert_equal(loot.count(&"rusty_scrap"), 2, "offline cache A grants the actual two scrap")
		t.assert_true(not is_instance_valid(first) or not first.enabled, "positive offline gather consumes its marker")
		t.assert_equal(state.progress[0], 2, "offline gather advances the shipped quest")
		await _interact(t, boot, &"scrap_cache_b")
		t.assert_equal(loot.count(&"rusty_scrap"), 4, "two distinct caches grant four scrap")
		t.assert_equal(state.progress[0], 3, "shipped quest caps scrap at three")
		var collects := events.filter(func(e: GameplayEvent) -> bool: return e.type == QuestObjectiveDefinition.ObjectiveType.COLLECT_ITEM)
		t.assert_equal(collects.size(), 2, "exactly one source per cache")
		for event: GameplayEvent in collects:
			t.assert_true(event.target_id == &"rusty_scrap" and event.amount == 2 and event.actor_player_id == GameSession.get_local_player_id(), "gather fact matches the successful grant")
		var escape: EscapePoint2D
		for node in region.get_children():
			if node is EscapePoint2D and node.interaction_id == &"sewer_entrance":
				escape = node
		await _press_target(t, escape)
		t.assert_equal(SceneRouter.current_world_id(), &"settlement", "authored escape returns to Settlement")
		var discoveries := events.filter(func(e: GameplayEvent) -> bool: return e.type == QuestObjectiveDefinition.ObjectiveType.DISCOVER_POINT and e.target_id == &"sewer_entrance")
		t.assert_equal(discoveries.size(), 1, "revisiting the first escape point reports one discovery")
		var saved := []
		var on_storage := func() -> void:
			saved.append([state.completed, GameSession.settlement.facility_levels.get(&"workbench", 0), SaveManager.save_game("user://event_upgraded.json")])
		GameSession.settlement.storage.changed.connect(on_storage, CONNECT_ONE_SHOT)
		await _interact(t, boot, &"workbench")
		t.assert_equal(saved, [[true, 1, true]], "synchronous storage observer sees paid cost, changed level and completed quest and may save")
		t.assert_true(state.completed, "paid facility upgrade completes both objectives")
		var hud: Node = boot.get_node("UILayer/GameHUD")
		t.assert_true(hud.quest_label.text.contains("3/3") and hud.quest_label.text.contains("1/1"), "existing HUD displays completed counts")
		var upgrades := events.filter(func(e: GameplayEvent) -> bool: return e.type == QuestObjectiveDefinition.ObjectiveType.UPGRADE_FACILITY)
		t.assert_true(upgrades.size() == 1 and upgrades[0].amount == 1 and upgrades[0].target_id == &"workbench", "one actual upgrade emits one source")
		var sources_before := events.size()
		var before := GameSession.settlement.storage.count(&"mushroom_stew")
		await _interact(t, boot, &"milo")
		await _interact(t, boot, &"milo")
		t.assert_true(state.reward_claimed, "Milo accepts completed report")
		t.assert_equal(GameSession.settlement.storage.count(&"mushroom_stew"), before + 1, "Milo pays one shared reward after two requests")
		t.assert_equal(events.size(), sources_before, "two reward requests do not generate loot events")
		var path := "user://offline_quest_journey.json"
		t.assert_true(SaveManager.save_game(path) and SaveManager.load_game(path), "offline quest save round trip")
		var restored: QuestState = GameSession.get_shared_quest_states()[&"sewer_supplies"]
		t.assert_true(restored.completed and restored.reward_claimed, "completed and claimed flags survive load")
		t.assert_true(SceneRouter.go_to_settlement(), "load presents the restored settlement")
		await _verify_next_field(t, boot)
		_verify_pickup_save(t, boot)
	boot.queue_free()
	await t.get_tree().process_frame
	SceneRouter.register_world_layer(null)

func _verify_pickup_save(t: Node, boot: AppRoot) -> void:
	var quest := QuestDefinition.new()
	quest.id = &"test_pickup_save"
	var obj := QuestObjectiveDefinition.new()
	obj.target_id = &"berry"
	quest.objectives = [obj]
	ContentRegistry._definitions[quest.id] = quest
	GameSession.start_quest(quest.id)
	var actor := NetworkManager.authoritative_actor(1)
	var manager := boot.world_layer.get_child(0).get_node("LootSpawnManager") as LootSpawnManager
	var bag := actor.player_state().inventory
	var before := bag.count(&"berry")
	var entity := manager.spawn_loot(ItemStack.new(&"berry", 1), actor.global_position)
	var path := "user://event_pickup_save.json"
	var snapshots := []
	var capture := func() -> void:
		snapshots.append([bag.count(&"berry"), GameSession.get_shared_quest_states()[quest.id].completed, SaveManager.save_game(path)])
	bag.changed.connect(capture, CONNECT_ONE_SHOT)
	t.assert_true(manager.server_try_pickup(1, entity).success, "settlement field pickup succeeds")
	t.assert_equal(snapshots, [[before + 1, true, true]], "bag observer saves only after collection progress commits")
	t.assert_true(SaveManager.load_game(path) and GameSession.get_shared_quest_states()[quest.id].completed, "synchronously saved pickup progress restores")
	t.assert_equal(GameSession.get_local_player().inventory.count(&"berry"), before + 1, "synchronously saved item restores exactly once")
	GameSession.start_new_game()
	ContentRegistry._definitions.erase(quest.id)

func _interact(t: Node, boot: AppRoot, id: StringName) -> void:
	var target := boot.world_layer.get_child(0).get_node_or_null(NodePath(String(id))) as InteractionTarget
	await _press_target(t, target)

func _press_target(t: Node, target: InteractionTarget) -> void:
	var actor := NetworkManager.authoritative_actor(1)
	t.assert_true(target != null and actor != null, "journey has actor and interaction target")
	if target == null or actor == null:
		return
	actor.global_position = target.global_position
	actor.velocity = Vector2.ZERO
	for frame in 3:
		await t.get_tree().physics_frame
	t.assert_equal(actor.interaction.current_target, target, "actual physics selected %s" % target.interaction_id)
	var input := InputMap.action_get_events(&"interact")[0] as InputEventKey
	await WindowInput.key(t, input.physical_keycode)

func _check_death_sources(t: Node, region: Node, actor: PlayerActor) -> void:
	var manager := region.get_node("EnemySpawnManager") as EnemySpawnManager
	var session := GameSession.adventure.active_session
	var before: int = session.enemy_kills.get(&"sewer_beetle", 0)
	var kills: Array[GameplayEvent] = []
	var first := manager.get_enemy(manager.spawn_enemy(&"sewer_beetle", Vector2(520, 395)))
	var environment := manager.get_enemy(manager.spawn_enemy(&"sewer_beetle", Vector2(590, 395)))
	var capture := func(event: GameplayEvent) -> void:
		if event.type == QuestObjectiveDefinition.ObjectiveType.KILL_ENEMY:
			kills.append(event)
			first.drop_loot_and_remove() # Reentrant death callback inside the first report.
	GameSession.subscribe_gameplay_events(capture)
	first.health.receive_damage(DamageContext.new(9999.0, &"physical", actor, &"player", Vector2.ZERO))
	environment.health.receive_periodic_damage(9999.0)
	for frame in 120:
		if not is_instance_valid(first) and not is_instance_valid(environment):
			break
		await t.get_tree().physics_frame
	GameSession.unsubscribe_gameplay_events(capture)
	t.assert_equal(session.enemy_kills.get(&"sewer_beetle", 0), before + 2, "each real death counts once in expedition including environment")
	t.assert_true(kills.size() == 1 and kills[0].actor_player_id == GameSession.get_local_player_id(), "no event for environment or reentrant death callback")

func _verify_next_field(t: Node, boot: AppRoot) -> void:
	await _interact(t, boot, &"sewer_gate")
	var region: Node = boot.world_layer.get_child(0)
	var loot := GameSession.adventure.active_session.unsecured_loot
	var facts: Array[int] = []
	GameSession.subscribe_gameplay_events(func(e: GameplayEvent) -> void:
		if e.type == QuestObjectiveDefinition.ObjectiveType.COLLECT_ITEM:
			facts.append(e.amount)
	)
	var actor := NetworkManager.authoritative_actor(1)
	var target := region.get_node("scrap_cache_a") as InteractionTarget
	t.assert_true(not region._try_gather(1, target.interaction_id), "out of range gather rejected")
	t.assert_true(not region._try_gather(9876, target.interaction_id), "absent world participant rejected")
	loot.initialize([], 0)
	await _press_target(t, target)
	t.assert_true(target.enabled and facts.is_empty(), "zero capacity keeps marker available and publishes nothing")
	var max_stack := ContentRegistry.get_item(&"rusty_scrap").max_stack
	loot.initialize([ItemStack.new(&"rusty_scrap", max_stack - 1)], 1)
	var runtime := GameSession.get_player_runtime(actor.peer_id)
	runtime.life_phase = PlayerRuntimeState.LifePhase.DEAD
	t.assert_true(not region._try_gather(actor.peer_id, target.interaction_id), "dead participant rejected")
	runtime.life_phase = PlayerRuntimeState.LifePhase.ALIVE
	await _press_target(t, target)
	t.assert_equal(facts, [1], "fresh field instance reports partially accepted amount exactly once")
	t.assert_equal(loot.count(&"rusty_scrap"), max_stack, "positive partial grant fills final slot")
	t.assert_true(not region._try_gather(1, &"scrap_cache_a"), "consumed partial node stays consumed")
	await _check_death_sources(t, region, actor)
	NetworkManager.request_return_to_settlement(AdventureSession.Result.NORMAL_ESCAPE)
