class_name QuestDefinition
extends ContentDefinition

## Integer values are stored in .tres files and network payloads. Append only.
enum Scope { PERSONAL, PARTY, WORLD }

const CAMP_UNLOCKS := {
	&"camp_archive": "QUEST_CAMP_ARCHIVE",
	&"camp_storage": "QUEST_CAMP_STORAGE",
	&"camp_bench": "QUEST_CAMP_BENCH",
	&"camp_neighbors": "QUEST_CAMP_NEIGHBORS",
}
const INTRO_CHAIN := [&"lost_hamster", &"village_crate", &"village_bench", &"village_escort"]

## Journal grouping only. Repetition is the independent `repeatable` flag.
enum Category { MAIN, SIDE }
## EXPLICIT is the original behaviour: something calls start_quest directly.
## NPC needs an approved conversation with offer_npc_id. AUTO starts when its
## conditions become true at a defined evaluation point, never by polling.
enum StartPolicy { EXPLICIT, NPC, AUTO }

@export var title: String = ""
@export_multiline var description: String = ""
@export var scope: Scope = Scope.PARTY
@export var category: Category = Category.SIDE
@export var prerequisite_quest_ids: Array[StringName] = []
@export var objectives: Array[QuestObjectiveDefinition] = []
@export var reward_item_ids: Array[StringName] = []
@export var reward_amounts: Array[int] = []
@export var follow_up_quest_ids: Array[StringName] = []
@export var repeatable: bool = false

@export_group("Start and report")
@export var start_policy: StartPolicy = StartPolicy.EXPLICIT
## StartingResidentDefinition.resident_id of the resident who offers the quest.
@export var offer_npc_id: StringName
## When true the reward waits until the completed run is reported to report_npc_id.
@export var report_required: bool = false
@export var report_npc_id: StringName

@export_group("Unlocks on reward claim")
## Shared world progression granted once when the reward is claimed. Only
## PARTY/WORLD quests may grant them: one player's PERSONAL quest cannot open the
## shared world for everyone.
@export var unlock_region_ids: Array[StringName] = []
@export var unlock_exit_ids: Array[StringName] = []
@export var unlock_flags: Array[StringName] = []

func validate_definition(registry: Node) -> PackedStringArray:
	var errors := super.validate_definition(registry)
	if not id.is_empty() and not QuestObjectiveDefinition.is_valid_identifier(id):
		errors.append("%s: quest id must be lowercase snake_case" % id)
	if scope < Scope.PERSONAL or scope > Scope.WORLD:
		errors.append("%s: invalid quest scope" % id)
	if category < Category.MAIN or category > Category.SIDE:
		errors.append("%s: invalid quest category" % id)
	_validate_start_and_report(registry, errors)
	_validate_objectives(registry, errors)
	if reward_item_ids.size() != reward_amounts.size():
		errors.append("%s: quest reward arrays differ" % id)
	for item_id in reward_item_ids:
		if not registry.get_definition(item_id) is ItemDefinition:
			errors.append("%s: missing reward item %s" % [id, item_id])
	for amount in reward_amounts:
		# Zero stays allowed: shipped quests used it and transactions skip it.
		if amount < 0:
			errors.append("%s: negative quest reward" % id)
		elif amount > QuestObjectiveDefinition.MAX_REQUIRED_AMOUNT:
			errors.append("%s: quest reward amount above %d" % [id, QuestObjectiveDefinition.MAX_REQUIRED_AMOUNT])
	for quest_id in prerequisite_quest_ids:
		var linked := registry.get_definition(quest_id) as QuestDefinition
		if linked == null:
			errors.append("%s: missing quest reference %s" % [id, quest_id])
		elif not _allows_dependency(scope, linked.scope):
			errors.append("%s: incompatible quest scope dependency %s" % [id, quest_id])
	for quest_id in follow_up_quest_ids:
		var linked := registry.get_definition(quest_id) as QuestDefinition
		if linked == null:
			errors.append("%s: missing quest reference %s" % [id, quest_id])
		elif not _allows_dependency(linked.scope, scope):
			errors.append("%s: incompatible follow-up quest scope %s" % [id, quest_id])
	_validate_unlocks(registry, errors)
	return errors

func _validate_start_and_report(registry: Node, errors: PackedStringArray) -> void:
	if start_policy < StartPolicy.EXPLICIT or start_policy > StartPolicy.AUTO:
		errors.append("%s: invalid quest start policy" % id)
	if start_policy == StartPolicy.NPC and offer_npc_id.is_empty():
		errors.append("%s: NPC start policy needs offer_npc_id" % id)
	if not offer_npc_id.is_empty():
		if start_policy != StartPolicy.NPC:
			errors.append("%s: offer_npc_id is only used by the NPC start policy" % id)
		elif not QuestObjectiveDefinition.is_resident(offer_npc_id, registry):
			errors.append("%s: unknown offer NPC %s" % [id, offer_npc_id])
	# AUTO has no "next start" trigger of its own: a repeatable AUTO quest would
	# restart from the same claim that finished it.
	if start_policy == StartPolicy.AUTO and repeatable:
		errors.append("%s: AUTO start policy cannot be repeatable" % id)
	if report_required and report_npc_id.is_empty():
		errors.append("%s: report_required needs report_npc_id" % id)
	if not report_npc_id.is_empty():
		if not report_required:
			errors.append("%s: report_npc_id is set but report_required is false" % id)
		elif not QuestObjectiveDefinition.is_resident(report_npc_id, registry):
			errors.append("%s: unknown report NPC %s" % [id, report_npc_id])

func _validate_objectives(registry: Node, errors: PackedStringArray) -> void:
	if objectives.is_empty():
		errors.append("%s: quest has no objectives" % id)
		return
	var seen_ids: Dictionary[StringName, bool] = {}
	var stages: Dictionary[int, bool] = {}
	for objective in objectives:
		if objective == null:
			errors.append("%s: invalid quest objective" % id)
			continue
		if objective.objective_id.is_empty():
			errors.append("%s: quest objective has an empty objective_id" % id)
		elif not QuestObjectiveDefinition.is_valid_identifier(objective.objective_id):
			errors.append("%s: objective_id %s must be lowercase snake_case" % [id, objective.objective_id])
		elif seen_ids.has(objective.objective_id):
			errors.append("%s: duplicate objective_id %s" % [id, objective.objective_id])
		else:
			seen_ids[objective.objective_id] = true
		for region_id in objective.map_region_ids:
			if not registry.get_definition(region_id) is RegionDefinition:
				errors.append("%s: unknown objective region %s" % [id, region_id])
		if objective.credit_history and (scope == Scope.PERSONAL or repeatable or objective.stage != 0):
			errors.append("%s: history requires a one-time shared opening goal" % id)
		if not QuestObjectiveDefinition.is_known_type(objective.type):
			errors.append("%s: invalid quest objective type %d" % [id, objective.type])
			continue
		if not QuestObjectiveDefinition.is_quest_objective_type(objective.type):
			errors.append("%s: event type %s cannot be a quest objective" % [
				id, QuestObjectiveDefinition.ObjectiveType.keys()[objective.type]])
		if objective.required_amount < 1 or objective.required_amount > QuestObjectiveDefinition.MAX_REQUIRED_AMOUNT:
			errors.append("%s: invalid quest objective amount %s" % [id, objective.objective_id])
		if objective.stage < 0 or objective.stage > QuestObjectiveDefinition.MAX_STAGE:
			errors.append("%s: invalid quest objective stage %d" % [id, objective.stage])
		else:
			stages[objective.stage] = true
		if not QuestObjectiveDefinition.valid_target(objective.type, objective.target_id, registry):
			errors.append("%s: quest objective target type mismatch: %s" % [id, objective.target_id])
	for stage in stages.size():
		if not stages.has(stage):
			errors.append("%s: quest objective stages must be contiguous from 0 (missing stage %d)" % [id, stage])
			break

func _validate_unlocks(registry: Node, errors: PackedStringArray) -> void:
	var granted := unlock_region_ids.size() + unlock_exit_ids.size() + unlock_flags.size()
	if granted > 0 and scope == Scope.PERSONAL:
		errors.append("%s: a PERSONAL quest cannot unlock shared regions, exits or flags" % id)
	for region_id in unlock_region_ids:
		if not registry.get_definition(region_id) is RegionDefinition:
			errors.append("%s: unknown unlock region %s" % [id, region_id])
	for exit_id in unlock_exit_ids:
		if not registry.get_definition(exit_id) is SettlementExitDefinition:
			errors.append("%s: unknown unlock exit %s" % [id, exit_id])
	for flag in unlock_flags:
		if not QuestObjectiveDefinition.is_valid_identifier(flag):
			errors.append("%s: unlock flag %s must be lowercase snake_case" % [id, flag])
	for list: Array[StringName] in [unlock_region_ids, unlock_exit_ids, unlock_flags]:
		var unique: Dictionary[StringName, bool] = {}
		for value in list:
			if unique.has(value):
				errors.append("%s: duplicate unlock %s" % [id, value])
			unique[value] = true

## Number of stages. Validated content has contiguous stages, so this is the
## highest stage + 1. Content that never set a stage has one stage.
func stage_count() -> int:
	var highest := -1
	for objective in objectives:
		if objective != null:
			highest = maxi(highest, objective.stage)
	return highest + 1

static func _allows_dependency(owner_scope: Scope, dependency_scope: Scope) -> bool:
	match owner_scope:
		Scope.PERSONAL:
			return true
		Scope.PARTY:
			return dependency_scope in [Scope.PARTY, Scope.WORLD]
		Scope.WORLD:
			return dependency_scope == Scope.WORLD
	return false
