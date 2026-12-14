extends RefCounted
## STEP 6.2: saves written by the real STEP 6.1 build (write_step6_1_saves.gd)
## opened by this one, which ships five more quests and the first achievements.

const DIRECTORY := "res://tests/fixtures/step6_1_saves/"
const PLACEHOLDER := "player_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
const OTHER := &"player_bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
const T := QuestObjectiveDefinition.ObjectiveType
const R := AchievementState.RewardStatus
const NEW_QUESTS: Array[StringName] = [&"sewer_route_survey", &"forest_pathfinder", &"moss_supply_request", &"frog_hunter", &"berry_supplies"]

var _t: Node
var _local: StringName

func run(t: Node) -> void:
	_t = t
	NetworkManager.leave_game()
	GameSession.start_new_game()
	_local = GameSession.get_local_player_id()
	_test_quest_records()
	_test_new_quests()
	_test_statistics()
	_test_removed_repeatable()
	_test_refused_load()
	_test_before_statistics()
	GameSession.start_new_game()

func _raw(name: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(DIRECTORY + name + ".json").replace(PLACEHOLDER, String(_local)))

func _load_raw(data: Dictionary) -> bool:
	var path := "user://s62_upgrade_%d.json" % Time.get_ticks_usec()
	var stream := FileAccess.open(path, FileAccess.WRITE)
	stream.store_string(JSON.stringify(data))
	stream.close()
	var loaded := SaveManager.load_game(path)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	return loaded

func _state(id: StringName, player := _local) -> QuestState:
	return GameSession.progression.get_quest_state(id, player, ContentRegistry)

func _record(player := _local) -> AchievementState:
	return GameSession.progression.get_personal_progression(player).achievements

func _test_quest_records() -> void:
	for name: String in ["not_accepted", "in_progress", "goals_met", "claimed"]:
		var raw := _raw(name)
		_t.assert_true(_load_raw(raw), "a STEP 6.1 save opens: " + name)
		var written: Array = raw.shared.progression.quests
		var kept: Array = GameSession.export_persistent_state().shared.progression.quests
		_t.assert_equal(JSON.parse_string(JSON.stringify(kept)), written, "its shared quest records are unchanged: " + name)
		_t.assert_equal(GameSession.last_message, "Game loaded", "and need no repair: " + name)
	var state := _state(&"sewer_supplies")
	_t.assert_equal([state.run_id, state.completion_count, state.claimed_count, state.reported, state.reward_claimed], [1, 1, 1, true, true], "the paid bench quest stays paid")
	_t.assert_true(not GameSession.claim_quest_reward(&"sewer_supplies"), "and cannot be paid again")

func _test_new_quests() -> void:
	_t.assert_true(_load_raw(_raw("claimed")), "open the long-played world")
	var milo := QuestInteractionContext.new(&"milo", _local)
	for id in NEW_QUESTS:
		_t.assert_true(_state(id) == null, "%s was not started by the upgrade" % id)
		_t.assert_equal(GameSession.can_start_quest(id, milo).success, id != &"forest_pathfinder", "%s follows its own start rules" % id)
	var bag := GameSession.get_local_player().inventory.count(&"berry")
	GameSession.start_quest_command(&"berry_supplies", _local, milo, 0)
	_t.assert_true(bag > 0 and _state(&"berry_supplies").progress_by_objective_id.values() == [0], "berries gathered or carried before do not count")

## The old build counted events without having achievements to unlock.
func _test_statistics() -> void:
	var raw := _raw("claimed")
	_t.assert_true((raw.players[String(_local)].personal_progression.achievements.unlocked as Array).is_empty(), "the old save holds statistics and no unlock")
	var toasts: Array[StringName] = []
	var listen := func(player: StringName, _revision: int) -> void: toasts.append(player)
	GameSession.achievement_state_changed.connect(listen)
	_t.assert_true(_load_raw(raw), "open it")
	GameSession.achievement_state_changed.disconnect(listen)
	var ids := _record().unlocked.keys().map(func(id: StringName) -> String: return String(id))
	ids.sort()
	_t.assert_equal(ids, ["first_collection", "first_hunt", "first_quest", "first_upgrade", "meet_the_resident", "resource_collector"],
		"recorded facts are recognised; nothing is guessed from levels, bags or partial totals")
	_t.assert_true(_record().unlocked.values().all(func(u: AchievementState.Unlock) -> bool: return u.cause == AchievementState.Cause.REEVALUATION) and toasts.is_empty(),
		"as re-evaluation, without an announcement")
	_t.assert_equal([_record().unlock_record(&"first_hunt").reward_status, GameSession.get_local_player().inventory.count(&"berry")],
		[R.PENDING, int(raw.players[String(_local)].player_state.player_inventory.slots[0].stack.quantity)], "the reward waits unpaid")
	var statistics: Array = JSON.parse_string(JSON.stringify(GameSession.export_persistent_state())).players[String(_local)].personal_progression.achievements.stats
	_t.assert_equal(statistics, raw.players[String(_local)].personal_progression.achievements.stats, "the statistics themselves are untouched")
	_t.assert_equal(_record(OTHER).unlocked.keys(), [&"first_hunt"], "an absent player is recognised by their own record")
	# The remaining progress goes on live.
	GameSession.report_quest_event(T.SURVIVE_DURATION, &"survive_seconds", 200)
	_t.assert_equal(_record().unlock_record(&"expedition_survivor").cause, AchievementState.Cause.LIVE_EVENT, "400 saved seconds and 200 new ones make ten minutes")
	var path := "user://s62_upgrade_again_%d.json" % Time.get_ticks_usec()
	var first := _record().unlock_record(&"first_hunt").unlocked_at_utc
	_t.assert_true(GameSession.claim_achievement_reward_command(_local, &"first_hunt").success, "its owner claims the waiting reward")
	_t.assert_true(SaveManager.save_game(path) and SaveManager.load_game(path), "save and load once more")
	_t.assert_equal([_record().unlock_record(&"first_hunt").unlocked_at_utc, _record().unlock_record(&"first_hunt").reward_status, _record().unlocked.size()],
		[first, R.CLAIMED, 7], "a second load re-evaluates nothing again")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func _test_removed_repeatable() -> void:
	var raw := _raw("archived_repeat")
	_t.assert_true(_load_raw(raw), "a save with a quest this build does not ship opens")
	var archived := GameSession.progression.get_personal_progression(_local).archived_quests
	_t.assert_true(_state(&"old_repeatable") == null and archived.size() == 1 and archived[0].record.claimed_count == 3 and archived[0].record.run_id == 3,
		"its three paid runs stay as evidence")
	_t.assert_true(_state(&"sewer_supplies").run_id == 1, "the quest beside it goes on")
	_t.assert_true(GameSession.start_quest_command(&"moss_supply_request", _local, QuestInteractionContext.new(&"milo", _local), 0).success,
		"and the shipped repeatable quest is a different one")

func _test_refused_load() -> void:
	_t.assert_true(_load_raw(_raw("in_progress")), "a live world")
	var before := JSON.stringify(GameSession.export_persistent_state().players)
	var broken := _raw("claimed")
	broken.players[String(_local)].personal_progression.achievements.stats[0].value = -1
	_t.assert_true(not _load_raw(broken), "a damaged save is refused")
	_t.assert_equal(JSON.stringify(GameSession.export_persistent_state().players), before, "and neither replaces nor re-evaluates the live world")

## Save v5 and older recorded no events; a level-1 bench or a full bag proves none.
func _test_before_statistics() -> void:
	var raw := _raw("claimed")
	raw.players[String(_local)].personal_progression.achievements = {"stats": [], "seen": [], "unlocked": []}
	_t.assert_true(_load_raw(raw), "a world without statistics opens")
	_t.assert_true(_record() == null or _record().unlocked.is_empty(), "nothing is unlocked from what it owns")
	var old: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/legacy_v2_progress.json"))
	_t.assert_true(_load_raw(old), "a Save v2 world migrates and opens")
	_t.assert_true(_record() == null or _record().unlocked.is_empty(), "with no invented history")
