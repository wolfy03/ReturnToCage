extends RefCounted
## STEP 5-3: protocol v21 owner-private achievement snapshot and the in-place
## mirrors for quests and achievements.

const T := QuestObjectiveDefinition.ObjectiveType
const OWNER := &"player_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
const OTHER := &"player_bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"

func run(t: Node) -> void:
	t.assert_equal(NetworkProtocol.VERSION, 39, "the v21 snapshot shapes travel unchanged in protocol v39 (v22 connection-scoped baseline, v23 skills, v24 perks, v25 owner item mana)")
	_test_achievement_snapshot(t)
	_test_mirrors(t)
	_test_baseline_batch(t)

func _record() -> AchievementState:
	var state := AchievementState.new(OWNER)
	state.record_event(T.COLLECT_ITEM, &"berry", 3)
	state.record_event(T.KILL_ENEMY, &"sewer_beetle", 1)
	state.unlock(&"test_v21_badge", 1_800_000_000, true, AchievementState.Cause.LIVE_EVENT)
	return state

func _test_achievement_snapshot(t: Node) -> void:
	var state := _record()
	var payload := AchievementStateSnapshot.from_state(OWNER, state).to_payload()
	var parsed := AchievementStateSnapshot.from_payload(payload, OWNER)
	t.assert_true(parsed.error_message.is_empty() and parsed.revision == state.revision, "an owner snapshot round-trips")
	var mirrored := parsed.to_state()
	t.assert_equal([mirrored.stats, mirrored.seen.keys().size(), mirrored.unlock_record(&"test_v21_badge").reward_status],
		[state.stats, state.seen.keys().size(), AchievementState.RewardStatus.PENDING], "statistics, facts and unlocks survive the wire")
	t.assert_true(not AchievementStateSnapshot.from_payload(payload, OTHER).error_message.is_empty(), "another player's snapshot is refused")
	var empty := AchievementStateSnapshot.from_payload(AchievementStateSnapshot.from_state(OWNER, null).to_payload(), OWNER)
	t.assert_true(empty.error_message.is_empty() and empty.to_state() == null, "an owner without a record gets an empty snapshot")
	var cases: Dictionary = {
		"empty owner": func(p: Dictionary) -> void: p.owner_player_id = "",
		"negative revision": func(p: Dictionary) -> void: p.revision = -1,
		"text revision": func(p: Dictionary) -> void: p.revision = "3",
		"extra field": func(p: Dictionary) -> void: p["peer_id"] = 7,
		"missing record": func(p: Dictionary) -> void: p.erase("record"),
		"duplicate statistic": func(p: Dictionary) -> void: p.record.stats.append(p.record.stats[0].duplicate(true)),
		"statistic without fact": func(p: Dictionary) -> void: p.record.seen.clear(),
		"unknown cause": func(p: Dictionary) -> void: p.record.unlocked[0].cause = "GIFT",
	}
	for name in cases:
		var bad := payload.duplicate(true)
		cases[name].call(bad)
		t.assert_true(not AchievementStateSnapshot.from_payload(bad, OWNER).error_message.is_empty(), "achievement snapshot refuses: %s" % name)

func _test_mirrors(t: Node) -> void:
	var progression := ProgressionState.new()
	t.assert_equal([progression.accept_achievement_revision(OWNER, 3), progression.accept_achievement_revision(OWNER, 3),
		progression.accept_achievement_revision(OWNER, 2), progression.accept_achievement_revision(OWNER, 4)], [true, false, false, true],
		"achievement mirrors accept only newer revisions per owner")
	t.assert_true(progression.accept_achievement_revision(OTHER, 0), "revisions are tracked per owner")
	var mirror := AchievementState.new(OWNER)
	var held := mirror
	mirror.mirror_values(_record(), 9)
	t.assert_true(held == mirror and mirror.is_unlocked(&"test_v21_badge") and mirror.revision == 9 and mirror.published_revision == 9,
		"the achievement mirror keeps its object and adopts the host's values and revision")
	mirror.mirror_values(null, 10)
	t.assert_true(mirror.is_empty() and mirror.revision == 10, "an empty snapshot clears the mirror in place")
	var quest := ContentRegistry.get_definition(&"sewer_supplies") as QuestDefinition
	var state := QuestState.new(quest.id)
	state.initialize(quest)
	var listener := state
	state.apply_record({"run_id": 2, "completion_count": 1, "claimed_count": 1, "completed": false, "reported": false,
		"reward_claimed": false, "progress_by_objective_id": {"collect_rusty_scrap": 2, "upgrade_workbench": 0}})
	t.assert_true(listener == state and state.run_id == 2 and state.objective_progress(&"collect_rusty_scrap") == 2 \
			and state.invariant_errors(quest).is_empty(), "the quest mirror takes a later run in place")

func _test_baseline_batch(t: Node) -> void:
	var b := QuestBaselineBatch.new()
	var empty := AchievementStateSnapshot.from_state(OWNER, null)
	t.assert_true(not b.complete and not b.finish(0, 0), "nothing received is not a complete baseline")
	t.assert_true(b.begin(1, true, 5) and not b.finish(1, 0) and not b.complete, "missing achievement cannot be read as empty")
	t.assert_true(b.begin(2, true, 5) and b.record_achievement(2, empty) and b.finish(2, 0)
		and b.complete and b.keys.is_empty(), "explicitly empty achievement with zero quests completes")
	t.assert_true(not b.begin(3, false, 5) and b.batch == 2, "a batch for another session is ignored")
	t.assert_true(not b.begin(2, true, 5) and not b.begin(0, true, 6), "a repeated or zero batch is ignored")
	t.assert_true(b.begin(3, true, 5) and not b.complete, "a newer batch reopens the baseline")
	t.assert_true(b.record_quest(3, &"", &"sewer_supplies") and not b.record_quest(2, &"", &"late"), "superseded records are dropped")
	t.assert_true(not b.finish(3, 2) and b.ended and not b.complete, "an incomplete END closes the failed batch")
	t.assert_true(b.begin(4, true, 5) and b.keys.is_empty() and b.quest_count == 0, "a new begin clears failed staging")
	b.record_quest(4, OWNER, &"q")
	b.record_achievement(4, AchievementStateSnapshot.from_state(OWNER, _record()))
	t.assert_true(not b.finish(3, 1) and b.finish(4, 1) and b.keys.has("%s/q" % OWNER), "only the current END commits")
	t.assert_true(not b.record_quest(4, OWNER, &"after") and not b.finish(4, 1), "completed batches are closed")
	t.assert_true(not b.begin(4, true, 5) and not b.begin(2, true, 5), "late batches are ignored")
	t.assert_true(b.begin(1, true, 6) and b.generation == 6 and not b.complete, "new transport starts over")
	t.assert_true(not b.begin(9, true, 5), "an older transport cannot supersede the new one")
	b.record_achievement(1, empty)
	t.assert_true(not b.record_achievement(1, empty) and not b.finish(1, 0), "duplicates fail the whole batch")
	t.assert_true(b.begin(2, true, 6), "another batch can start after a duplicate")
	var invalid := AchievementStateSnapshot.from_payload(empty.to_payload(), OTHER)
	t.assert_true(not b.record_achievement(2, invalid) and not b.finish(2, 0), "wrong owner is a failed baseline")
