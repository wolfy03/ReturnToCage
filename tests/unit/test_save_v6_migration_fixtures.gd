extends RefCounted
## STEP 3 TASK N: the v5 objective order table and the v5 -> v6 quest migration
## fixtures. Checks the table against the shipped definitions, the reference
## calculation against every fixture case, the migrated states against the
## QuestState invariants and Save v5 representability, the round trip
## v5 -> migrated -> v5, and each case's stated agreement or disagreement with
## the real v5 loader. Nothing here touches SaveManager or GameSession.

const M := preload("res://tests/fixtures/save_v6_quest_migration.gd")
const MAP_PATH := "res://tests/fixtures/save_v5_objective_map.json"
const CASES_PATH := "res://tests/fixtures/save_v6_migration_cases.json"
const REQUIRED_COVERAGE := [
	"shared_open", "completed_unclaimed", "completed_claimed", "personal_quest", "different_owners",
	"reordered", "objective_removed", "objective_added", "deleted_definition", "length_differs",
	"invalid_reward_state", "duplicate_records",
]

func run(t: Node) -> void:
	var map_file: Variant = JSON.parse_string(FileAccess.get_file_as_string(MAP_PATH))
	var cases_file: Variant = JSON.parse_string(FileAccess.get_file_as_string(CASES_PATH))
	t.assert_true(map_file is Dictionary and cases_file is Dictionary, "migration fixtures parse as JSON objects")
	if not (map_file is Dictionary and cases_file is Dictionary):
		return
	map_file = M.normalize(map_file)
	cases_file = M.normalize(cases_file)
	_check_objective_map(t, map_file)
	var history: Dictionary = map_file.quests.duplicate()
	history.merge(cases_file.test_quests)
	var order := M.objective_order(history)
	var covered: Dictionary = {}
	for entry: Dictionary in cases_file.cases:
		for tag in entry.covers:
			covered[tag] = true
		_check_case(t, entry, history, order)
	for tag in REQUIRED_COVERAGE:
		t.assert_true(covered.has(tag), "a migration fixture covers %s" % tag)
	# STEP 4 moved production saves to v6; the wire protocol stays v20.
	t.assert_equal([SaveManager.CURRENT_VERSION, NetworkProtocol.VERSION], [6, 20], "production writes Save v6 and keeps protocol v20")

## N-1: every quest a v5 build shipped is in the table, with its index order,
## event type, target, amount and the stable id the current definition uses.
func _check_objective_map(t: Node, map_file: Dictionary) -> void:
	t.assert_equal(map_file.source_save_version, 5, "objective map describes Save v5")
	var shipped: Array[StringName] = []
	for definition in ContentRegistry.all_definitions():
		if definition is QuestDefinition:
			shipped.append(definition.id)
	# While builds still write v5, every shipped quest can appear in a v5 save.
	if SaveManager.CURRENT_VERSION == 5:
		for quest_id in shipped:
			t.assert_true(map_file.quests.has(String(quest_id)), "objective map lists shipped quest %s" % quest_id)
	for quest_id: String in map_file.quests:
		var entry: Dictionary = map_file.quests[quest_id]
		var definition := ContentRegistry.get_definition(StringName(quest_id)) as QuestDefinition
		t.assert_true(definition != null, "mapped quest %s is still defined" % quest_id)
		if definition == null:
			continue
		t.assert_equal(entry.scope, QuestDefinition.Scope.keys()[definition.scope], "%s scope matches the table" % quest_id)
		t.assert_equal(entry.objectives.size(), definition.objectives.size(), "%s objective count matches the table" % quest_id)
		for row: Dictionary in entry.objectives:
			var index: int = row.index
			if index >= definition.objectives.size():
				continue
			var objective := definition.objectives[index]
			t.assert_equal(
				[String(objective.objective_id), objective.type, QuestObjectiveDefinition.ObjectiveType.keys()[objective.type],
					String(objective.target_id), objective.required_amount],
				[row.objective_id, row.type_value, row.type, row.target_id, row.required_amount],
				"%s v5 index %d maps to %s" % [quest_id, index, row.objective_id])
	t.assert_equal(M.objective_order(map_file.quests).get("sewer_supplies"), ["collect_rusty_scrap", "upgrade_workbench"],
		"sewer_supplies v5 index 0 -> collect_rusty_scrap, 1 -> upgrade_workbench")

func _check_case(t: Node, entry: Dictionary, history: Dictionary, order: Dictionary) -> void:
	var name: String = entry.name
	var current: Dictionary = {}
	for quest_id: String in entry.current:
		var spec: Variant = entry.current[quest_id]
		current[quest_id] = _from_history(history[quest_id]) if spec is String and spec == "v5" else spec
	var result := M.migrate(order, current, entry.v5)
	var expected: Dictionary = entry.expected
	t.assert_equal(result.quests, expected.quests, "%s: migrated quest states match the fixture" % name)
	t.assert_equal(result.diagnostics, expected.diagnostics, "%s: migration diagnostics match the fixture" % name)
	t.assert_equal(result.achievements, expected.achievements, "%s: achievements start empty for every player" % name)
	var definitions: Dictionary = {}
	for quest_id: String in current:
		definitions[quest_id] = M.build(quest_id, current[quest_id])
	# Each migrated state is a valid QuestState that Save v5 can still hold.
	var round_trip := {"shared": []}
	if entry.v5.has("players"):
		round_trip.players = {}
		for player_id in entry.v5.players:
			round_trip.players[player_id] = []
	for migrated: Dictionary in result.quests:
		var definition: QuestDefinition = definitions[migrated.quest_id]
		var state := M.realize(migrated, definition)
		t.assert_equal(state.invariant_errors(definition), PackedStringArray(), "%s: %s/%s satisfies the QuestState invariants" % [name, migrated.owner, migrated.quest_id])
		t.assert_true(state.is_v5_representable(), "%s: %s/%s stays representable in Save v5" % [name, migrated.owner, migrated.quest_id])
		var record := state.to_dict()
		if migrated.owner.is_empty():
			round_trip.shared.append(record)
		else:
			round_trip.players[migrated.owner].append(record)
	# v5 -> migrated -> v5 -> migrated is a fixed point with nothing to report.
	var again := M.migrate(M.current_order(current), current, round_trip)
	t.assert_equal([again.quests, again.diagnostics], [result.quests, []], "%s: migrating the re-exported v5 data changes nothing" % name)
	if entry.lossless:
		t.assert_equal(round_trip, entry.v5, "%s: v5 -> migrated -> v5 returns the original records" % name)
	_check_v5_loader(t, entry, current, definitions, expected)

## Runs the real v5 loaders on the same records. "same" cases document that the
## migration only adds history to what v5 already loads; "differs" cases are the
## intended policy changes STEP 4 must implement deliberately.
func _check_v5_loader(t: Node, entry: Dictionary, current: Dictionary, definitions: Dictionary, expected: Dictionary) -> void:
	var candidates: Array[ContentDefinition] = []
	for quest_id in definitions:
		candidates.append(definitions[quest_id])
	var registry := ContentOverlayRegistry.new(ContentRegistry, candidates)
	var progression := ProgressionState.new()
	progression.restore({"quests": entry.v5.get("shared", [])}, registry)
	var loaded: Array = []
	for quest_id in progression.shared_quest_states:
		loaded.append(M.snapshot("", progression.shared_quest_states[quest_id]))
	var players: Array = entry.v5.get("players", {}).keys()
	players.sort()
	var achievement_records := 0
	for player_id: String in players:
		progression.restore_personal(StringName(player_id), {"quests": entry.v5.players[player_id]}, registry)
		var personal := progression.get_personal_progression(StringName(player_id))
		for quest_id in personal.quest_states:
			loaded.append(M.snapshot(player_id, personal.quest_states[quest_id]))
		if personal.achievements != null:
			achievement_records += 1
	registry.free()
	t.assert_equal(achievement_records, 0, "%s: loading v5 data creates no achievement record" % entry.name)
	if entry.v5_loader == "same":
		t.assert_equal(loaded, expected.quests, "%s: the v5 loader yields the same states" % entry.name)
	else:
		t.assert_true(loaded != expected.quests, "%s: the v5 loader differs, as the fixture documents" % entry.name)

func _from_history(entry: Dictionary) -> Dictionary:
	var objectives: Array = []
	for row: Dictionary in entry.objectives:
		objectives.append({"objective_id": row.objective_id, "type": row.type, "target_id": row.target_id,
			"required_amount": row.required_amount, "stage": 0})
	return {"scope": entry.scope, "objectives": objectives}
