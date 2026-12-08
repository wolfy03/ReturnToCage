extends RefCounted

func run(t: Node) -> void:
	GameSession.start_new_game()
	_test_dispatch(t)
	var types := QuestObjectiveDefinition.ObjectiveType
	t.assert_equal([types.COLLECT_ITEM, types.KILL_ENEMY, types.DISCOVER_POINT, types.UPGRADE_FACILITY, types.TALK_TO_NPC], [0, 1, 2, 3, 4], "shipped objective enum values")
	var quest := QuestDefinition.new()
	quest.id = &"test_event_contract"
	quest.scope = QuestDefinition.Scope.WORLD
	quest.repeatable = true
	quest.reward_item_ids = [&"berry"]
	quest.reward_amounts = [1]
	var scrap := QuestObjectiveDefinition.new()
	scrap.objective_id = &"collect_scrap"
	scrap.target_id = &"rusty_scrap"
	scrap.required_amount = 3
	var kill := QuestObjectiveDefinition.new()
	kill.objective_id = &"kill_beetles"
	kill.type = QuestObjectiveDefinition.ObjectiveType.KILL_ENEMY
	kill.target_id = &"sewer_beetle"
	kill.required_amount = 5
	var scrap_again := scrap.duplicate() as QuestObjectiveDefinition
	scrap_again.objective_id = &"collect_scrap_again"
	quest.objectives = [scrap, scrap_again, kill]
	ContentRegistry._definitions[quest.id] = quest
	var owner := GameSession.get_local_player_id()
	GameSession.report_gameplay_event(GameplayEvent.collect_item(owner, scrap.target_id, 1))
	t.assert_true(not GameSession.start_quest(&"absent_quest"), "unknown quest rejected")
	t.assert_true(GameSession.start_quest(quest.id), "WORLD repeatable starts")
	var late := quest.duplicate() as QuestDefinition
	late.id = &"_test_late_personal"
	late.scope = QuestDefinition.Scope.PERSONAL
	ContentRegistry._definitions[late.id] = late
	var state: QuestState = GameSession.get_shared_quest_states()[quest.id]
	state.changed.connect(func() -> void: GameSession.start_quest(late.id), CONNECT_ONE_SHOT)
	t.assert_equal(state.progress[0], 0, "prior event does not advance new quest")
	t.assert_true(not GameSession.start_quest(quest.id), "active repeatable rejects reacceptance")
	var counts := [0, 0]
	var changed := func() -> void: counts[0] += 1
	var facade := func(id: StringName, _scope: int, _owner: StringName, _rev: int) -> void:
		if id == quest.id:
			counts[1] += 1
	state.changed.connect(changed)
	GameSession.quest_state_changed.connect(facade)
	GameSession.report_gameplay_event(GameplayEvent.collect_item(owner, scrap.target_id, 3))
	t.assert_equal(counts, [1, 1], "two matching objectives emit one change")
	t.assert_equal(GameSession.get_local_personal_quest_states()[late.id].progress[0], 0, "a personal quest started from a shared signal misses its triggering fact")
	var received: Array[int] = []
	# Originals only: since STEP 5-2 the shipped extended rules also deliver one
	# derived COMPLETE_QUEST per completed run, checked separately below.
	var derived: Array[int] = []
	var observe := func(event: GameplayEvent) -> void:
		if event.derived:
			derived.append(event.type)
		else:
			received.append(event.source_id)
	GameSession.subscribe_gameplay_events(observe)
	var revision := GameSession.progression.quest_revision(quest.id)
	GameSession.report_gameplay_event(GameplayEvent.collect_item(owner, scrap.target_id, 1))
	for index in 127:
		GameSession.report_gameplay_event(GameplayEvent.collect_item(owner, scrap.target_id, 1))
	t.assert_equal(counts, [1, 1], "128 saturated facts emit neither state nor facade changes")
	t.assert_equal(GameSession.progression.quest_revision(quest.id), revision, "a saturated objective produces no snapshot revision")
	t.assert_equal(received.size(), 128, "saturated quest still delivers all actual sources")
	t.assert_equal(Array(state.progress), [3, 3, 0], "unrelated kill objective remains unchanged")
	state.changed.disconnect(changed)
	GameSession.quest_state_changed.disconnect(facade)
	GameSession.report_quest_event(types.KILL_ENEMY, kill.target_id, 5)
	t.assert_true(state.completed and not GameSession.start_quest(quest.id), "completed unclaimed repeatable rejects reacceptance")
	var stock := GameSession.settlement.storage.count(&"berry")
	GameSession.report_gameplay_event(GameplayEvent.collect_item(owner, scrap.target_id, 1))
	t.assert_true(GameSession.claim_quest_reward(quest.id) and GameSession.start_quest(quest.id), "claimed repeatable reopens")
	t.assert_equal(GameSession.settlement.storage.count(&"berry"), stock + 1, "WORLD reward commits once to shared storage")
	t.assert_equal(Array(GameSession.get_shared_quest_states()[quest.id].progress), [0, 0, 0], "next run starts empty")
	t.assert_true(not GameSession.claim_quest_reward(quest.id), "next run cannot claim before recompletion")
	t.assert_equal(received.size(), 130, "completed quest still delivers facts and reward creates none")
	t.assert_true(derived.size() >= 1 and derived.all(func(type: int) -> bool: return type == types.COMPLETE_QUEST),
		"the only derived facts are completions: %s" % [derived])
	GameSession.unsubscribe_gameplay_events(observe)
	ContentRegistry._definitions.erase(quest.id)
	ContentRegistry._definitions.erase(late.id)
	GameSession.start_new_game()

func _test_dispatch(t: Node) -> void:
	var owner := GameSession.get_local_player_id()
	var first := GameplayEvent.collect_item(owner, &"berry", 2)
	var nested := GameplayEvent.collect_item(owner, &"berry", 3)
	var amounts: Array[int] = []
	var sources: Array[int] = []
	var mutate := func(event: GameplayEvent) -> void:
		if event.source_id == first.source_id:
			GameSession.report_gameplay_event(first)
			GameSession.report_gameplay_event(event)
			GameSession.report_gameplay_event(nested)
		event.amount = 99
	var record := func(event: GameplayEvent) -> void:
		amounts.append(event.amount)
		sources.append(event.source_id)
	GameSession.subscribe_gameplay_events(mutate)
	GameSession.subscribe_gameplay_events(record)
	GameSession.subscribe_gameplay_events(record)
	GameSession.report_gameplay_event(first)
	GameSession.report_gameplay_event(first)
	t.assert_equal(amounts, [2, 3], "two consumers see independent copies and nested sources drain in order")
	t.assert_equal(sources, [first.source_id, nested.source_id], "one receipt per committed execution, even without active quests")
	for bad in [null, GameplayEvent.collect_item(owner, &"berry", 0), GameplayEvent.collect_item(owner, &"berry", -1),
			GameplayEvent.collect_item(owner, &"berry", 0x80000000), GameplayEvent.collect_item(owner, &"", 1),
			GameplayEvent.collect_item(owner, &"workbench", 1), GameplayEvent.collect_item(&"unknown", &"berry", 1),
			GameplayEvent.collect_item(&"", &"berry", 1), GameplayEvent.kill_enemy(&"", &"sewer_beetle"),
			GameplayEvent.new(99 as QuestObjectiveDefinition.ObjectiveType, owner, &"berry")]:
		GameSession.report_gameplay_event(bad)
	t.assert_equal(amounts.size(), 2, "invalid events never reach an additional consumer")
	GameSession.report_quest_event(QuestObjectiveDefinition.ObjectiveType.DISCOVER_POINT, &"sewer_ladder", 1, &"")
	t.assert_equal(amounts.size(), 3, "ownerless discovery remains a shared fact")
	var old := GameplayEvent.collect_item(owner, &"berry", 1)
	var remote_id := &"player_19e9203d4aac4dfeaa00657da46cdd59"
	t.assert_true(GameSession.attach_player(123, remote_id) != null, "attach an authoritative player for world revision coverage")
	var moved := GameplayEvent.collect_item(remote_id, &"berry", 1)
	var transition := GameSession.move_player_to_world(
		123, PlayerWorldState.WorldKind.ADVENTURE, &"adventure:sewer_region", &"sewer_region", &"sewer_entrance"
	)
	t.assert_true(transition.success, "move the authoritative player before delivering the old world result")
	GameSession.report_gameplay_event(moved)
	t.assert_equal(amounts.size(), 3, "old authoritative world revision cannot create a new source")
	var detached := GameplayEvent.collect_item(remote_id, &"berry", 1)
	GameSession.detach_player(123)
	t.assert_true(GameSession.attach_player(124, remote_id) != null, "reattach the same stable identity on a different peer")
	GameSession.report_gameplay_event(detached)
	t.assert_equal(amounts.size(), 3, "delayed source from an old attachment rejected")
	GameSession.start_new_game()
	GameSession.report_gameplay_event(old)
	GameSession.report_gameplay_event(GameplayEvent.collect_item(owner, &"berry", 1))
	t.assert_equal(amounts.size(), 3, "reset removes subscriptions")
	for index in 32:
		GameSession.subscribe_gameplay_events(record)
		GameSession.unsubscribe_gameplay_events(record)
		GameSession.start_new_game()
	GameSession.subscribe_gameplay_events(record)
	GameSession.report_gameplay_event(old)
	for index in 256:
		GameSession.report_gameplay_event(GameplayEvent.collect_item(owner, &"berry", 1))
	t.assert_equal(amounts.size(), 259, "new epoch accepts 256 distinct sources and rejects retired source")
	t.assert_true(not GameSession.has_pending_gameplay_events(), "dispatch retains no queued event after synchronous delivery")
	var once := GameplayEvent.collect_item(owner, &"berry", 1)
	var reference: WeakRef = weakref(once)
	GameSession.report_gameplay_event(once)
	once = null
	t.assert_true(reference.get_ref() == null, "source has no retained deduplication reference after dispatch")
	GameSession.unsubscribe_gameplay_events(record)
