extends RefCounted
## STEP 4-2: the production v5 -> v6 migration against the STEP 3 fixtures.
## Every case is written as a real Save v5 file and read through
## SaveManager.prepare_load(): migration, the strict v6 reader and full staging.
## The staged quest states must equal the fixture's expected states, the four
## "differs" cases must differ from the old v5 loader exactly as documented,
## archived records must keep the evidence the fixtures drop from play, and a
## migrated session must write and reload as an unchanged v6 file.

const M := preload("res://tests/fixtures/save_v6_quest_migration.gd")
const MAP_PATH := "res://tests/fixtures/save_v5_objective_map.json"
const CASES_PATH := "res://tests/fixtures/save_v6_migration_cases.json"
const REMOTE_B := &"player_bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"

var _paths: Array[String] = []
var _owner_ids: Dictionary = {}

func run(t: Node) -> void:
	NetworkManager.leave_game()
	var map_file: Dictionary = M.normalize(JSON.parse_string(FileAccess.get_file_as_string(MAP_PATH)))
	var cases_file: Dictionary = M.normalize(JSON.parse_string(FileAccess.get_file_as_string(CASES_PATH)))
	_check_shipped_map(t, map_file)
	var history: Dictionary = map_file.quests.duplicate(true)
	history.merge(cases_file.test_quests)
	var test_orders: Dictionary = {}
	for quest_id in cases_file.test_quests:
		test_orders[StringName(quest_id)] = M.objective_order(cases_file.test_quests)[quest_id]
	SaveManager.set_objective_order_overrides_for_tests(test_orders)
	_owner_ids = {"player_a": NetworkManager.local_profile_player_id(), "player_b": REMOTE_B}
	var shipped := ContentRegistry.get_definition(&"sewer_supplies")
	var differs: Array[String] = []
	for entry: Dictionary in cases_file.cases:
		_check_case(t, entry, history)
		if entry.v5_loader == "differs":
			differs.append(entry.name)
		ContentRegistry._definitions[&"sewer_supplies"] = shipped
		ContentRegistry._definitions.erase(&"scrap_drill")
	t.assert_equal(differs, ["objectives_reordered", "objective_added_after_claim", "claimed_without_completion", "duplicate_records"],
		"the four intended differences from the v5 loader are the documented ones")
	SaveManager.set_objective_order_overrides_for_tests({})
	t.assert_true(ContentRegistry.get_definition(&"sewer_supplies") == shipped and not ContentRegistry.has_id(&"scrap_drill"),
		"the shipped content is restored")
	_cleanup()

## The shipped historical order is the fixture's table, frozen.
func _check_shipped_map(t: Node, map_file: Dictionary) -> void:
	var fixture := M.objective_order(map_file.quests)
	var shipped: Dictionary = {}
	for quest_id in SaveV5ObjectiveMap.ORDER:
		shipped[String(quest_id)] = SaveV5ObjectiveMap.ORDER[quest_id].map(func(id: StringName) -> String: return String(id))
	t.assert_equal(shipped, fixture, "SaveV5ObjectiveMap is exactly the recorded v5 objective order")
	t.assert_equal(SaveV5ObjectiveMap.order(&"sewer_supplies"), [&"collect_rusty_scrap", &"upgrade_workbench"],
		"sewer_supplies v5 index 0 is collect_rusty_scrap and index 1 is upgrade_workbench")

func _install_current(entry: Dictionary, history: Dictionary) -> void:
	for quest_id: String in entry.current:
		var spec: Variant = entry.current[quest_id]
		if spec is String and spec == "v5":
			if quest_id == "sewer_supplies":
				continue
			spec = _from_history(history[quest_id])
		ContentRegistry._definitions[StringName(quest_id)] = M.build(quest_id, spec)

func _from_history(entry: Dictionary) -> Dictionary:
	var objectives: Array = []
	for row: Dictionary in entry.objectives:
		objectives.append({"objective_id": row.objective_id, "type": row.type, "target_id": row.target_id,
			"required_amount": row.required_amount, "stage": 0})
	return {"scope": entry.scope, "objectives": objectives}

## A real v5 envelope: the live session's v5 shape with the case's quest records.
func _v5_envelope(entry: Dictionary) -> Dictionary:
	GameSession.start_new_game()
	GameSession.attach_player(42, REMOTE_B)
	GameSession.detach_player(42)
	var envelope := GameSession.export_persistent_state()
	envelope["format_version"] = 5
	envelope["saved_at"] = "fixture %s" % entry.name
	var progression: Dictionary = envelope.shared.progression
	progression.erase("archived_quests")
	progression["quests"] = entry.v5.get("shared", []).duplicate(true)
	for player_id in envelope.players:
		envelope.players[player_id].personal_progression = {"quests": []}
	var players: Dictionary = entry.v5.get("players", {})
	for label in players:
		envelope.players[String(_owner_ids[label])].personal_progression = {"quests": players[label].duplicate(true)}
	return envelope

func _label_of(player_id: StringName) -> String:
	for label in _owner_ids:
		if _owner_ids[label] == player_id:
			return label
	return String(player_id)

func _staged_quests(snapshot: SessionSnapshot) -> Array:
	var result: Array = []
	for quest_id in snapshot.progression.shared_quest_states:
		result.append(M.snapshot("", snapshot.progression.shared_quest_states[quest_id]))
	var players: Array = snapshot.progression.personal_progression.keys()
	players.sort()
	for player_id in players:
		var personal: PersonalProgressionState = snapshot.progression.personal_progression[player_id]
		for quest_id in personal.quest_states:
			result.append(M.snapshot(_label_of(player_id), personal.quest_states[quest_id]))
	return _sorted(result)

func _sorted(records: Array) -> Array:
	var result := records.duplicate(true)
	result.sort_custom(func(left: Dictionary, right: Dictionary) -> bool:
		return "%s/%s" % [left.owner, left.quest_id] < "%s/%s" % [right.owner, right.quest_id])
	return result

func _archive(snapshot: SessionSnapshot) -> Array:
	var result: Array = []
	for entry in snapshot.progression.archived_shared_quests:
		result.append(["", entry.quest_id, entry.reason])
	for player_id in snapshot.progression.personal_progression:
		for entry in snapshot.progression.personal_progression[player_id].archived_quests:
			result.append([_label_of(player_id), entry.quest_id, entry.reason])
	result.sort()
	return result

func _check_case(t: Node, entry: Dictionary, history: Dictionary) -> void:
	var name: String = entry.name
	_install_current(entry, history)
	var path := "user://save_v6_migration_%s_%d.json" % [name, Time.get_ticks_usec()]
	_paths.append(path)
	var envelope := _v5_envelope(entry)
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(envelope))
	file.close()
	var original := FileAccess.get_file_as_string(path)
	var prepared := SaveManager.prepare_load(path)
	t.assert_true(prepared.success, "%s: the v5 file migrates and stages (%s)" % [name, prepared.error])
	if not prepared.success:
		return
	var snapshot: SessionSnapshot = prepared.snapshot
	t.assert_equal(_staged_quests(snapshot), _sorted(entry.expected.quests), "%s: production migration matches the fixture" % name)
	var achievement_records := 0
	for player_id in snapshot.progression.personal_progression:
		if snapshot.progression.personal_progression[player_id].achievements != null:
			achievement_records += 1
	t.assert_equal(achievement_records, 0, "%s: every player's achievements start empty" % name)
	t.assert_equal(prepared.warnings.is_empty(), entry.expected.diagnostics.is_empty(),
		"%s: the load reports migration diagnostics exactly when the fixture has them" % name)
	t.assert_equal(FileAccess.get_file_as_string(path), original, "%s: staging leaves the v5 file" % name)
	var archive := _archive(snapshot)
	match name:
		"deleted_definition":
			t.assert_equal(archive, [["", "flooded_cellar", QuestSaveCodec.ARCHIVE_DEFINITION_REMOVED]],
				"deleted_definition: the removed quest's record is kept inactive, the malformed one is dropped")
		"objective_removed":
			t.assert_equal(archive, [["", "sewer_supplies", QuestSaveCodec.ARCHIVE_OBJECTIVE_REMOVED]],
				"objective_removed: the original with the removed objective's progress is kept inactive")
		"scope_mismatch":
			t.assert_equal(archive, [], "scope_mismatch: a record in the wrong scope collection is dropped, not archived")
		"duplicate_records":
			t.assert_true(not archive.is_empty() and archive.all(func(row: Array) -> bool: return row[2] == QuestSaveCodec.ARCHIVE_DUPLICATE_V5_RECORD),
				"duplicate_records: the records that did not survive are kept inactive")
		_:
			t.assert_equal(archive, [], "%s: nothing to archive" % name)
	# The migrated session writes a v6 file that reads back unchanged.
	var migrated := SaveManager.migrate(JSON.parse_string(original))
	t.assert_equal(SaveManager.migrate(migrated), migrated, "%s: migrating the v6 result again changes nothing" % name)
	GameSession.start_new_game()
	t.assert_true(SaveManager.load_game(path), "%s: the v5 file loads" % name)
	var exported := GameSession.export_persistent_state()
	var resaved := path + ".v6.json"
	_paths.append(resaved)
	t.assert_true(SaveManager.save_game(resaved), "%s: the migrated session saves as v6" % name)
	GameSession.start_new_game()
	t.assert_true(SaveManager.load_game(resaved), "%s: the v6 file reloads" % name)
	t.assert_equal(GameSession.export_persistent_state(), exported, "%s: v5 -> v6 -> reload is stable" % name)

func _cleanup() -> void:
	for path in _paths:
		for suffix in ["", SaveManager.BACKUP_SUFFIX, SaveManager.TEMP_SUFFIX, SaveManager.BACKUP_ROLLBACK_SUFFIX, SaveManager.CORRUPT_SUFFIX]:
			if FileAccess.file_exists(path + suffix):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(path + suffix))
	GameSession.start_new_game()
