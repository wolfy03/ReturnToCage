class_name QuestDisplay
extends RefCounted
## Presentation formatting shared by journals, dialogue, and tracker.

const SCOPE := ["Personal", "Party", "World"]
const QUEST_STATUS := {
	&"LOCKED": "Locked", &"AVAILABLE": "Available", &"IN_PROGRESS": "In progress",
	&"REPORT_REQUIRED": "Report to a resident", &"REWARD_AVAILABLE": "Reward ready",
	&"REWARD_CLAIMED": "Reward claimed", &"REPEATABLE_AVAILABLE": "Available again",
	&"PROTECTED_HISTORY": "Protected history",
}
const EVENT_LABELS := [
	"Collect", "Defeat", "Discover an escape point", "Upgrade", "Talk to", "Craft",
	"Complete an expedition", "Complete quest", "Defeat boss", "Deaths", "Survive", "Use",
]

## Player statistics that never name a target.
const UNTARGETED := [QuestObjectiveDefinition.ObjectiveType.PLAYER_DEATH,
	QuestObjectiveDefinition.ObjectiveType.SURVIVE_DURATION]

static func name_for(id: StringName) -> String:
	if id.is_empty():
		return ""
	var definition := ContentRegistry.get_definition(id)
	if definition is QuestDefinition or definition is AchievementDefinition:
		return definition.title
	if definition is RecipeDefinition and not definition.output_item_ids.is_empty():
		return name_for(definition.output_item_ids[0])
	if definition is ItemDefinition or definition is EnemyDefinition or definition is FacilityDefinition \
			or definition is RegionDefinition or definition is SettlementExitDefinition:
		var display: Variant = definition.get("display_name")
		if display is String and not display.is_empty():
			return display
	return String(id).capitalize()

static func rewards(ids: Array[StringName], quantities: Array[int], personal: bool) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for index in mini(ids.size(), quantities.size()):
		if quantities[index] <= 0:
			continue
		var item := ContentRegistry.get_item(ids[index])
		rows.append({"item_id": ids[index], "title": item.display_name if item else "Unavailable item",
			"icon": item.icon if item else null, "description": item.description if item else "",
			"quantity": quantities[index], "destination": "Personal bag" if personal else "Shared storage"})
	return rows

static func unlocks(definition: QuestDefinition) -> PackedStringArray:
	var names := PackedStringArray()
	for id in definition.unlock_region_ids:
		names.append("Region · %s" % name_for(id))
	for id in definition.unlock_exit_ids:
		names.append("Exit · %s" % name_for(id))
	if not definition.unlock_flags.is_empty():
		names.append("New shared progression")
	return names

static func goal(row: Dictionary) -> String:
	var description: String = row.get("description", "")
	if not description.is_empty():
		return description
	var label := String(EVENT_LABELS[row.type])
	var target: String = row.get("target_display_name", name_for(row.get("target_id", &"")))
	if not target.is_empty() and row.type not in UNTARGETED:
		label += " · " + target
	return label

static func amount(value: int, kind: int) -> String:
	if kind != QuestObjectiveDefinition.ObjectiveType.SURVIVE_DURATION:
		return str(value)
	if value >= 3600:
		return "%dh %02dm %02ds" % [floori(value / 3600.0), floori(value / 60.0) % 60, value % 60]
	if value >= 60:
		return "%dm %02ds" % [floori(value / 60.0), value % 60]
	return "%ds" % value

static func progress(row: Dictionary, required: int) -> String:
	return "%s / %s" % [amount(mini(row.progress, required), row.type), amount(required, row.type)]
