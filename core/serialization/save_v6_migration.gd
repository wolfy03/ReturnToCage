class_name SaveV6Migration
extends RefCounted
## Save v5 -> v6. Runs after the v1..v4 steps, on a deep copy. Only the quest
## collections and the new personal sections change; everything else is v5 as
## it was. The output is an ordinary v6 envelope and goes through the strict v6
## reader like a v6 file, so no second, laxer loader exists.
##
## What v5 proves, and nothing more (the rules of
## tests/fixtures/save_v6_migration_cases.json):
## - every record is run 1; completion_count = completed, claimed_count =
##   reward_claimed; a completed run counts as reported (the pre-report rules let
##   it be claimed); achievements start empty.
## - progress maps by the historical v5 order (SaveV5ObjectiveMap), never by the
##   current definition's index. Removed objectives are dropped from the active
##   record, added ones start at 0, values are clamped to the current amount.
## - an unpaid record's completion follows its mapped progress (as the v5 loader
##   reconciled it). A paid record is a finished, paid run: completed, progress
##   filled, never paid again. That includes reward_claimed without completed.
## - of duplicate records in one domain the most advanced survives (claimed >
##   completed > open, the first on a tie). Progress is never summed and shared
##   and personal records are never merged.
##
## Kept inactive (QuestSaveCodec archive, with the original record): quests whose
## definition was removed, quests without a v5 order, the original of a record
## that lost an objective, and duplicate records that did not survive.
## Dropped with a warning, as the fixtures drop them: malformed records (not a
## dictionary, no quest id) and records in the wrong scope collection.

const SHARED := ""

## Returns {"data": v6 envelope or {}, "warnings": PackedStringArray}.
static func migrate(envelope: Dictionary, registry: Node, order_overrides: Dictionary = {}) -> Dictionary:
	var warnings := PackedStringArray()
	if not envelope.get("shared") is Dictionary or not envelope.get("players") is Dictionary \
			or not envelope.shared.get("progression") is Dictionary:
		return {"data": {}, "warnings": warnings}
	var result := envelope.duplicate(true)
	var shared: Dictionary = result.shared.progression
	var migrated := _migrate_collection(shared.get("quests", []), SHARED, registry, order_overrides, warnings)
	# The v5 reader defaulted a missing or malformed unlock list to empty and
	# skipped non-text entries, with a warning. The migration applies that same
	# reading once, so the v6 result is complete and the strict reader accepts it.
	var unlocks: Dictionary = {}
	for key in ["unlocked_regions", "unlocked_exits", "unlocked_flags", "discovered_escape_points"]:
		unlocks[key] = _text_list(shared.get(key, []), "shared progression %s" % key, warnings)
	shared.clear()
	shared["quests"] = migrated.quests
	shared["archived_quests"] = migrated.archive
	shared.merge(unlocks)
	var player_ids: Array = result.players.keys()
	player_ids.sort()
	for player_id in player_ids:
		var record: Variant = result.players[player_id]
		if not record is Dictionary or not record.get("personal_progression") is Dictionary:
			return {"data": {}, "warnings": warnings}
		var personal: Dictionary = record.personal_progression
		var personal_migrated := _migrate_collection(personal.get("quests", []), String(player_id), registry, order_overrides, warnings)
		record["personal_progression"] = {
			"quests": personal_migrated.quests,
			"archived_quests": personal_migrated.archive,
			"achievements": AchievementSaveCodec.empty(),
		}
	result["format_version"] = 6
	return {"data": result, "warnings": warnings}

static func _migrate_collection(raw_records: Variant, owner: String, registry: Node, overrides: Dictionary,
		warnings: PackedStringArray) -> Dictionary:
	var kept: Array = [] # [rank, v6 record, original]
	var slot_of: Dictionary = {}
	var archive: Array[Dictionary] = []
	if not raw_records is Array:
		warnings.append("v5 quest collection is not a list; migrated empty: %s" % _label(owner, ""))
		return {"quests": [], "archive": archive}
	for raw in raw_records:
		if not raw is Dictionary or not raw.get("quest_id") is String or String(raw.quest_id).is_empty():
			warnings.append("v5 quest record malformed; dropped: %s" % _label(owner, ""))
			continue
		var quest_id: String = raw.quest_id
		var label := _label(owner, quest_id)
		var definition := registry.get_definition(StringName(quest_id)) as QuestDefinition
		if definition == null:
			warnings.append("v5 quest definition removed; record kept inactive: %s" % label)
			archive.append(QuestSaveCodec.archive_entry(quest_id, QuestSaveCodec.ARCHIVE_DEFINITION_REMOVED, 5, raw))
			continue
		if (definition.scope == QuestDefinition.Scope.PERSONAL) != (owner != SHARED):
			warnings.append("v5 quest record in the wrong scope collection; dropped: %s" % label)
			continue
		if not SaveV5ObjectiveMap.has_quest(StringName(quest_id), overrides):
			warnings.append("v5 quest has no recorded objective order; record kept inactive: %s" % label)
			archive.append(QuestSaveCodec.archive_entry(quest_id, QuestSaveCodec.ARCHIVE_UNMAPPED_V5_ORDER, 5, raw))
			continue
		var converted := _convert(raw, definition, SaveV5ObjectiveMap.order(StringName(quest_id), overrides), label, warnings)
		if converted.removed:
			archive.append(QuestSaveCodec.archive_entry(quest_id, QuestSaveCodec.ARCHIVE_OBJECTIVE_REMOVED, 5, raw))
		var record: Dictionary = converted.record
		var rank := 2 if record.reward_claimed else (1 if record.completed else 0)
		if not slot_of.has(quest_id):
			slot_of[quest_id] = kept.size()
			kept.append([rank, record, raw])
			continue
		warnings.append("duplicate v5 quest record; the most advanced is kept: %s" % label)
		var slot: Array = kept[slot_of[quest_id]]
		if rank > slot[0]:
			archive.append(QuestSaveCodec.archive_entry(quest_id, QuestSaveCodec.ARCHIVE_DUPLICATE_V5_RECORD, 5, slot[2]))
			slot[0] = rank
			slot[1] = record
			slot[2] = raw
		else:
			archive.append(QuestSaveCodec.archive_entry(quest_id, QuestSaveCodec.ARCHIVE_DUPLICATE_V5_RECORD, 5, raw))
	var quests: Array[Dictionary] = []
	for slot in kept:
		quests.append(slot[1])
	return {"quests": quests, "archive": archive}

static func _convert(raw: Dictionary, definition: QuestDefinition, raw_order: Array, label: String,
		warnings: PackedStringArray) -> Dictionary:
	var order: Array[StringName] = []
	for objective_id in raw_order:
		order.append(StringName(objective_id))
	var required: Dictionary[StringName, int] = {}
	var progress: Dictionary = {}
	for objective in definition.objectives:
		if objective == null:
			continue
		required[objective.objective_id] = objective.required_amount
		progress[String(objective.objective_id)] = 0
		if not order.has(objective.objective_id):
			warnings.append("objective added since v5; it starts at 0: %s/%s" % [label, objective.objective_id])
	var removed := false
	var values: Variant = raw.get("progress", [])
	if not values is Array:
		values = []
		warnings.append("v5 quest progress is not a list: %s" % label)
	if values.size() != order.size():
		warnings.append("v5 quest progress length %d differs from its v5 order %d: %s" % [values.size(), order.size(), label])
	for index in order.size():
		var objective_id := order[index]
		if not required.has(objective_id):
			removed = true
			warnings.append("objective removed since v5; its progress is kept inactive: %s/%s" % [label, objective_id])
			continue
		if index >= values.size():
			continue
		if not SaveData.is_integer(values[index]):
			warnings.append("invalid v5 quest progress ignored: %s[%d]" % [label, index])
			continue
		var value := int(values[index])
		var clamped := clampi(value, 0, required[objective_id])
		if clamped != value:
			warnings.append("v5 quest progress clamped: %s[%d] %d -> %d" % [label, index, value, clamped])
		progress[String(objective_id)] = clamped
	var completed: bool = raw.get("completed", false) == true
	var claimed: bool = raw.get("reward_claimed", false) == true
	var met := true
	for objective_id in required:
		if progress[String(objective_id)] < required[objective_id]:
			met = false
	if claimed:
		if not completed:
			warnings.append("v5 reward claimed without completion; kept as a paid run: %s" % label)
		if not met:
			warnings.append("paid v5 run filled to its current objectives: %s" % label)
			for objective_id in required:
				progress[String(objective_id)] = required[objective_id]
		completed = true
	elif completed != met:
		warnings.append("v5 quest completion reconciled with its progress: %s" % label)
		completed = met
	return {"removed": removed, "record": {
		"quest_id": String(definition.id), "run_id": 1,
		"completion_count": 1 if completed else 0, "claimed_count": 1 if claimed else 0,
		"completed": completed, "reported": completed, "reward_claimed": claimed,
		"progress_by_objective_id": progress,
	}}

static func _text_list(raw: Variant, label: String, warnings: PackedStringArray) -> Array[String]:
	var result: Array[String] = []
	if not raw is Array:
		warnings.append("v5 %s is not a list; migrated empty" % label)
		return result
	for value in raw:
		if (value is String or value is StringName) and not String(value).is_empty():
			result.append(String(value))
		else:
			warnings.append("v5 %s entry is not a content id; dropped" % label)
	return result

static func _label(owner: String, quest_id: String) -> String:
	return "%s/%s" % ["shared" if owner == SHARED else owner, quest_id]
