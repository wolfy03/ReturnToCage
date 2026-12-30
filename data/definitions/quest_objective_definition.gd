class_name QuestObjectiveDefinition
extends Resource

## Gameplay event kinds. The integer values are stored in .tres files and carried
## inside GameplayEvent, so the list is append-only: never reorder or remove a
## value. 0-4 shipped with the first quest system; 5-11 were added for
## achievements (STEP 3). Quest objectives may use only QUEST_OBJECTIVE_TYPES.
enum ObjectiveType {
	COLLECT_ITEM,
	KILL_ENEMY,
	DISCOVER_POINT,
	UPGRADE_FACILITY,
	TALK_TO_NPC,
	CRAFT_ITEM,
	COMPLETE_ADVENTURE,
	COMPLETE_QUEST,
	DEFEAT_BOSS,
	PLAYER_DEATH,
	SURVIVE_DURATION,
	USE_ITEM,
	PIGEON_TRAFFIC_KILL,
}

## Largest amount a single event or a stored counter may carry (signed int32).
const MAX_AMOUNT := 0x7fffffff
const MAX_REQUIRED_AMOUNT := 9999
const MAX_STAGE := 99
## Event kinds a quest objective may use. COMPLETE_QUEST stays out so one quest
## completion can never advance another quest within the same dispatch.
const QUEST_OBJECTIVE_TYPES: Array[int] = [
	ObjectiveType.COLLECT_ITEM, ObjectiveType.KILL_ENEMY, ObjectiveType.DISCOVER_POINT,
	ObjectiveType.UPGRADE_FACILITY, ObjectiveType.TALK_TO_NPC,
]
## Kinds whose amount is always one fact (one completion, one death, ...).
const SINGLE_FACT_TYPES: Array[int] = [
	ObjectiveType.COMPLETE_ADVENTURE, ObjectiveType.COMPLETE_QUEST,
	ObjectiveType.DEFEAT_BOSS, ObjectiveType.PLAYER_DEATH, ObjectiveType.PIGEON_TRAFFIC_KILL,
]
## Kinds that are meaningless without a contributing player. COMPLETE_QUEST is
## absent because a shared quest can complete without a personal contributor.
const ACTOR_REQUIRED_TYPES: Array[int] = [
	ObjectiveType.COLLECT_ITEM, ObjectiveType.KILL_ENEMY, ObjectiveType.CRAFT_ITEM,
	ObjectiveType.COMPLETE_ADVENTURE, ObjectiveType.DEFEAT_BOSS, ObjectiveType.PLAYER_DEATH,
	ObjectiveType.SURVIVE_DURATION, ObjectiveType.USE_ITEM, ObjectiveType.PIGEON_TRAFFIC_KILL,
]
## Kinds whose target is a fixed statistic key, not a content ID.
const FIXED_TARGETS: Dictionary[int, StringName] = {
	ObjectiveType.PLAYER_DEATH: &"player_death",
	ObjectiveType.SURVIVE_DURATION: &"survive_seconds",
}

## Stable identifier inside its quest. Saves and network state key progress by
## it, so a shipped objective_id never changes even when the list is reordered.
@export var objective_id: StringName
@export var type: ObjectiveType = ObjectiveType.COLLECT_ITEM
@export var target_id: StringName
## Objectives of the same stage are an AND group. Stage n+1 opens only after
## every stage-n objective is met. Content that never sets it is all stage 0.
@export_range(0, 99, 1) var stage: int = 0
@export_range(1, 9999, 1) var required_amount: int = 1
@export var description: String = ""
## Suggested destinations for gathering, combat and discovery. Talk and
## facility goals derive theirs from the interaction target.
@export var map_region_ids: Array[StringName] = []
## One-time shared goals can credit actions before acceptance.
@export var credit_history := false

static func is_known_type(kind: int) -> bool:
	return kind >= ObjectiveType.COLLECT_ITEM and kind < ObjectiveType.size()

static func is_quest_objective_type(kind: int) -> bool:
	return QUEST_OBJECTIVE_TYPES.has(kind)

static func requires_actor(kind: int) -> bool:
	return ACTOR_REQUIRED_TYPES.has(kind)

static func max_event_amount(kind: int) -> int:
	return 1 if SINGLE_FACT_TYPES.has(kind) else MAX_AMOUNT

static func fixed_target(kind: int) -> StringName:
	return FIXED_TARGETS.get(kind, &"")

## Lowercase snake_case, not starting with a digit. Used for quest, achievement,
## objective, condition and flag identifiers authored for the quest systems.
static func is_valid_identifier(value: StringName) -> bool:
	var text := String(value)
	if text.is_empty() or text[0] in "0123456789":
		return false
	for character in text:
		if not character in "abcdefghijklmnopqrstuvwxyz0123456789_":
			return false
	return true

static func is_resident(id: StringName, registry: Node) -> bool:
	if id.is_empty():
		return false
	for definition in registry.all_definitions():
		if definition is GameStartDefinition:
			for resident in definition.residents:
				if resident != null and resident.resident_id == id:
					return true
	return false

static func is_usable_item(definition: ContentDefinition) -> bool:
	var item := definition as ItemDefinition
	if item == null or item is EquipmentDefinition:
		return false
	return item.is_consumable() or item.category == ItemDefinition.ItemCategory.RETURN_ITEM

static func is_crafted_item(id: StringName, registry: Node) -> bool:
	if not registry.get_definition(id) is ItemDefinition:
		return false
	for definition in registry.all_definitions():
		if definition is RecipeDefinition and definition.output_item_ids.has(id):
			return true
	return false

static func valid_target(kind: ObjectiveType, id: StringName, registry: Node) -> bool:
	if id.is_empty():
		return false
	match kind:
		ObjectiveType.COLLECT_ITEM:
			return registry.get_definition(id) is ItemDefinition
		ObjectiveType.PIGEON_TRAFFIC_KILL:
			return id in [&"pigeon_diver", &"pigeon_bruiser"] and registry.get_definition(id) is EnemyDefinition
		ObjectiveType.KILL_ENEMY:
			return registry.get_definition(id) is EnemyDefinition
		ObjectiveType.UPGRADE_FACILITY:
			return registry.get_definition(id) is FacilityDefinition
		ObjectiveType.DISCOVER_POINT:
			for definition in registry.all_definitions():
				if definition is RegionDefinition and definition.escape_point_ids.has(id):
					return true
		ObjectiveType.TALK_TO_NPC:
			return is_resident(id, registry)
		ObjectiveType.CRAFT_ITEM:
			return is_crafted_item(id, registry)
		ObjectiveType.COMPLETE_ADVENTURE:
			return registry.get_definition(id) is RegionDefinition
		ObjectiveType.COMPLETE_QUEST:
			return registry.get_definition(id) is QuestDefinition
		ObjectiveType.DEFEAT_BOSS:
			var enemy := registry.get_definition(id) as EnemyDefinition
			return enemy != null and enemy.is_boss
		ObjectiveType.PLAYER_DEATH, ObjectiveType.SURVIVE_DURATION:
			return id == fixed_target(kind)
		ObjectiveType.USE_ITEM:
			return is_usable_item(registry.get_definition(id))
	return false
