class_name AchievementDefinition
extends ContentDefinition

## Static grouping for a journal. It never decides who owns an event.
## Integer values are stored in .tres files. Append only.
enum Category { EXPLORATION, COMBAT, COLLECTION, SURVIVAL, SETTLEMENT, QUEST, SPECIAL }

@export var title: String = ""
@export_multiline var description: String = ""
@export var category: Category = Category.SPECIAL
## Display policy only. Evaluation is identical; a journal hides the title,
## description and conditions of a hidden achievement until it is unlocked.
## Installed Resources are readable by any client, so this is not secrecy.
@export var hidden: bool = false
## All conditions must hold (AND).
@export var conditions: Array[AchievementConditionDefinition] = []
## Optional. Empty arrays mean no reward. Claimed by hand into the owner's bag.
@export var reward_item_ids: Array[StringName] = []
@export var reward_amounts: Array[int] = []

func validate_definition(registry: Node) -> PackedStringArray:
	var errors := super.validate_definition(registry)
	if not id.is_empty() and not QuestObjectiveDefinition.is_valid_identifier(id):
		errors.append("%s: achievement id must be lowercase snake_case" % id)
	if title.strip_edges().is_empty():
		errors.append("%s: achievement needs a title" % id)
	if category < Category.EXPLORATION or category > Category.SPECIAL:
		errors.append("%s: invalid achievement category" % id)
	if conditions.is_empty():
		errors.append("%s: achievement has no conditions" % id)
	var seen: Dictionary[StringName, bool] = {}
	for condition in conditions:
		if condition == null:
			errors.append("%s: null achievement condition" % id)
			continue
		errors.append_array(condition.validate_condition(id, registry))
		if seen.has(condition.condition_id):
			errors.append("%s: duplicate condition_id %s" % [id, condition.condition_id])
		seen[condition.condition_id] = true
	errors.append_array(validate_reward(registry))
	return errors

func validate_reward(registry: Node) -> PackedStringArray:
	var errors := PackedStringArray()
	if reward_item_ids.size() != reward_amounts.size():
		errors.append("%s: achievement reward arrays differ" % id)
	for item_id in reward_item_ids:
		if not registry.get_definition(item_id) is ItemDefinition:
			errors.append("%s: missing reward item %s" % [id, item_id])
	# New content: unlike legacy quest rewards a zero amount is an authoring mistake.
	for amount in reward_amounts:
		if amount < 1 or amount > QuestObjectiveDefinition.MAX_REQUIRED_AMOUNT:
			errors.append("%s: achievement reward amount must be 1..%d" % [id, QuestObjectiveDefinition.MAX_REQUIRED_AMOUNT])
	return errors

func has_reward() -> bool:
	return not reward_item_ids.is_empty()
