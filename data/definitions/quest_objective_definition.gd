class_name QuestObjectiveDefinition
extends Resource

enum ObjectiveType { COLLECT_ITEM, KILL_ENEMY, DISCOVER_POINT, UPGRADE_FACILITY, TALK_TO_NPC }

@export var type: ObjectiveType = ObjectiveType.COLLECT_ITEM
@export var target_id: StringName
@export_range(1, 9999, 1) var required_amount: int = 1
@export var description: String = ""

static func valid_target(kind: ObjectiveType, id: StringName, registry: Node) -> bool:
	match kind:
		ObjectiveType.COLLECT_ITEM:
			return registry.get_definition(id) is ItemDefinition
		ObjectiveType.KILL_ENEMY:
			return registry.get_definition(id) is EnemyDefinition
		ObjectiveType.UPGRADE_FACILITY:
			return registry.get_definition(id) is FacilityDefinition
		ObjectiveType.DISCOVER_POINT:
			for definition in registry.all_definitions():
				if definition is RegionDefinition and definition.escape_point_ids.has(id):
					return true
		ObjectiveType.TALK_TO_NPC:
			for definition in registry.all_definitions():
				if definition is GameStartDefinition:
					for resident in definition.residents:
						if resident != null and resident.resident_id == id:
							return true
	return false
