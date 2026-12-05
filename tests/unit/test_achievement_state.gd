extends RefCounted
## STEP 3-3: AchievementState statistics, facts, saturation and unlock records.

const T := QuestObjectiveDefinition.ObjectiveType
const MAX := QuestObjectiveDefinition.MAX_AMOUNT

func run(t: Node) -> void:
	var state := AchievementState.new(&"player_a")
	t.assert_true(state.is_empty() and state.revision == 0, "a new record is empty")
	var scrap := AchievementConditionDefinition.make_key(T.COLLECT_ITEM, &"rusty_scrap")
	var berry := AchievementConditionDefinition.make_key(T.COLLECT_ITEM, &"berry")
	var any_item := AchievementConditionDefinition.make_key(T.COLLECT_ITEM, &"")
	t.assert_true(state.record_event(T.COLLECT_ITEM, &"rusty_scrap", 3), "first event changes the record")
	state.record_event(T.COLLECT_ITEM, &"berry", 2)
	t.assert_equal([state.stat(scrap), state.stat(berry), state.stat(any_item)], [3, 2, 5], "target totals and the all-targets bucket move together")
	t.assert_true(state.has_seen(scrap) and state.has_seen(any_item) and not state.has_seen(AchievementConditionDefinition.make_key(T.KILL_ENEMY, &"")),
		"facts are remembered per key, never invented for other kinds")
	t.assert_equal(state.revision, 2, "one revision per changing event")
	t.assert_true(not state.record_event(T.COLLECT_ITEM, &"berry", 0) and not state.record_event(T.COLLECT_ITEM, &"", 1), "zero amount or empty target is ignored")
	t.assert_equal(state.revision, 2, "ignored input bumps nothing")

	# Saturation instead of overflow.
	var deaths := AchievementConditionDefinition.make_key(T.PLAYER_DEATH, &"player_death")
	state.stats[deaths] = MAX - 2
	state.stats[AchievementConditionDefinition.make_key(T.PLAYER_DEATH, &"")] = MAX - 2
	state.seen[deaths] = true
	state.seen[AchievementConditionDefinition.make_key(T.PLAYER_DEATH, &"")] = true
	t.assert_true(state.record_event(T.PLAYER_DEATH, &"player_death", 5), "an event near the limit still changes")
	t.assert_equal(state.stat(deaths), MAX, "the total saturates at 2,147,483,647")
	var revision := state.revision
	t.assert_true(not state.record_event(T.PLAYER_DEATH, &"player_death", 1), "a saturated, already seen key does not change")
	t.assert_equal([state.stat(deaths), state.revision], [MAX, revision], "no overflow and no revision at saturation")
	t.assert_true(state.record_event(T.SURVIVE_DURATION, &"survive_seconds", MAX), "the largest single amount is accepted")
	t.assert_equal(state.stat(AchievementConditionDefinition.make_key(T.SURVIVE_DURATION, &"survive_seconds")), MAX, "largest amount stored exactly")

	# Unlock records.
	t.assert_true(state.unlock(&"first_collect", 100, false, AchievementState.Cause.LIVE_EVENT), "first unlock")
	t.assert_true(not state.unlock(&"first_collect", 200, true, AchievementState.Cause.REEVALUATION), "an unlock is recorded once")
	var record := state.unlock_record(&"first_collect")
	t.assert_equal([record.unlocked_at_utc, record.reward_status, record.cause], [100, AchievementState.RewardStatus.NONE, AchievementState.Cause.LIVE_EVENT],
		"the first unlock time, status and cause are kept")
	state.unlock(&"stew_tester", 150, true, AchievementState.Cause.LIVE_EVENT)
	t.assert_equal(state.unlock_record(&"stew_tester").reward_status, AchievementState.RewardStatus.PENDING, "a rewarded unlock waits as PENDING")
	t.assert_true(state.begin_reward_claim(&"stew_tester") and not state.begin_reward_claim(&"stew_tester"), "a claim in progress blocks a second one")
	state.end_reward_claim(&"stew_tester")
	t.assert_true(not state.begin_reward_claim(&"first_collect") and not state.begin_reward_claim(&"unknown"), "no claim without a pending reward")
	state.stats.clear()
	t.assert_true(state.is_unlocked(&"first_collect"), "statistics changes never revoke an unlock")
	t.assert_true(AchievementState.new(&"player_b").is_empty(), "records are per player")
