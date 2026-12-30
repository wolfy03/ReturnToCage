extends RefCounted
## STEP 6.2: the shipped quests, not fixtures. Pins what players' saves depend
## on (IDs, scopes, objectives, rewards), proves each goal has a source in the
## shipped worlds, and drives accept, stages, report, reward and repeat through
## GameSession's command path. Real input plays the same content in
## production_playthrough_probe.

const T := QuestObjectiveDefinition.ObjectiveType
const S := QuestDefinition.Scope
const P := QuestDefinition.StartPolicy
const B := &"player_bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
const C := &"player_cccccccccccccccccccccccccccccccc"
const PEER_B := 42
const PEER_C := 43

## id -> [scope, category, start policy, report NPC, repeatable, objectives
## [id, type, target, amount, stage], rewards, prerequisites, follow-ups].
const CONTRACT := {
	&"lost_hamster": [S.PARTY, QuestDefinition.Category.MAIN, P.AUTO, &"bori", false,
		[[&"find_bori", T.TALK_TO_NPC, &"bori", 1, 0]], {}, [], [&"village_crate"]],
	&"village_crate": [S.PARTY, QuestDefinition.Category.MAIN, P.NPC, &"bori", false,
		[[&"ask_podo", T.TALK_TO_NPC, &"podo", 1, 0]], {}, [], [&"village_bench"]],
	&"village_bench": [S.PARTY, QuestDefinition.Category.MAIN, P.NPC, &"bori", false,
		[[&"find_bark", T.COLLECT_ITEM, &"tree_bark", 1, 0]], {}, [], [&"village_escort"]],
	&"village_escort": [S.PARTY, QuestDefinition.Category.MAIN, P.NPC, &"bori", false,
		[[&"clear_frog", T.KILL_ENEMY, &"frog", 1, 0]], {}, [], []],
	&"village_message": [S.PERSONAL, QuestDefinition.Category.SIDE, P.NPC, &"bori", false,
		[[&"tell_podo", T.TALK_TO_NPC, &"podo", 1, 0]], {&"clean_pebble": 6}, [], []],
	&"village_berries": [S.PERSONAL, QuestDefinition.Category.SIDE, P.NPC, &"bori", true,
		[[&"pick_berries", T.COLLECT_ITEM, &"berry", 2, 0]], {&"clean_pebble": 4, &"mushroom_stew": 1}, [], []],
	&"sewer_supplies": [S.PARTY, QuestDefinition.Category.SIDE, P.EXPLICIT, &"", false,
		[[&"collect_rusty_scrap", T.COLLECT_ITEM, &"rusty_scrap", 3, 0], [&"upgrade_workbench", T.UPGRADE_FACILITY, &"workbench", 1, 0]],
		{&"mushroom_stew": 1}, [], []],
	&"sewer_route_survey": [S.PARTY, QuestDefinition.Category.MAIN, P.NPC, &"milo", false,
		[[&"clear_beetles", T.KILL_ENEMY, &"sewer_beetle", 2, 0], [&"survey_ladder", T.DISCOVER_POINT, &"sewer_ladder", 1, 0]],
		{&"water_drop": 2, &"berry": 2}, [], [&"forest_pathfinder"]],
	&"forest_pathfinder": [S.PARTY, QuestDefinition.Category.MAIN, P.NPC, &"milo", false,
		[[&"forest_berries", T.COLLECT_ITEM, &"berry", 3, 0], [&"forest_moss", T.COLLECT_ITEM, &"moss_fiber", 2, 0],
			[&"defeat_frog", T.KILL_ENEMY, &"frog", 1, 1], [&"survey_overlook", T.DISCOVER_POINT, &"forest_overlook", 1, 2]],
		{&"mushroom_stew": 2, &"water_drop": 2}, [&"sewer_route_survey"], [&"moving_label"]],
	&"moving_label": [S.PARTY, QuestDefinition.Category.MAIN, P.NPC, &"milo", false,
		[[&"ask_bori", T.TALK_TO_NPC, &"bori", 1, 0], [&"tell_podo", T.TALK_TO_NPC, &"podo", 1, 1]],
		{&"clean_pebble": 6, &"mushroom_stew": 2}, [&"forest_pathfinder"], []],
	&"moss_supply_request": [S.PERSONAL, QuestDefinition.Category.SIDE, P.NPC, &"", true,
		[[&"gather_moss", T.COLLECT_ITEM, &"moss_fiber", 5, 0]], {&"water_drop": 1}, [], []],
	&"frog_hunter": [S.PERSONAL, QuestDefinition.Category.SIDE, P.NPC, &"milo", false,
		[[&"defeat_frogs", T.KILL_ENEMY, &"frog", 2, 0]], {&"mushroom_stew": 1, &"berry": 2}, [], []],
	&"berry_supplies": [S.PERSONAL, QuestDefinition.Category.SIDE, P.EXPLICIT, &"milo", false,
		[[&"gather_berries", T.COLLECT_ITEM, &"berry", 5, 0]], {&"water_drop": 1, &"mushroom_stew": 1}, [], []],
}

var _t: Node
var _local: StringName

func run(t: Node) -> void:
	_t = t
	NetworkManager.leave_game()
	GameSession.start_new_game()
	_local = GameSession.get_local_player_id()
	_test_contract()
	_test_sources()
	_test_main_chain()
	_test_old_world_unlock()
	_test_ownership()
	_test_repeat()
	_test_full_bag()
	_test_spent_workbench()
	_test_prior_help()
	GameSession.start_new_game()

func _test_contract() -> void:
	_t.assert_equal(ContentRegistry.all_definitions().size(), 130, "the registry includes the crash and village chain")
	var bat := ContentRegistry.get_definition(&"bat") as EnemyDefinition
	_t.assert_true(bat != null and bat.loot_table_id == &"bat_loot"
			and ContentRegistry.get_definition(bat.loot_table_id) is LootTableDefinition, "bat drops use the shipped loot table")
	_t.assert_true(ContentRegistry.validate_all().is_empty(), "the shipped set validates, graph included")
	var shipped: Array[StringName] = []
	for definition in ContentRegistry.all_definitions():
		if definition is QuestDefinition:
			shipped.append(definition.id)
	_t.assert_equal(shipped.size(), CONTRACT.size(), "every shipped quest is under contract")
	for id: StringName in CONTRACT:
		var quest := ContentRegistry.get_definition(id) as QuestDefinition
		_t.assert_true(quest != null, "%s is shipped" % id)
		if quest == null:
			continue
		var objectives := quest.objectives.map(func(o: QuestObjectiveDefinition) -> Array:
			return [o.objective_id, o.type, o.target_id, o.required_amount, o.stage])
		var rewards := {}
		for index in quest.reward_item_ids.size():
			rewards[quest.reward_item_ids[index]] = quest.reward_amounts[index]
		_t.assert_equal([quest.scope, quest.category, quest.start_policy, quest.report_npc_id, quest.repeatable, objectives, rewards,
			Array(quest.prerequisite_quest_ids), Array(quest.follow_up_quest_ids)], CONTRACT[id], "%s keeps its contract" % id)
		_t.assert_equal([quest.report_required, quest.offer_npc_id], [not quest.report_npc_id.is_empty(), (&"bori" if id in [&"village_message", &"village_berries", &"village_crate", &"village_bench", &"village_escort"] else &"milo") if quest.start_policy == P.NPC else &""],
			"%s names its residents" % id)
		_t.assert_true(not quest.title.is_empty() and not quest.description.is_empty() \
			and quest.objectives.all(func(o: QuestObjectiveDefinition) -> bool: return not o.description.is_empty()), "%s has player text" % id)

## A registered target proves nothing: each goal needs a spawn, a cache or an
## escape marker in a region that a new game can enter.
func _test_sources() -> void:
	var start := GameSession.get_start_definition()
	var found := {T.COLLECT_ITEM: {}, T.KILL_ENEMY: {}, T.DISCOVER_POINT: {}}
	var reachable := start.unlocked_regions.duplicate()
	if reachable.has(&"forest_region"):
		reachable.append_array(ForestRoute.ALL_REGIONS.slice(1))
	for region_id in reachable:
		var region := ContentRegistry.get_definition(region_id) as RegionDefinition
		var scene := (load(region.scene_path) as PackedScene).instantiate()
		for marker in scene.find_children("*", "Marker2D", true, false):
			if marker is FieldGatherPoint and marker.enabled:
				_add(found[T.COLLECT_ITEM], marker.item_id, marker.amount)
			elif marker is FieldEnemySpawnPoint and marker.enabled:
				_add(found[T.KILL_ENEMY], marker.enemy_id, 1)
			elif marker is RegionPoint and marker.kind == RegionPoint.Kind.ESCAPE:
				_add(found[T.DISCOVER_POINT], marker.point_id, 1)
		scene.free()
	for id: StringName in CONTRACT:
		for objective: Array in CONTRACT[id][5]:
			if found.has(objective[1]):
				_t.assert_true(found[objective[1]].get(objective[2], 0) > 0, "%s/%s has a source in an open region" % [id, objective[0]])
			elif objective[1] == T.UPGRADE_FACILITY:
				var facility := ContentRegistry.get_definition(objective[2]) as FacilityDefinition
				_t.assert_true(facility.max_level > start.facility_levels[objective[2]], "%s/%s can still be upgraded in a new game" % [id, objective[0]])
	# What one visit holds; the balance section of the report reads these.
	_t.assert_equal([found[T.COLLECT_ITEM], found[T.KILL_ENEMY]],
		[{&"rusty_scrap": 4, &"berry": 12, &"moss_fiber": 9, &"tree_bark": 11, &"clean_pebble": 10},
		{&"cave_spider": 1, &"sewer_beetle": 6, &"sewer_rat": 2, &"sewer_rat_shield": 1, &"sewer_rat_spear": 1, &"sewer_rat_bow": 1, &"frog": 5, &"caterpillar": 4}], "one visit to each region holds these")

func _add(counts: Dictionary, id: StringName, amount: int) -> void:
	counts[id] = counts.get(id, 0) + amount

# Commands ----------------------------------------------------------------------

func _state(id: StringName, player := _local) -> QuestState:
	return GameSession.progression.get_quest_state(id, player, ContentRegistry)

func _milo(player: StringName) -> QuestInteractionContext:
	return QuestInteractionContext.new(&"milo", player)

func _accept(id: StringName, player := _local, run := 0) -> CommandResult:
	return GameSession.start_quest_command(id, player, _milo(player), run)

func _report(id: StringName, player := _local, run := 1) -> CommandResult:
	return GameSession.report_quest_command(id, player, _milo(player), run)

func _claim(id: StringName, player := _local, run := 1) -> CommandResult:
	return GameSession.claim_quest_reward_command(id, player, run)

func _event(type: T, target: StringName, amount := 1, player := _local) -> void:
	GameSession.report_quest_event(type, target, amount, player)

func _progress(id: StringName, player := _local) -> Array:
	return _state(id, player).progress_by_objective_id.values()

# Cases -------------------------------------------------------------------------

func _test_main_chain() -> void:
	GameSession.start_new_game()
	var survey := &"sewer_route_survey"
	var forest := &"forest_pathfinder"
	_t.assert_true(not _accept(&"moving_label").success, "the address search waits for the forest")
	_t.assert_true(not GameSession.start_quest(survey), "the survey starts only in a conversation")
	_t.assert_equal(_accept(forest).code, &"prerequisite_incomplete", "the forest quest waits for the survey")
	_event(T.KILL_ENEMY, &"sewer_beetle", 2)
	_t.assert_true(_accept(survey).success and _progress(survey) == [0, 0], "the survey starts without earlier kills")
	_event(T.DISCOVER_POINT, &"sewer_ladder")
	_event(T.KILL_ENEMY, &"sewer_beetle")
	_t.assert_true(not _state(survey).completed, "one beetle is not enough")
	_event(T.KILL_ENEMY, &"sewer_beetle")
	_t.assert_true(_state(survey).completed and not _claim(survey).success, "the goals may come in any order; the reward waits for the report")
	_t.assert_true(_report(survey).success and _accept(forest).code == &"parent_reward_unclaimed", "a report alone does not open the forest quest")
	var storage := GameSession.settlement.storage
	var before := [storage.count(&"water_drop"), storage.count(&"berry")]
	var gathered := _collected()
	_t.assert_true(_claim(survey).success and not _claim(survey).success, "the shared reward is paid once")
	_t.assert_equal([storage.count(&"water_drop") - before[0], storage.count(&"berry") - before[1]], [2, 2], "into shared storage")
	_t.assert_equal(_collected(), gathered, "and is not a gathering event")
	_t.assert_true(_state(forest) == null and _accept(forest).success, "the follow-up is offered, never started by itself")
	_event(T.KILL_ENEMY, &"frog")
	_event(T.DISCOVER_POINT, &"forest_overlook")
	_t.assert_equal(_progress(forest), [0, 0, 0, 0], "later stages are not earned early")
	_event(T.COLLECT_ITEM, &"berry", 4)
	_event(T.COLLECT_ITEM, &"moss_fiber", 2)
	_t.assert_equal([_state(forest).active_stage(ContentRegistry.get_definition(forest)), _progress(forest)], [1, [3, 2, 0, 0]], "supplies open the second stage")
	_event(T.KILL_ENEMY, &"frog")
	_event(T.DISCOVER_POINT, &"forest_overlook")
	_t.assert_true(_state(forest).completed and _report(forest).success and _claim(forest).success, "the last stage completes the quest")
	var label := &"moving_label"
	_t.assert_true(_accept(label).success, "Milo offers the address search")
	GameSession.report_npc_conversation(_local, &"podo")
	GameSession.report_npc_conversation(_local, &"bori")
	_t.assert_equal(_progress(label), [1, 0], "Podo needs Bori's news first")
	GameSession.report_npc_conversation(_local, &"podo")
	_t.assert_true(_state(label).completed, "the merchant supplies the label")
	var quest := ContentRegistry.get_definition(label) as QuestDefinition
	_t.assert_true(not ContentText.quest_description(quest, false, false).contains("12 Windmill Lane")
		and ContentText.quest_description(quest, true, false).contains("12 Windmill Lane")
		and ContentText.quest_description(quest, true, true).contains("12 Windmill Lane"), "the address is revealed and retained")
	_t.assert_true(_report(label).success and _claim(label).success and not _claim(label).success, "the address reward is shared once")
	_t.assert_true(not _accept(survey, _local, 1).success and not _accept(forest, _local, 1).success, "the main quests do not repeat")

func _collected() -> int:
	var record := GameSession.get_achievement_system().state_for(_local)
	return record.stat(AchievementConditionDefinition.make_key(T.COLLECT_ITEM, &""))

## A world saved before the forest shipped has no gate to it.
func _test_old_world_unlock() -> void:
	GameSession.start_new_game()
	var progression := GameSession.progression
	progression.unlocked_regions.erase(&"forest_region")
	progression.unlocked_exits.erase(&"forest_gate")
	_accept(&"sewer_route_survey")
	_event(T.KILL_ENEMY, &"sewer_beetle", 2)
	_event(T.DISCOVER_POINT, &"sewer_ladder")
	_report(&"sewer_route_survey")
	_t.assert_true(not GameSession.can_use_exit(&"forest_gate", &"forest_region").success, "an old world starts without the forest")
	_claim(&"sewer_route_survey")
	_t.assert_true(GameSession.can_use_exit(&"forest_gate", &"forest_region").success, "the survey reward opens it")
	_t.assert_equal([progression.unlocked_regions.count(&"forest_region"), progression.unlocked_regions.has(&"sewer_region")], [1, true], "without touching other access")

func _test_ownership() -> void:
	GameSession.start_new_game()
	GameSession.attach_player(PEER_B, B)
	GameSession.attach_player(PEER_C, C)
	_accept(&"sewer_route_survey", B)
	for player in [_local, B]:
		_t.assert_true(_accept(&"frog_hunter", player).success and _accept(&"moss_supply_request", player).success, "each player accepts a personal quest")
	_event(T.KILL_ENEMY, &"frog", 2, B)
	_event(T.COLLECT_ITEM, &"moss_fiber", 5, B)
	_event(T.COLLECT_ITEM, &"moss_fiber", 1, _local)
	_event(T.KILL_ENEMY, &"sewer_beetle", 1, _local)
	_event(T.KILL_ENEMY, &"sewer_beetle", 1, C)
	_event(T.DISCOVER_POINT, &"sewer_ladder", 1, B)
	_t.assert_equal([_progress(&"frog_hunter", B), _progress(&"frog_hunter"), _state(&"frog_hunter", C)], [[2], [0], null], "a kill belongs to the player who made it")
	_t.assert_equal([_progress(&"moss_supply_request", B), _progress(&"moss_supply_request")], [[5], [1]], "gathering too")
	_t.assert_true(_state(&"sewer_route_survey").completed, "everyone's work adds up in the shared quest")
	var bags := [_local, B, C].map(func(player: StringName) -> int: return GameSession.get_player_state_by_player_id(player).inventory.count(&"berry"))
	_report(&"frog_hunter", B)
	_t.assert_true(not _claim(&"frog_hunter").success and _claim(&"frog_hunter", B).success, "only the hunter is paid")
	_t.assert_equal([_local, B, C].map(func(player: StringName) -> int: return GameSession.get_player_state_by_player_id(player).inventory.count(&"berry")),
		[bags[0], bags[1] + 2, bags[2]], "into the hunter's bag")
	var seen := GameSession.quest_snapshots_for_player(C).map(func(snapshot: QuestStateSnapshot) -> StringName: return snapshot.quest_id)
	_t.assert_equal(seen, [&"lost_hamster", &"sewer_route_survey"], "another player's personal quests are never sent")
	GameSession.detach_player(PEER_B)
	GameSession.detach_player(PEER_C)

func _test_repeat() -> void:
	GameSession.start_new_game()
	GameSession.attach_player(PEER_B, B)
	var id := &"moss_supply_request"
	var path := "user://s62_repeat_%d.json" % Time.get_ticks_usec()
	for run in [1, 2, 3]:
		_t.assert_true(_accept(id, B, run - 1).success, "run %d is accepted" % run)
		_t.assert_equal([_state(id, B).run_id, _progress(id, B), _state(id, B).completion_count, _state(id, B).claimed_count],
			[run, [0], run - 1, run - 1], "run %d starts empty and keeps the totals" % run)
		_event(T.COLLECT_ITEM, &"moss_fiber", 3, B)
		if run == 2:
			# Half-way: a reconnect and a save keep the run.
			GameSession.detach_player(PEER_B)
			_t.assert_true(SaveManager.save_game(path) and SaveManager.load_game(path), "save and load during run 2")
			GameSession.attach_player(PEER_B, B)
			_t.assert_equal([_state(id, B).run_id, _progress(id, B)], [2, [3]], "the run survives a reconnect and a load")
		_event(T.COLLECT_ITEM, &"moss_fiber", 2, B)
		if run > 1:
			_t.assert_equal(_claim(id, B, run - 1).code, &"run_changed", "a request for run %d cannot claim run %d" % [run - 1, run])
		var water := GameSession.get_player_state_by_player_id(B).inventory.count(&"water_drop")
		_t.assert_true(_claim(id, B, run).success and not _claim(id, B, run).success, "run %d is paid once" % run)
		_t.assert_equal([GameSession.get_player_state_by_player_id(B).inventory.count(&"water_drop") - water, _state(id, B).completion_count, _state(id, B).claimed_count],
			[1, run, run], "run %d adds one drop and one claim" % run)
	_t.assert_equal(_accept(id, B, 1).code, &"run_changed", "an old accept cannot start another run")
	GameSession.detach_player(PEER_B)
	for suffix in ["", SaveManager.BACKUP_SUFFIX]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path + suffix))

func _test_full_bag() -> void:
	GameSession.start_new_game()
	_accept(&"berry_supplies")
	_t.assert_equal(_progress(&"berry_supplies"), [0], "berries already in the bag are not gathered again")
	_event(T.COLLECT_ITEM, &"berry", 5)
	_report(&"berry_supplies")
	var bag := GameSession.get_local_player().inventory
	var kept := bag.to_array()
	var junk: Array[ItemStack] = []
	for slot in bag.slots().size():
		junk.append(ItemStack.new(&"clean_pebble", ContentRegistry.get_item(&"clean_pebble").max_stack))
	bag.initialize(junk, bag.slots().size())
	_t.assert_equal(_claim(&"berry_supplies").code, &"reward_inventory_rejected", "a full bag refuses the reward")
	_t.assert_true(not _state(&"berry_supplies").reward_claimed and bag.count(&"water_drop") == 0, "which stays claimable, in full")
	bag.remove_item(&"clean_pebble", ContentRegistry.get_item(&"clean_pebble").max_stack * 2)
	_t.assert_true(_claim(&"berry_supplies").success and bag.count(&"water_drop") == 1 and bag.count(&"mushroom_stew") == 1, "two free slots take it")
	bag.restore(kept)

func _test_spent_workbench() -> void:
	GameSession.start_new_game()
	GameSession.settlement.storage.add_item(&"rusty_scrap", 6)
	_t.assert_true(GameSession.upgrade_facility(&"workbench") and GameSession.start_quest(&"sewer_supplies"), "the bench is upgraded before the quest")
	_event(T.COLLECT_ITEM, &"rusty_scrap", 3)
	_t.assert_true(not GameSession.upgrade_facility(&"workbench") and _state(&"sewer_supplies").completed, "a pre-upgraded bench counts without a second upgrade")
	_t.assert_true(_accept(&"sewer_route_survey").success, "the main quests start regardless")
	_t.assert_true(QuestDisplay.unlocks(ContentRegistry.get_definition(&"sewer_route_survey")).is_empty(), "already open routes are not presented as rewards")
	var state := _state(&"sewer_supplies")
	state.progress_by_objective_id[&"upgrade_workbench"] = 0
	state.adopt_v5_flags(false, false)
	var saved := GameSession.export_persistent_state()
	saved["format_version"] = SaveManager.CURRENT_VERSION
	var snapshot := GameSession.prepare_persistent_restore(saved)
	_t.assert_true(snapshot.fatal_error.is_empty(), "restore bench save " + snapshot.fatal_error)
	_t.assert_true(GameSession.apply_persistent_snapshot(snapshot) and _state(&"sewer_supplies").completed, "old saves with a spent bench recover")

func _test_prior_help() -> void:
	GameSession.start_new_game()
	var bori := QuestInteractionContext.new(&"bori", _local)
	GameSession.attach_player(PEER_B, B)
	_event(T.COLLECT_ITEM, &"tree_bark", 1, B)
	_event(T.KILL_ENEMY, &"frog", 1, B)
	_event(T.TALK_TO_NPC, &"bori")
	for id: StringName in QuestDefinition.INTRO_CHAIN:
		if id != &"lost_hamster":
			_t.assert_true(GameSession.start_quest_command(id, _local, bori, 0).success, "start " + id)
		if id == &"village_crate":
			_event(T.TALK_TO_NPC, &"podo")
		_t.assert_true(_state(id).completed and _state(id).completion_count == 1, "credit earlier party work once for " + id)
		_t.assert_true(GameSession.report_quest_command(id, _local, bori, 1).success and _claim(id).success, "keep report and reward gates")
	_t.assert_true(_accept(&"frog_hunter", B).success and _progress(&"frog_hunter", B) == [0], "personal hunt still needs fresh kills")
