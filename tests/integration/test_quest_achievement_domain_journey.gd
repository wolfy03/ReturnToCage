extends RefCounted
## STEP 3 TASK O: the ten domain scenarios as one continuous journey. Three
## players share one isolated authority (QuestDomainHarness) and one
## GameplayEventDispatch that carries the extended QuestSystem and the
## AchievementSystem consumer together, so every event moves quest progress,
## personal statistics, derived facts and achievements in the same drain.
## Each scenario is also tested on its own in the unit files listed in
## docs/quest_achievement_step3_report.md; this file checks they compose.

const F := preload("res://tests/fixtures/quest_achievement_fixtures.gd")
const H := preload("res://tests/fixtures/quest_domain_harness.gd")
const T := QuestObjectiveDefinition.ObjectiveType
const STAT := AchievementConditionDefinition.Kind.STAT_THRESHOLD
const OCCURRED := AchievementConditionDefinition.Kind.EVENT_OCCURRED
const A := &"player_a"
const B := &"player_b"
const C := &"player_c"

var h: QuestDomainHarness
var dispatch: GameplayEventDispatch
var unlocks: Array = [] # [player, achievement, cause]

func run(t: Node) -> void:
	var supplies := F.sewer_supplies_extended()
	var cleanup := F.sewer_cleanup()
	var patrol := F.quest(&"test_beetle_patrol", [F.objective(&"defeat_beetles", T.KILL_ENEMY, &"sewer_beetle", 3)],
		QuestDefinition.Scope.PERSONAL)
	patrol.repeatable = true
	patrol.reward_item_ids = [&"berry"]
	patrol.reward_amounts = [1]
	var after_patrol := F.quest(&"test_after_patrol", [F.objective(&"collect_berry", T.COLLECT_ITEM, &"berry")],
		QuestDefinition.Scope.PERSONAL)
	after_patrol.prerequisite_quest_ids = [patrol.id]
	var kills := F.achievement(&"test_kills_10", [F.condition(&"kills", STAT, T.KILL_ENEMY, &"sewer_beetle", 10)])
	var composite := F.achievement(&"test_sewer_veteran", [
		F.condition(&"any_kills", STAT, T.KILL_ENEMY, &"", 5, true),
		F.condition(&"scrap", STAT, T.COLLECT_ITEM, &"rusty_scrap", 10),
		F.condition(&"ladder", OCCURRED, T.DISCOVER_POINT, &"sewer_ladder"),
	])
	composite.reward_item_ids = [&"mushroom_stew"]
	composite.reward_amounts = [1]
	h = H.new([supplies, cleanup, patrol, after_patrol, kills, composite])
	dispatch = GameplayEventDispatch.new()
	dispatch.register_state_consumer(Callable(h.achievements, "apply_gameplay_event"), Callable(h.achievements, "publish_changes"))
	var on_unlock := func(player: StringName, id: StringName, cause: AchievementState.Cause) -> void:
		unlocks.append([player, id, cause])
	h.achievements.achievement_unlocked.connect(on_unlock)

	_parallel_quest_and_personal_stats(t, supplies)
	_staged_quest(t, cleanup)
	_repeatable_history_and_preacceptance(t, patrol, after_patrol)
	_composite_and_full_bag(t, composite)
	_reevaluation(t, composite)

	t.assert_true(not dispatch.has_pending() and dispatch.phase == GameplayEventDispatch.Phase.IDLE, "journey drains every event")
	h.achievements.achievement_unlocked.disconnect(on_unlock)
	dispatch.reset()
	dispatch = null
	h.dispose()
	h = null

func _submit(type: QuestObjectiveDefinition.ObjectiveType, actor: StringName, target: StringName, amount: int = 1) -> void:
	dispatch.submit(GameplayEvent.new(type, actor, target, amount), h.system)

func _stat(player: StringName, type: int, target: StringName) -> int:
	var record := h.progression.get_personal_progression(player).achievements
	return record.stat(AchievementConditionDefinition.make_key(type, target)) if record != null else 0

func _stats(type: int, target: StringName) -> Array:
	return [_stat(A, type, target), _stat(B, type, target), _stat(C, type, target)]

## Scenarios 1, 7 and 9 (shared part): Milo's parallel quest is fed by three
## players; each event raises the shared progress once and only its own
## contributor's statistics; the finishing contributor gets the completion fact.
func _parallel_quest_and_personal_stats(t: Node, supplies: QuestDefinition) -> void:
	t.assert_true(h.system.start_quest(supplies.id, A, h.milo(A), 0).success, "S1: A accepts the supplies quest at Milo")
	_submit(T.COLLECT_ITEM, A, &"rusty_scrap", 2)
	_submit(T.COLLECT_ITEM, B, &"rusty_scrap", 1)
	var state := h.state(supplies.id)
	t.assert_equal(state.objective_progress(&"collect_rusty_scrap"), 3, "S7: shared progress counts each event once (no per-player fan-out)")
	t.assert_equal(_stats(T.COLLECT_ITEM, &"rusty_scrap"), [2, 1, 0], "S7: only each contributor's own statistics rise")
	t.assert_true(not state.completed, "S1: the parallel quest waits for its other objective")
	_submit(T.UPGRADE_FACILITY, B, &"workbench")
	t.assert_equal([state.completed, state.reported, state.completion_count], [true, false, 1], "S1: both objectives met; the report is still due")
	t.assert_equal(_stats(T.COMPLETE_QUEST, supplies.id), [0, 1, 0], "S9: the completion fact goes to the finishing contributor only")
	t.assert_true(not h.system.claim_reward(supplies.id, A, 1).success, "S1: no reward before the report")
	t.assert_true(h.system.report_quest(supplies.id, C, h.milo(C), 1).success, "S1: any party member reports at Milo")
	var storage := h.settlement.storage.count(&"mushroom_stew")
	t.assert_true(h.system.claim_reward(supplies.id, A, 1).success, "S1: the reward is claimed")
	t.assert_true(not h.system.claim_reward(supplies.id, B, 1).success, "S1: a second claim of the same run fails")
	t.assert_equal(h.settlement.storage.count(&"mushroom_stew"), storage + 1, "S1: shared storage receives the reward exactly once")

## Scenario 2: only the active stage takes events; statistics take all of them.
func _staged_quest(t: Node, cleanup: QuestDefinition) -> void:
	t.assert_true(h.system.start_quest(cleanup.id, A).success, "S2: staged quest accepted")
	var state := h.state(cleanup.id)
	_submit(T.KILL_ENEMY, A, &"sewer_beetle")
	t.assert_equal([state.active_stage(cleanup), state.objective_progress(&"kill_sewer_beetle")], [0, 0],
		"S2: a stage-1 event during stage 0 is not applied")
	t.assert_equal(_stat(A, T.KILL_ENEMY, &"sewer_beetle"), 1, "S2: the same kill still counts in A's statistics")
	_submit(T.COLLECT_ITEM, A, &"rusty_scrap", 3)
	_submit(T.UPGRADE_FACILITY, A, &"workbench")
	t.assert_equal(state.active_stage(cleanup), 1, "S2: stage 0 done opens stage 1")
	_submit(T.DISCOVER_POINT, B, &"sewer_ladder")
	t.assert_equal(state.objective_progress(&"discover_sewer_ladder"), 0, "S2: a stage-2 event during stage 1 is not applied")
	_submit(T.KILL_ENEMY, A, &"sewer_beetle", 5)
	t.assert_equal(state.active_stage(cleanup), 2, "S2: stage 1 done opens stage 2")
	_submit(T.DISCOVER_POINT, B, &"sewer_ladder")
	t.assert_true(state.completed, "S2: the last stage completes the quest")

## Scenarios 3, 4 and 5: a repeatable personal quest across two runs, a gate
## on its history, and statistics that predate the acceptance.
func _repeatable_history_and_preacceptance(t: Node, patrol: QuestDefinition, after_patrol: QuestDefinition) -> void:
	var kills_before := _stat(A, T.KILL_ENEMY, &"sewer_beetle")
	t.assert_equal(kills_before, 6, "S5: A killed six beetles before accepting the patrol")
	t.assert_true(h.system.start_quest(patrol.id, A, null, 0).success, "S3: first acceptance")
	var state := h.state(patrol.id, A)
	t.assert_equal(state.objective_progress(&"defeat_beetles"), 0, "S5: earlier kills do not count toward the new quest")
	t.assert_true(not h.system.can_start_quest(after_patrol.id, A).success, "S4: the dependant waits for a completion")
	_submit(T.KILL_ENEMY, A, &"sewer_beetle", 3)
	var bag := h.players[A].inventory
	var berries := bag.count(&"berry")
	t.assert_true(h.system.claim_reward(patrol.id, A, 1).success, "S3: first run claimed (no report required)")
	t.assert_true(h.system.start_quest(patrol.id, A, null, 1).success, "S3: second acceptance")
	t.assert_true(not h.system.claim_reward(patrol.id, A, 1).success, "S3: a run-1 claim cannot pay run 2")
	t.assert_true(h.system.can_start_quest(after_patrol.id, A).success, "S4: history keeps the dependant open during run 2")
	_submit(T.KILL_ENEMY, A, &"sewer_beetle", 3)
	t.assert_true(h.system.claim_reward(patrol.id, A, 2).success, "S3: second run claimed")
	t.assert_equal([state.run_id, state.completion_count, state.claimed_count, bag.count(&"berry")], [2, 2, 2, berries + 2],
		"S3: two runs, two completions, two claims, two payouts")
	t.assert_equal(_stat(A, T.COMPLETE_QUEST, patrol.id), 2, "S9: one personal completion fact per run")
	t.assert_equal(_stat(A, T.KILL_ENEMY, &"sewer_beetle"), 12, "S5: statistics hold every kill (6 before, 6 during)")
	var kill_unlocks := unlocks.filter(func(row: Array) -> bool: return row[1] == &"test_kills_10")
	t.assert_equal(kill_unlocks, [[A, &"test_kills_10", AchievementState.Cause.LIVE_EVENT]], "S5: the 10-kill achievement unlocks once, for A")

## Scenarios 6 and 8: the AND achievement waits for its last condition, and a
## full bag keeps its reward pending until there is room.
func _composite_and_full_bag(t: Node, composite: AchievementDefinition) -> void:
	_submit(T.COLLECT_ITEM, A, &"rusty_scrap", 5)
	var record := h.achievements.state_for(A)
	t.assert_equal([_stat(A, T.KILL_ENEMY, &""), _stat(A, T.COLLECT_ITEM, &"rusty_scrap")], [12, 10], "S6: kill and scrap thresholds met")
	t.assert_true(not record.is_unlocked(composite.id), "S6: not unlocked without the discovery")
	t.assert_true(not h.achievements.state_for(B).is_unlocked(composite.id), "S6: B's discovery does not satisfy A's condition")
	var bag := h.players[A].inventory
	var capacity := bag.capacity
	var kept := bag.count(&"berry")
	bag.clear()
	bag.capacity = 1
	bag.add_item(&"rusty_scrap", 1)
	_submit(T.DISCOVER_POINT, A, &"sewer_ladder")
	t.assert_equal([record.is_unlocked(composite.id), record.unlock_record(composite.id).reward_status],
		[true, AchievementState.RewardStatus.PENDING], "S6/S8: the last condition unlocks it with the reward pending")
	t.assert_true(not h.achievements.claim_reward(A, composite.id, A).success, "S8: a full bag refuses the reward")
	t.assert_equal(record.unlock_record(composite.id).reward_status, AchievementState.RewardStatus.PENDING, "S8: still pending after the refusal")
	bag.clear()
	bag.capacity = capacity
	bag.add_item(&"berry", kept)
	t.assert_true(h.achievements.claim_reward(A, composite.id, A).success, "S8: the retry pays once there is room")
	t.assert_true(not h.achievements.claim_reward(A, composite.id, A).success, "S8: a second claim is refused")
	t.assert_equal(bag.count(&"mushroom_stew"), 1, "S8: exactly one payout")
	t.assert_equal(_stat(A, T.COLLECT_ITEM, &"mushroom_stew"), 0, "S8: the payout reports no COLLECT_ITEM")

## Scenario 10: a definition added later unlocks from stored statistics without
## repeating earlier unlocks or paying anything.
func _reevaluation(t: Node, composite: AchievementDefinition) -> void:
	var late := F.achievement(&"test_scrap_10_late", [F.condition(&"scrap", STAT, T.COLLECT_ITEM, &"rusty_scrap", 10)])
	h.registry.add(late)
	h.achievements.rebuild_index()
	var record := h.achievements.state_for(A)
	var unlocked_before := record.unlocked.size()
	var bag_before := h.players[A].inventory.count(&"mushroom_stew")
	var changes := h.achievements.reevaluate_owner(A)
	t.assert_true(changes.unlocked.size() == 1 and changes.unlocked[0] == late.id, "S10: only the new definition unlocks")
	t.assert_equal([record.unlocked.size(), record.unlock_record(late.id).cause], [unlocked_before + 1, AchievementState.Cause.REEVALUATION],
		"S10: one new record marked REEVALUATION")
	t.assert_equal(record.unlock_record(composite.id).reward_status, AchievementState.RewardStatus.CLAIMED, "S10: earlier unlocks are untouched")
	t.assert_equal(h.players[A].inventory.count(&"mushroom_stew"), bag_before, "S10: reevaluation pays nothing")
	t.assert_true(not h.achievements.reevaluate_owner(A).has_changes(), "S10: a second reevaluation changes nothing")
	t.assert_true(not h.achievements.reevaluate_owner(B).unlocked.has(late.id), "S10: B's statistics are evaluated on their own")
