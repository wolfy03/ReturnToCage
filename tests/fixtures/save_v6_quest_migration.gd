extends RefCounted
## Reference calculation of the planned Save v5 -> v6 quest migration (STEP 3,
## TASK N). Pure: it reads plain dictionaries and returns plain dictionaries,
## touches no session, registry or SaveManager, and is not wired into any
## production path. STEP 4 implements the real migration against the cases in
## save_v6_migration_cases.json, which this calculation keeps self-consistent.
##
## Inputs
##   objective_map  quest_id -> Array of objective_id in the v5 index order.
##   current        quest_id -> {"scope": "PARTY"|"WORLD"|"PERSONAL",
##                               "objectives": [{"objective_id", "required_amount"}]}
##   v5             {"shared": [record], "players": {player_id: [record]}}
##                  record = {"quest_id", "progress": [int], "completed", "reward_claimed"}
##
## Output
##   {"quests": [state], "achievements": {player_id: {"stats": {}, "unlocked": {}}},
##    "diagnostics": [String]}
##   state = {"owner": "" (shared) | player_id, "quest_id", "run_id",
##            "completion_count", "claimed_count", "completed", "reported",
##            "reward_claimed", "progress": {objective_id: int}}
##
## Policy (only what v5 can prove; nothing is guessed):
## - every surviving record is run 1; completion_count = completed ? 1 : 0;
##   claimed_count = reward_claimed ? 1 : 0; a completed run counts as reported
##   (the pre-report contract let it be claimed); achievements start empty.
## - progress is mapped by the v5 index order of objective_map, never by the
##   current definition's index. Objectives the current definition dropped are
##   discarded, new ones start at 0, values are clamped to the current amount.
## - an unclaimed record's completion follows its mapped progress (as the v5
##   loader reconciles it). A claimed record is a finished, paid run: it is
##   completed and its progress is filled, so it can never be paid again.
## - unknown quests, quests without a v5 order and records in the wrong scope
##   collection are dropped. Of duplicate records the most advanced one
##   (claimed > completed > open, first on a tie) survives, again so that a paid
##   run is never forgotten.

const SHARED := ""

static func migrate(objective_map: Dictionary, current: Dictionary, v5: Dictionary) -> Dictionary:
	var diagnostics: Array = []
	var kept: Array = [] # [owner, quest_id, rank, state]
	var slot_of: Dictionary = {} # "owner/quest" -> index into kept
	var owners: Array = [SHARED]
	var players: Dictionary = v5.get("players", {})
	var player_ids: Array = players.keys()
	player_ids.sort()
	owners.append_array(player_ids)
	for owner in owners:
		var records: Variant = v5.get("shared", []) if owner == SHARED else players[owner]
		if not records is Array:
			diagnostics.append("invalid_collection:%s" % _label(owner, ""))
			continue
		for raw in records:
			var state := _migrate_record(objective_map, current, owner, raw, diagnostics)
			if state.is_empty():
				continue
			var key := "%s/%s" % [owner, state.quest_id]
			var rank := 2 if state.reward_claimed else (1 if state.completed else 0)
			if not slot_of.has(key):
				slot_of[key] = kept.size()
				kept.append([owner, state.quest_id, rank, state])
				continue
			diagnostics.append("duplicate_record:%s" % _label(owner, state.quest_id))
			var slot: Array = kept[slot_of[key]]
			if rank > slot[2]:
				slot[2] = rank
				slot[3] = state
	var quests: Array = []
	for slot in kept:
		quests.append(slot[3])
	var achievements: Dictionary = {}
	for player_id in player_ids:
		achievements[player_id] = {"stats": {}, "unlocked": {}}
	return {"quests": quests, "achievements": achievements, "diagnostics": diagnostics}

static func _migrate_record(objective_map: Dictionary, current: Dictionary, owner: String, raw: Variant,
		diagnostics: Array) -> Dictionary:
	if not raw is Dictionary or not raw.get("quest_id") is String or String(raw.quest_id).is_empty():
		diagnostics.append("invalid_record:%s" % _label(owner, ""))
		return {}
	var quest_id: String = raw.quest_id
	var label := _label(owner, quest_id)
	if not current.has(quest_id):
		diagnostics.append("unknown_quest:%s" % label)
		return {}
	var definition: Dictionary = current[quest_id]
	if (definition.scope == "PERSONAL") != (owner != SHARED):
		diagnostics.append("scope_mismatch:%s" % label)
		return {}
	if not objective_map.has(quest_id):
		diagnostics.append("unmapped_quest:%s" % label)
		return {}
	var order: Array = objective_map[quest_id]
	var required: Dictionary = {}
	for objective: Dictionary in definition.objectives:
		required[objective.objective_id] = int(objective.required_amount)
	var progress: Dictionary = {}
	for objective: Dictionary in definition.objectives:
		progress[objective.objective_id] = 0
		if not order.has(objective.objective_id):
			diagnostics.append("objective_added:%s:%s" % [label, objective.objective_id])
	var values: Variant = raw.get("progress", [])
	if not values is Array:
		values = []
		diagnostics.append("invalid_progress:%s" % label)
	if values.size() != order.size():
		diagnostics.append("progress_length:%s:%d!=%d" % [label, values.size(), order.size()])
	for index in order.size():
		var objective_id: String = order[index]
		if not required.has(objective_id):
			diagnostics.append("objective_removed:%s:%s" % [label, objective_id])
			continue
		if index >= values.size():
			continue
		if not SaveData.is_integer(values[index]):
			diagnostics.append("invalid_progress:%s[%d]" % [label, index])
			continue
		var value := int(values[index])
		var clamped := clampi(value, 0, required[objective_id])
		if clamped != value:
			diagnostics.append("progress_clamped:%s[%d]:%d->%d" % [label, index, value, clamped])
		progress[objective_id] = clamped
	var completed: bool = raw.get("completed", false) == true
	var claimed: bool = raw.get("reward_claimed", false) == true
	var met := true
	for objective_id in required:
		if progress[objective_id] < required[objective_id]:
			met = false
	if claimed:
		if not completed:
			diagnostics.append("claimed_without_completion:%s" % label)
		if not met:
			diagnostics.append("claimed_progress_filled:%s" % label)
			for objective_id in required:
				progress[objective_id] = required[objective_id]
		completed = true
	elif completed != met:
		diagnostics.append("completion_reconciled:%s" % label)
		completed = met
	return {
		"owner": owner, "quest_id": quest_id, "run_id": 1,
		"completion_count": 1 if completed else 0, "claimed_count": 1 if claimed else 0,
		"completed": completed, "reported": completed, "reward_claimed": claimed,
		"progress": progress,
	}

static func _label(owner: String, quest_id: String) -> String:
	return "%s/%s" % ["shared" if owner == SHARED else owner, quest_id]

## The objective map file's "quests" section as objective_map input.
static func objective_order(map_quests: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	for quest_id in map_quests:
		var order: Array = []
		var objectives: Array = map_quests[quest_id].objectives
		for index in objectives.size():
			for entry: Dictionary in objectives:
				if int(entry.index) == index:
					order.append(entry.objective_id)
		result[quest_id] = order
	return result

## Identity map of current definitions: v5 records written by the current
## definitions (e.g. a migrated state exported again) use this order.
static func current_order(current: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	for quest_id in current:
		result[quest_id] = current[quest_id].objectives.map(func(objective: Dictionary) -> String:
			return objective.objective_id)
	return result

## Plain-dictionary form of a QuestDefinition, as the "current" input uses it.
static func describe(definition: QuestDefinition) -> Dictionary:
	var objectives: Array = []
	for objective in definition.objectives:
		objectives.append({
			"objective_id": String(objective.objective_id), "required_amount": objective.required_amount,
			"type": QuestObjectiveDefinition.ObjectiveType.keys()[objective.type],
			"target_id": String(objective.target_id), "stage": objective.stage,
		})
	return {"scope": QuestDefinition.Scope.keys()[definition.scope], "objectives": objectives}

## QuestDefinition built from describe() form (fixture content, never registered).
static func build(quest_id: String, description: Dictionary) -> QuestDefinition:
	var objectives: Array[QuestObjectiveDefinition] = []
	for entry: Dictionary in description.objectives:
		var objective := QuestObjectiveDefinition.new()
		objective.objective_id = StringName(entry.objective_id)
		objective.type = QuestObjectiveDefinition.ObjectiveType.get(entry.get("type", "COLLECT_ITEM"))
		objective.target_id = StringName(entry.get("target_id", "rusty_scrap"))
		objective.required_amount = int(entry.required_amount)
		objective.stage = int(entry.get("stage", 0))
		objectives.append(objective)
	var definition := QuestDefinition.new()
	definition.id = StringName(quest_id)
	definition.title = quest_id
	definition.scope = QuestDefinition.Scope.get(description.scope)
	definition.objectives = objectives
	return definition

## A migrated state installed into a real QuestState for definition.
static func realize(state: Dictionary, definition: QuestDefinition) -> QuestState:
	var result := QuestState.new(definition.id)
	result.initialize(definition)
	for objective_id in state.progress:
		result.progress_by_objective_id[StringName(objective_id)] = int(state.progress[objective_id])
	result.completed = state.completed
	result.reported = state.reported
	result.reward_claimed = state.reward_claimed
	result.run_id = int(state.run_id)
	result.completion_count = int(state.completion_count)
	result.claimed_count = int(state.claimed_count)
	return result

## The same record shape from a QuestState (used to compare the v5 loader).
static func snapshot(owner: String, state: QuestState) -> Dictionary:
	var progress: Dictionary = {}
	for objective_id in state.progress_by_objective_id:
		progress[String(objective_id)] = state.progress_by_objective_id[objective_id]
	return {
		"owner": owner, "quest_id": String(state.quest_id), "run_id": state.run_id,
		"completion_count": state.completion_count, "claimed_count": state.claimed_count,
		"completed": state.completed, "reported": state.reported, "reward_claimed": state.reward_claimed,
		"progress": progress,
	}

## JSON numbers arrive as floats; integral ones become ints so fixture data
## compares equal to calculated data.
static func normalize(value: Variant) -> Variant:
	if value is float and value == floorf(value) and absf(value) <= 2147483647.0:
		return int(value)
	if value is Array:
		return value.map(func(item: Variant) -> Variant: return normalize(item))
	if value is Dictionary:
		var result: Dictionary = {}
		for key in value:
			result[key] = normalize(value[key])
		return result
	return value
