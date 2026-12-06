class_name SaveV5ObjectiveMap
extends RefCounted
## Historical objective order of every quest a Save v5 build shipped. A v5 quest
## record stores progress as an index array in the definition order of the
## build that wrote it, so the v5 -> v6 migration maps index i to ORDER[quest][i],
## never to the current definition's i-th objective. The table is frozen: Save v6
## records are keyed by objective_id and never need it. The test
## test_save_v6_migration_production checks it against
## tests/fixtures/save_v5_objective_map.json and the history recorded there.

const ORDER: Dictionary[StringName, Array] = {
	&"sewer_supplies": [&"collect_rusty_scrap", &"upgrade_workbench"],
}

## objective_id order for quest_id, or an empty array when no v5 build shipped it.
static func order(quest_id: StringName, overrides: Dictionary = {}) -> Array:
	if overrides.has(quest_id):
		return overrides[quest_id]
	return ORDER.get(quest_id, [])

static func has_quest(quest_id: StringName, overrides: Dictionary = {}) -> bool:
	return overrides.has(quest_id) or ORDER.has(quest_id)
