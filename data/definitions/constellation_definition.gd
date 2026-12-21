class_name ConstellationDefinition
extends ContentDefinition
## A constellation: its name, description and the map position of each star.
## The keys of star_positions are the single record of which perks belong here.
## Positions are normalized: (0, 0) is the top left of the map, (1, 1) the
## bottom right. Art (background, silhouette) lives outside the content scan.

@export var display_name: String = ""
@export_multiline var description: String = ""
@export var star_positions: Dictionary[StringName, Vector2] = {}

func perk_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	ids.assign(star_positions.keys())
	ids.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return ids

func validate_definition(registry: Node) -> PackedStringArray:
	var errors := super.validate_definition(registry)
	if display_name.strip_edges().is_empty() or description.strip_edges().is_empty():
		errors.append("%s: constellation needs a display name and description" % id)
	if star_positions.is_empty():
		errors.append("%s: constellation has no stars" % id)
	for perk_id in star_positions:
		if registry == null or not registry.get_definition(perk_id) is PerkDefinition:
			errors.append("%s: star %s is not a PerkDefinition" % [id, perk_id])
		var position: Vector2 = star_positions[perk_id]
		if not position.is_finite() or position.x < 0.0 or position.x > 1.0 or position.y < 0.0 or position.y > 1.0:
			errors.append("%s: star %s position %s is outside 0..1" % [id, perk_id, position])
	return errors
