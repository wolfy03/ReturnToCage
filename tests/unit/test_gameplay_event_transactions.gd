extends RefCounted

class TestState:
	extends RefCounted
	var collected := {}
	var killed := {}
	var count := 0
	var last_source := 0

	func apply(event: GameplayEvent) -> void:
		var totals := collected if event.type == QuestObjectiveDefinition.ObjectiveType.COLLECT_ITEM else killed
		totals[event.actor_player_id] = totals.get(event.actor_player_id, 0) + event.amount
		count += 1
		last_source = event.source_id

func run(t: Node) -> void:
	_test_save_and_reward(t)
	_test_reentrant_facility(t)
	_test_subscriptions(t)
	_test_feedback_fifo(t)

func _test_save_and_reward(t: Node) -> void:
	GameSession.start_new_game()
	var parent := _quest(&"test_event_transaction")
	var child := _quest(&"test_event_followup")
	parent.follow_up_quest_ids = [child.id]
	parent.reward_item_ids = [&"berry"]
	parent.reward_amounts = [1]
	ContentRegistry._definitions[parent.id] = parent
	ContentRegistry._definitions[child.id] = child
	GameSession.start_quest(parent.id)
	var state: QuestState = GameSession.get_shared_quest_states()[parent.id]
	var owner := GameSession.get_local_player_id()
	var statistics := TestState.new()
	var observations: Array = []
	var blocked: Array = []
	var lifecycle: Array = []
	var path := "user://event_followup_transaction.json"
	# Since STEP 5-2 the shipped extended rules derive COMPLETE_QUEST from the
	# completing fact. It is collected apart; the transaction checks below are
	# about the original fact.
	var derived_facts: Array[int] = []
	var apply := func(event: GameplayEvent) -> void:
		if event.derived:
			derived_facts.append(event.type)
			return
		blocked.append([GameSession._gameplay_events.phase, GameSession.has_pending_gameplay_events(),
			state.completed, statistics.count, SaveManager.can_save().success,
			SaveManager.save_game("user://partial_event.json"), GameSession.export_persistent_state().is_empty()])
		lifecycle.append([GameSession.start_new_game(), SaveManager.load_game(path)])
		statistics.apply(event)
	t.assert_true(GameSession.register_gameplay_state_consumer(apply), "register the canonical test consumer")
	var inspect := func(label: String) -> void:
		observations.append([label, GameSession._gameplay_events.phase, GameSession.has_pending_gameplay_events(),
			state.completed, statistics.collected.get(owner, 0), SaveManager.can_save().success])
		lifecycle.append([GameSession.start_new_game(), SaveManager.load_game(path)])
	var legacy := func(id: StringName) -> void:
		if id == parent.id:
			inspect.call("quest_changed")
	var scoped := func(id: StringName, _scope: int, _owner: StringName, _revision: int) -> void:
		if id == parent.id:
			inspect.call("quest_state_changed")
	var observe := func(event: GameplayEvent) -> void:
		if not event.derived:
			inspect.call("observer")
	state.changed.connect(inspect.bind("model"), CONNECT_ONE_SHOT)
	GameSession.quest_changed.connect(legacy)
	GameSession.quest_state_changed.connect(scoped)
	GameSession.subscribe_gameplay_events(observe)
	var fact := GameplayEvent.collect_item(owner, &"berry", 1)
	var generation := GameSession.gameplay_event_generation
	GameSession.report_gameplay_event(fact)
	GameSession.quest_changed.disconnect(legacy)
	GameSession.quest_state_changed.disconnect(scoped)
	GameSession.unsubscribe_gameplay_events(observe)
	var publishing := GameplayEventDispatch.Phase.PUBLISHING
	t.assert_equal(blocked, [[GameplayEventDispatch.Phase.APPLYING, false, true, 0, false, false, true]],
		"the last fact is in flight and both save and direct export reject partial state")
	# The original's observers run while its derived COMPLETE_QUEST is still
	# queued, so saving waits until that fact is applied too (STEP 3-4 contract).
	t.assert_equal(observations, [
		["model", publishing, true, true, 1, false],
		["quest_changed", publishing, true, true, 1, false],
		["quest_state_changed", publishing, true, true, 1, false],
		["observer", GameplayEventDispatch.Phase.OBSERVING, true, true, 1, false],
	], "quest signals and the observer see both canonical writes; saving waits for the queued derived fact")
	t.assert_equal(lifecycle, [[false, false], [false, false], [false, false], [false, false], [false, false]],
		"reset and load reject mutation, both quest signal paths, and observer reentry")
	t.assert_equal(GameSession.gameplay_event_generation, generation, "reentrant replacement preserves the live generation")
	t.assert_equal(statistics.last_source, fact.source_id, "state consumer tracks the applied source")
	t.assert_equal(derived_facts, [QuestObjectiveDefinition.ObjectiveType.COMPLETE_QUEST] as Array[int],
		"the completion derives exactly one COMPLETE_QUEST behind the original")
	t.assert_true(SaveManager.save_game("user://committed_event.json"), "normal save works after the event")
	var storage_results: Array = []
	var capture := func() -> void:
		storage_results.append([state.reward_claimed, GameSession.get_shared_quest_states().has(child.id), SaveManager.save_game(path)])
	GameSession.storage_changed.connect(capture, CONNECT_ONE_SHOT)
	t.assert_true(GameSession.claim_quest_reward(parent.id), "the quest pays its reward")
	t.assert_equal(storage_results, [[true, true, true]], "storage observer saves the committed child and reward together")
	var prior_dispatch: WeakRef = weakref(GameSession._gameplay_events)
	var prior_quest_service: WeakRef = weakref(GameSession._quest_system)
	t.assert_true(SaveManager.load_game(path), "load the synchronous reward save")
	t.assert_true(GameSession.get_shared_quest_states().has(child.id), "follow-up survives the synchronous save round trip")
	t.assert_true(not GameSession.claim_quest_reward(parent.id), "the restored parent cannot pay twice")
	t.assert_equal(statistics.count, 1, "reward settlement and load emit no gameplay event")
	t.assert_true(prior_dispatch.get_ref() == null and prior_quest_service.get_ref() == null,
		"load releases both old services after installing the detached state")
	t.assert_true(GameSession._quest_system.progression == GameSession.progression, "restored service owns the restored model")
	GameSession.report_gameplay_event(GameplayEvent.kill_enemy(GameSession.get_local_player_id(), &"sewer_beetle"))
	t.assert_equal(statistics.count, 1, "old state consumer cannot retain or mutate restored state")
	GameSession.start_new_game()
	ContentRegistry._definitions.erase(parent.id)
	ContentRegistry._definitions.erase(child.id)

func _test_reentrant_facility(t: Node) -> void:
	var facility := FacilityDefinition.new()
	facility.id = &"test_event_facility"
	facility.max_level = 2
	for level in [1, 2]:
		var definition := FacilityLevelDefinition.new()
		definition.level = level
		definition.cost_item_ids = [&"berry"]
		definition.cost_amounts = [1]
		facility.levels.append(definition)
	ContentRegistry._definitions[facility.id] = facility
	GameSession.settlement.storage.add_granted_item(&"berry", 2)
	var owner := GameSession.get_local_player_id()
	var applied: Array[int] = []
	var callbacks: Array = []
	var nested: Array[bool] = []
	t.assert_true(GameSession.register_gameplay_state_consumer(func(event: GameplayEvent) -> void:
		if event.target_id == facility.id:
			applied.append(GameSession.settlement.facility_levels[facility.id])
	), "register facility consumer")
	var inspect := func(label: String, level: int) -> void:
		callbacks.append([label, level, applied.duplicate(), SaveManager.can_save().success])
	var facility_changed := func(id: StringName, level: int) -> void:
		if id == facility.id:
			inspect.call("facility", level)
	var storage_changed := func() -> void: inspect.call("storage", GameSession.settlement.facility_levels[facility.id])
	GameSession.facility_changed.connect(facility_changed)
	GameSession.storage_changed.connect(storage_changed)
	GameSession.subscribe_gameplay_events(func(event: GameplayEvent) -> void:
		if event.target_id == facility.id and applied == [1]:
			nested.append(GameSession.upgrade_facility(facility.id))
			nested.append(GameSession.has_pending_gameplay_events())
			nested.append(GameSession.start_new_game())
			nested.append(SaveManager.can_save().success)
	)
	t.assert_true(GameSession.upgrade_facility(facility.id), "the first real upgrade succeeds")
	t.assert_equal(nested, [true, true, false, false], "a queued committed fact blocks reset and save")
	t.assert_true(not GameSession.upgrade_facility(facility.id), "max level cannot generate another success")
	t.assert_equal(applied, [1, 2], "two real consecutive upgrades each deliver once")
	t.assert_true(callbacks.all(func(entry: Array) -> bool: return entry[2].has(entry[1]) and entry[3]),
		"storage and facility observers only see committed effects with a safe save boundary")
	t.assert_equal(GameSession.settlement.storage.count(&"berry"), 0, "both upgrade costs are paid once")
	GameSession.facility_changed.disconnect(facility_changed)
	GameSession.storage_changed.disconnect(storage_changed)
	GameSession.start_new_game()
	ContentRegistry._definitions.erase(facility.id)

func _test_subscriptions(t: Node) -> void:
	var owner := GameSession.get_local_player_id()
	var seen: Array[String] = []
	var snapshots := []
	var expected := []
	var statistics := TestState.new()
	t.assert_true(GameSession.register_gameplay_state_consumer(statistics.apply), "state consumer subscribes without an active quest")
	t.assert_true(not GameSession.register_gameplay_state_consumer(statistics.apply), "state consumer registration is unique")
	var slots: Dictionary[String, Callable] = {}
	slots["next"] = func(event: GameplayEvent) -> void:
		seen.append("next:%d" % event.amount)
		snapshots.append(_context(event))
	slots["moved"] = func(event: GameplayEvent) -> void: seen.append("moved:%d" % event.amount)
	var drop := Node.new()
	slots["freed"] = drop.set_name.bind("wrong")
	slots["first"] = func(event: GameplayEvent) -> void:
		seen.append("first:%d" % event.amount)
		GameSession.unsubscribe_gameplay_events(slots["first"])
		GameSession.unsubscribe_gameplay_events(slots["moved"])
		GameSession.subscribe_gameplay_events(slots["moved"])
		GameSession.subscribe_gameplay_events(slots["next"])
		drop.free()
		var next := GameplayEvent.collect_item(owner, &"berry", 2)
		expected.append(_context(next))
		GameSession.report_gameplay_event(next)
		next.amount = 999
		next.source_id = -2
		next.actor_player_id = &"not_an_owner"
		next.target_id = &"workbench"
		next.type = QuestObjectiveDefinition.ObjectiveType.UPGRADE_FACILITY
		next.generation = -3
		next.attachment_id = -4
		next.world_revision = -5
		event.amount = 888
	for key in ["first", "moved", "freed"]:
		GameSession.subscribe_gameplay_events(slots[key])
	GameSession.subscribe_gameplay_events(slots["first"])
	GameSession.report_gameplay_event(GameplayEvent.collect_item(owner, &"berry", 1))
	t.assert_equal(seen, ["first:1", "moved:2", "next:2"], "unsubscribe, replace, free and subscribe take effect without duplicate or mutated delivery")
	t.assert_equal(snapshots, expected, "approved queued context stays identical after all original fields are mutated")
	GameSession.report_gameplay_event(GameplayEvent.kill_enemy(owner, &"sewer_beetle"))
	t.assert_equal([statistics.count, statistics.collected, statistics.killed], [3, {owner: 3}, {owner: 1}],
		"the independent state consumer receives collection and kill facts even without quests")
	var generation := GameSession.gameplay_event_generation
	var rejoined := &"player_a5995964eb8a4c58bf13cf82b04b16b0"
	GameSession.attach_player(42, rejoined)
	GameSession.detach_player(42)
	GameSession.attach_player(43, rejoined)
	GameSession.report_gameplay_event(GameplayEvent.kill_enemy(rejoined, &"sewer_beetle"))
	t.assert_equal(GameSession.gameplay_event_generation, generation, "reconnect preserves the service generation")
	t.assert_equal(statistics.killed, {owner: 1, rejoined: 1}, "persistent owners retain separate totals across attachment changes")
	GameSession.start_new_game()
	slots.clear() # The self-unsubscribe callback captures the dictionary.

func _context(event: GameplayEvent) -> Array:
	return [event.type, event.actor_player_id, event.target_id, event.amount,
		event.source_id, event.generation, event.attachment_id, event.world_revision]

func _test_feedback_fifo(t: Node) -> void:
	var amounts: Array[int] = []
	for parity in [0, 1]:
		GameSession.subscribe_gameplay_events(func(event: GameplayEvent) -> void:
			if event.amount % 2 != parity:
				return
			amounts.append(event.amount)
			if event.amount < 8:
				GameSession.report_gameplay_event(GameplayEvent.collect_item(event.actor_player_id, &"berry", event.amount + 1))
		)
	GameSession.report_gameplay_event(GameplayEvent.collect_item(GameSession.get_local_player_id(), &"berry", 1))
	t.assert_equal(amounts, [1, 2, 3, 4, 5, 6, 7, 8], "mutual observer feedback drains iteratively in the original FIFO order")
	t.assert_true(not GameSession.has_pending_gameplay_events() and GameSession.can_replace_gameplay_state(),
		"the valid finite feedback leaves no pending facts and returns idle")
	GameSession.start_new_game()

func _quest(id: StringName) -> QuestDefinition:
	var definition := QuestDefinition.new()
	definition.id = id
	var objective := QuestObjectiveDefinition.new()
	objective.objective_id = &"collect_berry"
	objective.target_id = &"berry"
	definition.objectives = [objective]
	return definition
