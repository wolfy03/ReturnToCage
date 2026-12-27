class_name ExpeditionRoute
extends RefCounted

# The saved gate and unlock still identify the whole sewer expedition.
# Its first playable world rotates, and all peers share the same approach.
const ROADS: Array[StringName] = [&"roadside_1", &"roadside_2", &"roadside_3"]
const SEWER := &"sewer_region"
const DRAIN := &"roadside_drain"
const PASSAGE_MARKERS := {
	ForestRoute.WEST: ^"RegionPoints/WestPassage",
	ForestRoute.EAST: ^"RegionPoints/EastPassage",
	ForestRoute.FORK: ^"RegionPoints/ForkPassage",
	DRAIN: ^"RegionPoints/DrainPassage",
}

# Expand a saved expedition destination into its playable starting maps.
static func entrances(gate: StringName, region: StringName) -> Array[StringName]:
	if gate == &"sewer_gate" and region == SEWER:
		return ROADS
	return [region]

static func destination(region: StringName, passage: StringName) -> StringName:
	if passage == DRAIN:
		return SEWER if region in ROADS else &""
	return ForestRoute.destination(region, passage)

static func arrival(region: StringName, passage: StringName) -> StringName:
	return &"sewer_entrance" if passage == DRAIN else ForestRoute.arrival(region, passage)

static func sign_key(region: StringName) -> String:
	return "SIGN_ENTER_SEWER" if region == SEWER else ForestRoute.sign_key(region)

static func expedition_world(world_id: StringName) -> StringName:
	for road in ROADS:
		if world_id == PlayerWorldState.adventure_world_id(road):
			return PlayerWorldState.adventure_world_id(SEWER)
	return ForestRoute.expedition_world(world_id)
