extends RefCounted
## S3: Save v7 keeps each player's skill cooldowns next to the skill effect, in
## real files. Older files load with no cooldowns, malformed cooldowns are
## refused before the live session changes, and a corrupted primary falls back
## to its valid backup. No S4 activation exists yet: a use is simulated by
## applying the effect under the "skill:<id>" source and starting the cooldown.

const REMOTE_B := &"player_bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"

var _paths: Array[String] = []
var _sprint: SkillDefinition
var _guard: SkillDefinition

func run(t: Node) -> void:
	_sprint = ContentRegistry.get_skill_by_slot(1)
	_guard = ContentRegistry.get_skill_by_slot(2)
	t.assert_true(_sprint != null and _guard != null, "S3 test resolves both shipped skills")
	if _sprint == null or _guard == null:
		return
	var was_processing := GameSession.is_processing()
	GameSession.set_process(false)
	NetworkManager.leave_game()
	_test_codec(t)
	_test_new_game(t)
	var path := _test_round_trip(t)
	_test_detached_player(t)
	_test_legacy_files(t, path)
	_test_rejections(t, path)
	_test_backup_recovery(t)
	_test_save_restrictions(t)
	_cleanup()
	GameSession.set_process(was_processing)
	GameSession.start_new_game()

func _path(name: String) -> String:
	var path := "user://save_v7_skill_%s_%d_%d.json" % [name, Time.get_ticks_usec(), randi()]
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

func _effect_key(skill: SkillDefinition) -> StringName:
	return StringName("%s/%s" % [SkillCooldownSaveCodec.effect_source(skill.id), skill.effect_id])

## The S4 stand-in: the skill's effect under its source, and its cooldown.
func _use(state: PlayerState, skill: SkillDefinition) -> void:
	var effect := ContentRegistry.get_definition(skill.effect_id) as EffectDefinition
	state.effects.apply_effect(effect, ItemDefinition.FoodSlot.NONE, SkillCooldownSaveCodec.effect_source(skill.id), false, skill.id)
	state.skills.start(skill.id, skill.cooldown_seconds)

func _local_record(data: Dictionary) -> Dictionary:
	return data.players[String(GameSession.get_local_player_id())].player_state

func _test_codec(t: Node) -> void:
	var state := SkillState.new()
	state.start(_sprint.id, 5.0)
	var effects := EffectRuntimeModel.new()
	var cases := {
		"not a list": {},
		"NaN time": [{"skill_id": String(_sprint.id), "remaining": NAN}],
		"infinite time": [{"skill_id": String(_sprint.id), "remaining": INF}],
		"negative time": [{"skill_id": String(_sprint.id), "remaining": -1.0}],
		"StringName ID": [{"skill_id": _sprint.id, "remaining": 1.0}],
	}
	for name in cases:
		var error := SkillCooldownSaveCodec.read(cases[name], state, effects, ContentRegistry, "codec")
		t.assert_true(not error.is_empty(), "the codec rejects %s" % name)
	t.assert_equal(state.active_skill_ids(), [_sprint.id] as Array[StringName], "a rejected read leaves the state unchanged")
	t.assert_equal(state.remaining(_sprint.id), 5.0, "a rejected read keeps the remaining time")
	var raw := [{"skill_id": String(_sprint.id), "remaining": 12.0}, {"skill_id": String(_guard.id), "remaining": 0.5}]
	t.assert_equal(SkillCooldownSaveCodec.read(raw, state, effects, ContentRegistry, "codec"), "", "the codec accepts the full range")
	t.assert_equal(SkillCooldownSaveCodec.to_save(state), [
		{"skill_id": String(_guard.id), "remaining": 0.5}, {"skill_id": String(_sprint.id), "remaining": 12.0},
	], "the codec writes entries in ID order")

func _test_new_game(t: Node) -> void:
	t.assert_true(GameSession.start_new_game(), "S3 starts a new game")
	t.assert_equal(_local_record(GameSession.export_persistent_state())[SkillCooldownSaveCodec.FIELD], [], "a new game exports no cooldowns")
	t.assert_true(not GameSession.export_state().is_empty(), "the legacy flat export stays available without cooldowns")

func _test_round_trip(t: Node) -> String:
	var state := GameSession.player
	var base_speed := state.stats.value(&"move_speed")
	_use(state, _sprint)
	GameSession._process(2.0)
	var path := _path("round_trip")
	t.assert_true(SaveManager.save_game(path), "a settlement save after a 2 s old sprint succeeds")
	var saved := _read(path)
	t.assert_equal(saved.format_version, float(SaveManager.CURRENT_VERSION), "the file is the current Save format")
	var record := _local_record(saved)
	t.assert_equal(record[SkillCooldownSaveCodec.FIELD], [{"skill_id": String(_sprint.id), "remaining": 10.0}], "the file holds 10 s of cooldown")
	var saved_effects: Array = record.active_effects.filter(func(raw: Dictionary) -> bool: return raw.source_id == String(SkillCooldownSaveCodec.effect_source(_sprint.id)))
	t.assert_true(saved_effects.size() == 1 and saved_effects[0].remaining == 2.0, "the file holds 2 s of the sprint effect")
	for key in ["stamina", "peer_id", "sequence"]:
		t.assert_true(not JSON.stringify(record).contains("\"%s\"" % key), "the player record has no runtime %s" % key)
	t.assert_true(GameSession.export_state().is_empty(), "the legacy flat export refuses to drop an active cooldown")

	t.assert_true(GameSession.start_new_game(), "a new game replaces the session")
	t.assert_equal(GameSession.player.skills.remaining(_sprint.id), 0.0, "the new game has no cooldown")
	t.assert_true(SaveManager.load_game(path), "the v7 save loads")
	var loaded := GameSession.player
	var effect: ActiveEffect = loaded.effects.active_effects.get(_effect_key(_sprint))
	t.assert_true(effect != null and effect.remaining == 2.0, "the loaded sprint effect has 2 s left")
	t.assert_equal(loaded.skills.remaining(_sprint.id), 10.0, "the loaded sprint cooldown has 10 s left")
	t.assert_equal(loaded.stats.value(&"move_speed"), base_speed + 45.0, "the loaded effect still raises move speed")
	t.assert_true(not loaded.skills.start(_sprint.id, _sprint.cooldown_seconds), "a load cannot be used to reuse the skill early")
	GameSession._process(2.0)
	t.assert_true(not loaded.effects.active_effects.has(_effect_key(_sprint)) and loaded.skills.remaining(_sprint.id) == 8.0,
		"after 2 s the effect ends and 8 s of cooldown remain")
	t.assert_equal(loaded.stats.value(&"move_speed"), base_speed, "move speed returns when the loaded effect ends")
	return path

func _test_detached_player(t: Node) -> void:
	t.assert_true(GameSession.start_new_game(), "detached-player case starts a session")
	var remote := GameSession.attach_player(42, REMOTE_B)
	_use(remote, _guard)
	GameSession._process(3.0)
	GameSession.detach_player(42)
	var path := _path("detached")
	t.assert_true(SaveManager.save_game(path), "a session with a detached player saves")
	t.assert_equal(_read(path).players[String(REMOTE_B)].player_state[SkillCooldownSaveCodec.FIELD],
		[{"skill_id": String(_guard.id), "remaining": 15.0}], "the detached player's cooldown is written")
	GameSession.start_new_game()
	t.assert_true(SaveManager.load_game(path), "the detached-player save loads")
	var restored := GameSession.get_player_state_by_player_id(REMOTE_B)
	t.assert_true(restored != null and restored.skills.remaining(_guard.id) == 15.0, "the detached player's cooldown is restored")
	t.assert_true(restored != null and restored.effects.active_effects.has(_effect_key(_guard)), "the detached player's skill effect is restored")
	t.assert_equal(GameSession.player.skills.active_skill_ids(), [] as Array[StringName], "the local player's cooldowns stay separate")

func _test_legacy_files(t: Node, path: String) -> void:
	var current := _read(path)
	var v6 := current.duplicate(true)
	v6.format_version = 6
	for record in v6.players.values():
		record.player_state.erase(SkillCooldownSaveCodec.FIELD)
		record.player_state.active_effects = (record.player_state.active_effects as Array).filter(
			func(raw: Dictionary) -> bool: return not String(raw.source_id).begins_with(SkillCooldownSaveCodec.EFFECT_SOURCE_PREFIX))
	var migration := SaveManager.migrate_with_warnings(v6)
	t.assert_equal(migration.warnings, PackedStringArray(), "a v6 file migrates without warnings")
	t.assert_equal(migration.data.format_version, SaveManager.CURRENT_VERSION, "a v6 file migrates to the current format")
	for record in migration.data.players.values():
		t.assert_equal(record.player_state[SkillCooldownSaveCodec.FIELD], [], "every migrated player starts without cooldowns")
	t.assert_true(not v6.players.values()[0].player_state.has(SkillCooldownSaveCodec.FIELD), "migration does not change its input")
	var v6_path := _path("v6")
	_write(v6_path, v6)
	GameSession.start_new_game()
	t.assert_true(SaveManager.load_game(v6_path), "a v6 file loads")
	t.assert_equal(GameSession.player.skills.active_skill_ids(), [] as Array[StringName], "a v6 file loads without cooldowns")
	t.assert_true(SaveManager.save_game(v6_path), "the loaded v6 session saves")
	t.assert_equal(_read(v6_path).format_version, float(SaveManager.CURRENT_VERSION), "the rewritten file is the current format")

	var smuggled := current.duplicate(true)
	smuggled.format_version = 6
	for record in smuggled.players.values():
		record.player_state.erase(SkillCooldownSaveCodec.FIELD)
	var smuggled_path := _path("v6_skill_effect")
	_write(smuggled_path, smuggled)
	t.assert_true(not SaveManager.load_game(smuggled_path), "a v6 file with a skill effect and no cooldown is refused")

func _test_rejections(t: Node, path: String) -> void:
	var good := _read(path)
	var local := String(GameSession.get_local_player_id())
	var sprint_effect := func(d: Dictionary) -> Dictionary:
		for raw in d.players[local].player_state.active_effects:
			if raw.source_id == String(SkillCooldownSaveCodec.effect_source(_sprint.id)):
				return raw
		return {}
	var cooldowns := func(d: Dictionary) -> Array: return d.players[local].player_state[SkillCooldownSaveCodec.FIELD]
	var cases := {
		"missing field": func(d: Dictionary) -> void: d.players[local].player_state.erase(SkillCooldownSaveCodec.FIELD),
		"not a list": func(d: Dictionary) -> void: d.players[local].player_state[SkillCooldownSaveCodec.FIELD] = {},
		"record not a dictionary": func(d: Dictionary) -> void: cooldowns.call(d)[0] = "skill_sprint",
		"missing skill_id": func(d: Dictionary) -> void: cooldowns.call(d)[0].erase("skill_id"),
		"missing remaining": func(d: Dictionary) -> void: cooldowns.call(d)[0].erase("remaining"),
		"unknown field": func(d: Dictionary) -> void: cooldowns.call(d)[0]["stamina"] = 20,
		"empty ID": func(d: Dictionary) -> void: cooldowns.call(d)[0].skill_id = "",
		"duplicate ID": func(d: Dictionary) -> void: cooldowns.call(d).append({"skill_id": String(_sprint.id), "remaining": 11.0}),
		"unregistered ID": func(d: Dictionary) -> void: cooldowns.call(d)[0].skill_id = "skill_missing",
		"non-skill ID": func(d: Dictionary) -> void: cooldowns.call(d)[0].skill_id = "berry",
		"text time": func(d: Dictionary) -> void: cooldowns.call(d)[0].remaining = "10",
		"zero time": func(d: Dictionary) -> void: cooldowns.call(d)[0].remaining = 0,
		"negative time": func(d: Dictionary) -> void: cooldowns.call(d)[0].remaining = -3,
		"time above the definition": func(d: Dictionary) -> void: cooldowns.call(d)[0].remaining = _sprint.cooldown_seconds + 0.5,
		"cooldown shorter than its effect": func(d: Dictionary) -> void: cooldowns.call(d)[0].remaining = 1.0,
		"skill effect without cooldown": func(d: Dictionary) -> void: cooldowns.call(d).clear(),
		"skill effect of another skill": func(d: Dictionary) -> void: sprint_effect.call(d).effect_id = String(_guard.effect_id),
		"skill effect of an unknown skill": func(d: Dictionary) -> void: sprint_effect.call(d).source_id = "skill:skill_missing",
	}
	t.assert_true(not cooldowns.call(good).is_empty() and not sprint_effect.call(good).is_empty(), "the rejection table starts from an active sprint")
	GameSession.start_new_game()
	GameSession.player.skills.start(_guard.id, 6.0)
	var live := GameSession.export_persistent_state()
	for name in cases:
		var bad := good.duplicate(true)
		cases[name].call(bad)
		var bad_path := _path("reject")
		_write(bad_path, bad)
		var bytes := FileAccess.get_file_as_string(bad_path)
		t.assert_true(not SaveManager.load_game(bad_path), "malformed v7 cooldowns are refused: %s" % name)
		t.assert_equal(GameSession.export_persistent_state(), live, "a refused load leaves the live session: %s" % name)
		t.assert_equal(FileAccess.get_file_as_string(bad_path), bytes, "a refused load leaves the file: %s" % name)
	t.assert_equal(GameSession.player.skills.remaining(_guard.id), 6.0, "the live cooldown survives every refused load")

func _test_backup_recovery(t: Node) -> void:
	t.assert_true(GameSession.start_new_game(), "backup case starts a session")
	_use(GameSession.player, _sprint)
	GameSession._process(2.0)
	var path := _path("backup")
	t.assert_true(SaveManager.save_game(path), "the first save writes the primary")
	GameSession._process(1.0)
	t.assert_true(SaveManager.save_game(path), "the second save rotates the first into the backup")
	t.assert_equal(_local_record(_read(SaveManager.backup_path(path)))[SkillCooldownSaveCodec.FIELD],
		[{"skill_id": String(_sprint.id), "remaining": 10.0}], "the backup holds the earlier cooldown")
	var primary := _read(path)
	_local_record(primary)[SkillCooldownSaveCodec.FIELD][0].remaining = 99.0
	_write(path, primary)
	GameSession.start_new_game()
	t.assert_true(SaveManager.load_game(path), "an invalid primary cooldown falls back to the backup")
	t.assert_true(SaveManager.last_load_result.recovered_from_backup, "the load reports the backup recovery")
	t.assert_equal(GameSession.player.skills.remaining(_sprint.id), 10.0, "the backup's cooldown is restored")
	var effect: ActiveEffect = GameSession.player.effects.active_effects.get(_effect_key(_sprint))
	t.assert_true(effect != null and effect.remaining == 2.0, "the backup's effect is restored with it")
	_write(path, "{ not json")
	GameSession.start_new_game()
	t.assert_true(SaveManager.load_game(path) and SaveManager.last_load_result.recovered_from_backup, "an unreadable primary also falls back")
	t.assert_equal(GameSession.player.skills.remaining(_sprint.id), 10.0, "the cooldown survives the unreadable primary")

func _test_save_restrictions(t: Node) -> void:
	t.assert_true(GameSession.start_new_game(), "restriction case starts a session")
	_use(GameSession.player, _sprint)
	var path := _path("expedition")
	t.assert_true(GameSession.request_adventure_from_exit(&"sewer_gate", &"sewer_region") != null, "the player leaves on an expedition")
	t.assert_true(not SaveManager.can_save().success and not SaveManager.save_game(path), "an expedition still cannot save")
	t.assert_true(not FileAccess.file_exists(path), "a refused expedition save writes nothing")
