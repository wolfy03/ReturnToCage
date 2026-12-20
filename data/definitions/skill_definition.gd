class_name SkillDefinition
extends ContentDefinition

const SLOT_STATS := {1: &"move_speed", 2: &"defense"}

@export var display_name: String = ""
@export_multiline var description: String = ""
@export var slot: int = 0
@export var granted_by_default: bool = false
@export var stamina_cost: float = 0.0
@export var cooldown_seconds: float = 0.0
@export var effect_id: StringName

func validate_definition(registry: Node) -> PackedStringArray:
	var errors := super.validate_definition(registry)
	if display_name.strip_edges().is_empty() or description.strip_edges().is_empty():
		errors.append("%s: skill needs a display name and description" % id)
	if not is_finite(stamina_cost) or stamina_cost <= 0.0:
		errors.append("%s: stamina_cost must be finite and positive" % id)
	if not is_finite(cooldown_seconds) or cooldown_seconds <= 0.0:
		errors.append("%s: cooldown_seconds must be finite and positive" % id)
	var effect := registry.get_definition(effect_id) as EffectDefinition
	if effect == null:
		errors.append("%s: missing or invalid EffectDefinition %s" % [id, effect_id])
		return errors
	if effect.kind != EffectDefinition.EffectKind.STAT_MODIFIER or effect.operation != EffectDefinition.Operation.ADD \
			or effect.stack_policy != EffectDefinition.StackPolicy.REFRESH:
		errors.append("%s: %s must use STAT_MODIFIER / ADD / REFRESH" % [id, effect_id])
	if SLOT_STATS.has(slot) and effect.target_stat != SLOT_STATS[slot]:
		errors.append("%s: %s must target %s" % [id, effect_id, SLOT_STATS[slot]])
	if not is_finite(effect.duration_seconds) or effect.duration_seconds <= 0.0 or effect.duration_seconds > cooldown_seconds:
		errors.append("%s: %s duration_seconds must be finite, positive and at most cooldown_seconds" % [id, effect_id])
	return errors
