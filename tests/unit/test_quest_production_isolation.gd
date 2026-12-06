extends RefCounted
## STEP 3-2: the shipped play path keeps legacy quest rules, and state that Save
## v5 / protocol v20 cannot hold is refused instead of being written partially.

const F := preload("res://tests/fixtures/quest_achievement_fixtures.gd")
const T := QuestObjectiveDefinition.ObjectiveType

func run(t: Node) -> void:
	GameSession.start_new_game()
	t.assert_true(not GameSession._quest_system.extended_rules, "GameSession builds the quest system with legacy rules")
	var quest := F.simple_quest(&"test_isolated_repeat")
	quest.repeatable = true
	quest.start_policy = QuestDefinition.StartPolicy.NPC
	quest.offer_npc_id = &"milo"
	quest.report_required = true
	quest.report_npc_id = &"milo"
	quest.unlock_flags = [&"field_route_unlocked"]
	ContentRegistry._definitions[quest.id] = quest
	var flags_before := GameSession.progression.unlocked_flags.duplicate()

	t.assert_true(GameSession.start_quest(quest.id), "legacy path ignores the NPC start policy")
	GameSession.report_quest_event(T.COLLECT_ITEM, &"berry", 1)
	var state: QuestState = GameSession.get_shared_quest_states()[quest.id]
	t.assert_equal([state.completed, state.reported], [true, true], "legacy completion needs no report")
	t.assert_true(GameSession.claim_quest_reward(quest.id), "legacy claim needs no report or expected run")
	t.assert_equal(GameSession.progression.unlocked_flags, flags_before, "legacy claim grants no extended unlocks")
	t.assert_true(GameSession.start_quest(quest.id), "legacy repeat restart")
	t.assert_equal([state.run_id, state.completion_count, state.claimed_count], [1, 0, 0], "legacy restart keeps a v5-sized history")
	t.assert_true(GameSession.progression.v5_unrepresentable_quests().is_empty(), "nothing on the shipped path exceeds Save v5")
	t.assert_true(SaveManager.can_save().success, "settlement save stays available")
	t.assert_true(not GameSession.export_persistent_state().is_empty(), "persistent export is written")
	t.assert_true(GameSession.make_quest_snapshot(quest.id) != null, "v20 snapshot is produced")

	# State only the extended rules can create is never cut down to v5. Save v6
	# (STEP 4) holds it; the v5-shaped export and the v20 snapshot still refuse.
	state.run_id = 2
	state.completion_count = 1
	state.claimed_count = 1
	t.assert_true(SaveManager.can_save().success, "Save v6 accepts run history")
	var exported := GameSession.export_persistent_state()
	var saved_quests: Array = exported.get("shared", {}).get("progression", {}).get("quests", [])
	t.assert_true(saved_quests.size() == 1 and saved_quests[0].run_id == 2 and saved_quests[0].claimed_count == 1,
		"the persistent export keeps the run history")
	t.assert_true(GameSession.export_state().is_empty(), "the v5-shaped flat export still refuses")
	t.assert_true(GameSession.make_quest_snapshot(quest.id) == null, "no v20 snapshot is built")
	var snapshot := QuestStateSnapshot.from_state(quest, state, &"", 1)
	t.assert_equal(snapshot.error_message, "Quest state cannot be represented in protocol v20", "snapshot DTO reports why")
	state.run_id = 1
	state.completion_count = 0
	state.claimed_count = 0

	var personal := F.simple_quest(&"test_isolated_personal", QuestDefinition.Scope.PERSONAL)
	ContentRegistry._definitions[personal.id] = personal
	var local_id := GameSession.get_local_player_id()
	GameSession.start_quest(personal.id, local_id)
	var personal_state: QuestState = GameSession.get_local_personal_quest_states()[personal.id]
	personal_state.apply_event(personal, T.COLLECT_ITEM, &"berry", 1, false, true)
	t.assert_true(GameSession.progression.v5_unrepresentable_quests().has("%s/%s" % [local_id, personal.id]),
		"an unreported PERSONAL run is reported per owner")
	t.assert_true(SaveManager.can_save().success, "an unreported PERSONAL run is saved by Save v6")

	ContentRegistry._definitions.erase(quest.id)
	ContentRegistry._definitions.erase(personal.id)
	GameSession.start_new_game()
	t.assert_true(SaveManager.can_save().success, "a new game is saveable again")
	t.assert_equal(ContentRegistry.all_definitions().size(), 37, "temporary quests removed")
