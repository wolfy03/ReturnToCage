class_name ExpeditionRoute
extends RefCounted

# The saved gate and unlock still identify the whole sewer expedition.
# Enter at the crossing, then follow the same ordered route in either direction.
const ROADS: Array[StringName] = [&"roadside_1", &"roadside_2", &"roadside_3"]
const SEWER := &"sewer_region"
const EAST := &"roadside_east"
const WEST := &"roadside_west"
const DRAIN := &"roadside_drain"
const PASSAGE_MARKERS := {
	ForestRoute.WEST: ^"RegionPoints/WestPassage",
	ForestRoute.EAST: ^"RegionPoints/EastPassage",
	ForestRoute.FORK: ^"RegionPoints/ForkPassage",
	EAST: ^"RegionPoints/EastPassage",
	WEST: ^"RegionPoints/WestPassage",
	DRAIN: ^"RegionPoints/DrainPassage",
}

static func entrance(gate: StringName, region: StringName) -> StringName:
	return ROADS[0] if gate == &"sewer_gate" and region == SEWER else region

static func forward_passage(region: StringName) -> StringName:
	return DRAIN if region == ROADS.back() else EAST

static func destination(region: StringName, passage: StringName) -> StringName:
	if region == SEWER and passage == WEST:
		return ROADS.back()
	var index := ROADS.find(region)
	if index < 0:
		return ForestRoute.destination(region, passage)
	if passage == WEST and index > 0:
		return ROADS[index - 1]
	if passage == EAST and index + 1 < ROADS.size():
		return ROADS[index + 1]
	if passage == DRAIN and region == ROADS.back():
		return SEWER
	return &""

static func arrival(region: StringName, passage: StringName) -> StringName:
	if passage == DRAIN:
		return &"sewer_entrance"
	if passage == WEST:
		return &"trail_east"
	if passage == EAST:
		return &"trail_west"
	return ForestRoute.arrival(region, passage)

static func sign_key(region: StringName) -> String:
	if region in ROADS:
		return "REGION_%s_NAME" % region.to_upper()
	return "SIGN_ENTER_SEWER" if region == SEWER else ForestRoute.sign_key(region)

static func expedition_world(world_id: StringName) -> StringName:
	for road in ROADS:
		if world_id == PlayerWorldState.adventure_world_id(road):
			return PlayerWorldState.adventure_world_id(SEWER)
	return ForestRoute.expedition_world(world_id)
