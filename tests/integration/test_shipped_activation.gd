extends RefCounted
## STEP 5-2: the shipped session's activation. Exactly one achievement consumer
## per session generation (new game, load, Host Saved Game restore), AUTO quests
## evaluated only at a new game and a player's first personal state, live
## achievement unlocks on the real dispatcher, and no evaluation, start or
## unlock from loading.

const F := preload("res://tests/fixtures/quest_achievement_fixtures.gd")
const T := QuestObjectiveDefinition.ObjectiveType
const REMOTE_B := &"player_bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"

var _ids: Array[StringName] = []
var _paths: Array[String] = []

func run(t: Node) -> void:
	var shipped := F.set_aside_achievements()
	NetworkManager.leave_game()
	t.assert_true(GameSession.activate_offline_local_identity(), "activation tests start offline")
	var auto_personal := F.simple_quest(&"test_auto_personal", QuestDefinition.Scope.PERSONAL)
	auto_personal.start_policy = QuestDefinition.StartPolicy.AUTO
	var auto_shared := F.simple_quest(&"test_auto_shared")
	auto_shared.start_policy = QuestDefinition.StartPolicy.AUTO
	var gatherer := F.achievement(&"test_shipped_gatherer", [F.condition(&"berries", F.STAT, T.COLLECT_ITEM, &"berry", 3)])
	for definition: ContentDefinition in [auto_personal, auto_shared, gatherer]:
		ContentRegistry._definitions[definition.id] = definition
		_ids.append(definition.id)
	_test_consumer_per_generation(t)
	_test_auto_points(t, auto_personal, auto_shared)
	_test_live_unlock_and_load_reevaluation(t)
	await _test_host_restore_consumer(t)
	for path in _paths:
		for suffix in ["", SaveManager.BACKUP_SUFFIX, SaveManager.TEMP_SUFFIX]:
			if FileAccess.file_exists(path + suffix):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(path + suffix))
	for id in _ids:
		ContentRegistry._definitions.erase(id)
	NetworkManager.leave_game()
	t.assert_true(GameSession.activate_offline_local_identity(), "activation tests restore the offline identity")
	GameSession.start_new_game()
	F.put_back(shipped)
	GameSession.start_new_game()

func _path(name: String) -> String:
	var path := "user://shipped_activation_%s_%d.json" % [name, Time.get_ticks_usec()]
	_paths.append(path)
	return path

func _consumers() -> int:
	return GameSession._gameplay_events.state_consumer_count()

func _test_consumer_per_generation(t: Node) -> void:
	GameSession.start_new_game()
	t.assert_equal(_consumers(), 1, "a new game registers one achievement consumer")
	GameSession._create_quest_system()
	t.assert_equal(_consumers(), 1, "rebuilding the quest system on the same dispatcher replaces the consumer, never adds one")
	var path := _path("generation")
	t.assert_true(SaveManager.save_game(path) and SaveManager.load_game(path), "save and load")
	t.assert_equal(_consumers(), 1, "a load registers one consumer on its new dispatcher")
	GameSession.report_gameplay_event(GameplayEvent.collect_item(GameSession.get_local_player_id(), &"berry", 1))
	var record := GameSession.progression.get_personal_progression(GameSession.get_local_player_id()).achievements
	t.assert_equal(record.stat(AchievementConditionDefinition.make_key(T.COLLECT_ITEM, &"berry")), 1, "one event counts once")

func _test_auto_points(t: Node, auto_personal: QuestDefinition, auto_shared: QuestDefinition) -> void:
	GameSession.start_new_game()
	var local := GameSession.get_local_player_id()
	var mine := GameSession.get_local_personal_quest_states().get(auto_personal.id) as QuestState
	var shared := GameSession.get_shared_quest_states().get(auto_shared.id) as QuestState
	t.assert_true(mine != null and shared != null, "a new game starts the AUTO quests for the shared world and the local player")
	var path := _path("auto")
	t.assert_true(SaveManager.save_game(path), "save the started AUTO quests")
	var state := GameSession.get_shared_quest_states()[auto_shared.id] as QuestState
	state.progress_by_objective_id[state.progress_by_objective_id.keys()[0]] = 1
	t.assert_true(SaveManager.load_game(path), "load the save")
	t.assert_equal([GameSession.get_shared_quest_states()[auto_shared.id].run_id,
		GameSession.get_local_personal_quest_states()[auto_personal.id].run_id], [1, 1], "loading starts nothing again")
	var b_state := GameSession.attach_player(42, REMOTE_B)
	t.assert_true(b_state != null and GameSession.progression.get_personal_progression(REMOTE_B).quest_states.has(auto_personal.id),
		"a player's first personal state in this save world starts their AUTO quest")
	var b_quest := GameSession.progression.get_personal_progression(REMOTE_B).quest_states[auto_personal.id] as QuestState
	GameSession.detach_player(42)
	GameSession.attach_player(43, REMOTE_B)
	t.assert_true(GameSession.progression.get_personal_progression(REMOTE_B).quest_states[auto_personal.id] == b_quest and b_quest.run_id == 1,
		"reattaching evaluates nothing and keeps the same run")
	GameSession.detach_player(43)
	t.assert_true(GameSession.get_local_personal_quest_states().has(auto_personal.id) and local == GameSession.get_local_player_id(),
		"the local player's AUTO quest is untouched by another player's attach")

func _test_live_unlock_and_load_reevaluation(t: Node) -> void:
	GameSession.start_new_game()
	var local := GameSession.get_local_player_id()
	var unlocked: Array[StringName] = []
	var on_unlock := func(_player: StringName, id: StringName, _cause: int) -> void: unlocked.append(id)
	GameSession.get_achievement_system().achievement_unlocked.connect(on_unlock)
	GameSession.report_gameplay_event(GameplayEvent.collect_item(local, &"berry", 3))
	GameSession.get_achievement_system().achievement_unlocked.disconnect(on_unlock)
	t.assert_equal(unlocked, [&"test_shipped_gatherer"] as Array[StringName], "a live event unlocks a shipped-session achievement once")
	var record := GameSession.progression.get_personal_progression(local).achievements
	t.assert_true(record.is_unlocked(&"test_shipped_gatherer") and record.unlock_record(&"test_shipped_gatherer").cause == AchievementState.Cause.LIVE_EVENT,
		"the unlock is recorded as a live event")
	var path := _path("reevaluation")
	t.assert_true(SaveManager.save_game(path), "save the statistics")
	var late := F.achievement(&"test_shipped_late", [F.condition(&"berries", F.STAT, T.COLLECT_ITEM, &"berry", 2)])
	late.reward_item_ids = [&"berry"]
	late.reward_amounts = [2]
	ContentRegistry._definitions[late.id] = late
	_ids.append(late.id)
	var first := record.unlock_record(&"test_shipped_gatherer").unlocked_at_utc
	var announced: Array[StringName] = []
	var on_state := func(player: StringName, _revision: int) -> void: announced.append(player)
	GameSession.achievement_state_changed.connect(on_state)
	t.assert_true(SaveManager.load_game(path), "load after a satisfied definition was added")
	GameSession.achievement_state_changed.disconnect(on_state)
	# STEP 6.2 made a committed load the defined evaluation point (STEP 5-2 had none).
	var loaded := GameSession.progression.get_personal_progression(local).achievements
	var found := loaded.unlock_record(&"test_shipped_late")
	t.assert_true(found != null and found.cause == AchievementState.Cause.REEVALUATION and found.reward_status == AchievementState.RewardStatus.PENDING,
		"a committed load recognises recorded statistics: re-evaluated, reward left pending")
	t.assert_equal([loaded.stat(AchievementConditionDefinition.make_key(T.COLLECT_ITEM, &"berry")), announced], [3, [] as Array[StringName]],
		"and adds no event, payment or announcement")
	t.assert_true(loaded.unlock_record(&"test_shipped_gatherer").unlocked_at_utc == first \
		and loaded.unlock_record(&"test_shipped_gatherer").cause == AchievementState.Cause.LIVE_EVENT, "an earlier unlock keeps its record")

func _test_host_restore_consumer(t: Node) -> void:
	GameSession.start_new_game()
	var path := _path("host")
	t.assert_true(SaveManager.save_game(path), "save for the host restore")
	var prepared := SaveManager.prepare_load(path)
	t.assert_true(prepared.success, "the save stages")
	t.assert_equal(NetworkManager.begin_host_restore(29000 + randi_range(0, 500), 3), OK, "a gated restoring transport opens")
	t.assert_true(not NetworkManager.is_authoritative_simulation(), "restoring has no gameplay authority")
	t.assert_true(GameSession.apply_persistent_snapshot(prepared.snapshot), "the staged session installs while restoring")
	t.assert_equal(_consumers(), 1, "the achievement consumer registers even without gameplay authority")
	t.assert_equal(NetworkManager.finalize_host_restore(), OK, "the host restore finalizes")
	GameSession.report_gameplay_event(GameplayEvent.collect_item(GameSession.get_local_player_id(), &"berry", 1))
	var record := GameSession.progression.get_personal_progression(GameSession.get_local_player_id()).achievements
	t.assert_true(record != null and record.stat(AchievementConditionDefinition.make_key(T.COLLECT_ITEM, &"berry")) == 1,
		"the restored host records achievements once")
	NetworkManager.leave_game()
	await t.get_tree().process_frame
