extends RefCounted
## STEP 3-2: objective progress keyed by objective_id and stage-gated application.
## (Definition-side checks — empty/duplicate objective_id, negative or missing
## stage, empty list, amount and target — are in test_quest_definition_extended.)

const F := preload("res://tests/fixtures/quest_achievement_fixtures.gd")
const T := QuestObjectiveDefinition.ObjectiveType

func run(t: Node) -> void:
	_test_parallel_stage_zero(t)
	_test_staged_sequence(t)
	_test_same_target_in_two_stages(t)
	_test_same_target_in_one_stage(t)
	_test_index_view(t)

func _fresh(definition: QuestDefinition) -> QuestState:
	var state := QuestState.new(definition.id)
	state.initialize(definition)
	return state

func _test_parallel_stage_zero(t: Node) -> void:
	var definition := F.sewer_supplies_extended()
	var state := _fresh(definition)
	t.assert_equal([definition.stage_count(), state.active_stage(definition)], [1, 0], "parallel objectives are one active stage")
	t.assert_true(state.apply_event(definition, T.UPGRADE_FACILITY, &"workbench", 1, false), "either parallel objective may advance first")
	t.assert_true(not state.completed, "one of two parallel objectives does not complete")
	t.assert_true(state.apply_event(definition, T.COLLECT_ITEM, &"rusty_scrap", 5, false), "collect advances")
	t.assert_equal([state.objective_progress(&"collect_rusty_scrap"), state.objective_progress(&"upgrade_workbench")], [3, 1], "progress capped at the required amount")
	t.assert_true(state.completed and state.completion_count == 1, "completing all stage-0 objectives completes the run once")
	t.assert_true(not state.apply_event(definition, T.COLLECT_ITEM, &"rusty_scrap", 1, false), "a completed run ignores further events")
	t.assert_equal(state.completion_count, 1, "no second completion transition")

func _test_staged_sequence(t: Node) -> void:
	var definition := F.sewer_cleanup()
	var state := _fresh(definition)
	t.assert_equal(definition.stage_count(), 3, "three stages")
	t.assert_true(not state.apply_event(definition, T.KILL_ENEMY, &"sewer_beetle", 5, false), "stage-1 event before stage 0 is done changes nothing")
	t.assert_true(not state.apply_event(definition, T.DISCOVER_POINT, &"sewer_ladder", 1, false), "stage-2 event before its stage changes nothing")
	t.assert_equal(state.objective_progress(&"kill_sewer_beetle"), 0, "early kills are not counted later")
	state.apply_event(definition, T.COLLECT_ITEM, &"rusty_scrap", 3, false)
	t.assert_equal(state.active_stage(definition), 0, "stage 0 stays active until every objective in it is met")
	state.apply_event(definition, T.UPGRADE_FACILITY, &"workbench", 1, false)
	t.assert_equal(state.active_stage(definition), 1, "stage 1 opens after the whole AND group")
	t.assert_true(state.apply_event(definition, T.KILL_ENEMY, &"sewer_beetle", 4, false), "stage 1 now advances")
	t.assert_true(not state.apply_event(definition, T.COLLECT_ITEM, &"rusty_scrap", 1, false), "a finished stage takes no more progress")
	state.apply_event(definition, T.KILL_ENEMY, &"sewer_beetle", 1, false)
	t.assert_equal([state.active_stage(definition), state.completed], [2, false], "stage 2 open, run not complete")
	t.assert_true(state.apply_event(definition, T.DISCOVER_POINT, &"sewer_ladder", 1, false) and state.completed, "last stage completes the run")
	t.assert_equal(state.active_stage(definition), 3, "no active stage after completion")
	t.assert_equal(state.invariant_errors(definition), PackedStringArray(), "completed staged run is consistent")

func _test_same_target_in_two_stages(t: Node) -> void:
	var definition := F.quest(&"test_two_stage_scrap", [
		F.objective(&"first_scrap", T.COLLECT_ITEM, &"rusty_scrap", 2, 0),
		F.objective(&"second_scrap", T.COLLECT_ITEM, &"rusty_scrap", 3, 1),
	])
	var state := _fresh(definition)
	state.apply_event(definition, T.COLLECT_ITEM, &"rusty_scrap", 5, false)
	t.assert_equal([state.objective_progress(&"first_scrap"), state.objective_progress(&"second_scrap")], [2, 0],
		"the event that finishes stage 0 does not spill into stage 1")
	state.apply_event(definition, T.COLLECT_ITEM, &"rusty_scrap", 1, false)
	t.assert_equal(state.objective_progress(&"second_scrap"), 1, "stage 1 advances from the next event")

func _test_same_target_in_one_stage(t: Node) -> void:
	var definition := F.quest(&"test_same_stage_scrap", [
		F.objective(&"small", T.COLLECT_ITEM, &"rusty_scrap", 2),
		F.objective(&"large", T.COLLECT_ITEM, &"rusty_scrap", 5),
	])
	var state := _fresh(definition)
	state.apply_event(definition, T.COLLECT_ITEM, &"rusty_scrap", 3, false)
	t.assert_equal([state.objective_progress(&"small"), state.objective_progress(&"large")], [2, 3], "every matching objective of the active stage advances")
	t.assert_true(state.apply_event(definition, T.COLLECT_ITEM, &"rusty_scrap", 1, false), "a partly saturated stage still changes")
	state.apply_event(definition, T.COLLECT_ITEM, &"rusty_scrap", 1, false)
	t.assert_true(state.completed, "both objectives met")
	var notified := [0]
	var other := _fresh(definition)
	other.changed.connect(func() -> void: notified[0] += 1)
	other.apply_event(definition, T.COLLECT_ITEM, &"rusty_scrap", 2)
	other.apply_event(definition, T.COLLECT_ITEM, &"berry", 5)
	t.assert_equal(notified[0], 1, "an unrelated event emits no change")

func _test_index_view(t: Node) -> void:
	var definition := F.sewer_cleanup()
	var state := _fresh(definition)
	t.assert_equal(state.progress, PackedInt32Array([0, 0, 0, 0]), "index view follows definition order")
	t.assert_true(state.set_index_progress(2, 4) and not state.set_index_progress(4, 1), "index adapter writes known indexes only")
	t.assert_equal(state.objective_progress(&"kill_sewer_beetle"), 4, "index adapter writes the canonical objective")
	state.load_index_progress(PackedInt32Array([3, 1]))
	t.assert_equal(state.progress, PackedInt32Array([3, 1, 4, 0]), "a shorter v5 array loads only the indexes it has")
	t.assert_equal(state.progress_by_objective_id.size(), 4, "canonical map has one entry per objective")
