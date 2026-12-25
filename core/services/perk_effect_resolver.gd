class_name PerkEffectResolver
extends RefCounted
## Turns validated perk ranks into their effects (P5), all at once:
## - stat modifiers per perk, under the source "perk:<perk_id>" (additive),
## - the skills the perks unlock,
## - the total stamina cost reduction per skill.
##
## apply_to_stats() swaps every perk source of a StatBlock inside one
## begin_update()/end_update(): a perk's source is replaced, a source whose perk
## is gone is removed, base values and shared definitions are never written.
## Calling it again with the same ranks changes nothing and emits no stat signal. Perks are never put in
## the timed effect list.

const SOURCE_PREFIX := "perk:"

class Effects:
	extends RefCounted
	## source -> [StatModifier]
	var stat_modifiers: Dictionary[StringName, Array] = {}
	var bow_aim := false
	var bow_damage := 0.0
	var bow_cost_reduction := 0.0
	var bow_impact := 0.0
	var spear_damage := 0.0
	var spear_cost_reduction := 0.0
	var spear_impact := 0.0
	var unlocked_skills: Dictionary[StringName, bool] = {}
	var cost_reductions: Dictionary[StringName, float] = {}

static func source_of(perk_id: StringName) -> StringName:
	return StringName(SOURCE_PREFIX + String(perk_id))

static func resolve(ranks: Dictionary, registry: Node) -> Effects:
	var effects := Effects.new()
	var ids: Array = ranks.keys()
	ids.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	for perk_id: StringName in ids:
		var rank := int(ranks[perk_id])
		var perk := registry.get_definition(perk_id) as PerkDefinition if registry != null else null
		if perk == null or rank <= 0:
			continue
		var source := source_of(perk_id)
		var modifiers: Array[StatModifier] = []
		for effect in perk.effects:
			if effect == null:
				continue
			match effect.kind:
				PerkEffect.Kind.BOW_AIM:
					effects.bow_aim = true
				PerkEffect.Kind.BOW_DAMAGE:
					effects.bow_damage += effect.amount_per_rank * rank
				PerkEffect.Kind.BOW_COST:
					effects.bow_cost_reduction += effect.amount_per_rank * rank
				PerkEffect.Kind.BOW_IMPACT:
					effects.bow_impact += effect.amount_per_rank * rank
				PerkEffect.Kind.SPEAR_DAMAGE:
					effects.spear_damage += effect.amount_per_rank * rank
				PerkEffect.Kind.SPEAR_COST:
					effects.spear_cost_reduction += effect.amount_per_rank * rank
				PerkEffect.Kind.SPEAR_IMPACT:
					effects.spear_impact += effect.amount_per_rank * rank
				PerkEffect.Kind.STAT_ADD:
					modifiers.append(StatModifier.new(source, effect.stat_id, effect.amount_per_rank * rank, 1.0))
				PerkEffect.Kind.UNLOCK_SKILL:
					effects.unlocked_skills[effect.skill_id] = true
				PerkEffect.Kind.SKILL_COST_REDUCTION:
					effects.cost_reductions[effect.skill_id] = float(effects.cost_reductions.get(effect.skill_id, 0.0)) + effect.amount_per_rank * rank
		if not modifiers.is_empty():
			effects.stat_modifiers[source] = modifiers
	return effects

static func apply_to_stats(stats: StatBlock, ranks: Dictionary, registry: Node) -> Effects:
	var effects := resolve(ranks, registry)
	if stats == null:
		return effects
	stats.begin_update()
	for source in stats.source_ids():
		if String(source).begins_with(SOURCE_PREFIX) and not effects.stat_modifiers.has(source):
			stats.remove_source(source)
	for source in effects.stat_modifiers:
		var modifiers: Array[StatModifier] = []
		modifiers.assign(effects.stat_modifiers[source])
		# An unchanged source is left alone: re-applying is silent.
		if not stats.source_matches(source, modifiers):
			stats.replace_source(source, modifiers)
	stats.end_update()
	return effects
