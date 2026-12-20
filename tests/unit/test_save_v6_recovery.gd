extends RefCounted
## STEP 4-3: Save v6 at the file, identity and host boundaries.
## - Host Saved Game hosts a v6 save with run history (protocol v21 carries it,
##   STEP 5-3; STEP 4 refused it under v20) and a save with personal
##   achievements and a detached player, with every owner intact.
## - A host that is already serving loads a run-history save as well.
## - A failed v6 save over a v5 primary keeps the original bytes and the live
##   session; the next good save makes the v5 bytes the backup.
## - Identity inspection, fingerprints and the primary-first policy hold for v6.

const F := preload("res://tests/fixtures/quest_achievement_fixtures.gd")
const T := QuestObjectiveDefinition.ObjectiveType
const REMOTE_B := &"player_bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
const WORLD := &"test_v6_host_world"
const DRILL := &"test_v6_host_drill"

var _paths: Array[String] = []

func run(t: Node) -> void:
	# These fixtures record statistics without the unlocks a live session would have
	# earned with them. A committed load would add those (STEP 6.2), so the file
	# round trip is checked without shipped achievements.
	var shipped := F.set_aside_achievements()
	NetworkManager.leave_game()
	t.assert_true(GameSession.activate_offline_local_identity(), "v6 recovery tests start offline")
	var world := F.quest(WORLD, [F.objective(&"collect_scrap", T.COLLECT_ITEM, &"rusty_scrap", 3)], QuestDefinition.Scope.WORLD)
	world.repeatable = true
	var drill := F.quest(DRILL, [F.objective(&"gather_berries", T.COLLECT_ITEM, &"berry", 2)], QuestDefinition.Scope.PERSONAL)
	ContentRegistry._definitions[WORLD] = world
	ContentRegistry._definitions[DRILL] = drill
	var compatible := _path("compatible")
	var incompatible := _path("incompatible")
	_write_fixtures(t, compatible, incompatible)
	await _test_saved_host_boundary(t, compatible, incompatible)
	_test_load_while_hosting(t, compatible, incompatible)
	_test_expedition_refuses_save_and_load(t, compatible)
	_test_failed_save_keeps_original(t, compatible)
	_test_identity_and_candidates(t, compatible)
	for path in _paths:
		for suffix in ["", SaveManager.BACKUP_SUFFIX, SaveManager.TEMP_SUFFIX, SaveManager.BACKUP_ROLLBACK_SUFFIX, SaveManager.CORRUPT_SUFFIX]:
			if FileAccess.file_exists(path + suffix):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(path + suffix))
	ContentRegistry._definitions.erase(WORLD)
	ContentRegistry._definitions.erase(DRILL)
	NetworkManager.leave_game()
	t.assert_true(GameSession.activate_offline_local_identity(), "v6 recovery tests restore the offline identity")
	F.put_back(shipped)

func _path(name: String) -> String:
	var path := "user://save_v6_recovery_%s_%d_%d.json" % [name, Time.get_ticks_usec(), randi()]
	_paths.append(path)
	return path

func _read(path: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}

func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()

## compatible: personal achievements for host and detached B, a paid personal
## run for B. incompatible: the same plus a shared run 2 v20 cannot carry.
func _write_fixtures(t: Node, compatible: String, incompatible: String) -> void:
	t.assert_true(GameSession.start_new_game(), "host fixture session")
	var local := GameSession.get_local_player_id()
	GameSession.session_id = "v6-host-session"
	var remote := GameSession.attach_player(42, REMOTE_B)
	remote.inventory.initialize([ItemStack.new(&"berry", 1)])
	GameSession.detach_player(42)
	var progression := GameSession.progression
	var paid := QuestState.new(DRILL)
	paid.initialize(ContentRegistry.get_definition(DRILL))
	paid.progress_by_objective_id[&"gather_berries"] = 2
	paid.adopt_v5_flags(true, true)
	progression.set_quest_state(DRILL, REMOTE_B, paid, ContentRegistry)
	var mine := AchievementState.new(local)
	mine.record_event(T.COLLECT_ITEM, &"berry", 2)
	mine.unlock(&"test_v6_host_badge", 1_800_000_000, false, AchievementState.Cause.LIVE_EVENT)
	progression.get_personal_progression(local).achievements = mine
	var theirs := AchievementState.new(REMOTE_B)
	theirs.record_event(T.KILL_ENEMY, &"sewer_beetle", 4)
	progression.get_personal_progression(REMOTE_B).achievements = theirs
	t.assert_true(SaveManager.save_game(compatible), "a v20-compatible v6 save with achievements is written")
	var later := QuestState.new(WORLD)
	later.initialize(ContentRegistry.get_definition(WORLD))
	later.run_id = 2
	later.completion_count = 1
	later.claimed_count = 1
	progression.set_quest_state(WORLD, &"", later, ContentRegistry)
	t.assert_true(SaveManager.save_game(incompatible), "offline Save v6 also writes run history")
	GameSession.start_new_game()

func _test_saved_host_boundary(t: Node, compatible: String, incompatible: String) -> void:
	var app := (load("res://core/boot.tscn") as PackedScene).instantiate() as AppRoot
	t.add_child(app)
	await t.get_tree().process_frame
	app._host_saved_game(incompatible, 27000 + randi_range(0, 400), 3)
	t.assert_equal(NetworkManager.state, NetworkManager.ConnectionState.HOSTING, "a run-history save hosts over protocol v21")
	var hosted := GameSession.make_quest_snapshot(WORLD)
	t.assert_true(hosted != null and hosted.record.run_id == 2 and hosted.record.claimed_count == 1,
		"its WORLD run 2 is replicable with its history")
	NetworkManager.leave_game()
	app.queue_free()
	await t.get_tree().process_frame
	t.assert_true(GameSession.activate_offline_local_identity(), "offline again before the next Saved Host")
	app = (load("res://core/boot.tscn") as PackedScene).instantiate() as AppRoot
	t.add_child(app)
	await t.get_tree().process_frame

	var local := NetworkManager.local_profile_player_id()
	app._host_saved_game(compatible, 27500 + randi_range(0, 400), 3)
	t.assert_equal(NetworkManager.state, NetworkManager.ConnectionState.HOSTING, "a compatible v6 save with achievements hosts")
	t.assert_equal(GameSession.session_id, "v6-host-session", "the saved session is restored")
	var host_record := GameSession.progression.get_personal_progression(local).achievements
	var b_personal := GameSession.progression.get_personal_progression(REMOTE_B)
	t.assert_true(host_record != null and host_record.player_id == local and host_record.is_unlocked(&"test_v6_host_badge"),
		"the host keeps its own achievement record")
	t.assert_true(b_personal != null and b_personal.achievements != null and b_personal.achievements.player_id == REMOTE_B \
			and b_personal.achievements.stat(AchievementConditionDefinition.make_key(T.KILL_ENEMY, &"sewer_beetle")) == 4,
		"detached B keeps its own statistics under its persistent ID")
	t.assert_equal(NetworkManager.peer_id_for_player(REMOTE_B), 0, "B has no peer until it reconnects")
	var restored_b := GameSession.get_player_state_by_player_id(REMOTE_B)
	t.assert_true(NetworkManager._set_identity(77, REMOTE_B), "returning B gets a peer mapping")
	NetworkManager.players[77] = NetworkPlayerInfo.new(77, REMOTE_B, "B", true)
	NetworkManager._returning_peers[77] = true
	t.assert_true(GameSession.attach_player(77, REMOTE_B) == restored_b, "returning B attaches its saved record")
	t.assert_true(GameSession.progression.get_personal_progression(REMOTE_B) == b_personal \
			and b_personal.achievements.stat(AchievementConditionDefinition.make_key(T.KILL_ENEMY, &"")) == 4,
		"reattaching keeps B's personal progression object and achievements")
	t.assert_true((b_personal.quest_states.get(DRILL) as QuestState).reward_claimed, "B's paid run stays paid")
	NetworkManager.leave_game()
	app.queue_free()
	await t.get_tree().process_frame

func _test_load_while_hosting(t: Node, compatible: String, incompatible: String) -> void:
	t.assert_true(GameSession.activate_offline_local_identity(), "offline before the hosting load check")
	GameSession.start_new_game()
	t.assert_equal(NetworkManager.host_game(28000 + randi_range(0, 400), 3), OK, "a fresh host is serving")
	t.assert_true(SaveManager.load_game(incompatible), "a serving host loads a run-history save over protocol v21")
	t.assert_equal(NetworkManager.state, NetworkManager.ConnectionState.HOSTING, "the host keeps serving")
	t.assert_true(SaveManager.load_game(compatible), "and a save with achievements")
	NetworkManager.leave_game()
	t.assert_true(GameSession.activate_offline_local_identity(), "offline after the hosting load check")

func _test_expedition_refuses_save_and_load(t: Node, compatible: String) -> void:
	GameSession.start_new_game()
	t.assert_true(SaveManager.load_game(compatible), "the v6 save loads in the settlement")
	var bytes := FileAccess.get_file_as_string(compatible)
	t.assert_true(GameSession.request_adventure_from_exit(&"sewer_gate", &"sewer_region") != null, "an expedition starts")
	var refused := SaveManager.can_save()
	t.assert_true(not refused.success and refused.message == "Save is only available in the settlement", "saving is refused on an expedition")
	t.assert_true(not SaveManager.save_game(compatible) and FileAccess.get_file_as_string(compatible) == bytes,
		"the refused save leaves the v6 file")
	t.assert_true(not SaveManager.can_load().success and not SaveManager.load_game(compatible), "loading is refused on an expedition")
	t.assert_true(GameSession.progression.get_personal_progression(GameSession.get_local_player_id()).achievements != null,
		"the loaded achievement record stays with the expedition player")
	GameSession.start_new_game()

func _test_failed_save_keeps_original(t: Node, compatible: String) -> void:
	var v5 := _read(compatible)
	v5.format_version = 5
	v5.shared.progression.erase("archived_quests")
	for player_id in v5.players:
		v5.players[player_id].personal_progression = {"quests": []}
	var path := _path("failed_save")
	_write(path, JSON.stringify(v5))
	var original := FileAccess.get_file_as_string(path)
	GameSession.start_new_game()
	t.assert_true(SaveManager.load_game(path), "the v5 primary loads")
	var live := GameSession.export_persistent_state()
	for operation in [SaveManager.OP_TEMP_VALIDATE, SaveManager.OP_BACKUP_CREATE, SaveManager.OP_PRIMARY_INSTALL]:
		SaveManager.set_failure_hook_for_tests(func(op: StringName) -> bool: return op == operation)
		t.assert_true(not SaveManager.save_game(path), "a v6 save failing at %s reports failure" % operation)
		SaveManager.set_failure_hook_for_tests(Callable())
		t.assert_equal(FileAccess.get_file_as_string(path), original, "the v5 primary bytes survive a failure at %s" % operation)
		t.assert_true(not FileAccess.file_exists(SaveManager.backup_path(path)) and not FileAccess.file_exists(path + SaveManager.TEMP_SUFFIX),
			"no backup or temporary is left after a failure at %s" % operation)
		t.assert_equal(GameSession.export_persistent_state(), live, "the live session is unchanged by a failure at %s" % operation)
	t.assert_true(SaveManager.save_game(path), "the next save succeeds")
	t.assert_equal(_read(path).format_version, 7.0, "the primary is v7")
	t.assert_equal(FileAccess.get_file_as_string(SaveManager.backup_path(path)), original, "the v5 bytes are the backup")

func _test_identity_and_candidates(t: Node, compatible: String) -> void:
	var local := NetworkManager.local_profile_player_id()
	var inspection := SaveManager.inspect_identity_candidates(compatible)
	var expected_ids: Array[StringName] = [local, REMOTE_B]
	expected_ids.sort_custom(func(left: StringName, right: StringName) -> bool: return String(left) < String(right))
	t.assert_equal([inspection.status, inspection.candidates, inspection.format_version],
		[SaveManager.IdentityInspectionStatus.MULTIPLE_CANDIDATES, expected_ids, SaveManager.CURRENT_VERSION], "a current-format save is an identity source")
	t.assert_true(SaveManager.validate_identity_candidate(REMOTE_B, compatible, inspection).success, "the inspected v6 candidate stages")
	var changed := _path("changed")
	_write(changed, FileAccess.get_file_as_string(compatible))
	var pinned := SaveManager.inspect_identity_candidates(changed)
	_write(changed, FileAccess.get_file_as_string(compatible) + "\n")
	t.assert_equal(SaveManager.validate_identity_candidate(REMOTE_B, changed, pinned).error,
		"Save changed since identity inspection; inspect it again", "a changed v6 file fails the fingerprint check")

	var stranger := _read(compatible)
	stranger.players.erase(String(local))
	var primary_path := _path("primary_first")
	_write(primary_path, JSON.stringify(stranger))
	_write(SaveManager.backup_path(primary_path), FileAccess.get_file_as_string(compatible))
	var prepared := SaveManager.prepare_load(primary_path)
	t.assert_true(not prepared.success and String(prepared.error).contains("local profile player") \
			and prepared.source == SaveManager.SaveSource.PRIMARY,
		"a structurally valid v6 primary without this identity is an identity error, never a backup fallback")
	_write(primary_path, "{broken")
	prepared = SaveManager.prepare_load(primary_path)
	t.assert_true(prepared.success and prepared.recovered_from_backup, "a corrupt primary falls back to the valid v6 backup")
	var temp_only := _path("temp_only")
	_write(temp_only + SaveManager.TEMP_SUFFIX, FileAccess.get_file_as_string(compatible))
	t.assert_true(not SaveManager.prepare_load(temp_only).success, "a valid v6 .tmp is never a load candidate")
