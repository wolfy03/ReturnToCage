class_name PerkDefinition
extends ContentDefinition
## One star of a constellation (static content). Its membership in a
## constellation is recorded only by ConstellationDefinition.star_positions.

@export var display_name: String = ""
@export_multiline var description: String = ""
@export var max_rank: int = 1
## Points for each rank, rank 1 first; one entry per rank.
@export var rank_costs: Array[int] = []
@export var prerequisites: Array[PerkPrerequisite] = []
@export var effects: Array[PerkEffect] = []

func cost_of_rank(rank: int) -> int:
	return rank_costs[rank - 1] if rank >= 1 and rank <= rank_costs.size() else 0

## Points spent to hold `rank`.
func cost_up_to(rank: int) -> int:
	var total := 0
	for index in clampi(rank, 0, rank_costs.size()):
		total += rank_costs[index]
	return total

func validate_definition(registry: Node) -> PackedStringArray:
	var errors := super.validate_definition(registry)
	if display_name.strip_edges().is_empty() or description.strip_edges().is_empty():
		errors.append("%s: perk needs a display name and description" % id)
	if max_rank < 1:
		errors.append("%s: max_rank must be at least 1" % id)
	if rank_costs.size() != max_rank:
		errors.append("%s: rank_costs has %d entries for max_rank %d" % [id, rank_costs.size(), max_rank])
	for cost in rank_costs:
		if cost <= 0:
			errors.append("%s: every rank must cost at least 1 point" % id)
			break
	var seen: Array[StringName] = []
	for prerequisite in prerequisites:
		if prerequisite == null:
			errors.append("%s: empty prerequisite" % id)
			continue
		if seen.has(prerequisite.perk_id):
			errors.append("%s: duplicate prerequisite %s" % [id, prerequisite.perk_id])
		seen.append(prerequisite.perk_id)
		errors.append_array(prerequisite.validate(id, registry))
	if effects.is_empty():
		errors.append("%s: perk needs at least one effect" % id)
	for effect in effects:
		if effect == null:
			errors.append("%s: empty effect" % id)
			continue
		errors.append_array(effect.validate(id, registry))
	return errors
