class_name QuestAchievementGraphValidator
extends RefCounted
## Cross-definition checks that a single validate_definition() cannot make.
## Runs on a whole definition set: ContentRegistry.validate_all() passes every
## registered definition, validate_batch() passes the existing set with the
## candidates laid over it, and tests pass fixture sets.
##
## Quest edges are normalized to "A must happen before B":
##   prerequisite   A in B.prerequisite_quest_ids          (A completed)
##   follow-up      B in A.follow_up_quest_ids             (A reward claimed)
##   completion     B has a COMPLETE_QUEST(A) objective    (A completed)
## The same pair declared twice in different lists is one logical edge. Any cycle
## means no quest on it can ever start or complete, so every cycle is an error;
## the message names the edge kinds and the path.

const PREREQUISITE := "prerequisite"
const FOLLOW_UP := "follow-up"
const COMPLETION := "completion objective"

static func validate(definitions: Array[ContentDefinition]) -> PackedStringArray:
	var errors := PackedStringArray()
	var quests: Dictionary[StringName, QuestDefinition] = {}
	for definition in definitions:
		if definition is QuestDefinition and not definition.id.is_empty():
			quests[definition.id] = definition as QuestDefinition
	var edges := _quest_edges(quests, errors)
	_find_cycles(quests, edges, errors)
	_check_facility_prerequisites(definitions, quests, errors)
	_check_quest_flags(definitions, quests, errors)
	return errors

## from -> {to -> [kinds]}. Self references and repeated entries in one list are
## reported here and kept out of the graph.
static func _quest_edges(quests: Dictionary[StringName, QuestDefinition], errors: PackedStringArray) -> Dictionary:
	var edges := {}
	var ids := _sorted(quests.keys())
	for quest_id: StringName in ids:
		var quest := quests[quest_id]
		_add_list(edges, quests, quest_id, quest.prerequisite_quest_ids, PREREQUISITE, true, errors)
		_add_list(edges, quests, quest_id, quest.follow_up_quest_ids, FOLLOW_UP, false, errors)
		var completions: Array[StringName] = []
		for objective in quest.objectives:
			if objective != null and objective.type == QuestObjectiveDefinition.ObjectiveType.COMPLETE_QUEST:
				completions.append(objective.target_id)
		_add_list(edges, quests, quest_id, completions, COMPLETION, true, errors)
	return edges

static func _add_list(edges: Dictionary, quests: Dictionary[StringName, QuestDefinition], quest_id: StringName,
		list: Array[StringName], kind: String, incoming: bool, errors: PackedStringArray) -> void:
	var seen: Dictionary[StringName, bool] = {}
	for other in list:
		if other == quest_id:
			errors.append("%s: quest references itself as %s" % [quest_id, kind])
			continue
		if seen.has(other):
			errors.append("%s: duplicate %s relation %s" % [quest_id, kind, other])
			continue
		seen[other] = true
		if not quests.has(other):
			continue # Missing references are reported by QuestDefinition.
		var from: StringName = other if incoming else quest_id
		var to: StringName = quest_id if incoming else other
		var targets: Dictionary = edges.get_or_add(from, {})
		var kinds: Array = targets.get_or_add(to, [])
		if not kinds.has(kind):
			kinds.append(kind)

static func _find_cycles(quests: Dictionary[StringName, QuestDefinition], edges: Dictionary, errors: PackedStringArray) -> void:
	var state: Dictionary[StringName, int] = {} # 1 = on the current path, 2 = finished
	var reported: Dictionary[String, bool] = {}
	var ids := _sorted(quests.keys())
	for start: StringName in ids:
		if state.has(start):
			continue
		# Iterative DFS: each frame is [node, sorted successors, next index].
		var path: Array[StringName] = [start]
		var frames: Array = [[start, _successors(edges, start), 0]]
		state[start] = 1
		while not frames.is_empty():
			var frame: Array = frames.back()
			var node: StringName = frame[0]
			var successors: Array = frame[1]
			if frame[2] >= successors.size():
				state[node] = 2
				frames.pop_back()
				path.pop_back()
				continue
			var next: StringName = successors[frame[2]]
			frame[2] += 1
			if state.get(next, 0) == 1:
				var cycle := path.slice(path.find(next))
				cycle.append(next)
				_report_cycle(cycle, edges, reported, errors)
			elif not state.has(next):
				state[next] = 1
				path.append(next)
				frames.append([next, _successors(edges, next), 0])

## StringName ordering is by internal pointer, not by text. Sort by text so the
## walk order and every reported path are the same on every run.
static func _sorted(values: Array) -> Array:
	var result := values.duplicate()
	result.sort_custom(func(left: Variant, right: Variant) -> bool: return String(left) < String(right))
	return result

static func _successors(edges: Dictionary, node: StringName) -> Array:
	return _sorted((edges.get(node, {}) as Dictionary).keys())

static func _report_cycle(cycle: Array[StringName], edges: Dictionary, reported: Dictionary[String, bool], errors: PackedStringArray) -> void:
	var members := _sorted(cycle.slice(0, cycle.size() - 1))
	var signature := ",".join(PackedStringArray(members))
	if reported.has(signature):
		return
	reported[signature] = true
	var kinds: Array[String] = []
	for index in cycle.size() - 1:
		for kind: String in edges[cycle[index]][cycle[index + 1]]:
			if not kinds.has(kind):
				kinds.append(kind)
	kinds.sort()
	var steps := " -> ".join(PackedStringArray(cycle))
	errors.append("%s: quest dependency cycle (%s): %s; no quest on it can ever start or complete" % [
		cycle[0], "+".join(PackedStringArray(kinds)), steps])

## FacilityDefinition.prerequisite_quest_ids is read from shared progression only
## (ProgressionService.facility_check), so a PERSONAL quest there can never be met.
static func _check_facility_prerequisites(definitions: Array[ContentDefinition],
		quests: Dictionary[StringName, QuestDefinition], errors: PackedStringArray) -> void:
	for definition in definitions:
		if not definition is FacilityDefinition:
			continue
		for quest_id in (definition as FacilityDefinition).prerequisite_quest_ids:
			var quest: QuestDefinition = quests.get(quest_id)
			if quest != null and quest.scope == QuestDefinition.Scope.PERSONAL:
				errors.append("%s: facility prerequisite %s is a PERSONAL quest; shared facilities only read PARTY/WORLD quests" % [
					definition.id, quest_id])

## A flag a quest grants must gate something (a settlement feature, exit, region or recipe);
## otherwise it is a typo or dead content.
static func _check_quest_flags(definitions: Array[ContentDefinition],
		quests: Dictionary[StringName, QuestDefinition], errors: PackedStringArray) -> void:
	var required: Dictionary[StringName, bool] = {}
	for definition in definitions:
		var flags: Array[StringName] = []
		if definition is SettlementExitDefinition:
			flags = (definition as SettlementExitDefinition).required_flags
		elif definition is RegionDefinition:
			flags = (definition as RegionDefinition).unlock_flags
		elif definition is RecipeDefinition:
			flags = (definition as RecipeDefinition).unlock_flags
		for flag in flags:
			required[flag] = true
	var ids := _sorted(quests.keys())
	for quest_id: StringName in ids:
		for flag in quests[quest_id].unlock_flags:
			if not required.has(flag) and not QuestDefinition.CAMP_UNLOCKS.has(flag):
				errors.append("%s: unlock flag %s is not required by any exit, region or recipe" % [quest_id, flag])
