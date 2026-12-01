extends RefCounted

func run(t: Node) -> void:
	GameSession.start_new_game()
	var types := QuestObjectiveDefinition.ObjectiveType
	t.assert_equal([types.COLLECT_ITEM, types.KILL_ENEMY, types.DISCOVER_POINT, types.UPGRADE_FACILITY, types.TALK_TO_NPC], [0, 1, 2, 3, 4], "shipped objective enum values")
	var quest := QuestDefinition.new()
	quest.id = &"test_event_contract"
	quest.scope = QuestDefinition.Scope.WORLD
	quest.repeatable = true
	var scrap := QuestObjectiveDefinition.new()
	scrap.target_id = &"rusty_scrap"
	scrap.required_amount = 3
	var kill := QuestObjectiveDefinition.new()
	kill.type = QuestObjectiveDefinition.ObjectiveType.KILL_ENEMY
	kill.target_id = &"sewer_beetle"
	kill.required_amount = 5
	quest.objectives = [scrap, scrap.duplicate() as QuestObjectiveDefinition, kill]
	ContentRegistry._definitions[quest.id] = quest
	var owner := GameSession.get_local_player_id()
	GameSession.report_gameplay_event(GameplayEvent.collect_item(owner, scrap.target_id, 1))
	t.assert_true(not GameSession.start_quest(&"absent_quest"), "unknown quest rejected")
	t.assert_true(GameSession.start_quest(quest.id), "WORLD repeatable starts")
	var state: QuestState = GameSession.get_shared_quest_states()[quest.id]
	t.assert_equal(state.progress[0], 0, "prior event does not advance new quest")
	t.assert_true(not GameSession.start_quest(quest.id), "active repeatable rejects reacceptance")
	var counts := [0, 0]
	var changed := func() -> void: counts[0] += 1
	var facade := func(_id: StringName, _scope: int, _owner: StringName, _rev: int) -> void: counts[1] += 1
	state.changed.connect(changed)
	GameSession.quest_state_changed.connect(facade)
	GameSession.report_gameplay_event(GameplayEvent.collect_item(owner, scrap.target_id, 3))
	t.assert_equal(counts, [1, 1], "two matching objectives emit one change")
	var revision := GameSession.progression.quest_revision(quest.id)
	GameSession.report_gameplay_event(GameplayEvent.collect_item(owner, scrap.target_id, 1))
	t.assert_equal(counts, [1, 1], "a saturated objective emits neither state nor facade change")
	t.assert_equal(GameSession.progression.quest_revision(quest.id), revision, "a saturated objective produces no snapshot revision")
	t.assert_equal(Array(state.progress), [3, 3, 0], "unrelated kill objective remains unchanged")
	state.changed.disconnect(changed)
	GameSession.quest_state_changed.disconnect(facade)
	GameSession.report_quest_event(types.KILL_ENEMY, kill.target_id, 5)
	t.assert_true(state.completed and not GameSession.start_quest(quest.id), "completed unclaimed repeatable rejects reacceptance")
	t.assert_true(GameSession.claim_quest_reward(quest.id) and GameSession.start_quest(quest.id), "claimed repeatable reopens")
	t.assert_equal(Array(GameSession.get_shared_quest_states()[quest.id].progress), [0, 0, 0], "next run starts empty")
	t.assert_true(not GameSession.claim_quest_reward(quest.id), "next run cannot claim before recompletion")
	ContentRegistry._definitions.erase(quest.id)
	GameSession.start_new_game()
