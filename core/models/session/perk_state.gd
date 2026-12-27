class_name PerkState
extends RefCounted
## One player's invested perk ranks (P3). Owned by PersonalProgressionState, so
## it follows the persistent player_id like quests and achievements.
##
## The ranks are the only source of truth: points total, spent and left are
## derived (PerkService) and never stored. A rank of 0 is not kept. revision is a
## runtime counter for screens and requests: it grows with every rank change
## and every change of the player's point budget, and is never saved.

signal changed(revision: int)

var _ranks: Dictionary[StringName, int] = {}
var revision: int = 0
# Session-only. Keep purchase order so a save can omit only the unaffordable suffix.
var debug_point_delta := 0
var debug_purchases: Array[StringName] = []
## The point total last announced through revision; -1 until first seen.
var known_total: int = -1

func rank(perk_id: StringName) -> int:
	return _ranks.get(perk_id, 0)

func ranks() -> Dictionary[StringName, int]:
	return _ranks.duplicate()

func perk_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	ids.assign(_ranks.keys())
	ids.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return ids

func is_empty() -> bool:
	return _ranks.is_empty()

## Sets one rank and announces a new revision. Only PerkService (and its
## validated commit) calls this.
func commit_rank(perk_id: StringName, new_rank: int) -> int:
	if new_rank <= 0:
		_ranks.erase(perk_id)
	else:
		_ranks[perk_id] = new_rank
	return bump()

func bump() -> int:
	revision += 1
	changed.emit(revision)
	return revision

## Replaces every rank with validated values (load, mirror). No signal: the
## caller announces the new state itself.
func restore(values: Dictionary[StringName, int]) -> void:
	debug_point_delta = 0
	debug_purchases.clear()
	_ranks.clear()
	for perk_id in values:
		if values[perk_id] > 0:
			_ranks[perk_id] = values[perk_id]

func reset() -> void:
	restore({})
	known_total = -1
