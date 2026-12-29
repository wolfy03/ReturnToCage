class_name ContentText
extends RefCounted
## Player-facing text of static content, translated by a fixed key convention.
##
## Content definitions keep their authored English text (the editors and
## validation read it), and the translation key is derived from the content
## type and stable id: `ITEM_BERRY_NAME`, `QUEST_SEWER_SUPPLIES_DESC`,
## `QUEST_SEWER_SUPPLIES_OBJ_COLLECT_RUSTY_SCRAP`. The translation key is never
## the id itself, and nothing here reaches gameplay: ids, Saves and payloads are
## unchanged. validate_localization checks that every displayed field has its
## key and that the English column matches the authored text.
##
## Renaming a content id renames its keys; update translations.csv with it.

## Field suffixes per displayed content type, most specific class first.
const FIELDS := {
	&"display_name": "NAME",
	&"title": "TITLE",
	&"description": "DESC",
	&"prompt": "PROMPT",
	&"recommended_gear": "GEAR",
}

## [prefix, displayed fields] for a definition, or [] when its type is not
## shown to players.
static func schema(definition: ContentDefinition) -> Array:
	if definition is ItemDefinition:
		return ["ITEM", [&"display_name", &"description"]]
	if definition is QuestDefinition:
		return ["QUEST", [&"title", &"description"]]
	if definition is AchievementDefinition:
		return ["ACHIEVEMENT", [&"title", &"description"]]
	if definition is EnemyDefinition:
		return ["ENEMY", [&"display_name"]]
	if definition is FacilityDefinition:
		return ["FACILITY", [&"display_name", &"description"]]
	if definition is RegionDefinition:
		return ["REGION", [&"display_name", &"description", &"recommended_gear"]]
	if definition is SettlementExitDefinition:
		return ["EXIT", [&"display_name", &"prompt"]]
	if definition is EffectDefinition:
		return ["EFFECT", [&"display_name", &"description"]]
	if definition is SkillDefinition:
		return ["SKILL", [&"display_name", &"description"]]
	if definition is PerkDefinition:
		return ["PERK", [&"display_name", &"description"]]
	if definition is ConstellationDefinition:
		return ["CONSTELLATION", [&"display_name", &"description"]]
	if definition is DifficultyDefinition:
		return ["DIFFICULTY", [&"display_name"]]
	return []

static func key(definition: ContentDefinition, field: StringName) -> String:
	var shape := schema(definition)
	if shape.is_empty() or not FIELDS.has(field):
		return ""
	return "%s_%s_%s" % [shape[0], String(definition.id).to_upper(), FIELDS[field]]

## The field in the current language; the authored text when no key exists.
static func field(definition: ContentDefinition, field_name: StringName) -> String:
	if definition == null:
		return ""
	var authored := String(definition.get(field_name)) if field_name in definition else ""
	var translation_key := key(definition, field_name)
	if translation_key.is_empty() or authored.is_empty():
		return authored
	var translated := String(TranslationServer.translate(translation_key))
	return translated if translated != translation_key else authored

## Name or title, whichever the type has.
static func display_name(definition: ContentDefinition) -> String:
	if definition == null:
		return ""
	return field(definition, &"title" if &"title" in definition else &"display_name")

static func description(definition: ContentDefinition) -> String:
	return field(definition, &"description")

## Optional story entries replace the assignment once the clue is found.
static func quest_description(quest: QuestDefinition, completed: bool, reported: bool) -> String:
	if completed:
		match quest.id:
			&"lost_hamster":
				return LocalizationManager.text("QUEST_LOST_HAMSTER_DONE")
			&"sewer_route_survey":
				return LocalizationManager.text("QUEST_SEWER_ROUTE_SURVEY_DONE")
			&"forest_pathfinder":
				return LocalizationManager.text("QUEST_FOREST_PATHFINDER_DONE")
			&"moving_label":
				return LocalizationManager.text("QUEST_MOVING_LABEL_REPORTED" if reported else "QUEST_MOVING_LABEL_DONE")
	return description(quest)

static func objective_key(quest: QuestDefinition, objective: QuestObjectiveDefinition) -> String:
	return "QUEST_%s_OBJ_%s" % [String(quest.id).to_upper(), String(objective.objective_id).to_upper()]

static func objective(quest: QuestDefinition, objective_definition: QuestObjectiveDefinition) -> String:
	if quest == null or objective_definition == null or objective_definition.description.is_empty():
		return objective_definition.description if objective_definition != null else ""
	var translation_key := objective_key(quest, objective_definition)
	var translated := String(TranslationServer.translate(translation_key))
	return translated if translated != translation_key else objective_definition.description

## The display name of any content id; a resident's name for other ids.
static func name_of(id: StringName) -> String:
	var definition := ContentRegistry.get_definition(id) if not id.is_empty() else null
	if definition != null:
		var display := display_name(definition)
		if not display.is_empty():
			return display
	return npc_name(id)

## Residents are not content definitions; their names are keyed by NPC id.
static func npc_key(npc_id: StringName) -> String:
	return "NPC_%s_NAME" % String(npc_id).to_upper()

static func npc_name(npc_id: StringName) -> String:
	if npc_id.is_empty():
		return ""
	var translation_key := npc_key(npc_id)
	var translated := String(TranslationServer.translate(translation_key))
	return translated if translated != translation_key else String(npc_id).capitalize()

## Every key a definition needs, mapped to its authored English text.
static func expected_keys(definition: ContentDefinition) -> Dictionary:
	var keys := {}
	var shape := schema(definition)
	if shape.is_empty():
		return keys
	for field_name: StringName in shape[1]:
		var authored := String(definition.get(field_name))
		if not authored.is_empty():
			keys[key(definition, field_name)] = authored
	if definition is QuestDefinition:
		for objective_definition: QuestObjectiveDefinition in definition.objectives:
			if objective_definition != null and not objective_definition.description.is_empty():
				keys[objective_key(definition, objective_definition)] = objective_definition.description
	return keys
