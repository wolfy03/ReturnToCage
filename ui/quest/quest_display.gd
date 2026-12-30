class_name QuestDisplay
extends RefCounted
## Presentation formatting shared by journals, dialogue, and tracker. Every
## caption here is in the current language; the tables hold translation keys.

## Indexed by QuestDefinition.Scope.
const SCOPE := ["QUEST_SCOPE_PERSONAL", "QUEST_SCOPE_PARTY", "QUEST_SCOPE_WORLD"]
## Same scopes, as "<scope> quest" captions.
const SCOPE_QUEST := ["QUEST_SCOPE_PERSONAL_QUEST", "QUEST_SCOPE_PARTY_QUEST", "QUEST_SCOPE_WORLD_QUEST"]
const QUEST_STATUS := {
	&"LOCKED": "QUEST_STATUS_LOCKED", &"AVAILABLE": "QUEST_STATUS_AVAILABLE", &"IN_PROGRESS": "QUEST_STATUS_IN_PROGRESS",
	&"REPORT_REQUIRED": "QUEST_STATUS_REPORT_REQUIRED", &"REWARD_AVAILABLE": "QUEST_STATUS_REWARD_AVAILABLE",
	&"REWARD_CLAIMED": "QUEST_STATUS_REWARD_CLAIMED", &"REPEATABLE_AVAILABLE": "QUEST_STATUS_REPEATABLE_AVAILABLE",
	&"PROTECTED_HISTORY": "QUEST_STATUS_PROTECTED_HISTORY",
}
## Indexed by QuestObjectiveDefinition.ObjectiveType.
const EVENT_LABELS := [
	"QUEST_GOAL_COLLECT", "QUEST_GOAL_DEFEAT", "QUEST_GOAL_DISCOVER_ESCAPE", "QUEST_GOAL_UPGRADE",
	"QUEST_GOAL_TALK", "QUEST_GOAL_CRAFT", "QUEST_GOAL_COMPLETE_EXPEDITION", "QUEST_GOAL_COMPLETE_QUEST",
	"QUEST_GOAL_DEFEAT_BOSS", "QUEST_GOAL_DEATHS", "QUEST_GOAL_SURVIVE", "QUEST_GOAL_USE",
	"QUEST_GOAL_PIGEON_TRAFFIC_KILL",
]

static func scope_text(scope: int) -> String:
	return LocalizationManager.text(SCOPE[scope])

static func scope_quest_text(scope: int) -> String:
	return LocalizationManager.text(SCOPE_QUEST[scope])

static func status_text(status: StringName) -> String:
	return LocalizationManager.text(QUEST_STATUS[status])

## Player statistics that never name a target.
const UNTARGETED := [QuestObjectiveDefinition.ObjectiveType.PLAYER_DEATH,
	QuestObjectiveDefinition.ObjectiveType.SURVIVE_DURATION]

static func name_for(id: StringName) -> String:
	if id.is_empty():
		return ""
	var definition := ContentRegistry.get_definition(id)
	if definition is QuestDefinition or definition is AchievementDefinition:
		return ContentText.display_name(definition)
	if definition is RecipeDefinition and not definition.output_item_ids.is_empty():
		return name_for(definition.output_item_ids[0])
	if definition is ItemDefinition or definition is EnemyDefinition or definition is FacilityDefinition \
			or definition is RegionDefinition or definition is SettlementExitDefinition:
		var display := ContentText.display_name(definition)
		if not display.is_empty():
			return display
	# Residents are not content definitions.
	return ContentText.npc_name(id)

static func rewards(ids: Array[StringName], quantities: Array[int], personal: bool) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for index in mini(ids.size(), quantities.size()):
		if quantities[index] <= 0:
			continue
		var item := ContentRegistry.get_item(ids[index])
		rows.append({"item_id": ids[index],
			"title": ContentText.display_name(item) if item else LocalizationManager.text("QUEST_REWARD_UNAVAILABLE_ITEM"),
			"icon": item.icon if item else null, "description": ContentText.description(item) if item else "",
			"quantity": quantities[index],
			"destination": LocalizationManager.text("QUEST_REWARD_PERSONAL_BAG" if personal else "QUEST_REWARD_SHARED_STORAGE")})
	return rows

static func unlocks(definition: QuestDefinition) -> PackedStringArray:
	var names := PackedStringArray()
	for id in definition.unlock_region_ids:
		if id in GameSession.progression.unlocked_regions:
			continue
		names.append(LocalizationManager.text("QUEST_UNLOCK_REGION", {"name": name_for(id)}))
	for id in definition.unlock_exit_ids:
		if id in GameSession.progression.unlocked_exits:
			continue
		names.append(LocalizationManager.text("QUEST_UNLOCK_EXIT", {"name": name_for(id)}))
	for flag in definition.unlock_flags:
		var key: String = QuestDefinition.CAMP_UNLOCKS.get(flag, "QUEST_UNLOCK_SHARED_PROGRESSION")
		var caption := LocalizationManager.text(key)
		if not names.has(caption):
			names.append(caption)
	return names

static func goal(row: Dictionary) -> String:
	var description: String = row.get("description", "")
	if not description.is_empty():
		return description
	var label := LocalizationManager.text(EVENT_LABELS[row.type])
	var target: String = row.get("target_display_name", name_for(row.get("target_id", &"")))
	if not target.is_empty() and row.type not in UNTARGETED:
		return LocalizationManager.text("QUEST_GOAL_WITH_TARGET", {"goal": label, "target": target})
	return label

static func amount(value: int, kind: int) -> String:
	if kind != QuestObjectiveDefinition.ObjectiveType.SURVIVE_DURATION:
		return str(value)
	var minutes := "%02d" % (floori(value / 60.0) % 60)
	var seconds := "%02d" % (value % 60)
	if value >= 3600:
		return LocalizationManager.text("QUEST_DURATION_HMS", {"hours": floori(value / 3600.0), "minutes": minutes, "seconds": seconds})
	if value >= 60:
		return LocalizationManager.text("QUEST_DURATION_MS", {"minutes": floori(value / 60.0), "seconds": seconds})
	return LocalizationManager.text("QUEST_DURATION_S", {"seconds": value})

static func progress(row: Dictionary, required: int) -> String:
	return "%s / %s" % [amount(mini(row.progress, required), row.type), amount(required, row.type)]
