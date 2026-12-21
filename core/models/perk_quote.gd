class_name PerkQuote
extends RefCounted
## The answer to "can this player buy the next rank of this perk?" (P3). A pure
## reading: PerkService.quote() builds one without changing anything, and
## try_rank_up() returns one describing what it did.

enum Code {
	OK,
	UNKNOWN_PERK,
	MAX_RANK,
	PREREQUISITE,
	NO_POINTS,
	## The request was made against another rank or revision than the current one.
	STALE_RANK,
	STALE_REVISION,
}

var code: Code = Code.UNKNOWN_PERK
var success: bool = false
var perk_id: StringName
var current_rank: int = 0
var max_rank: int = 0
## 0 when the perk is at its max rank.
var next_rank: int = 0
var next_cost: int = 0
var total_points: int = 0
var spent_points: int = 0
var available_points: int = 0
## Unmet prerequisites: [{perk_id, current_rank, required_rank}], in prerequisite order.
var unmet: Array[Dictionary] = []
var revision: int = 0

func code_name() -> StringName:
	return StringName(Code.keys()[code])
