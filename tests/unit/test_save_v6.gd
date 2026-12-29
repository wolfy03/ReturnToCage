extends RefCounted
## STEP 4: Save v6 through real files. A session holding every kind of quest
## and achievement state a later rule set can create (PERSONAL/PARTY/WORLD,
## staged and repeated runs, a pending report, paid runs, several owners with a
## detached player, statistics, facts, unlock times, causes, reward states and
## archived records) must survive write -> read -> write unchanged; malformed v6
## files must be refused before anything changes; the shipped legacy rules must
## not rewrite history they cannot represent; v1..v5 files must load, save as
## v6 and keep their original bytes as the backup.

const F := preload("res://tests/fixtures/quest_achievement_fixtures.gd")
const T := QuestObjectiveDefinition.ObjectiveType
const REMOTE_B := &"player_bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
const DRILL := &"test_v6_drill"
const WORLD := &"test_v6_world"
const ACHIEVEMENT := &"test_v6_achievement"
const REMOVED_ACHIEVEMENT := &"test_v6_removed_achievement"

var _registered: Array[StringName] = []
var _paths: Array[String] = []

func run(t: Node) -> void:
	# These fixtures record statistics without the unlocks a live session would have
	# earned with them. A committed load would add those (STEP 6.2), so the file
	# round trip is checked without shipped achievements.
	var shipped := F.set_aside_achievements()
	NetworkManager.leave_game()
	_register_content()
	var path := _path("round_trip")
	_build_rich_session(t)
	_test_round_trip(t, path)
	_test_load_has_no_side_effects(t, path)
	_test_legacy_rules_protect_history(t, path)
	_test_claims_once_across_loads(t, path)
	_test_rejections(t, path)
	_test_legacy_files(t)
	_cleanup()
	F.put_back(shipped)
	GameSession.start_new_game()

func _path(name: String) -> String:
	var path := "user://save_v6_%s_%d_%d.json" % [name, Time.get_ticks_usec(), randi()]
	_paths.append(path)
	return path

func _register_content() -> void:
	var drill := F.quest(DRILL, [
		F.objective(&"gather_berries", T.COLLECT_ITEM, &"berry", 2, 0),
		F.objective(&"defeat_beetle", T.KILL_ENEMY, &"sewer_beetle", 1, 1),
	], QuestDefinition.Scope.PERSONAL)
	drill.repeatable = true
	drill.report_required = true
	drill.report_npc_id = &"milo"
	var world := F.quest(WORLD, [F.objective(&"collect_scrap", T.COLLECT_ITEM, &"rusty_scrap", 3)], QuestDefinition.Scope.WORLD)
	world.repeatable = true
	var achievement := F.achievement(ACHIEVEMENT, [F.condition(&"berries", F.STAT, T.COLLECT_ITEM, &"berry", 3)])
	achievement.reward_item_ids = [&"berry"]
	achievement.reward_amounts = [1]
	for definition: ContentDefinition in [drill, world, achievement]:
		ContentRegistry._definitions[definition.id] = definition
		_registered.append(definition.id)

func _state(quest_id: StringName, run_id: int, completions: int, claims: int, completed: bool, reported: bool,
		claimed: bool, progress: Dictionary) -> QuestState:
	var definition := ContentRegistry.get_definition(quest_id) as QuestDefinition
	var state := QuestState.new(quest_id)
	state.initialize(definition)
	for objective_id in progress:
		state.progress_by_objective_id[objective_id] = progress[objective_id]
	state.run_id = run_id
	state.completion_count = completions
	state.claimed_count = claims
	state.completed = completed
	state.reported = reported
	state.reward_claimed = claimed
	return state

func _build_rich_session(t: Node) -> void:
	t.assert_true(GameSession.start_new_game(), "v6 fixture starts a session")
	var local := GameSession.get_local_player_id()
	var remote := GameSession.attach_player(42, REMOTE_B)
	remote.inventory.initialize([ItemStack.new(&"berry", 2)])
	GameSession.detach_player(42)
	var progression := GameSession.progression
	progression.ensure_personal_progression(REMOTE_B)
	var registry := ContentRegistry
	progression.set_quest_state(&"sewer_supplies", &"", _state(&"sewer_supplies", 1, 0, 0, false, false, false,
		{&"collect_rusty_scrap": 2, &"upgrade_workbench": 0}), registry)
	progression.set_quest_state(WORLD, &"", _state(WORLD, 3, 2, 2, false, false, false, {&"collect_scrap": 1}), registry)
	progression.set_quest_state(DRILL, local, _state(DRILL, 2, 2, 1, true, false, false,
		{&"gather_berries": 2, &"defeat_beetle": 1}), registry)
	progression.set_quest_state(DRILL, REMOTE_B, _state(DRILL, 1, 1, 1, true, true, true,
		{&"gather_berries": 2, &"defeat_beetle": 1}), registry)
	var mine := AchievementState.new(local)
	mine.record_event(T.COLLECT_ITEM, &"berry", 3)
	mine.record_event(T.KILL_ENEMY, &"sewer_beetle", 1)
	mine.unlock(ACHIEVEMENT, 1_800_000_123, true, AchievementState.Cause.LIVE_EVENT)
	mine.unlock(REMOVED_ACHIEVEMENT, 1_700_000_000, true, AchievementState.Cause.REEVALUATION)
	mine.unlocked[REMOVED_ACHIEVEMENT].reward_status = AchievementState.RewardStatus.CLAIMED
	progression.get_personal_progression(local).achievements = mine
	var theirs := AchievementState.new(REMOTE_B)
	theirs.record_event(T.PLAYER_DEATH, &"player_death", 1)
	progression.get_personal_progression(REMOTE_B).achievements = theirs
	progression.archived_shared_quests.append(QuestSaveCodec.archive_entry("flooded_cellar",
		QuestSaveCodec.ARCHIVE_DEFINITION_REMOVED, 5, {"quest_id": "flooded_cellar", "progress": [1], "completed": false, "reward_claimed": true}))
	progression.get_personal_progression(local).archived_quests.append(QuestSaveCodec.archive_entry(String(DRILL),
		QuestSaveCodec.ARCHIVE_OBJECTIVE_REMOVED, 6, {"quest_id": String(DRILL), "note": "evidence"}))

func _read(path: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}

func _write(path: String, data: Variant) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(data if data is String else JSON.stringify(data, "  "))
	file.close()

func _without_time(data: Dictionary) -> Dictionary:
	var copy := data.duplicate(true)
	copy.erase("saved_at")
	return copy

func _test_round_trip(t: Node, path: String) -> void:
	var local := String(GameSession.get_local_player_id())
	var exported := GameSession.export_persistent_state()
	t.assert_true(SaveManager.save_game(path), "Save v6 writes the full quest and achievement state")
	var first := _read(path)
	t.assert_equal(first.format_version, 8.0, "the file is format 8")
	var shared: Dictionary = first.shared.progression
	t.assert_equal(shared.quests.map(func(record: Dictionary) -> String: return record.quest_id), ["lost_hamster", "sewer_supplies", String(WORLD)],
		"shared quests are written sorted by id")
	var world: Dictionary = shared.quests[2]
	t.assert_equal([world.run_id, world.completion_count, world.claimed_count, world.completed, world.reported, world.reward_claimed],
		[3.0, 2.0, 2.0, false, false, false], "a WORLD quest keeps its run history")
	var drill: Dictionary = first.players[local].personal_progression.quests[0]
	t.assert_equal([drill.run_id, drill.completed, drill.reported, drill.reward_claimed, drill.progress_by_objective_id],
		[2.0, true, false, false, {"gather_berries": 2.0, "defeat_beetle": 1.0}], "a PERSONAL staged run keeps its pending report")
	var theirs: Dictionary = first.players[String(REMOTE_B)].personal_progression
	t.assert_equal([theirs.quests[0].reward_claimed, theirs.achievements.stats.size()], [true, 2],
		"the detached player's own quest and statistics stay under their record")
	var achievements: Dictionary = first.players[local].personal_progression.achievements
	t.assert_equal(achievements.stats[0], {"event_type": 0.0, "target_id": "", "all_targets": true, "value": 3.0},
		"the all-targets bucket is written as its parts")
	t.assert_equal(achievements.unlocked, [
		{"achievement_id": String(ACHIEVEMENT), "unlocked_at_utc": 1_800_000_123.0, "reward_status": "PENDING", "cause": "LIVE_EVENT"},
		{"achievement_id": String(REMOVED_ACHIEVEMENT), "unlocked_at_utc": 1_700_000_000.0, "reward_status": "CLAIMED", "cause": "REEVALUATION"},
	], "unlock times, reward states and causes are written by name, with no definition needed")
	t.assert_equal(shared.archived_quests.size(), 1, "the shared archive is written")

	GameSession.start_new_game()
	t.assert_true(SaveManager.load_game(path), "Save v6 loads")
	t.assert_equal(GameSession.export_persistent_state(), exported, "load reproduces every exported value")
	var again := _path("round_trip_again")
	t.assert_true(SaveManager.save_game(again), "the loaded session saves again")
	t.assert_equal(_without_time(_read(again)), _without_time(first), "write -> read -> write is stable apart from saved_at")
	var first_text := FileAccess.get_file_as_string(path).replace(String(first.saved_at), "")
	var again_text := FileAccess.get_file_as_string(again).replace(String(_read(again).saved_at), "")
	t.assert_equal(again_text, first_text, "the rewritten file is byte-identical apart from saved_at")
	var migrated := SaveManager.migrate(first)
	t.assert_equal(migrated, first, "migrating a current-format file changes nothing")
	var state := GameSession.progression.get_personal_progression(StringName(local)).achievements
	t.assert_equal([state.revision, state.published_revision], [0, 0], "runtime revisions restart and are not saved")

func _test_load_has_no_side_effects(t: Node, path: String) -> void:
	var counts := [0, 0, 0]
	var on_event := func(_event: GameplayEvent) -> void: counts[0] += 1
	var on_quest := func(_id: StringName, _scope: int, _owner: StringName, _revision: int) -> void: counts[1] += 1
	var on_inventory := func() -> void: counts[2] += 1
	GameSession.subscribe_gameplay_events(on_event)
	GameSession.quest_state_changed.connect(on_quest)
	GameSession.inventory_changed.connect(on_inventory)
	var bag_before: Variant = _read(path).players[String(GameSession.get_local_player_id())].player_state
	t.assert_true(SaveManager.load_game(path), "reload for the side-effect check")
	GameSession.quest_state_changed.disconnect(on_quest)
	GameSession.inventory_changed.disconnect(on_inventory)
	GameSession.unsubscribe_gameplay_events(on_event)
	t.assert_equal(counts, [0, 0, 0], "a load reports no gameplay event, quest change or inventory grant")
	var state := GameSession.progression.get_personal_progression(GameSession.get_local_player_id()).achievements
	t.assert_equal(state.unlock_record(ACHIEVEMENT).reward_status, AchievementState.RewardStatus.PENDING,
		"a pending reward stays pending; nothing is paid on load")
	t.assert_equal(JSON.parse_string(JSON.stringify(GameSession.export_persistent_state().players[String(GameSession.get_local_player_id())].player_state)),
		bag_before, "the player's items are exactly the saved ones")

func _test_legacy_rules_protect_history(t: Node, path: String) -> void:
	# The STEP 4 compatibility boundary is a property of the legacy rules; the
	# shipped session runs the extended rules since STEP 5-2, so a legacy
	# QuestSystem over the loaded models is checked directly.
	t.assert_true(SaveManager.load_game(path), "reload for the legacy boundary")
	var local := GameSession.get_local_player_id()
	var legacy := QuestSystem.new(GameSession.progression, GameSession.settlement, ContentRegistry,
		Callable(GameSession, "get_player_state_by_player_id"), false)
	var world := GameSession.get_shared_quest_states()[WORLD] as QuestState
	var drill := GameSession.get_local_personal_quest_states()[DRILL] as QuestState
	var before := [QuestSaveCodec.to_v6(world), QuestSaveCodec.to_v6(drill)]
	legacy.apply_gameplay_event(GameplayEvent.new(T.COLLECT_ITEM, local, &"rusty_scrap", 3))
	legacy.apply_gameplay_event(GameplayEvent.new(T.KILL_ENEMY, local, &"sewer_beetle", 1))
	t.assert_true(legacy.is_protected(world) and legacy.is_protected(drill), "legacy rules protect the states they cannot represent")
	t.assert_true(not legacy.start_quest(WORLD, local).success, "the legacy rules cannot restart a run they cannot represent")
	t.assert_true(not legacy.claim_reward(DRILL, local).success, "nor pay a run whose report is pending")
	t.assert_equal([QuestSaveCodec.to_v6(world), QuestSaveCodec.to_v6(drill)], before, "both protected records are untouched")
	t.assert_equal((GameSession.get_shared_quest_states()[&"sewer_supplies"] as QuestState).objective_progress(&"collect_rusty_scrap"), 3,
		"a representable quest still progresses under legacy rules")

	# The shipped extended rules resume the same loaded states normally.
	t.assert_true(SaveManager.load_game(path), "reload for the extended resume")
	world = GameSession.get_shared_quest_states()[WORLD] as QuestState
	drill = GameSession.get_local_personal_quest_states()[DRILL] as QuestState
	GameSession.report_quest_event(T.COLLECT_ITEM, &"rusty_scrap", 3)
	t.assert_equal([world.run_id, world.completed, world.completion_count, world.claimed_count], [3, true, 3, 2],
		"the loaded WORLD run 3 completes and keeps its history")
	t.assert_true(not GameSession.claim_quest_reward(DRILL, local), "the pending-report PERSONAL run still waits for its report")
	t.assert_true(GameSession._quest_system.report_quest(DRILL, local, QuestInteractionContext.new(&"milo", local), drill.run_id).success,
		"it is reported to Milo")
	t.assert_true(GameSession.claim_quest_reward(DRILL, local), "then claimed for its current run")
	t.assert_equal([drill.run_id, drill.claimed_count, drill.reward_claimed], [2, 2, true], "the resumed run is paid once")

## A paid quest run and a paid achievement reward stay paid through save and
## load: claiming again after any number of reloads adds nothing.
func _test_claims_once_across_loads(t: Node, path: String) -> void:
	t.assert_true(SaveManager.load_game(path), "reload for the claim-once check")
	var local := GameSession.get_local_player_id()
	var sewer := GameSession.get_shared_quest_states()[&"sewer_supplies"] as QuestState
	sewer.progress_by_objective_id[&"collect_rusty_scrap"] = 3
	sewer.progress_by_objective_id[&"upgrade_workbench"] = 1
	sewer.adopt_v5_flags(true, false)
	var definition := ContentRegistry.get_definition(&"sewer_supplies") as QuestDefinition
	var reward_id: StringName = definition.reward_item_ids[0]
	var storage_before := GameSession.settlement.storage.count(reward_id)
	t.assert_true(GameSession.claim_quest_reward(&"sewer_supplies"), "the completed shared run is claimed once")
	var storage_paid := GameSession.settlement.storage.count(reward_id)
	t.assert_true(storage_paid > storage_before, "the quest reward reached shared storage")
	var achievements := AchievementSystem.new(GameSession.progression, ContentRegistry, Callable(GameSession, "get_player_state_by_player_id"))
	var bag := GameSession.get_player_state_by_player_id(local).inventory
	var berries_before := bag.count(&"berry")
	t.assert_true(achievements.claim_reward(local, ACHIEVEMENT, local).success, "the pending achievement reward is claimed once")
	var berries_paid := bag.count(&"berry")
	t.assert_equal(berries_paid, berries_before + 1, "the achievement reward reached the owner's bag")
	var paid := _path("paid")
	t.assert_true(SaveManager.save_game(paid), "the paid session saves")
	for attempt in 2:
		t.assert_true(SaveManager.load_game(paid), "the paid save loads (%d)" % attempt)
		t.assert_true(not GameSession.claim_quest_reward(&"sewer_supplies"), "the paid quest run cannot be claimed again (%d)" % attempt)
		var reloaded := AchievementSystem.new(GameSession.progression, ContentRegistry, Callable(GameSession, "get_player_state_by_player_id"))
		t.assert_equal(reloaded.claim_reward(local, ACHIEVEMENT, local).message, "Achievement reward already claimed",
			"the paid achievement reward cannot be claimed again (%d)" % attempt)
		t.assert_equal([GameSession.settlement.storage.count(reward_id), GameSession.get_player_state_by_player_id(local).inventory.count(&"berry")],
			[storage_paid, berries_paid], "no quantity grows across reloads (%d)" % attempt)

func _test_rejections(t: Node, path: String) -> void:
	t.assert_true(SaveManager.load_game(path), "known-good session before the rejection table")
	var live := GameSession.export_persistent_state()
	var good := _read(path)
	var local := String(GameSession.get_local_player_id())
	var b := String(REMOTE_B)
	var weapon: Dictionary = {}
	for slot in good.players[local].player_state.equipment:
		if not String(good.players[local].player_state.equipment[slot].get("instance_id", "")).is_empty():
			weapon = good.players[local].player_state.equipment[slot]
	var cases: Dictionary = {
		"fractional progress": func(d: Dictionary) -> void: d.shared.progression.quests[0].progress_by_objective_id.collect_rusty_scrap = 1.5,
		"text progress": func(d: Dictionary) -> void: d.shared.progression.quests[0].progress_by_objective_id.collect_rusty_scrap = "NaN",
		"negative progress": func(d: Dictionary) -> void: d.shared.progression.quests[0].progress_by_objective_id.collect_rusty_scrap = -1,
		"huge progress": func(d: Dictionary) -> void: d.shared.progression.quests[0].progress_by_objective_id.collect_rusty_scrap = 1e12,
		"run zero": func(d: Dictionary) -> void: d.shared.progression.quests[0].run_id = 0,
		"integer as bool": func(d: Dictionary) -> void: d.shared.progression.quests[0].completed = 0,
		"reported before completion": func(d: Dictionary) -> void: d.shared.progression.quests[0].reported = true,
		"claimed before report": func(d: Dictionary) -> void: d.players[local].personal_progression.quests[0].reward_claimed = true,
		"totals disagree": func(d: Dictionary) -> void: d.shared.progression.quests[1].completion_count = 3,
		"claims above completions": func(d: Dictionary) -> void: d.shared.progression.quests[1].claimed_count = 3,
		"completion contradicts progress": func(d: Dictionary) -> void:
			var record: Dictionary = d.shared.progression.quests[0]
			record.completed = true
			record.reported = true
			record.completion_count = 1,
		"duplicate quest": func(d: Dictionary) -> void: d.shared.progression.quests.append(d.shared.progression.quests[0].duplicate(true)),
		"personal quest in shared": func(d: Dictionary) -> void: d.shared.progression.quests.append(d.players[b].personal_progression.quests[0].duplicate(true)),
		"shared quest in personal": func(d: Dictionary) -> void: d.players[b].personal_progression.quests.append(d.shared.progression.quests[0].duplicate(true)),
		"unknown quest field": func(d: Dictionary) -> void: d.shared.progression.quests[0]["bonus"] = 1,
		"missing archive list": func(d: Dictionary) -> void: d.shared.progression.erase("archived_quests"),
		"bad archive reason": func(d: Dictionary) -> void: d.shared.progression.archived_quests[0].reason = "lost",
		"missing achievements": func(d: Dictionary) -> void: d.players[local].personal_progression.erase("achievements"),
		"duplicate statistic": func(d: Dictionary) -> void:
			var stats: Array = d.players[local].personal_progression.achievements.stats
			stats.append(stats[0].duplicate(true)),
		"zero statistic": func(d: Dictionary) -> void: d.players[local].personal_progression.achievements.stats[1].value = 0,
		"statistic without fact": func(d: Dictionary) -> void: d.players[local].personal_progression.achievements.seen.clear(),
		"bucket below target": func(d: Dictionary) -> void: d.players[local].personal_progression.achievements.stats[0].value = 1,
		"target with all_targets": func(d: Dictionary) -> void: d.players[local].personal_progression.achievements.stats[0].target_id = "berry",
		"unknown event type": func(d: Dictionary) -> void: d.players[local].personal_progression.achievements.seen[0].event_type = 99,
		"unknown reward status": func(d: Dictionary) -> void: d.players[local].personal_progression.achievements.unlocked[0].reward_status = "PAID",
		"numeric cause": func(d: Dictionary) -> void: d.players[local].personal_progression.achievements.unlocked[0].cause = 0,
		"negative unlock time": func(d: Dictionary) -> void: d.players[local].personal_progression.achievements.unlocked[0].unlocked_at_utc = -5,
		"duplicate unlock": func(d: Dictionary) -> void:
			var unlocked: Array = d.players[local].personal_progression.achievements.unlocked
			unlocked.append(unlocked[0].duplicate(true)),
		"duplicate item instance": func(d: Dictionary) -> void:
			var slots: Array = d.players[b].player_state.player_inventory.slots
			slots.append({"index": int(d.players[b].player_state.player_inventory.capacity) - 1, "stack": weapon.duplicate(true)}),
		"future version": func(d: Dictionary) -> void: d.format_version = SaveManager.CURRENT_VERSION + 1,
	}
	t.assert_true(not weapon.is_empty(), "the rejection table has an item instance to duplicate")
	for name in cases:
		var bad := good.duplicate(true)
		cases[name].call(bad)
		var bad_path := _path("reject")
		_write(bad_path, bad)
		var bytes := FileAccess.get_file_as_string(bad_path)
		t.assert_true(not SaveManager.load_game(bad_path), "malformed v6 is refused: %s (%s)" % [name, SaveManager.last_load_result.get("message", "")])
		t.assert_equal(GameSession.export_persistent_state(), live, "a refused load leaves the live session: %s" % name)
		t.assert_equal(FileAccess.get_file_as_string(bad_path), bytes, "a refused load leaves the file: %s" % name)
		t.assert_true(not FileAccess.file_exists(SaveManager.backup_path(bad_path)), "a refused load creates no backup: %s" % name)

## v1..v5 files: load, write v6, keep the original bytes as the backup.
func _test_legacy_files(t: Node) -> void:
	GameSession.start_new_game()
	var local := GameSession.get_local_player_id()
	GameSession.start_quest(&"sewer_supplies")
	var sewer := GameSession.get_shared_quest_states()[&"sewer_supplies"] as QuestState
	sewer.progress_by_objective_id[&"collect_rusty_scrap"] = 3
	sewer.progress_by_objective_id[&"upgrade_workbench"] = 1
	sewer.adopt_v5_flags(true, true)
	var flat := GameSession.export_state()
	t.assert_true(not flat.is_empty(), "a v5-representable session still has the flat legacy export")
	var current := GameSession.export_persistent_state()
	var v5 := _down_to_v5(current)
	var v4 := _down_to_v4(v5)
	var files: Dictionary = {
		1: {"format_version": 1, "saved_at": "v1", "game_state": _flat_v1(flat)},
		2: {"format_version": 2, "saved_at": "v2", "game_state": _flat_v2(flat)},
		3: {"format_version": 3, "saved_at": "v3", "game_state": flat.duplicate(true)},
		4: v4,
		5: v5,
	}
	for version: int in files:
		var path := _path("legacy_v%d" % version)
		_write(path, files[version])
		var original := FileAccess.get_file_as_string(path)
		GameSession.start_new_game()
		t.assert_true(SaveManager.load_game(path), "a real v%d file loads (%s)" % [version, SaveManager.last_load_result.get("message", "")])
		t.assert_equal(FileAccess.get_file_as_string(path), original, "loading v%d does not rewrite the file" % version)
		t.assert_true(not FileAccess.file_exists(SaveManager.backup_path(path)), "loading v%d creates no backup" % version)
		var loaded := GameSession.get_shared_quest_states().get(&"sewer_supplies") as QuestState
		t.assert_true(loaded != null and loaded.reward_claimed and loaded.completed and loaded.run_id == 1,
			"v%d keeps the paid sewer_supplies run" % version)
		t.assert_equal(GameSession.get_local_player_id(), local, "v%d loads under the local profile owner" % version)
		t.assert_true(SaveManager.save_game(path), "v%d session saves as v6" % version)
		t.assert_equal(_read(path).format_version, 8.0, "v%d primary is now v8" % version)
		t.assert_equal(FileAccess.get_file_as_string(SaveManager.backup_path(path)), original, "v%d original bytes are the backup" % version)
		var resaved := GameSession.export_persistent_state()
		t.assert_true(SaveManager.load_game(path), "the v6 written from v%d reloads" % version)
		t.assert_equal(GameSession.export_persistent_state(), resaved, "v%d -> v6 -> reload is stable" % version)
	var v5_path := _path("legacy_v5_slots")
	_write(v5_path, v5)
	t.assert_true(SaveManager.load_game(v5_path), "v5 slot layout loads")
	t.assert_equal(JSON.parse_string(JSON.stringify(GameSession.export_persistent_state().players[String(local)].player_state.player_inventory)),
		JSON.parse_string(JSON.stringify(v5.players[String(local)].player_state.player_inventory)), "v5 indexed slots are kept exactly")

## Down-converts a v6 export to the v5 shape (index-order progress, no archive or achievements).
func _down_to_v5(v6: Dictionary) -> Dictionary:
	var v5 := v6.duplicate(true)
	v5["format_version"] = 5
	v5["saved_at"] = "v5"
	v5.shared.progression.quests = v5.shared.progression.quests.map(_v5_record)
	v5.shared.progression.erase("archived_quests")
	for player_id in v5.players:
		var personal: Dictionary = v5.players[player_id].personal_progression
		v5.players[player_id].personal_progression = {"quests": personal.quests.map(_v5_record)}
	return v5

func _v5_record(record: Dictionary) -> Dictionary:
	var definition := ContentRegistry.get_definition(StringName(record.quest_id)) as QuestDefinition
	var progress: Array = []
	for objective in definition.objectives:
		progress.append(record.progress_by_objective_id.get(String(objective.objective_id), 0))
	return {"quest_id": record.quest_id, "progress": progress, "completed": record.completed, "reward_claimed": record.reward_claimed}

func _down_to_v4(v5: Dictionary) -> Dictionary:
	var v4 := v5.duplicate(true)
	v4["format_version"] = 4
	v4["saved_at"] = "v4"
	for record in v4.players.values():
		for key in ["player_inventory", "protected_inventory"]:
			record.player_state[key] = _dense(record.player_state[key])
	v4.shared.settlement.settlement_storage = _dense(v4.shared.settlement.settlement_storage)
	return v4

func _dense(layout: Dictionary) -> Array:
	var cells: Array = layout.slots.duplicate(true)
	cells.sort_custom(func(left: Dictionary, right: Dictionary) -> bool: return int(left.index) < int(right.index))
	return cells.map(func(cell: Dictionary) -> Dictionary: return cell.stack)

func _flat_v2(flat: Dictionary) -> Dictionary:
	var state := flat.duplicate(true)
	for key in ["active_effects", "death_drops", "pending_loot"]:
		state.erase(key)
	return state

func _flat_v1(flat: Dictionary) -> Dictionary:
	var state := _flat_v2(flat)
	state.erase("difficulty_overrides")
	state.erase("protected_inventory")
	return state

func _cleanup() -> void:
	for path in _paths:
		for suffix in ["", SaveManager.BACKUP_SUFFIX, SaveManager.TEMP_SUFFIX, SaveManager.BACKUP_ROLLBACK_SUFFIX, SaveManager.CORRUPT_SUFFIX]:
			if FileAccess.file_exists(path + suffix):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(path + suffix))
	for id in _registered:
		ContentRegistry._definitions.erase(id)
	GameSession.start_new_game()
