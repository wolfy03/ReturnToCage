class_name SkillDefinition
extends ContentDefinition

const FIREBALL_SLOT := 3
const HEAL_SLOT := 4
const SLOTS: Array[int] = [1, 2, FIREBALL_SLOT, HEAL_SLOT]
const SLOT_STATS := {1: &"move_speed", 2: &"defense"}

@export var display_name: String = ""
@export_multiline var description: String = ""
@export var slot: int = 0
@export var granted_by_default: bool = false
@export var stamina_cost: float = 0.0
@export var mana_cost: float = 0.0
@export var heal_amount: float = 0.0
@export var projectile_damage: float = 0.0
@export var projectile_speed: float = 0.0
@export var projectile_range: float = 0.0
@export var cooldown_seconds: float = 0.0
@export var effect_id: StringName

func is_spell() -> bool:
	return slot == FIREBALL_SLOT or slot == HEAL_SLOT

func validate_definition(registry: Node) -> PackedStringArray:
	var errors := super.validate_definition(registry)
	if display_name.strip_edges().is_empty() or description.strip_edges().is_empty():
		errors.append("%s: skill needs a display name and description" % id)
	if not is_finite(cooldown_seconds) or cooldown_seconds <= 0.0:
		errors.append("%s: cooldown_seconds must be finite and positive" % id)
	if slot != HEAL_SLOT and heal_amount != 0.0:
		errors.append("%s: only Heal may restore health" % id)
	if is_spell():
		if not effect_id.is_empty() or stamina_cost != 0.0:
			errors.append("%s: spells cannot apply a stat buff or spend stamina" % id)
		var fields := [&"mana_cost"]
		if slot == HEAL_SLOT:
			fields.append(&"heal_amount")
			if projectile_damage != 0.0 or projectile_speed != 0.0 or projectile_range != 0.0:
				errors.append("%s: Heal cannot launch a projectile" % id)
		else:
			fields.append_array([&"projectile_damage", &"projectile_speed", &"projectile_range"])
		for field in fields:
			var value: float = get(field)
			if not is_finite(value) or value <= 0.0:
				errors.append("%s: %s must be finite and positive" % [id, field])
		return errors
	if not is_finite(stamina_cost) or stamina_cost <= 0.0:
		errors.append("%s: stamina_cost must be finite and positive" % id)
	if mana_cost != 0.0:
		errors.append("%s: buff skills cannot spend mana" % id)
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
