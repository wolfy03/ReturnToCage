extends RefCounted
## P4: Save v8 keeps each player's perk ranks in personal_progression.perks.
## Older files load with no ranks and their achievements' points intact, a
## malformed perk record rejects the whole candidate before anything changes,
## and a corrupted primary falls back to its valid backup.

const REMOTE_B := &"player_bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
const A := &"perk_first_breath"
const B := &"perk_wingbeat"
const C := &"perk_plumage"
const E := &"perk_guard"

var _paths: Array[String] = []

func run(t: Node) -> void:
	NetworkManager.leave_game()
	var path := _test_round_trip(t)
	_test_older_files(t, path)
	_test_detached_player(t)
	_test_rejections(t, path)
	_test_backup(t)
	_cleanup()
	GameSession.start_new_game()

func _path(name: String) -> String:
	var path := "user://save_v8_perks_%s_%d_%d.json" % [name, Time.get_ticks_usec(), randi()]
	_paths.append(path)
	return path

func _read(path: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}

func _write(path: String, data: Variant) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(data if data is String else JSON.stringify(data, "  "))
	file.close()

func _cleanup() -> void:
	for path in _paths:
		for suffix in ["", SaveManager.BACKUP_SUFFIX, SaveManager.TEMP_SUFFIX, SaveManager.BACKUP_ROLLBACK_SUFFIX, SaveManager.CORRUPT_SUFFIX]:
			if FileAccess.file_exists(path + suffix):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(path + suffix))
	_paths.clear()

func _personal(player_id: StringName = &"") -> PersonalProgressionState:
	return GameSession.progression.ensure_personal_progression(player_id if not player_id.is_empty() else GameSession.get_local_player_id())

func _grant(player_id: StringName, achievement_ids: Array[StringName]) -> void:
	var personal := _personal(player_id)
	if personal.achievements == null:
		personal.achievements = AchievementState.new(personal.player_id)
	for achievement_id in achievement_ids:
		personal.achievements.unlock(achievement_id, 1_800_000_000, false, AchievementState.Cause.LIVE_EVENT)

func _buy(player_id: StringName, perk_id: StringName) -> bool:
	var personal := _personal(player_id)
	return GameSession.perks().try_rank_up(personal, perk_id, personal.perks.rank(perk_id), personal.perks.revision).success

func _local_record(data: Dictionary) -> Dictionary:
	return data.players[String(GameSession.get_local_player_id())].personal_progression

func _test_round_trip(t: Node) -> String:
	t.assert_true(GameSession.start_new_game(), "a new game")
	t.assert_equal(GameSession.perks().points(_personal()), {"total": 1, "spent": 0, "available": 1}, "a new player holds 1 point")
	_grant(&"", [&"first_collection", &"safe_return"])
	t.assert_true(_buy(&"", A) and _buy(&"", C) and _buy(&"", E), "A, C and E are bought")
	var path := _path("round_trip")
	t.assert_true(SaveManager.save_game(path), "the settlement saves")
	var saved := _read(path)
	t.assert_equal(saved.format_version, 8.0, "the file is Save v8")
	t.assert_equal(_local_record(saved).perks, [{"perk_id": String(A), "rank": 1.0}, {"perk_id": String(E), "rank": 1.0}, {"perk_id": String(C), "rank": 1.0}],
		"the ranks are written in perk ID order (JSON numbers read back as floats)")
	var text := JSON.stringify(_local_record(saved))
	for key in ["available", "total", "spent", "revision", "stamina_regen"]:
		t.assert_true(not text.contains("\"%s\"" % key), "no derived %s in the personal record" % key)
	t.assert_true(GameSession.start_new_game(), "a new game (as after reconnecting)")
	t.assert_true(_personal().perks.is_empty(), "the new game holds no ranks")
	t.assert_true(SaveManager.load_game(path), "the v8 save loads")
	t.assert_equal(_personal().perks.ranks(), {A: 1, C: 1, E: 1}, "the ranks come back")
	t.assert_equal(GameSession.perks().points(_personal()), {"total": 3, "spent": 3, "available": 0}, "0 points left after loading")
	t.assert_true(_personal().achievements.is_unlocked(&"safe_return"), "the achievements come back with them")
	return path

func _test_older_files(t: Node, path: String) -> void:
	var current := _read(path)
	var v7 := current.duplicate(true)
	v7.format_version = 7
	for record in v7.players.values():
		record.personal_progression.erase(PerkSaveCodec.FIELD)
	var migration := SaveManager.migrate_with_warnings(v7)
	t.assert_equal([migration.warnings, migration.data.format_version], [PackedStringArray(), 8], "a v7 file migrates to v8 without warnings")
	for record in migration.data.players.values():
		t.assert_equal(record.personal_progression[PerkSaveCodec.FIELD], [], "every migrated player starts with no ranks")
	t.assert_true(not v7.players.values()[0].personal_progression.has(PerkSaveCodec.FIELD), "migration does not change its input")
	var v7_path := _path("v7")
	_write(v7_path, v7)
	GameSession.start_new_game()
	t.assert_true(SaveManager.load_game(v7_path), "a v7 file with two achievements loads")
	t.assert_equal([_personal().perks.ranks(), GameSession.perks().points(_personal()).available], [{}, 3], "0 invested and 3 points to spend")

	var v6 := current.duplicate(true)
	v6.format_version = 6
	for record in v6.players.values():
		record.personal_progression.erase(PerkSaveCodec.FIELD)
		record.player_state.erase(SkillCooldownSaveCodec.FIELD)
	var chain := SaveManager.migrate_with_warnings(v6)
	var first: Dictionary = chain.data.players.values()[0]
	t.assert_equal([chain.data.format_version, first.player_state[SkillCooldownSaveCodec.FIELD], first.personal_progression[PerkSaveCodec.FIELD]],
		[8, [], []], "v6 becomes v7 (cooldowns) and then v8 (perks) in order")
	t.assert_equal(first.personal_progression.achievements, current.players.values()[0].personal_progression.achievements, "achievements pass through both steps")
	var v6_path := _path("v6")
	_write(v6_path, v6)
	GameSession.start_new_game()
	t.assert_true(SaveManager.load_game(v6_path) and SaveManager.save_game(v6_path), "a v6 file loads and is written again")
	t.assert_equal(_read(v6_path).format_version, 8.0, "the rewritten file is v8")
	GameSession.start_new_game()
	t.assert_true(SaveManager.load_game(v6_path), "the rewritten file loads")
	t.assert_equal(GameSession.perks().points(_personal()).available, 3, "the latest format keeps the 3 points")

func _test_detached_player(t: Node) -> void:
	t.assert_true(GameSession.start_new_game(), "a new game for the detached case")
	GameSession.attach_player(42, REMOTE_B)
	_grant(REMOTE_B, [&"first_hunt"])
	t.assert_true(_buy(REMOTE_B, A) and _buy(REMOTE_B, B), "B buys A and Wingbeat 1")
	GameSession.detach_player(42)
	var path := _path("detached")
	t.assert_true(SaveManager.save_game(path), "a session with a detached player saves")
	t.assert_equal(_read(path).players[String(REMOTE_B)].personal_progression.perks,
		[{"perk_id": String(A), "rank": 1.0}, {"perk_id": String(B), "rank": 1.0}], "the detached player's ranks are written")
	GameSession.start_new_game()
	t.assert_true(SaveManager.load_game(path), "the save loads")
	t.assert_equal(_personal(REMOTE_B).perks.ranks(), {A: 1, B: 1}, "the detached player's ranks are kept")
	t.assert_true(_personal().perks.is_empty(), "the local player's ranks stay separate")

func _test_rejections(t: Node, path: String) -> void:
	var good := _read(path)
	var local := String(GameSession.get_local_player_id())
	var perks := func(d: Dictionary) -> Array: return d.players[local].personal_progression.perks
	var cases := {
		"unknown perk": func(d: Dictionary) -> void: perks.call(d)[0].perk_id = "perk_missing",
		"not a perk": func(d: Dictionary) -> void: perks.call(d)[0].perk_id = "skill_guard",
		"duplicate": func(d: Dictionary) -> void: perks.call(d).append({"perk_id": String(A), "rank": 1}),
		"fractional rank": func(d: Dictionary) -> void: perks.call(d)[0].rank = 1.5,
		"zero rank": func(d: Dictionary) -> void: perks.call(d)[0].rank = 0,
		"negative rank": func(d: Dictionary) -> void: perks.call(d)[0].rank = -1,
		"rank above max": func(d: Dictionary) -> void: perks.call(d)[2].rank = 3,
		"text rank": func(d: Dictionary) -> void: perks.call(d)[0].rank = "1",
		"missing perk_id": func(d: Dictionary) -> void: perks.call(d)[0].erase("perk_id"),
		"missing rank": func(d: Dictionary) -> void: perks.call(d)[0].erase("rank"),
		"extra field": func(d: Dictionary) -> void: perks.call(d)[0]["points"] = 1,
		"not a list": func(d: Dictionary) -> void: d.players[local].personal_progression.perks = {},
		"missing perks section": func(d: Dictionary) -> void: d.players[local].personal_progression.erase("perks"),
		"extra personal field": func(d: Dictionary) -> void: d.players[local].personal_progression["balance"] = 0,
		"missing achievements section": func(d: Dictionary) -> void: d.players[local].personal_progression.erase("achievements"),
		"missing prerequisite": func(d: Dictionary) -> void: perks.call(d).remove_at(2),
		"overspent": func(d: Dictionary) -> void: perks.call(d).append({"perk_id": String(B), "rank": 2}),
		"overspent after losing an achievement": func(d: Dictionary) -> void:
			var unlocked: Array = d.players[local].personal_progression.achievements.unlocked
			d.players[local].personal_progression.achievements.unlocked = unlocked.filter(func(u: Dictionary) -> bool: return u.achievement_id != "safe_return"),
	}
	t.assert_equal(Array(perks.call(good)).size(), 3, "the rejection table starts from A, C and E")
	GameSession.start_new_game()
	_grant(&"", [&"first_craft"])
	_buy(&"", A)
	var live := GameSession.export_persistent_state()
	for name in cases:
		var bad := good.duplicate(true)
		cases[name].call(bad)
		var bad_path := _path("reject")
		_write(bad_path, bad)
		var bytes := FileAccess.get_file_as_string(bad_path)
		t.assert_true(not SaveManager.load_game(bad_path), "a malformed v8 perk record is refused: %s" % name)
		t.assert_equal(GameSession.export_persistent_state(), live, "the live session is kept: %s" % name)
		t.assert_equal(FileAccess.get_file_as_string(bad_path), bytes, "the file is kept: %s" % name)

	# Two players: B's record is corrupt, so A's valid ranks are not applied alone.
	var two := good.duplicate(true)
	var b_record: Dictionary = two.players[local].duplicate(true)
	b_record.personal_progression.perks = [{"perk_id": String(E), "rank": 1}]
	two.players[String(REMOTE_B)] = b_record
	var two_path := _path("two_players")
	_write(two_path, two)
	t.assert_true(not SaveManager.load_game(two_path), "a corrupt second player rejects the whole file")
	t.assert_equal(GameSession.export_persistent_state(), live, "no player of that file was applied")

func _test_backup(t: Node) -> void:
	t.assert_true(GameSession.start_new_game(), "a new game for the backup case")
	_grant(&"", [&"first_quest"])
	_buy(&"", A)
	var path := _path("backup")
	t.assert_true(SaveManager.save_game(path), "the first save")
	_buy(&"", C)
	t.assert_true(SaveManager.save_game(path), "the second save rotates the first into the backup")
	var primary := _read(path)
	_local_record(primary).perks.append({"perk_id": String(E), "rank": 1})
	_write(path, primary)
	GameSession.start_new_game()
	t.assert_true(SaveManager.load_game(path) and SaveManager.last_load_result.recovered_from_backup, "an overspent primary falls back to the backup")
	t.assert_equal(_personal().perks.ranks(), {A: 1}, "the backup's ranks are restored")
	_write(path, "{ broken")
	_write(SaveManager.backup_path(path), "{ broken")
	var live := GameSession.export_persistent_state()
	t.assert_true(not SaveManager.load_game(path), "both files broken: the load fails")
	t.assert_equal(GameSession.export_persistent_state(), live, "and the live session is kept")
