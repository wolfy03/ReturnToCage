extends RefCounted

const REMOTE_PLAYER_ID := &"player_bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
const PLACEHOLDER_PLAYER_ID := &"player_cccccccccccccccccccccccccccccccc"
const PERSONAL_QUEST_ID := &"_test_save_v4_personal"

func run(t: Node) -> void:
	var local_id := NetworkManager.local_profile_player_id()
	t.assert_true(LocalPlayerProfile.is_valid_player_id(local_id), "Save v4 tests use the persistent local profile identity")
	var definition := _register_personal_quest()
	GameSession.start_new_game()
	var remote := GameSession.attach_player(42, REMOTE_PLAYER_ID)
	remote.set_health(37.0)
	remote.inventory.initialize([ItemStack.new(&"berry", 4)])
	remote.protected_inventory.initialize([_instance(&"leaf_vest", "remote_protected_vest", 45)])
	var personal := GameSession.progression.ensure_personal_progression(REMOTE_PLAYER_ID)
	var quest := QuestState.new(PERSONAL_QUEST_ID)
	quest.initialize(definition)
	quest.set_index_progress(0, 1)
	personal.quest_states[PERSONAL_QUEST_ID] = quest
	GameSession.start_quest(&"sewer_supplies", local_id)
	GameSession.detach_player(42)

	var path := "user://save_v4_round_trip_test.json"
	t.assert_true(SaveManager.save_game(path), "Save v4 writes an authoritative offline session")
	var saved := _read_json(path)
	t.assert_equal(saved.get("format_version"), 8.0, "Save writer emits format version 8")
	t.assert_true(saved.has("shared") and saved.has("players") and not saved.has("game_state"), "Save v4 root separates shared and player records")
	t.assert_true(saved["players"].has(String(local_id)) and saved["players"].has(String(REMOTE_PLAYER_ID)), "attached and detached canonical players are saved by player_id")
	t.assert_true(not _contains_key(saved, "peer_id"), "Save v4 persists no transient peer identity")
	for runtime_key in ["world_ready_peers", "peer_to_player", "player_to_peer", "item_state_revision", "settlement_revision", "shared_revision", "command_sequence", "snapshot_cache"]:
		t.assert_true(not _contains_key(saved, runtime_key), "Save v4 excludes runtime-only field: %s" % runtime_key)
	for shared_key in ["session", "settlement", "progression", "difficulty", "adventure"]:
		t.assert_true(saved["shared"].get(shared_key, null) is Dictionary, "Save v4 contains shared contract object: %s" % shared_key)
	for player_id in saved["players"]:
		var record: Dictionary = saved["players"][player_id]
		t.assert_true(record.get("player_state", null) is Dictionary and record.get("personal_progression", null) is Dictionary, "Save v4 player record contains state and personal progression")
	var shared_quest_ids := _quest_ids(saved["shared"]["progression"])
	var remote_personal_ids := _quest_ids(saved["players"][String(REMOTE_PLAYER_ID)]["personal_progression"])
	t.assert_true(shared_quest_ids.has(&"sewer_supplies") and not shared_quest_ids.has(PERSONAL_QUEST_ID), "shared persistence contains PARTY/WORLD quests only")
	t.assert_true(remote_personal_ids.has(PERSONAL_QUEST_ID) and not remote_personal_ids.has(&"sewer_supplies"), "player persistence contains PERSONAL quests only")

	for missing_shared_key in ["session", "settlement", "progression", "difficulty", "adventure"]:
		var missing_shared := saved.duplicate(true)
		missing_shared["shared"].erase(missing_shared_key)
		t.assert_true(not GameSession.prepare_persistent_restore(missing_shared).fatal_error.is_empty(), "missing shared contract is fatal: %s" % missing_shared_key)
	for missing_player_key in ["player_state", "personal_progression"]:
		var missing_player := saved.duplicate(true)
		missing_player["players"][String(local_id)].erase(missing_player_key)
		t.assert_true(not GameSession.prepare_persistent_restore(missing_player).fatal_error.is_empty(), "missing player contract is fatal: %s" % missing_player_key)
	for malformed_root in [
		{"shared": {}, "players": {}},
		{"format_version": 4, "shared": [], "players": {}},
		{"format_version": 4, "shared": {}, "players": []},
		{"format_version": "4", "shared": {}, "players": {}},
	]:
		t.assert_true(SaveManager.migrate(malformed_root).is_empty(), "malformed Save v4 top-level contract is rejected")

	GameSession.start_new_game()
	t.assert_true(SaveManager.load_game(path), "Save v4 loads through detached staging")
	t.assert_equal(GameSession.players.size(), 1, "persistent load attaches only the local profile player")
	t.assert_equal(GameSession.persistent_player_count(), 2, "persistent load restores remote records as detached canonical state")
	var restored := GameSession.get_player_state_by_player_id(REMOTE_PLAYER_ID)
	t.assert_true(restored != null and restored.health == 37.0, "detached remote health survives Save v4")
	t.assert_equal(restored.inventory.count(&"berry"), 4, "detached remote inventory survives Save v4")
	t.assert_equal(restored.protected_inventory.stacks()[0].instance_id, "remote_protected_vest", "protected inventory survives Save v4")
	t.assert_equal(restored.item_state_revision, 0, "private item synchronization revision resets after persistent load")
	t.assert_equal(GameSession.settlement.revision, 0, "settlement replication revision resets after persistent load")
	t.assert_equal(GameSession.progression.shared_revision, 0, "shared progression replication revision resets after persistent load")
	t.assert_equal(GameSession.progression.get_personal_progression(REMOTE_PLAYER_ID).quest_states[PERSONAL_QUEST_ID].progress[0], 1, "personal quest state survives Save v4")
	t.assert_true(GameSession.progression.shared_quest_states.has(&"sewer_supplies"), "shared PARTY quest state survives Save v4")

	var legacy := {"format_version": 3, "game_state": GameSession.export_state()}
	var migrated := SaveManager.migrate(legacy)
	t.assert_equal(migrated.get("format_version"), 8, "Save v3 migrates through v4, v5 and v6 and v7 to v8")
	t.assert_true(migrated["players"].has(String(local_id)), "v3 migration assigns the local profile identity")
	t.assert_equal(migrated["players"][String(local_id)]["personal_progression"]["quests"], [], "v3 migration invents no personal quest progress")

	var missing_local := GameSession.export_persistent_state()
	missing_local["players"].erase(String(local_id))
	t.assert_true(not GameSession.prepare_persistent_restore(missing_local).fatal_error.is_empty(), "Save v4 without the local profile player is rejected")
	var malformed_id := GameSession.export_persistent_state()
	malformed_id["players"]["invalid"] = malformed_id["players"][String(local_id)].duplicate(true)
	t.assert_true(not GameSession.prepare_persistent_restore(malformed_id).fatal_error.is_empty(), "malformed persistent player ID is rejected")

	var duplicate := GameSession.export_persistent_state()
	var duplicate_stack := _instance(&"leaf_vest", "global_duplicate", 45).to_dict()
	duplicate["players"][String(local_id)]["player_state"]["player_inventory"] = [duplicate_stack]
	duplicate["players"][String(REMOTE_PLAYER_ID)]["player_state"]["protected_inventory"] = [duplicate_stack]
	var duplicate_snapshot := GameSession.prepare_persistent_restore(duplicate)
	t.assert_true(not duplicate_snapshot.fatal_error.is_empty(), "cross-player item instance duplication is a fatal Save v4 error")
	var shared_duplicate := GameSession.export_persistent_state()
	shared_duplicate["shared"]["settlement"]["settlement_storage"] = [duplicate_stack]
	shared_duplicate["players"][String(local_id)]["player_state"]["protected_inventory"] = [duplicate_stack]
	t.assert_true(not GameSession.prepare_persistent_restore(shared_duplicate).fatal_error.is_empty(), "shared/player item instance duplication is a fatal Save v4 error")
	var drop_duplicate := GameSession.export_persistent_state()
	drop_duplicate["players"][String(local_id)]["player_state"]["equipment"] = {"1": duplicate_stack}
	drop_duplicate["shared"]["adventure"]["death_drops"] = [{
		"id": "duplicate-drop", "region_id": "sewer_region", "position": [0, 0],
		"items": [duplicate_stack], "session_id": "test", "recovered": false,
	}]
	t.assert_true(not GameSession.prepare_persistent_restore(drop_duplicate).fatal_error.is_empty(), "death drop/player item instance duplication is a fatal Save v4 error")
	var invalid_drop_owner := GameSession.export_persistent_state()
	invalid_drop_owner["shared"]["adventure"]["death_drops"] = [{
		"id": "invalid-owner", "region_id": "sewer_region", "position": [0, 0],
		"items": [], "session_id": "test", "recovered": false, "owner_player_id": "peer_42",
	}]
	t.assert_true(not GameSession.prepare_persistent_restore(invalid_drop_owner).fatal_error.is_empty(), "invalid persistent death drop owner is fatal")

	var overflow := GameSession.export_persistent_state()
	overflow["shared"]["settlement"]["settlement_storage"] = []
	overflow["shared"]["settlement"]["pending_loot"] = []
	var overflow_inventory: Array[Dictionary] = []
	for index in 12:
		overflow_inventory.append(_instance(&"leaf_vest", "restore_slot_%d" % index, 45).to_dict())
	overflow_inventory.append(_instance(&"leaf_vest", "restore_overflow_vest", 45).to_dict())
	overflow["players"][String(local_id)]["player_state"]["player_inventory"] = overflow_inventory
	var overflow_snapshot := GameSession.prepare_persistent_restore(overflow)
	t.assert_true(overflow_snapshot.fatal_error.is_empty(), "validated player overflow stages successfully")
	var overflow_count := 0
	for stack in overflow_snapshot.settlement.pending_loot:
		if stack.instance_id == "restore_overflow_vest":
			overflow_count += 1
	t.assert_equal(overflow_count, 1, "restore overflow transfers one reserved instance into pending loot")

	var before := GameSession.export_persistent_state()
	var late_corrupt := GameSession.export_persistent_state()
	late_corrupt["players"]["player_ffffffffffffffffffffffffffffffff"] = {
		"player_state": {"player_inventory": "corrupt"},
		"personal_progression": {"quests": []},
	}
	late_corrupt["format_version"] = 5
	late_corrupt["saved_at"] = "test"
	_write_json(path, late_corrupt)
	t.assert_true(not SaveManager.load_game(path), "invalid staged Save v5 does not apply")
	t.assert_equal(GameSession.export_persistent_state(), before, "late player staging failure leaves the live session unchanged")

	var save_messages: Array[String] = []
	var save_callback := func(_success: bool, message: String) -> void: save_messages.append(message)
	SaveManager.save_finished.connect(save_callback)
	var unavailable_path := "user://missing_save_parent_%d/save.json" % Time.get_ticks_usec()
	t.assert_true(not SaveManager.save_game(unavailable_path), "temporary save open failure is reported")
	t.assert_true(not save_messages.is_empty() and save_messages[-1].begins_with("Cannot create temporary save"), "save write failure is not reported as success")
	SaveManager.save_finished.disconnect(save_callback)

	NetworkManager.state = NetworkManager.ConnectionState.HOSTING
	NetworkManager._session_entered = true
	NetworkManager._accepting_handshakes = true
	NetworkManager._set_identity(1, local_id)
	NetworkManager.players[1] = NetworkPlayerInfo.new(1, local_id, "Host", true)
	t.assert_true(SaveManager.can_load().success, "host may load with detached canonical players and no active remotes")
	NetworkManager._set_identity(42, REMOTE_PLAYER_ID)
	NetworkManager.players[42] = NetworkPlayerInfo.new(42, REMOTE_PLAYER_ID, "Remote", true)
	t.assert_true(not SaveManager.can_load().success, "host cannot load while a remote peer is active")
	NetworkManager.leave_game()

	_test_client_remote_cleanup(t)
	ContentRegistry._definitions.erase(PERSONAL_QUEST_ID)
	_cleanup(path)
	GameSession.start_new_game()

func _test_client_remote_cleanup(t: Node) -> void:
	var placeholder := GameSession.attach_player(77, PLACEHOLDER_PLAYER_ID)
	t.assert_true(placeholder != null, "client cleanup fixture creates a remote placeholder")
	NetworkManager._set_identity(77, PLACEHOLDER_PLAYER_ID)
	NetworkManager.players[77] = NetworkPlayerInfo.new(77, PLACEHOLDER_PLAYER_ID, "Remote", true)
	NetworkManager._client_remove_peer(77)
	t.assert_true(not GameSession.has_player(77), "client peer removal clears the active attachment")
	t.assert_true(not GameSession.has_persistent_player(PLACEHOLDER_PLAYER_ID), "client peer removal discards the remote placeholder registry state")

func _register_personal_quest() -> QuestDefinition:
	var objective := QuestObjectiveDefinition.new()
	objective.objective_id = &"collect_berry"
	objective.type = QuestObjectiveDefinition.ObjectiveType.COLLECT_ITEM
	objective.target_id = &"berry"
	objective.required_amount = 2
	var definition := QuestDefinition.new()
	definition.id = PERSONAL_QUEST_ID
	definition.title = "Save v4 personal fixture"
	definition.scope = QuestDefinition.Scope.PERSONAL
	definition.objectives = [objective]
	ContentRegistry._definitions[PERSONAL_QUEST_ID] = definition
	return definition

func _instance(item_id: StringName, instance_id: String, durability: int) -> ItemStack:
	var stack := ItemStack.new(item_id, 1)
	stack.instance_id = instance_id
	stack.durability = durability
	return stack

func _contains_key(value: Variant, key: String) -> bool:
	if value is Dictionary:
		for child_key in value:
			if String(child_key) == key or _contains_key(value[child_key], key):
				return true
	elif value is Array:
		for child in value:
			if _contains_key(child, key):
				return true
	return false

func _quest_ids(data: Dictionary) -> Array[StringName]:
	var result: Array[StringName] = []
	for raw in data.get("quests", []):
		if raw is Dictionary:
			result.append(StringName(raw.get("quest_id", "")))
	return result

func _read_json(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	var parser := JSON.new()
	return parser.data if file != null and parser.parse(file.get_as_text()) == OK and parser.data is Dictionary else {}

func _write_json(path: String, data: Dictionary) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(data))
	file.close()

func _cleanup(path: String) -> void:
	for suffix in ["", ".tmp", ".bak"]:
		var absolute := ProjectSettings.globalize_path(path + suffix)
		if FileAccess.file_exists(path + suffix):
			DirAccess.remove_absolute(absolute)
