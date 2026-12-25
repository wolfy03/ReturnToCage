class_name PerkEffect
extends Resource
## One effect of a perk, embedded in its PerkDefinition. Each kind has its own fields.
##
## - STAT_ADD: stat_id gains amount_per_rank × rank (additive, source "perk:<id>").
## - UNLOCK_SKILL: skill_id becomes usable from rank 1. amount_per_rank stays 0.
## - SKILL_COST_REDUCTION: skill_id costs amount_per_rank × rank less stamina.

enum Kind { STAT_ADD, UNLOCK_SKILL, SKILL_COST_REDUCTION, BOW_AIM, BOW_DAMAGE, BOW_COST, BOW_IMPACT, SPEAR_DAMAGE, SPEAR_COST, SPEAR_IMPACT }

## max_health is excluded for now: SessionSnapshot clamps saved health before
## personal progression (and so perks) is read. Allowing it needs that order
## changed first (docs/constellation_perk_system_instructions.md, section 1).
const EXCLUDED_STATS: Array[StringName] = [&"max_health"]

@export var kind: Kind = Kind.STAT_ADD
@export var stat_id: StringName
@export var skill_id: StringName
@export var amount_per_rank: float = 0.0

func validate(owner_id: StringName, registry: Node) -> PackedStringArray:
	var errors := PackedStringArray()
	if not is_finite(amount_per_rank):
		errors.append("%s: effect amount_per_rank must be finite" % owner_id)
		return errors
	match kind:
		Kind.BOW_AIM, Kind.BOW_DAMAGE, Kind.BOW_COST, Kind.BOW_IMPACT, \
		Kind.SPEAR_DAMAGE, Kind.SPEAR_COST, Kind.SPEAR_IMPACT:
			if not stat_id.is_empty() or not skill_id.is_empty():
				errors.append("%s: weapon effects take no stat or skill ID" % owner_id)
			if (kind == Kind.BOW_AIM and amount_per_rank != 0.0) or (kind != Kind.BOW_AIM and amount_per_rank <= 0.0):
				errors.append("%s: invalid weapon effect amount" % owner_id)
		Kind.STAT_ADD:
			if EXCLUDED_STATS.has(stat_id) or not (StatBlock.DEFAULT_BASE_VALUES.has(stat_id) or StatBlock.OPTIONAL_BASE_VALUES.has(stat_id)):
				errors.append("%s: STAT_ADD targets unknown or unsupported stat %s" % [owner_id, stat_id])
			if not skill_id.is_empty():
				errors.append("%s: STAT_ADD takes no skill_id" % owner_id)
			if amount_per_rank == 0.0:
				errors.append("%s: STAT_ADD amount_per_rank must not be 0" % owner_id)
		Kind.UNLOCK_SKILL:
			errors.append_array(_skill_errors(owner_id, registry))
			if amount_per_rank != 0.0:
				errors.append("%s: UNLOCK_SKILL takes no amount" % owner_id)
		Kind.SKILL_COST_REDUCTION:
			errors.append_array(_skill_errors(owner_id, registry))
			if amount_per_rank <= 0.0:
				errors.append("%s: SKILL_COST_REDUCTION amount_per_rank must be positive" % owner_id)
		_:
			errors.append("%s: unknown effect kind %d" % [owner_id, kind])
	return errors

func _skill_errors(owner_id: StringName, registry: Node) -> PackedStringArray:
	var errors := PackedStringArray()
	if not stat_id.is_empty():
		errors.append("%s: skill effects take no stat_id" % owner_id)
	if skill_id.is_empty() or registry == null or not registry.get_definition(skill_id) is SkillDefinition:
		errors.append("%s: effect skill_id %s is not a SkillDefinition" % [owner_id, skill_id])
	return errors
