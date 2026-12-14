extends RefCounted
## STEP 5.1 regressions (S5.1-01..06). Each case first reproduces the review
## scenario on the production path (actual craft, return channel, save file,
## quest commands) and then checks its edge cases. The baseline duplicate case
## runs on the batch model; tests/integration/multiplayer_authority_probe.gd
## repeats it through the real ENet receive path.

const F := preload("res://tests/fixtures/quest_achievement_fixtures.gd")
const H := preload("res://tests/fixtures/quest_domain_harness.gd")
const T := QuestObjectiveDefinition.ObjectiveType
const GEAR: Array[StringName] = [&"leaf_hat", &"acorn_necklace", &"seed_ring"]

func run(t: Node) -> void:
	var shipped := F.set_aside_achievements()
	_test_craft_boundary(t)
	_test_craft_edges(t)
	_test_archived_payment_file(t)
	_test_archived_payment_domain(t)
	_test_report_policy_domain(t)
	_test_report_policy_file(t)
	_test_achievement_order(t)
	_test_achievement_order_session(t)
	_test_baseline_unique(t)
	await _test_return_seed(t)
	_remove_files()
	F.put_back(shipped)
	GameSession.start_new_game()

func _remove_files() -> void:
	for name in ["s51_craft_first", "s51_craft_last", "s51_craft_bag", "s51_craft_nested", "s51_paid", "s51_absent",
			"s51_report", "s51_report_claimed", "s51_seed_finished", "s51_seed_phase", "s51_seed_scene"]:
		var path := "user://%s.json" % name
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func _fresh_file(name: String) -> String:
	var path := "user://%s.json" % name
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	return path

## [items in the snapshot, CRAFT_ITEM stats in the snapshot] or [] when the
## file is missing or unreadable.
func _saved_gear(path: String, owner: StringName) -> Array:
	if not FileAccess.file_exists(path):
		return []
	var prepared := SaveManager.prepare_load(path)
	if not prepared.success:
		return []
	var snapshot: SessionSnapshot = prepared.snapshot
	var items: Array = []
	var stats: Array = []
	for id in GEAR:
		items.append(snapshot.player.inventory.count(id))
		stats.append(snapshot.progression.get_personal_progression(owner).achievements.stat(
			AchievementConditionDefinition.make_key(T.CRAFT_ITEM, id)))
	return [items, stats]

func _live_gear(owner: StringName) -> Array:
	var items: Array = []
	var stats: Array = []
	var state := GameSession.get_achievement_system().state_for(owner)
	for id in GEAR:
		items.append(GameSession.player.inventory.count(id))
		stats.append(state.stat(AchievementConditionDefinition.make_key(T.CRAFT_ITEM, id)))
	return [items, stats]

func _craft_session(sets: int) -> StringName:
	GameSession.start_new_game()
	var storage := GameSession.settlement.storage
	storage.remove_item(&"moss_fiber", storage.count(&"moss_fiber"))
	storage.remove_item(&"rusty_scrap", storage.count(&"rusty_scrap"))
	if sets > 0:
		storage.add_item(&"moss_fiber", 2 * sets)
		storage.add_item(&"rusty_scrap", sets)
	return GameSession.get_local_player_id()

# S5.1-01 -------------------------------------------------------------------

func _test_craft_boundary(t: Node) -> void:
	var local := _craft_session(1)
	var first_path := _fresh_file("s51_craft_first")
	var last_path := _fresh_file("s51_craft_last")
	var bag_path := _fresh_file("s51_craft_bag")
	var first_save: Array = []
	var last_save: Array = []
	var crafts: Array[GameplayEvent] = []
	var observe := func(event: GameplayEvent) -> void:
		if event.type != T.CRAFT_ITEM:
			return
		crafts.append(event)
		if event.target_id == &"leaf_hat":
			first_save.append([SaveManager.can_save().message, SaveManager.save_game(first_path)])
		elif event.target_id == &"seed_ring":
			last_save.append(SaveManager.save_game(last_path))
	var bag_saves: Array[bool] = []
	var bag_observe := func() -> void: bag_saves.append(SaveManager.save_game(bag_path))
	GameSession.subscribe_gameplay_events(observe)
	GameSession.player.inventory.changed.connect(bag_observe, CONNECT_ONE_SHOT)
	t.assert_true(GameSession.execute_craft_command(&"field_gear_recipe", local).success, "S5.1-01 field gear craft succeeds")
	GameSession.unsubscribe_gameplay_events(observe)
	t.assert_equal(first_save, [["Gameplay results are still being applied", false]],
		"S5.1-01 a save asked for at the first output is refused with the pending-results message")
	t.assert_true(not FileAccess.file_exists(first_path), "S5.1-01 the refused save writes no file")
	t.assert_equal(last_save, [true], "S5.1-01 the last output's observer can save in the same call stack")
	t.assert_equal(_saved_gear(last_path, local), [[1, 1, 1], [1, 1, 1]],
		"S5.1-01 the completed transaction saves all three items with all three statistics")
	t.assert_equal(bag_saves, [true], "S5.1-01 the bag signal follows the facts and can save")
	t.assert_equal(_saved_gear(bag_path, local), [[1, 1, 1], [1, 1, 1]], "S5.1-01 the bag-signal save holds items and statistics")
	t.assert_equal(crafts.map(func(e: GameplayEvent) -> Array: return [e.target_id, e.amount]),
		[[&"leaf_hat", 1], [&"acorn_necklace", 1], [&"seed_ring", 1]], "S5.1-01 one fact per output, in recipe order")
	t.assert_equal(_live_gear(local), [[1, 1, 1], [1, 1, 1]], "S5.1-01 live items and statistics agree")

func _test_craft_edges(t: Node) -> void:
	# Failure: no inputs, no facts.
	var local := _craft_session(0)
	var seen: Array[GameplayEvent] = []
	var observe := func(event: GameplayEvent) -> void: seen.append(event)
	GameSession.subscribe_gameplay_events(observe)
	t.assert_true(not GameSession.execute_craft_command(&"field_gear_recipe", local).success, "S5.1-01 craft without inputs fails")
	t.assert_true(seen.is_empty(), "S5.1-01 a failed craft reports no fact")
	# Single output keeps the single-event save behaviour.
	GameSession.settlement.set_facility_level(&"workbench", 1)
	GameSession.settlement.storage.add_item(&"berry", 2)
	GameSession.settlement.storage.add_item(&"moss_fiber", 1)
	var single: Array[bool] = []
	var single_observe := func(event: GameplayEvent) -> void:
		if event.type == T.CRAFT_ITEM:
			single.append(SaveManager.can_save().success)
	GameSession.subscribe_gameplay_events(single_observe)
	t.assert_true(GameSession.execute_craft_command(&"stew_recipe", local).success, "S5.1-01 single-output craft succeeds")
	GameSession.unsubscribe_gameplay_events(single_observe)
	t.assert_equal(single, [true], "S5.1-01 a one-fact craft can still be saved from its observer")
	var stew := seen.filter(func(e: GameplayEvent) -> bool: return e.type == T.CRAFT_ITEM)
	t.assert_true(stew.size() == 1 and stew[0].target_id == &"mushroom_stew" and stew[0].amount == 1, "S5.1-01 single output reports once")
	GameSession.unsubscribe_gameplay_events(observe)
	# A repeated output ID is one fact with the summed quantity.
	var recipe := RecipeDefinition.new()
	recipe.id = &"_s51_double_berry"
	recipe.input_item_ids = [&"moss_fiber"]
	recipe.input_amounts = [1]
	recipe.output_item_ids = [&"berry", &"water_drop", &"berry"]
	recipe.output_amounts = [1, 1, 2]
	ContentRegistry._definitions[recipe.id] = recipe
	GameSession.settlement.storage.add_item(&"moss_fiber", 1)
	var doubled: Array[GameplayEvent] = []
	var double_observe := func(event: GameplayEvent) -> void:
		if event.type == T.CRAFT_ITEM:
			doubled.append(event)
	GameSession.subscribe_gameplay_events(double_observe)
	t.assert_true(GameSession.execute_craft_command(recipe.id, local).success, "S5.1-01 repeated-output craft succeeds")
	GameSession.unsubscribe_gameplay_events(double_observe)
	ContentRegistry._definitions.erase(recipe.id)
	t.assert_equal(doubled.map(func(e: GameplayEvent) -> Array: return [e.target_id, e.amount]),
		[[&"berry", 3], [&"water_drop", 1]], "S5.1-01 a repeated output ID is summed into one fact")
	# Synchronous re-entry: a craft from the first observer queues behind.
	local = _craft_session(2)
	var nested_path := _fresh_file("s51_craft_nested")
	var nested: Array[bool] = []
	var order: Array[StringName] = []
	var finals: Array[bool] = []
	var reenter := func(event: GameplayEvent) -> void:
		if event.type != T.CRAFT_ITEM:
			return
		order.append(event.target_id)
		if order.size() == 1:
			nested.append(GameSession.execute_craft_command(&"field_gear_recipe", local).success)
			nested.append(SaveManager.save_game(nested_path))
		elif order.size() == 6:
			finals.append(SaveManager.save_game(nested_path))
	GameSession.subscribe_gameplay_events(reenter)
	t.assert_true(GameSession.execute_craft_command(&"field_gear_recipe", local).success, "S5.1-01 outer craft succeeds")
	GameSession.unsubscribe_gameplay_events(reenter)
	t.assert_equal(nested, [true, false], "S5.1-01 a re-entrant craft commits; a save inside it is refused")
	t.assert_equal(order, [&"leaf_hat", &"acorn_necklace", &"seed_ring", &"leaf_hat", &"acorn_necklace", &"seed_ring"],
		"S5.1-01 the re-entrant craft's facts follow the outer craft's (FIFO)")
	t.assert_equal(finals, [true], "S5.1-01 the last fact of both crafts can save")
	t.assert_equal(_saved_gear(nested_path, local), [[2, 2, 2], [2, 2, 2]], "S5.1-01 both crafts saved whole")

# S5.1-02 -------------------------------------------------------------------

func _test_archived_payment_file(t: Node) -> void:
	var id := &"_s51_unrepeatable"
	var definition := F.simple_quest(id)
	definition.reward_item_ids = [&"mushroom_stew"]
	definition.reward_amounts = [1]
	ContentRegistry._definitions[id] = definition
	var paid := _fresh_file("s51_paid")
	var absent := _fresh_file("s51_absent")
	GameSession.start_new_game()
	t.assert_true(GameSession.start_quest(id), "S5.1-02 first acceptance")
	GameSession.report_quest_event(T.COLLECT_ITEM, &"berry")
	t.assert_true(GameSession.claim_quest_reward(id), "S5.1-02 first payment")
	t.assert_true(SaveManager.save_game(paid), "S5.1-02 save the paid run")
	ContentRegistry._definitions.erase(id)
	t.assert_true(SaveManager.load_game(paid), "S5.1-02 load without the definition")
	t.assert_equal(GameSession.progression.archived_shared_quests.size(), 1, "S5.1-02 the paid record is archived")
	t.assert_true(SaveManager.save_game(absent), "S5.1-02 save with the archive")
	var archived_before: Variant = _file_archive(absent)
	ContentRegistry._definitions[id] = definition
	t.assert_true(SaveManager.load_game(absent), "S5.1-02 load with the definition restored")
	t.assert_equal(GameSession.get_shared_quest_states().get(id), null, "S5.1-02 the archive is not reactivated")
	var before := GameSession.settlement.storage.count(&"mushroom_stew")
	t.assert_equal(GameSession._quest_system.can_start_quest(id, GameSession.get_local_player_id()).message,
		"Quest reward already claimed", "S5.1-02 the read-only check refuses the paid one-time quest")
	t.assert_true(not GameSession.start_quest(id), "S5.1-02 the paid one-time quest cannot be accepted again")
	GameSession.report_quest_event(T.COLLECT_ITEM, &"berry")
	t.assert_true(not GameSession.claim_quest_reward(id), "S5.1-02 nothing can be claimed again")
	t.assert_equal(GameSession.settlement.storage.count(&"mushroom_stew"), before, "S5.1-02 the reward count does not grow")
	t.assert_true(SaveManager.save_game(absent), "S5.1-02 save again")
	t.assert_equal(_file_archive(absent), archived_before, "S5.1-02 the archive round-trips unchanged")
	ContentRegistry._definitions.erase(id)

func _file_archive(path: String) -> Variant:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return data.shared.progression.archived_quests if data is Dictionary else null

## Pays a run in a harness holding definitions, then archives it by reading it
## without archived_id and reads that back with the definitions again.
## Returns the third harness.
func _archive_round(definitions: Array[ContentDefinition], pay: Callable, archived_id: StringName,
		personal_owner: StringName = &"") -> QuestDomainHarness:
	var first := H.new(definitions)
	pay.call(first)
	var data := first.progression.personal_to_save_dict_v6(personal_owner) if not personal_owner.is_empty() \
		else first.progression.to_save_dict_v6()
	first.dispose()
	var without: Array[ContentDefinition] = []
	for definition in definitions:
		if definition.id != archived_id:
			without.append(definition)
	var second := H.new(without)
	var restored: Array = second.progression.restore_personal_v6(personal_owner, data, second.registry) \
		if not personal_owner.is_empty() else second.progression.restore_v6(data, second.registry)
	data = second.progression.personal_to_save_dict_v6(personal_owner) if not personal_owner.is_empty() \
		else second.progression.to_save_dict_v6()
	second.dispose()
	var third := H.new(definitions)
	if not personal_owner.is_empty():
		third.progression.restore_personal_v6(personal_owner, data, third.registry)
	else:
		third.progression.restore_v6(data, third.registry)
		for player_id in third.players:
			third.progression.ensure_personal_progression(player_id)
	return third if String(restored[1]).is_empty() else null

func _paid_quest(id: StringName, scope: QuestDefinition.Scope = QuestDefinition.Scope.PARTY, repeatable := false) -> QuestDefinition:
	var definition := F.simple_quest(id, scope)
	definition.repeatable = repeatable
	definition.reward_item_ids = [&"mushroom_stew"]
	definition.reward_amounts = [1]
	return definition

func _pay(h: QuestDomainHarness, id: StringName, player: StringName = &"player_a") -> bool:
	var state := h.state(id, player)
	var run := state.run_id if state != null else 0
	if not h.system.start_quest(id, player, null, run).success:
		return false
	h.event(T.COLLECT_ITEM, player, &"berry")
	return h.system.claim_reward(id, player, run + 1).success

func _test_archived_payment_domain(t: Node) -> void:
	# Personal: the owner's archive blocks only the owner.
	var personal := _paid_quest(&"_s51_personal", QuestDefinition.Scope.PERSONAL)
	var pay_personal := func(x: QuestDomainHarness) -> void: _pay(x, personal.id)
	var h := _archive_round([personal], pay_personal, personal.id, &"player_a")
	t.assert_true(h != null and h.progression.get_personal_progression(&"player_a").archived_quests.size() == 1,
		"S5.1-02 the personal paid record is archived")
	if h != null:
		var bag_a := h.players[&"player_a"].inventory.count(&"mushroom_stew")
		t.assert_true(not h.system.start_quest(personal.id, &"player_a").success, "S5.1-02 the paying owner cannot start again")
		t.assert_equal(h.players[&"player_a"].inventory.count(&"mushroom_stew"), bag_a, "S5.1-02 the owner's bag is unchanged")
		var bag_b := h.players[&"player_b"].inventory.count(&"mushroom_stew")
		t.assert_true(_pay(h, personal.id, &"player_b"), "S5.1-02 another player's personal run starts and pays")
		t.assert_equal(h.players[&"player_b"].inventory.count(&"mushroom_stew"), bag_b + 1, "S5.1-02 the other owner is paid once")
		h.dispose()
	# An unpaid archived record proves nothing.
	var unpaid := _paid_quest(&"_s51_unpaid")
	var complete_unpaid := func(x: QuestDomainHarness) -> void:
		x.system.start_quest(unpaid.id, &"player_a")
		x.event(T.COLLECT_ITEM, &"player_a", &"berry")
	h = _archive_round([unpaid], complete_unpaid, unpaid.id)
	t.assert_true(h != null and h.progression.archived_shared_quests.size() == 1, "S5.1-02 the unpaid record is archived")
	if h != null:
		t.assert_true(_pay(h, unpaid.id), "S5.1-02 an unpaid archive does not block a new run")
		h.dispose()
	# A trustworthy v6 archived run is recovered before accepting the next run.
	var repeatable := _paid_quest(&"_s51_repeatable", QuestDefinition.Scope.PARTY, true)
	var pay_repeatable := func(x: QuestDomainHarness) -> void: _pay(x, repeatable.id)
	h = _archive_round([repeatable], pay_repeatable, repeatable.id)
	if h != null:
		t.assert_true(h.system.start_quest(repeatable.id, &"player_a").success, "S5.1-02 an archived repeatable quest starts again")
		t.assert_equal(h.state(repeatable.id).run_id, 2, "S5.2 the new run continues after the recovered paid run")
		h.dispose()
	# AUTO and follow-up starts reach the same check.
	var auto := _paid_quest(&"_s51_auto")
	auto.start_policy = QuestDefinition.StartPolicy.AUTO
	var pay_auto := func(x: QuestDomainHarness) -> void:
		x.system.evaluate_auto_starts(&"player_a")
		x.event(T.COLLECT_ITEM, &"player_a", &"berry")
		x.system.claim_reward(auto.id, &"player_a", 1)
	h = _archive_round([auto], pay_auto, auto.id)
	if h != null:
		t.assert_equal(h.system.evaluate_auto_starts(&"player_a"), [] as Array[StringName], "S5.1-02 a paid AUTO quest does not start again")
		h.dispose()
	var parent := _paid_quest(&"_s51_parent", QuestDefinition.Scope.PARTY, true)
	var child := _paid_quest(&"_s51_child")
	parent.follow_up_quest_ids = [child.id]
	var pay_child := func(x: QuestDomainHarness) -> void:
		_pay(x, parent.id)
		x.event(T.COLLECT_ITEM, &"player_a", &"berry")
		x.system.claim_reward(child.id, &"player_a", 1)
	h = _archive_round([parent, child], pay_child, child.id)
	t.assert_true(h != null and h.state(parent.id) != null and h.state(child.id) == null,
		"S5.1-02 the parent stays active and the paid follow-up is archived")
	if h != null:
		var stews := h.settlement.storage.count(&"mushroom_stew")
		t.assert_true(_pay(h, parent.id), "S5.1-02 the repeatable parent pays its next run")
		t.assert_equal(h.state(child.id), null, "S5.1-02 the paid follow-up is not started again by its parent")
		t.assert_equal(h.settlement.storage.count(&"mushroom_stew"), stews + 1, "S5.1-02 only the parent's run was paid")
		h.dispose()
	# An archived copy beside an active run never blocks that run.
	var two := F.quest(&"_s51_active", [F.objective(&"collect_berry", T.COLLECT_ITEM, &"berry"),
		F.objective(&"collect_water", T.COLLECT_ITEM, &"water_drop")])
	two.repeatable = true
	two.reward_item_ids = [&"mushroom_stew"]
	two.reward_amounts = [1]
	var first := H.new([two])
	first.system.start_quest(two.id, &"player_a")
	first.event(T.COLLECT_ITEM, &"player_a", &"berry")
	first.event(T.COLLECT_ITEM, &"player_a", &"water_drop")
	t.assert_true(first.system.claim_reward(two.id, &"player_a", 1).success, "S5.1-02 the two-objective run pays")
	var data := first.progression.to_save_dict_v6()
	first.dispose()
	var one := _paid_quest(two.id, QuestDefinition.Scope.PARTY, true)
	h = H.new([one])
	t.assert_equal(h.progression.restore_v6(data, h.registry)[1], "", "S5.1-02 an objective removal reads")
	t.assert_true(h.state(two.id) != null and h.progression.archived_shared_quests.size() == 1,
		"S5.1-02 the active run and its archived original coexist")
	t.assert_true(_pay(h, two.id), "S5.1-02 the active repeatable run starts its next run and pays")
	t.assert_equal(h.state(two.id).run_id, 2, "S5.1-02 the next run follows the active run")
	h.dispose()
	# v5 evidence: reward_claimed == true only. The active unpaid run still pays.
	var v5 := _paid_quest(&"_s51_v5")
	for example in [[true, false], ["true", true], [false, true]]:
		h = H.new([v5])
		var shared := {"quests": [], "archived_quests": [QuestSaveCodec.archive_entry(String(v5.id),
			QuestSaveCodec.ARCHIVE_DUPLICATE_V5_RECORD, 5, {"quest_id": String(v5.id), "progress": [1],
			"completed": true, "reward_claimed": example[0]})],
			"unlocked_regions": [], "unlocked_exits": [], "unlocked_flags": [], "discovered_escape_points": []}
		h.progression.restore_v6(shared, h.registry)
		t.assert_equal(h.system.can_start_quest(v5.id, &"player_a").success, example[1],
			"S5.1-02 v5 reward_claimed=%s is%s payment evidence" % [example[0], "" if not example[1] else " not"])
		h.dispose()
	h = H.new([v5])
	var active := {"quest_id": String(v5.id), "run_id": 1, "completion_count": 1, "claimed_count": 0, "completed": true,
		"reported": true, "reward_claimed": false, "progress_by_objective_id": {"collect_berry": 1}}
	h.progression.restore_v6({"quests": [active], "archived_quests": [QuestSaveCodec.archive_entry(String(v5.id),
		QuestSaveCodec.ARCHIVE_DUPLICATE_V5_RECORD, 5, {"quest_id": String(v5.id), "reward_claimed": true})],
		"unlocked_regions": [], "unlocked_exits": [], "unlocked_flags": [], "discovered_escape_points": []}, h.registry)
	t.assert_true(h.system.claim_reward(v5.id, &"player_a", 1).success, "S5.1-02 the active unpaid run beside a paid duplicate pays")
	t.assert_true(not h.system.claim_reward(v5.id, &"player_a", 1).success, "S5.1-02 and only once")
	h.dispose()
	# A malformed v6 archived record is not evidence.
	var broken := {"quest_id": String(v5.id), "run_id": 1, "completion_count": 0, "claimed_count": 0, "completed": true,
		"reported": true, "reward_claimed": true, "progress_by_objective_id": {}}
	t.assert_true(not QuestSaveCodec.archive_shows_payment(QuestSaveCodec.archive_entry(String(v5.id),
		QuestSaveCodec.ARCHIVE_DEFINITION_REMOVED, 6, broken)), "S5.1-02 a v6 record with contradictory totals proves no payment")
	broken["completion_count"] = 1
	broken["claimed_count"] = 1
	t.assert_true(QuestSaveCodec.archive_shows_payment(QuestSaveCodec.archive_entry(String(v5.id),
		QuestSaveCodec.ARCHIVE_DEFINITION_REMOVED, 6, broken)), "S5.1-02 a consistent paid v6 record does")

# S5.1-05 -------------------------------------------------------------------

func _report_definition(id: StringName, required: bool) -> QuestDefinition:
	var definition := F.simple_quest(id)
	definition.report_required = required
	definition.report_npc_id = &"milo" if required else &""
	definition.reward_item_ids = [&"mushroom_stew"]
	definition.reward_amounts = [1]
	return definition

func _test_report_policy_domain(t: Node) -> void:
	var id := &"_s51_report"
	var first := H.new([_report_definition(id, true)])
	t.assert_true(first.system.start_quest(id, &"player_a").success, "S5.1-05 report-required quest accepted")
	first.event(T.COLLECT_ITEM, &"player_a", &"berry")
	var data := first.progression.to_save_dict_v6()
	first.dispose()
	var second := H.new([_report_definition(id, false)])
	var restored := second.progression.restore_v6(data, second.registry)
	t.assert_equal(restored[1], "", "S5.1-05 loads when only the report rule changed")
	t.assert_true(Array(restored[0]).any(func(w: String) -> bool: return w.begins_with("quest report requirement removed")),
		"S5.1-05 the load leaves a diagnostic")
	var state := second.state(id)
	t.assert_true(state.completed and state.reported and not state.reward_claimed, "S5.1-05 the completed run counts as reported")
	t.assert_equal([state.run_id, state.completion_count, state.claimed_count], [1, 1, 0], "S5.1-05 run and totals unchanged")
	t.assert_equal(second.system.report_quest(id, &"player_a", second.milo(&"player_a"), 1).message, "Quest needs no report",
		"S5.1-05 no report is required any more")
	t.assert_true(second.system.claim_reward(id, &"player_a", 1).success, "S5.1-05 the completed run pays")
	t.assert_true(not second.system.claim_reward(id, &"player_a", 1).success, "S5.1-05 exactly once")
	second.dispose()
	# Still required: the completed run keeps needing its report.
	var third := H.new([_report_definition(id, true)])
	third.progression.restore_v6(data, third.registry)
	t.assert_true(not third.state(id).reported, "S5.1-05 a still-required report stays pending")
	t.assert_true(not third.system.claim_reward(id, &"player_a", 1).success, "S5.1-05 no payment before the report")
	third.dispose()
	# Incomplete: removing the report rule never completes or reports a run.
	var open := H.new([_report_definition(id, true)])
	open.system.start_quest(id, &"player_a")
	var open_data := open.progression.to_save_dict_v6()
	open.dispose()
	var fourth := H.new([_report_definition(id, false)])
	t.assert_equal(fourth.progression.restore_v6(open_data, fourth.registry)[1], "", "S5.1-05 an open run loads")
	t.assert_true(not fourth.state(id).completed and not fourth.state(id).reported, "S5.1-05 an open run stays open and unreported")
	fourth.dispose()

func _test_report_policy_file(t: Node) -> void:
	var id := &"_s51_report_file"
	ContentRegistry._definitions[id] = _report_definition(id, true)
	var path := _fresh_file("s51_report")
	GameSession.start_new_game()
	var local := GameSession.get_local_player_id()
	t.assert_true(GameSession.start_quest(id), "S5.1-05 accept the report-required quest")
	GameSession.report_quest_event(T.COLLECT_ITEM, &"berry")
	t.assert_true(SaveManager.save_game(path), "S5.1-05 save before the report")
	var original := FileAccess.get_file_as_string(path)
	var collect := AchievementConditionDefinition.make_key(T.COLLECT_ITEM, &"berry")
	var talk := AchievementConditionDefinition.make_key(T.TALK_TO_NPC, &"milo")
	var completed := AchievementConditionDefinition.make_key(T.COMPLETE_QUEST, id)
	ContentRegistry._definitions[id] = _report_definition(id, false)
	t.assert_true(SaveManager.load_game(path), "S5.1-05 load under the no-report definition")
	t.assert_equal(FileAccess.get_file_as_string(path), original, "S5.1-05 loading does not rewrite the save")
	var stats := GameSession.get_achievement_system().state_for(local)
	t.assert_equal([stats.stat(collect), stats.stat(talk), stats.stat(completed)], [1, 0, 1],
		"S5.1-05 loading replays no fact (no extra collect, talk or completion)")
	var before := GameSession.settlement.storage.count(&"mushroom_stew")
	t.assert_true(GameSession.claim_quest_reward(id), "S5.1-05 the loaded run is claimed explicitly")
	t.assert_true(not GameSession.claim_quest_reward(id), "S5.1-05 once")
	t.assert_equal(GameSession.settlement.storage.count(&"mushroom_stew"), before + 1, "S5.1-05 one payment")
	var claimed_path := _fresh_file("s51_report_claimed")
	t.assert_true(SaveManager.save_game(claimed_path), "S5.1-05 save the paid run")
	t.assert_true(SaveManager.load_game(claimed_path), "S5.1-05 reload the paid run")
	var state: QuestState = GameSession.get_shared_quest_states().get(id)
	t.assert_true(state != null and state.completed and state.reported and state.reward_claimed and state.run_id == 1,
		"S5.1-05 the paid run survives save and reload")
	var definition := ContentRegistry.get_definition(id) as QuestDefinition
	var snapshot := QuestStateSnapshot.from_state(definition, state, &"", 3)
	var received := QuestStateSnapshot.from_payload(snapshot.to_payload(), ContentRegistry, local)
	t.assert_true(received.error_message.is_empty() and received.record == QuestSaveCodec.to_v6(state),
		"S5.1-05 the v21 snapshot carries the same run")
	t.assert_true(not GameSession.claim_quest_reward(id), "S5.1-05 the reloaded paid run cannot pay again")
	ContentRegistry._definitions.erase(id)

# S5.1-04 -------------------------------------------------------------------

func _test_achievement_order(t: Node) -> void:
	var id := &"_s51_reward"
	var definition := F.achievement(id, [F.condition(&"seen", F.OCCURRED, T.COLLECT_ITEM, &"mushroom_stew")])
	definition.reward_item_ids = [&"berry"]
	definition.reward_amounts = [2]
	var other := F.achievement(&"_s51_second", [F.condition(&"seen", F.OCCURRED, T.COLLECT_ITEM, &"water_drop")])
	var h := H.new([definition, other])
	var service := h.achievements
	var first_seen: Array = []
	var later_seen: Array = []
	var claims: Array[bool] = []
	var berries := h.players[&"player_a"].inventory.count(&"berry")
	var claim_once := func(owner: StringName, revision: int) -> void:
		first_seen.append([owner, revision])
		var record := service.state_for(owner).unlock_record(id)
		if record != null and record.reward_status == AchievementState.RewardStatus.PENDING:
			claims.append(service.claim_reward(owner, id, owner).success)
	service.achievement_state_changed.connect(claim_once)
	service.achievement_state_changed.connect(func(owner: StringName, revision: int) -> void: later_seen.append([owner, revision]))
	h.achieve(T.COLLECT_ITEM, &"player_a", &"mushroom_stew")
	t.assert_equal(claims, [true], "S5.1-04 the first subscriber claims the reward once")
	t.assert_equal(later_seen, [[&"player_a", 2], [&"player_a", 3]], "S5.1-04 the later subscriber sees increasing revisions")
	t.assert_equal(first_seen, later_seen, "S5.1-04 every subscriber sees the same sequence")
	t.assert_equal(h.players[&"player_a"].inventory.count(&"berry"), berries + 2, "S5.1-04 paid once")
	h.achieve(T.COLLECT_ITEM, &"player_a", &"mushroom_stew")
	h.achieve(T.COLLECT_ITEM, &"player_a", &"water_drop")
	h.achieve(T.COLLECT_ITEM, &"player_b", &"water_drop")
	var revisions: Array = later_seen.filter(func(e: Array) -> bool: return e[0] == &"player_a").map(func(e: Array) -> int: return e[1])
	var increasing := true
	for index in range(1, revisions.size()):
		increasing = increasing and revisions[index] > revisions[index - 1]
	t.assert_true(increasing, "S5.1-04 one owner's revisions never repeat or go back")
	t.assert_equal(revisions.back(), service.state_for(&"player_a").revision, "S5.1-04 the last announcement is the current revision")
	t.assert_equal(claims, [true], "S5.1-04 no further claim was possible")
	t.assert_equal(later_seen.filter(func(e: Array) -> bool: return e[0] == &"player_b").size(), 1, "S5.1-04 the other owner is announced once")
	# A retired instance announces nothing it still had queued.
	var retiring := H.new([definition])
	var announced: Array[int] = []
	var retired_system := retiring.achievements
	var retire_on_claim := func(owner: StringName, revision: int) -> void:
		announced.append(revision)
		if revision == 2:
			retired_system.claim_reward(owner, id, owner)
			retired_system.retire()
	retired_system.achievement_state_changed.connect(retire_on_claim)
	retiring.achieve(T.COLLECT_ITEM, &"player_a", &"mushroom_stew")
	t.assert_equal(announced, [2], "S5.1-04 a retired system drops its queued announcement")
	t.assert_equal(retired_system.state_for(&"player_a").revision, 3, "S5.1-04 the claim itself still committed")
	retired_system.achievement_state_changed.disconnect(retire_on_claim)
	retired_system = null
	retiring.dispose()
	service.achievement_state_changed.disconnect(claim_once)
	h.dispose()

func _test_achievement_order_session(t: Node) -> void:
	var id := &"_s51_session_reward"
	var definition := F.achievement(id, [F.condition(&"seen", F.OCCURRED, T.COLLECT_ITEM, &"mushroom_stew")])
	definition.reward_item_ids = [&"berry"]
	definition.reward_amounts = [1]
	ContentRegistry._definitions[id] = definition
	GameSession.start_new_game()
	var local := GameSession.get_local_player_id()
	var old_system := GameSession.get_achievement_system()
	var first_seen: Array[int] = []
	var later_seen: Array[int] = []
	var claims: Array[bool] = []
	var claim := func(owner: StringName, revision: int) -> void:
		first_seen.append(revision)
		if claims.is_empty():
			claims.append(GameSession.claim_achievement_reward_command(owner, id).success)
	var later := func(_owner: StringName, revision: int) -> void: later_seen.append(revision)
	GameSession.achievement_state_changed.connect(claim)
	GameSession.achievement_state_changed.connect(later)
	var berries := GameSession.player.inventory.count(&"berry")
	GameSession.report_quest_event(T.COLLECT_ITEM, &"mushroom_stew")
	t.assert_equal(claims, [true], "S5.1-04 a GameSession subscriber claims during the announcement")
	t.assert_true(later_seen.size() == 2 and later_seen[0] < later_seen[1], "S5.1-04 later GameSession subscribers see increasing revisions")
	t.assert_equal(first_seen, later_seen, "S5.1-04 both GameSession subscribers see the same order")
	t.assert_equal(later_seen.back(), GameSession.get_achievement_system().state_for(local).revision, "S5.1-04 the last revision is current")
	t.assert_equal(GameSession.player.inventory.count(&"berry"), berries + 1, "S5.1-04 the reward is paid once")
	GameSession.achievement_state_changed.disconnect(claim)
	GameSession.start_new_game()
	var relayed := later_seen.size()
	old_system.achievement_state_changed.emit(local, 99)
	t.assert_equal(later_seen.size(), relayed, "S5.1-04 a replaced system no longer reaches GameSession subscribers")
	GameSession.achievement_state_changed.disconnect(later)
	ContentRegistry._definitions.erase(id)
	GameSession.start_new_game()

# S5.1-06 -------------------------------------------------------------------

func _test_baseline_unique(t: Node) -> void:
	var batch := QuestBaselineBatch.new()
	var empty := AchievementStateSnapshot.from_state(&"player_a", null)
	t.assert_true(batch.begin(1, true, 1), "S5.1-06 baseline begins")
	t.assert_true(batch.record_quest(1, &"", &"first"), "S5.1-06 the first record counts")
	t.assert_equal([batch.quest_count, batch.keys.size()], [1, 1], "S5.1-06 only the unique record counts")
	t.assert_true(not batch.record_quest(1, &"", &"first"), "S5.1-06 a duplicate record is refused")
	t.assert_true(not batch.finish(1, 2), "S5.1-06 one unique record cannot finish a batch of two")
	t.assert_true(not batch.complete and batch.keys.is_empty(), "S5.2 the failed batch clears staging")
	t.assert_true(batch.begin(2, true, 1), "S5.2 a failed batch can be replaced")
	t.assert_true(batch.record_quest(2, &"", &"first") and batch.record_quest(2, &"player_a", &"first"),
		"S5.1-06 the same quest of another owner is its own record")
	t.assert_true(batch.record_achievement(2, empty) and batch.finish(2, 2), "two unique quests and one achievement complete")
	t.assert_true(not batch.record_quest(2, &"", &"late"), "S5.1-06 a record after the end is refused")
	var zero := QuestBaselineBatch.new()
	t.assert_true(zero.begin(4, true, 1) and zero.record_achievement(4, empty) and zero.finish(4, 0),
		"S5.1-06 an empty baseline with an explicit empty achievement completes")
	var missing := QuestBaselineBatch.new()
	missing.begin(5, true, 1)
	missing.record_quest(5, &"", &"a")
	missing.record_achievement(5, empty)
	t.assert_true(not missing.finish(5, 2), "S5.1-06 a missing quest keeps the batch incomplete")
	t.assert_true(not missing.begin(6, false, 1), "S5.1-06 another session's begin is ignored")
	t.assert_true(not missing.begin(5, true, 1) and not missing.begin(4, true, 1), "S5.1-06 a late begin is ignored")
	t.assert_true(not missing.record_quest(4, &"", &"b"), "S5.1-06 a late batch's record is ignored")
	t.assert_true(missing.begin(1, true, 2), "S5.1-06 a new transport generation starts over")
	t.assert_true(missing.record_quest(1, &"", &"a") and missing.record_quest(1, &"", &"b")
		and missing.record_achievement(1, empty) and missing.finish(1, 2), "S5.1-06 the following normal batch completes")

# S5.1-03 -------------------------------------------------------------------

func _test_return_seed(t: Node) -> void:
	var boot := preload("res://core/boot.tscn").instantiate() as AppRoot
	t.add_child(boot)
	await t.get_tree().process_frame
	await t.get_tree().process_frame
	GameSession.start_new_game()
	var use := AchievementConditionDefinition.make_key(T.USE_ITEM, &"return_seed")
	var done := AchievementConditionDefinition.make_key(T.COMPLETE_ADVENTURE, &"sewer_region")
	# adventure_finished: the review scenario.
	var actor := await _enter_sewer(t)
	if actor == null:
		boot.queue_free()
		await t.get_tree().process_frame
		SceneRouter.register_world_layer(null)
		return
	var local := GameSession.get_local_player_id()
	var bag := GameSession.player.inventory
	var before := bag.count(&"return_seed")
	var finished_path := _fresh_file("s51_seed_finished")
	var phase_path := _fresh_file("s51_seed_phase")
	var saves: Array = []
	var seen_in_bag: Array = []
	var facts: Array[StringName] = []
	var on_fact := func(event: GameplayEvent) -> void:
		facts.append(StringName("%s:%s" % [T.find_key(event.type), event.target_id]))
		saves.append(["fact", SaveManager.can_save().success])
	var on_bag := func() -> void:
		var state := GameSession.get_achievement_system().state_for(local)
		seen_in_bag.append([bag.count(&"return_seed"), state.stat(use), state.stat(done), SaveManager.can_save().success])
	var on_phase := func() -> void:
		if GameSession.phase == GameSession.Phase.SETTLEMENT:
			saves.append(["phase", SaveManager.save_game(phase_path)])
	var on_finished := func(result: AdventureSession.Result, _message: String) -> void:
		saves.append(["finished", result == AdventureSession.Result.RETURN_ITEM_ESCAPE and SaveManager.save_game(finished_path)])
	GameSession.subscribe_gameplay_events(on_fact)
	bag.changed.connect(on_bag, CONNECT_ONE_SHOT)
	GameSession.phase_changed.connect(on_phase, CONNECT_ONE_SHOT)
	GameSession.adventure_finished.connect(on_finished, CONNECT_ONE_SHOT)
	t.assert_true(actor.begin_return_channel(), "S5.1-03 the seed channel begins")
	actor.return_channel = actor.return_channel_required
	var returned := NetworkManager.complete_return_item(actor)
	GameSession.unsubscribe_gameplay_events(on_fact)
	t.assert_true(returned.success, "S5.1-03 the offline return succeeds")
	t.assert_equal(facts, [&"COMPLETE_ADVENTURE:sewer_region", &"USE_ITEM:return_seed"], "S5.1-03 one completion and one seed use")
	t.assert_equal(saves, [["fact", false], ["fact", false], ["phase", true], ["finished", true]],
		"S5.1-03 saves are refused during the facts and allowed from the phase change and the finish signal")
	t.assert_equal(seen_in_bag, [[before - 1, 1, 1, false]], "S5.1-03 the bag signal sees the seed and both facts; saving there is refused")
	for path in [phase_path, finished_path]:
		var prepared := SaveManager.prepare_load(path)
		var stored: Array = []
		if prepared.success:
			var snapshot: SessionSnapshot = prepared.snapshot
			var achievements := snapshot.progression.get_personal_progression(local).achievements
			stored = [snapshot.player.inventory.count(&"return_seed"), achievements.stat(use), achievements.stat(done)]
		t.assert_equal(stored, [before - 1, 1, 1], "S5.1-03 the save holds the spent seed with both facts: %s" % path)
	# Duplicate completion: nothing more is consumed or recorded.
	var stats := GameSession.get_achievement_system().state_for(local)
	t.assert_true(not NetworkManager.complete_return_item(actor).success, "S5.1-03 a second completion is refused")
	t.assert_true(not NetworkManager.request_return_to_settlement(AdventureSession.Result.RETURN_ITEM_ESCAPE).success,
		"S5.1-03 an offline return-item result without a channel is refused")
	t.assert_equal([bag.count(&"return_seed"), stats.stat(use), stats.stat(done)], [before - 1, 1, 1],
		"S5.1-03 refused completions consume and record nothing")
	# Failed consumption: the model is not finished and nothing is recorded.
	actor = await _enter_sewer(t)
	if actor != null:
		var count := bag.count(&"return_seed")
		var guard := bag.mutation_guard
		bag.mutation_guard = func() -> bool: return false
		actor.begin_return_channel()
		actor.return_channel = actor.return_channel_required
		var refused := NetworkManager.complete_return_item(actor)
		bag.mutation_guard = guard
		t.assert_true(not refused.success and GameSession.adventure.active_session != null, "S5.1-03 a failed seed removal keeps the expedition")
		t.assert_equal([bag.count(&"return_seed"), stats.stat(use), stats.stat(done)], [count, 1, 1],
			"S5.1-03 a failed seed removal records nothing")
		actor._cancel_return_channel()
		# Cancelled channel: no seed, no fact.
		actor.begin_return_channel()
		actor._cancel_return_channel()
		t.assert_true(not NetworkManager.complete_return_item(actor).success, "S5.1-03 a cancelled channel cannot complete")
		t.assert_equal([bag.count(&"return_seed"), stats.stat(use)], [count, 1], "S5.1-03 a cancelled channel consumes nothing")
		# The model commits but the Settlement scene fails: the seed stays spent
		# with its use recorded, and the failure is reported as the scene's.
		var layer := boot.world_layer
		var scene_path := _fresh_file("s51_seed_scene")
		var drop_layer := func(_result: AdventureSession.Result, _message: String) -> void: SceneRouter.register_world_layer(null)
		GameSession.adventure_finished.connect(drop_layer, CONNECT_ONE_SHOT)
		actor.begin_return_channel()
		actor.return_channel = actor.return_channel_required
		var scene_failure := NetworkManager.complete_return_item(actor)
		SceneRouter.register_world_layer(layer)
		t.assert_equal([scene_failure.success, scene_failure.message],
			[false, "Returned to the Settlement, but its scene could not be loaded"], "S5.1-03 a scene failure is reported as its own")
		t.assert_true(GameSession.phase == GameSession.Phase.SETTLEMENT and GameSession.adventure.active_session == null,
			"S5.1-03 the model transition stands")
		t.assert_equal([bag.count(&"return_seed"), stats.stat(use), stats.stat(done)], [count - 1, 2, 2],
			"S5.1-03 the seed and both facts agree after a scene failure")
		t.assert_true(SaveManager.save_game(scene_path), "S5.1-03 the committed return can be saved")
		t.assert_true(SceneRouter.go_to_settlement(), "S5.1-03 the Settlement scene loads on retry")
	# Normal escape keeps its seed and records only the completion.
	actor = await _enter_sewer(t)
	if actor != null:
		var seeds := bag.count(&"return_seed")
		var completions := stats.stat(done)
		t.assert_true(NetworkManager.request_return_to_settlement(AdventureSession.Result.NORMAL_ESCAPE).success, "S5.1-03 a normal escape returns")
		t.assert_equal([bag.count(&"return_seed"), stats.stat(use), stats.stat(done)], [seeds, stats.stat(use), completions + 1],
			"S5.1-03 a normal escape spends no seed")
	boot.queue_free()
	await t.get_tree().process_frame
	SceneRouter.register_world_layer(null)

func _enter_sewer(t: Node) -> PlayerActor:
	if GameSession.phase != GameSession.Phase.SETTLEMENT:
		GameSession.start_new_game()
	if SceneRouter.current_world_id() != &"settlement":
		SceneRouter.go_to_settlement()
	var context := GameSession.request_adventure_from_exit(&"sewer_gate", &"sewer_region")
	if context == null or not SceneRouter.go_to_adventure(context):
		t.assert_true(false, "S5.1-03 the sewer field is presented")
		return null
	await t.get_tree().process_frame
	await t.get_tree().process_frame
	var actor := NetworkManager.authoritative_actor(1)
	t.assert_true(actor != null, "S5.1-03 the authoritative field actor exists")
	if actor == null:
		return null
	actor.set_physics_process(false)
	if GameSession.player.inventory.count(&"return_seed") < 1:
		GameSession.player.inventory.add_item(&"return_seed", 1)
	return actor
