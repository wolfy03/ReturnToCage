extends RefCounted
## STEP 3-2: run_id / completion_count / claimed_count, repeat acceptance,
## history-based gates, invariants and the v5 representability rule.

const F := preload("res://tests/fixtures/quest_achievement_fixtures.gd")
const H := preload("res://tests/fixtures/quest_domain_harness.gd")
const T := QuestObjectiveDefinition.ObjectiveType

func run(t: Node) -> void:
	_test_repeatable_runs(t)
	_test_history_gates(t)
	_test_legacy_restart(t)
	_test_invariants_and_v5(t)

func _repeatable() -> QuestDefinition:
	var quest := F.simple_quest(&"test_daily_berries")
	quest.repeatable = true
	quest.reward_item_ids = [&"berry"]
	quest.reward_amounts = [1]
	return quest

## Scenario 3.
func _test_repeatable_runs(t: Node) -> void:
	var quest := _repeatable()
	var h := H.new([quest])
	var a := &"player_a"
	t.assert_true(not h.system.start_quest(quest.id, a, null, 1).success, "first acceptance must expect previous run 0")
	t.assert_true(h.system.start_quest(quest.id, a, null, 0).success, "first acceptance")
	var state := h.state(quest.id)
	t.assert_equal([state.run_id, state.completion_count, state.claimed_count], [1, 0, 0], "first run starts with empty history")
	h.event(T.COLLECT_ITEM, a, &"berry")
	t.assert_equal([state.completed, state.reported, state.completion_count], [true, true, 1], "first completion; no report required")
	t.assert_true(not h.system.start_quest(quest.id, a, null, 1).success, "completed but unclaimed run cannot be re-accepted")
	var storage := h.settlement.storage.count(&"berry")
	t.assert_true(not h.system.claim_reward(quest.id, a).success, "extended claim requires an expected run")
	t.assert_true(h.system.claim_reward(quest.id, a, 1).success, "first reward claim")
	t.assert_equal([state.reward_claimed, state.claimed_count, h.settlement.storage.count(&"berry")], [true, 1, storage + 1], "first claim recorded and paid once")
	t.assert_true(not h.system.claim_reward(quest.id, a, 1).success, "same run cannot be claimed twice")
	t.assert_true(not h.system.start_quest(quest.id, a, null, 0).success, "stale expected previous run rejected")
	t.assert_true(h.system.start_quest(quest.id, a, null, 1).success, "second acceptance")
	t.assert_true(h.state(quest.id) == state, "the same state object continues into run 2")
	t.assert_equal([state.run_id, state.completion_count, state.claimed_count], [2, 1, 1], "run 2 keeps the totals")
	t.assert_equal([state.completed, state.reported, state.reward_claimed, state.objective_progress(&"collect_berry")],
		[false, false, false, 0], "run 2 resets the current run only")
	t.assert_true(not h.system.claim_reward(quest.id, a, 1).success, "a late claim for run 1 cannot pay run 2")
	h.event(T.COLLECT_ITEM, a, &"berry")
	t.assert_true(not h.system.claim_reward(quest.id, a, 1).success, "a late run-1 claim is rejected even after run 2 completes")
	t.assert_true(h.system.claim_reward(quest.id, a, 2).success, "run 2 reward claim")
	t.assert_equal([state.completion_count, state.claimed_count, h.settlement.storage.count(&"berry")], [2, 2, storage + 2],
		"two completions, two claims, exactly two payouts")
	t.assert_equal(state.invariant_errors(quest), PackedStringArray(), "history invariants hold after two runs")
	t.assert_true(not state.is_v5_representable(), "run 2 history cannot be written as a v5 record")
	h.dispose()

## Scenario 4: the next run of a repeatable prerequisite keeps dependants open.
func _test_history_gates(t: Node) -> void:
	var daily := _repeatable()
	var after := F.simple_quest(&"test_after_daily")
	after.prerequisite_quest_ids = [daily.id]
	var child := F.simple_quest(&"test_daily_child")
	daily.follow_up_quest_ids = [child.id]
	child.start_policy = QuestDefinition.StartPolicy.NPC
	child.offer_npc_id = &"milo"
	var bench := (ContentRegistry.get_definition(&"workbench") as FacilityDefinition).duplicate(true) as FacilityDefinition
	bench.id = &"test_daily_bench"
	bench.prerequisite_facility_ids = []
	bench.prerequisite_quest_ids = [daily.id]
	var h := H.new([daily, after, child, bench])
	var a := &"player_a"
	h.system.start_quest(daily.id, a)
	h.event(T.COLLECT_ITEM, a, &"berry")
	h.system.claim_reward(daily.id, a, 1)
	t.assert_true(h.state(child.id) == null, "an NPC-offered follow-up is not started by the parent claim")
	t.assert_true(h.system.can_start_quest(child.id, a, h.milo(a)).success, "it becomes acceptable at its NPC")
	h.system.start_quest(daily.id, a, null, 1)
	t.assert_true(not h.state(daily.id).completed, "prerequisite is in a fresh run")
	t.assert_true(h.system.can_start_quest(after.id, a).success, "earlier completion still satisfies the prerequisite")
	t.assert_true(h.system.can_start_quest(child.id, a, h.milo(a)).success, "earlier claim still satisfies the follow-up parent")
	t.assert_true(ProgressionService.facility_check(bench.id, h.settlement, h.progression, h.registry, true).message != "Prerequisite quest incomplete",
		"history-based facility gate stays open")
	t.assert_equal(ProgressionService.facility_check(bench.id, h.settlement, h.progression, h.registry, false).message, "Prerequisite quest incomplete",
		"the legacy current-run gate closes, as shipped")
	t.assert_true(not h.system.can_start_quest(child.id, a).success, "NPC policy needs the approved conversation")
	t.assert_true(not h.system.can_start_quest(child.id, a, QuestInteractionContext.new(&"milo", &"player_b")).success, "conversation of another player is refused")
	t.assert_true(not h.system.can_start_quest(child.id, a, QuestInteractionContext.new(&"nobody", a)).success, "wrong resident is refused")
	t.assert_true(h.system.start_quest(child.id, a, h.milo(a)).success, "accepted from Milo")
	h.dispose()

func _test_legacy_restart(t: Node) -> void:
	var quest := _repeatable()
	var dependant := F.simple_quest(&"test_after_legacy")
	dependant.prerequisite_quest_ids = [quest.id]
	var h := H.new([quest, dependant], [&"player_a"], false)
	var a := &"player_a"
	h.system.start_quest(quest.id, a)
	h.event(T.COLLECT_ITEM, a, &"berry")
	t.assert_true(h.system.claim_reward(quest.id, a).success, "legacy claim needs no expected run")
	var state := h.state(quest.id)
	t.assert_true(h.system.start_quest(quest.id, a).success, "legacy repeat restart")
	t.assert_true(h.state(quest.id) == state, "legacy restart also keeps the state object")
	t.assert_equal([state.run_id, state.completion_count, state.claimed_count], [1, 0, 0], "legacy restart starts over at run 1")
	t.assert_true(state.is_v5_representable(), "legacy states stay representable in Save v5")
	t.assert_true(not h.system.can_start_quest(dependant.id, a).success, "legacy prerequisite reads the current run, as shipped")
	t.assert_true(not h.system.report_quest(quest.id, a, h.milo(a), 1).success, "legacy rules have no report command")
	h.dispose()

func _test_invariants_and_v5(t: Node) -> void:
	var quest := F.sewer_supplies_extended()
	var state := QuestState.new(quest.id)
	state.initialize(quest)
	t.assert_true(state.is_v5_representable() and state.invariant_errors(quest).is_empty(), "fresh run")
	state.apply_event(quest, T.COLLECT_ITEM, &"rusty_scrap", 3, false, true)
	state.apply_event(quest, T.UPGRADE_FACILITY, &"workbench", 1, false, true)
	t.assert_equal([state.completed, state.reported], [true, false], "a report-required run completes unreported")
	t.assert_true(not state.is_v5_representable(), "a pending report cannot be written as v5")
	t.assert_true(not state.begin_reward_claim(), "reward waits for the report")
	t.assert_true(state.mark_reported() and not state.mark_reported(), "report is recorded once")
	t.assert_true(state.is_v5_representable(), "a reported, unclaimed run 1 is a v5 completed record")
	var broken := QuestState.new(quest.id)
	broken.initialize(quest)
	broken.reward_claimed = true
	broken.claimed_count = 1
	var errors := broken.invariant_errors(quest)
	for fragment in ["claimed 1, completed 0", "reward claimed before completion and report"]:
		t.assert_true(_has(errors, fragment), "invariant check reports: %s" % fragment)
	var drifted := QuestState.new(quest.id)
	drifted.initialize(quest)
	drifted.run_id = 3
	drifted.completion_count = 1
	drifted.claimed_count = 1
	t.assert_true(_has(drifted.invariant_errors(quest), "history totals disagree with run 3"), "unknown extra runs are not invented")
	var migrated := QuestState.new(quest.id)
	migrated.initialize(quest)
	migrated.load_index_progress(PackedInt32Array([3, 1]))
	migrated.adopt_v5_flags(true, false)
	t.assert_equal([migrated.run_id, migrated.completion_count, migrated.claimed_count, migrated.reported], [1, 1, 0, true],
		"a v5 completed record proves run 1 and one completion, and counts as reported")
	t.assert_true(migrated.is_v5_representable() and migrated.invariant_errors(quest).is_empty(), "v5 adoption round-trips")

func _has(errors: PackedStringArray, fragment: String) -> bool:
	for error in errors:
		if error.contains(fragment):
			return true
	return false
