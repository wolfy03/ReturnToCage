extends RefCounted
## STEP 5-2 (was the STEP 3-2 isolation check): the shipped session runs the
## extended quest rules. Start policy, reports, expected runs, run history and
## unlock rewards apply on the real GameSession path; Save v6 and protocol v21
## carry every state they produce, while the v5-shaped flat export still
## refuses what v5 cannot hold.

const F := preload("res://tests/fixtures/quest_achievement_fixtures.gd")
const T := QuestObjectiveDefinition.ObjectiveType

func run(t: Node) -> void:
	var before := ContentRegistry.all_definitions()
	NetworkManager.leave_game()
	GameSession.start_new_game()
	t.assert_true(GameSession._quest_system.extended_rules, "GameSession builds the quest system with extended rules")
	var owner := GameSession.get_local_player_id()

	var offered := F.simple_quest(&"test_shipped_offered")
	offered.start_policy = QuestDefinition.StartPolicy.NPC
	offered.offer_npc_id = &"milo"
	ContentRegistry._definitions[offered.id] = offered
	t.assert_true(not GameSession.start_quest(offered.id), "an NPC-offered quest cannot start without its conversation")

	var quest := F.simple_quest(&"test_shipped_repeat")
	quest.repeatable = true
	quest.report_required = true
	quest.report_npc_id = &"milo"
	quest.unlock_flags = [&"field_route_unlocked"]
	ContentRegistry._definitions[quest.id] = quest
	t.assert_true(GameSession.start_quest(quest.id), "an explicitly started quest starts from the facade")
	GameSession.report_quest_event(T.COLLECT_ITEM, &"berry", 1)
	var state: QuestState = GameSession.get_shared_quest_states()[quest.id]
	t.assert_equal([state.completed, state.reported], [true, false], "completion waits for the report")
	t.assert_true(not GameSession.claim_quest_reward(quest.id), "an unreported run cannot be claimed")
	t.assert_true(GameSession.progression.v5_unrepresentable_quests().has(String(quest.id)), "a pending report is beyond v5")
	var pending := GameSession.make_quest_snapshot(quest.id)
	t.assert_true(pending != null and pending.record.completed and not pending.record.reported,
		"the protocol v21 snapshot carries the pending report")
	t.assert_true(SaveManager.can_save().success, "Save v6 accepts the pending report")
	var reported := GameSession._quest_system.report_quest(quest.id, owner, QuestInteractionContext.new(&"milo", owner), state.run_id)
	t.assert_true(reported.success and state.reported, "the report to Milo is recorded")
	var flags_before := GameSession.progression.unlocked_flags.duplicate()
	t.assert_true(GameSession.claim_quest_reward(quest.id), "the reported run is claimed for its current run")
	t.assert_true(GameSession.progression.unlocked_flags.has(&"field_route_unlocked") and not flags_before.has(&"field_route_unlocked"),
		"the claim grants the quest's unlock flag")
	t.assert_true(SharedProgressionSnapshot._known_flags(ContentRegistry).has(&"field_route_unlocked"),
		"quest unlock flags are a known source for shared progression replication")
	t.assert_true(GameSession.start_quest(quest.id), "the repeatable quest starts its next run")
	t.assert_equal([state.run_id, state.completion_count, state.claimed_count], [2, 1, 1], "the next run keeps the history")
	var envelope := GameSession.export_persistent_state()
	envelope["format_version"] = SaveManager.CURRENT_VERSION
	var staged := GameSession.prepare_persistent_restore(envelope)
	t.assert_true(staged.fatal_error.is_empty(), "the run history stages as Save v6")
	t.assert_true(GameSession.export_state().is_empty(), "the v5-shaped flat export still refuses")
	var snapshot := QuestStateSnapshot.from_payload(QuestStateSnapshot.from_state(quest, state, &"", 1).to_payload(), ContentRegistry)
	t.assert_true(snapshot.error_message.is_empty() and [snapshot.record.run_id, snapshot.record.completion_count, snapshot.record.claimed_count] == [2, 1, 1],
		"the protocol v21 snapshot round-trips the run history")

	var personal := F.simple_quest(&"test_shipped_personal", QuestDefinition.Scope.PERSONAL)
	personal.report_required = true
	personal.report_npc_id = &"milo"
	ContentRegistry._definitions[personal.id] = personal
	t.assert_true(GameSession.start_quest(personal.id, owner), "a personal quest starts")
	GameSession.report_quest_event(T.COLLECT_ITEM, &"berry", 1)
	t.assert_true(GameSession.progression.v5_unrepresentable_quests().has("%s/%s" % [owner, personal.id]),
		"an unreported PERSONAL run is reported per owner")
	t.assert_true(SaveManager.can_save().success, "an unreported PERSONAL run is saved by Save v6")

	for id in [offered.id, quest.id, personal.id]:
		ContentRegistry._definitions.erase(id)
	GameSession.start_new_game()
	t.assert_true(SaveManager.can_save().success, "a new game is saveable again")
	t.assert_equal(ContentRegistry.all_definitions(), before, "temporary quests removed")
