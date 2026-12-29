extends RefCounted
## STEP 6.2: the shipped achievements, each earned through the facts its
## description promises, in the live session.

const T := QuestObjectiveDefinition.ObjectiveType
const K := AchievementConditionDefinition.Kind
const C := AchievementDefinition.Category
const R := AchievementState.RewardStatus

## id -> [category, hidden, conditions [id, kind, type, target ("" = all), threshold], rewards].
const CONTRACT := {
	&"first_collection": [C.COLLECTION, false, [[&"collect_any", K.EVENT_OCCURRED, T.COLLECT_ITEM, &"", 1]], {}],
	&"jaywalking": [C.COMBAT, true, [[&"push_into_traffic", K.EVENT_OCCURRED, T.PIGEON_TRAFFIC_KILL, &"", 1]], {}],
	&"first_hunt": [C.COMBAT, false, [[&"defeat_any", K.EVENT_OCCURRED, T.KILL_ENEMY, &"", 1]], {&"berry": 2}],
	&"safe_return": [C.EXPLORATION, false, [[&"return_any", K.EVENT_OCCURRED, T.COMPLETE_ADVENTURE, &"", 1]], {}],
	&"first_upgrade": [C.SETTLEMENT, false, [[&"upgrade_any", K.EVENT_OCCURRED, T.UPGRADE_FACILITY, &"", 1]], {}],
	&"first_craft": [C.SETTLEMENT, false, [[&"craft_any", K.EVENT_OCCURRED, T.CRAFT_ITEM, &"", 1]], {}],
	&"first_discovery": [C.EXPLORATION, false, [[&"discover_any", K.EVENT_OCCURRED, T.DISCOVER_POINT, &"", 1]], {}],
	&"meet_the_resident": [C.SETTLEMENT, false, [[&"talk_to_milo", K.EVENT_OCCURRED, T.TALK_TO_NPC, &"milo", 1]], {}],
	&"first_quest": [C.QUEST, false, [[&"complete_any", K.EVENT_OCCURRED, T.COMPLETE_QUEST, &"", 1]], {}],
	&"resource_collector": [C.COLLECTION, false, [[&"collect_total", K.STAT_THRESHOLD, T.COLLECT_ITEM, &"", 30]], {}],
	&"expedition_survivor": [C.SURVIVAL, false, [[&"survive_total", K.STAT_THRESHOLD, T.SURVIVE_DURATION, &"survive_seconds", 600]], {}],
	&"field_veteran": [C.COMBAT, false, [[&"kill_beetles", K.STAT_THRESHOLD, T.KILL_ENEMY, &"sewer_beetle", 5],
		[&"kill_frogs", K.STAT_THRESHOLD, T.KILL_ENEMY, &"frog", 2], [&"return_successfully", K.STAT_THRESHOLD, T.COMPLETE_ADVENTURE, &"", 3]],
		{&"mushroom_stew": 1}],
	&"emergency_escape": [C.SPECIAL, true, [[&"use_return_seed", K.EVENT_OCCURRED, T.USE_ITEM, &"return_seed", 1]], {}],
}

var _t: Node

func run(t: Node) -> void:
	_t = t
	NetworkManager.leave_game()
	_test_contract()
	_test_one_shots()
	_test_totals()
	_test_field_veteran()
	_test_hidden()
	_test_rewards()
	GameSession.start_new_game()

func _test_contract() -> void:
	var shipped := ContentRegistry.all_definitions().filter(func(d: ContentDefinition) -> bool: return d is AchievementDefinition)
	_t.assert_equal(shipped.size(), CONTRACT.size(), "every shipped achievement is under contract")
	for achievement: AchievementDefinition in shipped:
		var conditions := achievement.conditions.map(func(c: AchievementConditionDefinition) -> Array:
			return [c.condition_id, c.kind, c.event_type, c.target_id, c.threshold])
		var rewards := {}
		for index in achievement.reward_item_ids.size():
			rewards[achievement.reward_item_ids[index]] = achievement.reward_amounts[index]
		_t.assert_equal([achievement.category, achievement.hidden, conditions, rewards], CONTRACT.get(achievement.id), "%s keeps its contract" % achievement.id)
		_t.assert_true(achievement.conditions.all(func(c: AchievementConditionDefinition) -> bool: return c.all_targets == c.target_id.is_empty()),
			"%s says 'all targets' explicitly" % achievement.id)
		_t.assert_true(not achievement.title.is_empty() and not achievement.description.is_empty(), "%s has player text" % achievement.id)

func _event(type: T, target: StringName, amount := 1) -> void:
	GameSession.report_quest_event(type, target, amount)

func _record() -> AchievementState:
	return GameSession.get_achievement_system().state_for(GameSession.get_local_player_id())

func _unlocked() -> Array:
	var ids := _record().unlocked.keys().map(func(id: StringName) -> String: return String(id))
	ids.sort()
	return ids

func _test_one_shots() -> void:
	for pigeon in [&"pigeon_diver", &"pigeon_bruiser"]:
		GameSession.start_new_game()
		_event(T.KILL_ENEMY, pigeon)
		_t.assert_equal(_unlocked(), ["first_hunt"], "ordinary pigeon kills do not award jaywalking")
		var system := GameSession.get_achievement_system()
		var local := GameSession.get_local_player_id()
		var view := system.presentation_for(local, &"jaywalking")
		_t.assert_equal([view.concealed, view.title, view.description, view.conditions], [true, "", "", []], "ordinary kills reveal no clues")
		_event(T.PIGEON_TRAFFIC_KILL, pigeon)
		view = system.presentation_for(local, &"jaywalking")
		_t.assert_true(not view.concealed and view.title == "The Price of Jaywalking" and not view.description.is_empty() and view.conditions.size() == 1, "traffic kill reveals the title and condition")
		_t.assert_equal(_unlocked(), ["first_hunt", "jaywalking"], "either pigeon qualifies")
	for entry: Array in [[T.COLLECT_ITEM, &"clean_pebble", "first_collection"], [T.KILL_ENEMY, &"frog", "first_hunt"],
			[T.COMPLETE_ADVENTURE, &"forest_region", "safe_return"], [T.CRAFT_ITEM, &"leaf_hat", "first_craft"],
			[T.DISCOVER_POINT, &"sewer_ladder", "first_discovery"], [T.TALK_TO_NPC, &"milo", "meet_the_resident"]]:
		GameSession.start_new_game()
		_event(entry[0], entry[1])
		_t.assert_equal(_unlocked(), [entry[2]], "%s alone unlocks %s" % [T.keys()[entry[0]], entry[2]])
		var first := _record().unlock_record(StringName(entry[2])).unlocked_at_utc
		_event(entry[0], entry[1])
		_t.assert_true(_unlocked() == [entry[2]] and _record().unlock_record(StringName(entry[2])).unlocked_at_utc == first, "once")
	GameSession.start_new_game()
	GameSession.settlement.storage.add_item(&"rusty_scrap", 3)
	GameSession.upgrade_facility(&"workbench")
	_t.assert_equal(_unlocked(), ["first_upgrade"], "a paid upgrade unlocks first_upgrade")
	GameSession.upgrade_facility(&"workbench")
	_t.assert_equal(_record().stat(AchievementConditionDefinition.make_key(T.UPGRADE_FACILITY, &"workbench")), 1, "a refused upgrade is no event")
	GameSession.start_new_game()
	GameSession.start_quest(&"sewer_supplies")
	_t.assert_equal(_unlocked(), [], "accepting a quest completes nothing")
	GameSession.settlement.storage.add_item(&"rusty_scrap", 3)
	_event(T.COLLECT_ITEM, &"rusty_scrap", 3)
	GameSession.upgrade_facility(&"workbench")
	_t.assert_equal(_unlocked(), ["first_collection", "first_quest", "first_upgrade"], "finishing one unlocks first_quest before any reward")

func _test_totals() -> void:
	GameSession.start_new_game()
	_event(T.COLLECT_ITEM, &"berry", 14)
	_event(T.COLLECT_ITEM, &"moss_fiber", 15)
	GameSession.get_local_player().inventory.add_item(&"berry", 5)
	_t.assert_true(not _unlocked().has("resource_collector"), "29 gathered, whatever the bag holds")
	_event(T.COLLECT_ITEM, &"rusty_scrap")
	_t.assert_true(_unlocked().has("resource_collector"), "the thirtieth resource counts across kinds")
	var system := GameSession.get_achievement_system()
	_t.assert_equal(system.presentation_for(GameSession.get_local_player_id(), &"expedition_survivor").conditions[0].progress, 0, "no survival time in the settlement")
	_event(T.SURVIVE_DURATION, &"survive_seconds", 599)
	_t.assert_true(not _unlocked().has("expedition_survivor"), "599 seconds are not ten minutes")
	_event(T.SURVIVE_DURATION, &"survive_seconds", 1)
	_t.assert_true(_unlocked().has("expedition_survivor"), "600 are")

func _test_field_veteran() -> void:
	GameSession.start_new_game()
	var local := GameSession.get_local_player_id()
	var system := GameSession.get_achievement_system()
	var announced: Array[StringName] = []
	var listen := func(_player: StringName, id: StringName, _cause: int) -> void: announced.append(id)
	system.achievement_unlocked.connect(listen)
	_event(T.KILL_ENEMY, &"sewer_beetle", 5)
	_event(T.KILL_ENEMY, &"frog", 1)
	_event(T.COMPLETE_ADVENTURE, &"sewer_region")
	var view := system.presentation_for(local, &"field_veteran")
	_t.assert_equal([view.unlocked, view.conditions.map(func(c: Dictionary) -> Array: return [c.progress, c.threshold])],
		[false, [[5, 5], [1, 2], [1, 3]]], "each condition shows its own progress")
	_event(T.KILL_ENEMY, &"frog", 1)
	_event(T.COMPLETE_ADVENTURE, &"forest_region")
	_t.assert_true(not announced.has(&"field_veteran"), "two of three conditions are not enough")
	_event(T.COMPLETE_ADVENTURE, &"sewer_region")
	_event(T.KILL_ENEMY, &"frog", 5)
	_event(T.COMPLETE_ADVENTURE, &"sewer_region")
	_t.assert_equal(announced.count(&"field_veteran"), 1, "the last condition unlocks it, once")
	system.achievement_unlocked.disconnect(listen)
	var path := "user://s62_veteran_%d.json" % Time.get_ticks_usec()
	_t.assert_true(SaveManager.save_game(path) and SaveManager.load_game(path), "save and load the veteran")
	var kept := _record().unlock_record(&"field_veteran")
	_t.assert_equal([kept.cause, kept.reward_status], [AchievementState.Cause.LIVE_EVENT, R.PENDING], "the unlock and its pending reward survive")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func _test_hidden() -> void:
	GameSession.start_new_game()
	var local := GameSession.get_local_player_id()
	var system := GameSession.get_achievement_system()
	_event(T.USE_ITEM, &"berry")
	_event(T.COMPLETE_ADVENTURE, &"sewer_region")
	var view := system.presentation_for(local, &"emergency_escape")
	_t.assert_equal([view.concealed, view.title, view.description, view.conditions], [true, "", "", []], "owning a seed or coming home another way reveals nothing")
	_event(T.USE_ITEM, &"return_seed")
	view = system.presentation_for(local, &"emergency_escape")
	_t.assert_equal([view.concealed, view.title, view.unlocked], [false, "Homeward Bound", true], "the spent seed reveals it")

func _test_rewards() -> void:
	GameSession.start_new_game()
	var local := GameSession.get_local_player_id()
	var bag := GameSession.get_local_player().inventory
	var key := AchievementConditionDefinition.make_key(T.COLLECT_ITEM, &"")
	_t.assert_true(not GameSession.claim_achievement_reward_command(local, &"first_hunt").success, "a locked achievement pays nothing")
	_event(T.KILL_ENEMY, &"sewer_beetle")
	_t.assert_equal(_record().unlock_record(&"first_hunt").reward_status, R.PENDING, "the reward waits for its owner")
	var kept := bag.to_array()
	var junk: Array[ItemStack] = []
	for slot in bag.slots().size():
		junk.append(ItemStack.new(&"clean_pebble", ContentRegistry.get_item(&"clean_pebble").max_stack))
	bag.initialize(junk, bag.slots().size())
	_t.assert_equal([GameSession.claim_achievement_reward_command(local, &"first_hunt").code, _record().unlock_record(&"first_hunt").reward_status],
		[&"reward_inventory_rejected", R.PENDING], "a full bag leaves it waiting")
	bag.restore(kept)
	var berries := bag.count(&"berry")
	_t.assert_true(GameSession.claim_achievement_reward_command(local, &"first_hunt").success, "space pays it")
	_t.assert_equal([bag.count(&"berry") - berries, _record().unlock_record(&"first_hunt").reward_status, _record().stat(key)], [2, R.CLAIMED, 0],
		"two berries, claimed, and nothing counted as gathered")
	_t.assert_true(not GameSession.claim_achievement_reward_command(local, &"first_hunt").success and not _unlocked().has("first_collection"), "once")
