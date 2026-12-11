extends RefCounted

const F := preload("res://tests/fixtures/quest_achievement_fixtures.gd")
const H := preload("res://tests/fixtures/quest_domain_harness.gd")
const TYPE := QuestObjectiveDefinition.ObjectiveType
const OWNER := &"player_a"

func run(t: Node) -> void:
	_test_content_rewards(t)
	_test_archived_repeats(t)
	_test_intent_codec(t)
	_measure_staging(t)

func _test_content_rewards(t: Node) -> void:
	var definition := F.achievement(&"s52_reward", [F.condition(&"seen", F.OCCURRED, TYPE.COLLECT_ITEM, &"berry")])
	definition.reward_item_ids = [&"mushroom_stew"]
	definition.reward_amounts = [1]
	var h := H.new([definition])
	h.achieve(TYPE.COLLECT_ITEM, OWNER, &"berry")
	var state := h.achievements.state_for(OWNER)
	var initial := state.unlock_record(definition.id)
	var when := initial.unlocked_at_utc
	var bag := h.players[OWNER].inventory
	var before := bag.to_slot_dict()
	# Persist the pending entitlement before removing its reward or definition.
	var saved := AchievementSaveCodec.to_v6(state)
	var read := AchievementSaveCodec.read_v6(saved, OWNER)
	h.progression.get_personal_progression(OWNER).achievements = read[0]
	state = read[0]
	var record := state.unlock_record(definition.id)
	definition.reward_item_ids = []
	definition.reward_amounts = []
	t.assert_equal(h.achievements.claim_reward(OWNER, definition.id, OWNER).code, &"reward_content_unavailable",
		"empty pending reward stays payable in the future")
	definition.reward_item_ids = [&"berry", &"missing_s52_item"]
	definition.reward_amounts = [2, 1]
	t.assert_true(not h.achievements.claim_reward(OWNER, definition.id, OWNER).success,
		"a reward with a deleted item definition cannot grant its valid prefix")
	t.assert_equal([bag.to_slot_dict(), record.reward_status, record.unlocked_at_utc],
		[before, AchievementState.RewardStatus.PENDING, when], "failed availability leaves bag, entitlement and date intact")
	definition.reward_item_ids = [&"berry"]
	definition.reward_amounts = [0]
	t.assert_true(not h.achievements.claim_reward(OWNER, definition.id, OWNER).success, "zero current reward is refused")
	definition.reward_amounts = [3]
	var berry := bag.count(&"berry")
	t.assert_true(h.achievements.claim_reward(OWNER, definition.id, OWNER).success, "restored content pays the current valid reward")
	definition.reward_amounts = [5]
	t.assert_true(not h.achievements.claim_reward(OWNER, definition.id, OWNER).success, "changing a claimed reward never grants again")
	t.assert_equal(bag.count(&"berry"), berry + 3, "current definition was applied exactly once")
	var restored := AchievementSaveCodec.read_v6(AchievementSaveCodec.to_v6(state), OWNER)[0] as AchievementState
	t.assert_equal([restored.unlock_record(definition.id).unlocked_at_utc, restored.unlock_record(definition.id).reward_status],
		[when, AchievementState.RewardStatus.CLAIMED], "claimed and timestamp round trip")
	h.dispose()

func _test_archived_repeats(t: Node) -> void:
	var quest := F.simple_quest(&"s52_repeat", QuestDefinition.Scope.PERSONAL)
	quest.repeatable = true
	var h := H.new([quest])
	var paid := {"quest_id": String(quest.id), "run_id": 12, "completion_count": 12, "claimed_count": 12,
		"completed": true, "reported": true, "reward_claimed": true, "progress_by_objective_id": {"collect_berry": 1}}
	var prior := paid.duplicate(true)
	prior.merge({"run_id": 11, "completion_count": 11, "claimed_count": 11}, true)
	var data := _archived_data(quest.id, [prior, paid, paid])
	var read := h.progression.restore_personal_v6(OWNER, data, h.registry)
	t.assert_equal(read[1], "", "v6 archive remains loadable")
	t.assert_true(h.system.start_quest(quest.id, OWNER, null, 12).success, "a paid archive continues at the next run")
	var active := h.state(quest.id, OWNER)
	if active != null:
		t.assert_equal([active.run_id, active.completion_count, active.claimed_count], [13, 12, 12],
			"choose the highest trustworthy run and do not sum duplicate copies")
	t.assert_true(h.system.start_quest(quest.id, &"player_b", null, 0).success, "another owner has their own run")
	t.assert_equal(h.state(quest.id, &"player_b").run_id, 1, "personal history is never shared")
	quest.objectives[0].required_amount = 2
	h.progression.restore_personal_v6(OWNER, data, h.registry)
	var changed := h.state(quest.id, OWNER)
	t.assert_true(changed != null and changed.reward_claimed and changed.run_id == 12
		and changed.objective_progress(&"collect_berry") == 2, "closed paid history survives a changed objective amount")
	quest.objectives[0].required_amount = 1
	var pending := paid.duplicate(true)
	pending.merge({"claimed_count": 11, "reward_claimed": false}, true)
	h.progression.restore_personal_v6(OWNER, _archived_data(quest.id, [pending]), h.registry)
	t.assert_true(not h.system.start_quest(quest.id, OWNER, null, 12).success, "a pending right must be handled before starting again")
	t.assert_true(h.system.claim_reward(quest.id, OWNER, 12).success, "a compatible archived pending run retains its claim")
	pending.progress_by_objective_id = {"removed_objective": 1}
	h.progression.restore_personal_v6(OWNER, _archived_data(quest.id, [pending]), h.registry)
	t.assert_true(h.state(quest.id, OWNER) == null and not h.system.start_quest(quest.id, OWNER, null, 0).success,
		"an incompatible pending run is protected without inventing run 1")
	var max_run := QuestObjectiveDefinition.MAX_AMOUNT
	paid.merge({"run_id": max_run, "completion_count": max_run, "claimed_count": max_run}, true)
	h.progression.restore_personal_v6(OWNER, _archived_data(quest.id, [paid]), h.registry)
	t.assert_true(not h.system.start_quest(quest.id, OWNER, null, max_run).success, "the maximum run cannot be reused")
	t.assert_true(not h.state(quest.id, OWNER).begin_next_run(quest, true), "the model also rejects a new run at the limit")
	h.dispose()

func _archived_data(id: StringName, records: Array[Dictionary]) -> Dictionary:
	var archive: Array[Dictionary] = []
	for record in records:
		archive.append(QuestSaveCodec.archive_entry(String(id), QuestSaveCodec.ARCHIVE_DEFINITION_REMOVED, 6, record))
	return {"quests": [], "archived_quests": archive, "achievements": AchievementSaveCodec.empty()}

func _test_intent_codec(t: Node) -> void:
	var command := QuestIntentCommand.make(QuestIntentCommand.Action.CLAIM, &"sewer_supplies", 2, 15, &"settlement", 6)
	var result := QuestIntentResult.make(command, false, &"run_changed", "A display message that can be translated")
	var raw: Dictionary = JSON.parse_string(result.encode())
	var decoded := QuestIntentResult.decode(false, raw, command)
	t.assert_true(decoded != null and decoded.code == &"run_changed" and decoded.sequence == 15, "result correlates without interpreting display text")
	t.assert_true(QuestIntentResult.decode(true, raw, command) == null, "inconsistent status rejected")
	for key in ["sequence", "action", "expected_run", "target_id"]:
		var stale := raw.duplicate(true)
		stale[key] = 0
		t.assert_true(QuestIntentResult.decode(false, stale, command) == null, "mismatched result is rejected: %s" % key)

func _measure_staging(t: Node) -> void:
	var definition := F.simple_quest(&"s52_measured")
	var state := QuestState.new(definition.id)
	state.initialize(definition)
	var mirror := QuestState.new(definition.id)
	mirror.initialize(definition)
	var snapshot := QuestStateSnapshot.from_state(definition, state, &"", 1)
	var batch := QuestBaselineBatch.new()
	var baseline_objects := int(Performance.get_monitor(Performance.OBJECT_COUNT))
	for count in [0, 10, 100, 500]:
		var started := Time.get_ticks_usec()
		var size := 0
		for iteration in 25:
			var sequence := batch.batch + 1
			batch.begin(sequence, true, 1)
			for index in count:
				var owner := OWNER if index % 2 == 0 else &""
				if batch.record_quest(sequence, owner, StringName("measured_%d" % index)):
					batch.quests.append(snapshot)
			var achievements := AchievementState.new(OWNER)
			for index in mini(count, 50):
				achievements.record_event(TYPE.COLLECT_ITEM, StringName("item_%d" % index), 1)
			batch.record_achievement(sequence, AchievementStateSnapshot.from_state(OWNER, achievements))
			size = maxi(size, batch.quests.size())
			if batch.finish(sequence, count):
				for entry in batch.quests:
					mirror.apply_record(entry.record)
			batch.clear_staged_records()
		print("STEP 5.2 staging: records=%d peak=%d runs=25 elapsed_usec=%d live_object_delta=%d" %
			[count, size, Time.get_ticks_usec() - started,
			int(Performance.get_monitor(Performance.OBJECT_COUNT)) - baseline_objects])
		t.assert_true(batch.complete and batch.quests.is_empty() and batch.achievement == null,
			"staging clears detached record references at %d quests" % count)
	var next := batch.batch + 1
	batch.begin(next, true, 1)
	batch.quests.append(snapshot)
	batch.fail("test")
	t.assert_true(batch.quests.is_empty() and batch.achievement == null and batch.keys.is_empty(),
		"failed staging releases all detached record references")
