class_name PerkPrerequisite
extends Resource
## One prerequisite of a perk: another perk at least at a given rank. Embedded in
## its PerkDefinition. The constellation map draws its lines from these same
## records, so the rule and the picture can never disagree.

@export var perk_id: StringName
@export var min_rank: int = 1

func validate(owner_id: StringName, registry: Node) -> PackedStringArray:
	var errors := PackedStringArray()
	if perk_id.is_empty():
		errors.append("%s: prerequisite needs a perk_id" % owner_id)
		return errors
	if perk_id == owner_id:
		errors.append("%s: a perk cannot require itself" % owner_id)
		return errors
	var target := registry.get_definition(perk_id) as PerkDefinition if registry != null else null
	if target == null:
		errors.append("%s: prerequisite %s is not a PerkDefinition" % [owner_id, perk_id])
		return errors
	if min_rank < 1 or min_rank > target.max_rank:
		errors.append("%s: prerequisite %s min_rank %d is outside 1..%d" % [owner_id, perk_id, min_rank, target.max_rank])
	return errors
