class_name AchievementConditionDefinition
extends Resource

## STAT_THRESHOLD: the owner's accumulated total for (event_type, target) reaches
## threshold. EVENT_OCCURRED: at least one approved event of (event_type, target)
## happened; remembered as a normalized fact, so threshold is always 1.
## Integer values are stored in .tres files. Append only.
enum Kind { STAT_THRESHOLD, EVENT_OCCURRED }

## Unique inside its achievement. Saved progress refers to it.
@export var condition_id: StringName
@export var kind: Kind = Kind.STAT_THRESHOLD
@export var event_type: QuestObjectiveDefinition.ObjectiveType = QuestObjectiveDefinition.ObjectiveType.COLLECT_ITEM
## The content ID (or fixed statistic key) the condition counts. Must be empty
## exactly when all_targets is true: an empty target never means "any" by accident.
@export var target_id: StringName
## Count every target of event_type (all items, all enemies, ...).
@export var all_targets: bool = false
@export_range(1, 2147483647, 1) var threshold: int = 1

func validate_condition(owner_id: StringName, registry: Node) -> PackedStringArray:
	var errors := PackedStringArray()
	var label := "%s/%s" % [owner_id, condition_id]
	if condition_id.is_empty():
		errors.append("%s: achievement condition has an empty condition_id" % owner_id)
	elif not QuestObjectiveDefinition.is_valid_identifier(condition_id):
		errors.append("%s: condition_id must be lowercase snake_case" % label)
	if kind < Kind.STAT_THRESHOLD or kind > Kind.EVENT_OCCURRED:
		errors.append("%s: invalid achievement condition kind" % label)
	if not QuestObjectiveDefinition.is_known_type(event_type):
		errors.append("%s: invalid achievement event type %d" % [label, event_type])
		return errors
	var fixed := QuestObjectiveDefinition.fixed_target(event_type)
	if all_targets:
		if not target_id.is_empty():
			errors.append("%s: all_targets condition must leave target_id empty" % label)
		if not fixed.is_empty():
			errors.append("%s: %s has a single fixed target; use target_id %s" % [
				label, QuestObjectiveDefinition.ObjectiveType.keys()[event_type], fixed])
	elif target_id.is_empty():
		errors.append("%s: condition needs target_id or all_targets" % label)
	elif not QuestObjectiveDefinition.valid_target(event_type, target_id, registry):
		errors.append("%s: condition target %s is not valid for %s" % [
			label, target_id, QuestObjectiveDefinition.ObjectiveType.keys()[event_type]])
	if kind == Kind.EVENT_OCCURRED and threshold != 1:
		errors.append("%s: EVENT_OCCURRED condition threshold must be 1" % label)
	if threshold < 1 or threshold > QuestObjectiveDefinition.MAX_AMOUNT:
		errors.append("%s: condition threshold out of range" % label)
	return errors

## The statistic / fact key this condition reads: (event_type, target or ALL).
func stat_key() -> StringName:
	return AchievementConditionDefinition.make_key(event_type, &"" if all_targets else target_id)

## Normalized key shared by conditions, statistics and remembered facts. An empty
## target is the explicit all-targets bucket, written "*" so it cannot collide.
static func make_key(type: int, target: StringName) -> StringName:
	return StringName("%d:%s" % [type, "*" if target.is_empty() else String(target)])
