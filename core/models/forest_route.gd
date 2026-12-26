class_name ForestRoute
extends RefCounted

const REGIONS: Array[StringName] = [
	&"forest_region", &"forest_fern", &"forest_brook",
	&"forest_ridge", &"forest_orchard", &"mouse_village_region",
]
const EAST := &"forest_east"
const WEST := &"forest_west"

static func legacy_region(x: float) -> StringName:
	const STARTS := [2400, 3800, 5200, 6600, 8000]
	return REGIONS[STARTS.bsearch(x, false)]

static func destination(region: StringName, passage: StringName) -> StringName:
	var index := REGIONS.find(region)
	if index < 0:
		return &""
	if passage == EAST and index + 1 < REGIONS.size():
		return REGIONS[index + 1]
	if passage == WEST and index > 0:
		return REGIONS[index - 1]
	return &""

static func arrival(passage: StringName) -> StringName:
	return &"trail_west" if passage == EAST else &"trail_east"

static func sign_key(region: StringName) -> String:
	return "SIGN_MOUSE_VILLAGE" if region == REGIONS.back() else "SIGN_FOREST_%d" % (REGIONS.find(region) + 1)

# Each map has its own simulation, but the expedition lasts until settlement.
static func expedition_world(world_id: StringName) -> StringName:
	for region in REGIONS:
		if world_id == PlayerWorldState.adventure_world_id(region):
			return PlayerWorldState.adventure_world_id(REGIONS[0])
	return world_id
