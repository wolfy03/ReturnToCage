class_name PerkSaveCodec
extends RefCounted
## Save v8 form of one player's perk ranks (P4):
## players[id].personal_progression.perks.
##
##   [{"perk_id": "perk_first_breath", "rank": 1}]
##
## Written in perk ID order; a rank of 0 is never written. Derived values —
## stats, point totals and balance, unlocked skills, map position, the runtime
## revision — are not saved. read() is strict and runs after the player's
## achievements were read, because the spent points are checked against the
## budget those achievements give. Any error rejects the whole candidate.
##
## Removing a perk ID or changing costs or prerequisites later needs an explicit
## conversion with a refund rule; this reader never silently repairs a record.

const KEYS: Array[String] = ["perk_id", "rank"]
const FIELD := "perks"

static func to_save(state: PerkState) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if state == null:
		return result
	for perk_id in state.perk_ids():
		result.append({"perk_id": String(perk_id), "rank": state.rank(perk_id)})
	return result

## Returns [ranks: Dictionary[StringName, int] or null, error].
static func read(raw: Variant, achievements: AchievementState, registry: Node, label: String) -> Array:
	if not raw is Array:
		return [null, "Invalid Save v8 perks: %s" % label]
	var ranks: Dictionary[StringName, int] = {}
	for entry in raw:
		if not entry is Dictionary:
			return [null, "Invalid Save v8 perk record: %s" % label]
		var record: Dictionary = entry
		for key in record:
			if not key is String or not KEYS.has(key):
				return [null, "Unknown field in Save v8 perk: %s" % label]
		for key in KEYS:
			if not record.has(key):
				return [null, "Missing field in Save v8 perk: %s.%s" % [label, key]]
		if not record.perk_id is String or String(record.perk_id).is_empty():
			return [null, "Invalid Save v8 perk ID: %s" % label]
		var perk_id := StringName(record.perk_id)
		var perk_label := "%s/%s" % [label, perk_id]
		if ranks.has(perk_id):
			return [null, "Duplicate Save v8 perk: %s" % perk_label]
		var perk := registry.get_definition(perk_id) as PerkDefinition if registry != null else null
		if perk == null:
			return [null, "Unknown perk in Save v8: %s" % perk_label]
		if not SaveData.is_integer(record.rank):
			return [null, "Invalid Save v8 perk rank: %s" % perk_label]
		var rank := int(record.rank)
		if rank < 1 or rank > perk.max_rank:
			return [null, "Save v8 perk rank out of range: %s" % perk_label]
		ranks[perk_id] = rank
	var spent := 0
	for perk_id in ranks:
		var perk := registry.get_definition(perk_id) as PerkDefinition
		for prerequisite in perk.prerequisites:
			if int(ranks.get(prerequisite.perk_id, 0)) < prerequisite.min_rank:
				return [null, "Save v8 perk misses its prerequisite: %s/%s needs %s %d" % [label, perk_id, prerequisite.perk_id, prerequisite.min_rank]]
		spent += perk.cost_up_to(ranks[perk_id])
	var total := PerkPointPolicy.total(achievements)
	if spent > total:
		return [null, "Save v8 perks spend %d of %d points: %s" % [spent, total, label]]
	return [ranks, ""]
