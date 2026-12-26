class_name ForestRoute
extends RefCounted

# Keep the main road order stable for legacy death drops.
const REGIONS: Array[StringName] = [
	&"forest_region", &"forest_fern", &"forest_brook",
	&"forest_ridge", &"forest_orchard", &"mouse_village_region",
]
const SIDE_PATH: Array[StringName] = [
	&"forest_path_1", &"forest_path_2", &"forest_path_3", &"forest_treetop",
]
const ALL_REGIONS := REGIONS + SIDE_PATH
const FORK := &"forest_fork"
const EAST := &"forest_east"
const WEST := &"forest_west"

const PASSAGE_MARKERS := {
	WEST: ^"RegionPoints/WestPassage",
	EAST: ^"RegionPoints/EastPassage",
	FORK: ^"RegionPoints/ForkPassage",
}

static func legacy_region(x: float) -> StringName:
	const STARTS := [2400, 3800, 5200, 6600, 8000]
	return REGIONS[STARTS.bsearch(x, false)]

static func destination(region: StringName, passage: StringName) -> StringName:
	if passage == FORK and region == &"forest_orchard":
		return SIDE_PATH.front()
	if region == SIDE_PATH.front() and passage == WEST:
		return &"forest_orchard"
	var route := SIDE_PATH if region in SIDE_PATH else REGIONS
	var index := route.find(region)
	if index < 0:
		return &""
	if passage == EAST and index + 1 < route.size():
		return route[index + 1]
	if passage == WEST and index > 0:
		return route[index - 1]
	return &""

static func arrival(region: StringName, passage: StringName) -> StringName:
	if region == SIDE_PATH.front() and passage == WEST:
		return &"trail_fork"
	return &"trail_east" if passage == WEST else &"trail_west"

static func sign_key(region: StringName) -> String:
	if region in SIDE_PATH:
		return "REGION_%s_NAME" % region.to_upper()
	return "SIGN_MOUSE_VILLAGE" if region == REGIONS.back() else "SIGN_FOREST_%d" % (REGIONS.find(region) + 1)

# Each map has its own simulation, but the expedition lasts until settlement.
static func expedition_world(world_id: StringName) -> StringName:
	for region in ALL_REGIONS:
		if world_id == PlayerWorldState.adventure_world_id(region):
			return PlayerWorldState.adventure_world_id(REGIONS[0])
	return world_id
