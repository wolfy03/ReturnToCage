class_name PerkService
extends RefCounted
## Perk point accounting and the one-rank purchase rule (P3). Works on one
## player's PersonalProgressionState; nothing here knows peers, worlds or UI.
##
## total = PerkPointPolicy.total(achievements), spent = cost of every held rank,
## available = total - spent. None of the three is stored. A purchase evaluates
## exactly the rules of quote() again and changes one rank, or nothing.

var _registry: Node

func _init(registry: Node) -> void:
	_registry = registry

## total_override >= 0 uses that total (a client's host-sent mirror) instead of
## computing it from achievements.
func points(progression: PersonalProgressionState, total_override: int = -1) -> Dictionary:
	var total := total_override if total_override >= 0 else PerkPointPolicy.total(progression.achievements if progression != null else null)
	if OS.is_debug_build() and progression != null and total_override < 0:
		total += progression.perks.debug_point_delta
	var spent := 0
	if progression != null:
		var ranks := progression.perks.ranks()
		for perk_id in ranks:
			var perk := _registry.get_definition(perk_id) as PerkDefinition
			if perk != null:
				spent += perk.cost_up_to(ranks[perk_id])
	return {"total": total, "spent": spent, "available": total - spent}

func quote(progression: PersonalProgressionState, perk_id: StringName, total_override: int = -1) -> PerkQuote:
	var result := PerkQuote.new()
	result.perk_id = perk_id
	if progression == null:
		return result
	var budget := points(progression, total_override)
	result.total_points = budget.total
	result.spent_points = budget.spent
	result.available_points = budget.available
	result.revision = progression.perks.revision
	var perk := _registry.get_definition(perk_id) as PerkDefinition if _registry != null else null
	if perk == null:
		result.code = PerkQuote.Code.UNKNOWN_PERK
		return result
	result.current_rank = progression.perks.rank(perk_id)
	result.max_rank = perk.max_rank
	if result.current_rank >= perk.max_rank:
		result.code = PerkQuote.Code.MAX_RANK
		return result
	result.next_rank = result.current_rank + 1
	result.next_cost = perk.cost_of_rank(result.next_rank)
	for prerequisite in perk.prerequisites:
		var held := progression.perks.rank(prerequisite.perk_id)
		if held < prerequisite.min_rank:
			result.unmet.append({"perk_id": prerequisite.perk_id, "current_rank": held, "required_rank": prerequisite.min_rank})
	if not result.unmet.is_empty():
		result.code = PerkQuote.Code.PREREQUISITE
	elif result.available_points < result.next_cost:
		result.code = PerkQuote.Code.NO_POINTS
	else:
		result.code = PerkQuote.Code.OK
	return result

## Buys exactly the next rank when the request still matches what the player
## saw (expected_rank, expected_revision) and every rule passes. On failure the
## state, its revision and its signal are untouched.
func try_rank_up(progression: PersonalProgressionState, perk_id: StringName, expected_rank: int,
		expected_revision: int) -> PerkQuote:
	var result := quote(progression, perk_id)
	if result.code == PerkQuote.Code.UNKNOWN_PERK:
		return result
	if expected_rank != result.current_rank:
		result.code = PerkQuote.Code.STALE_RANK
		return result
	if expected_revision != result.revision:
		result.code = PerkQuote.Code.STALE_REVISION
		return result
	if result.code != PerkQuote.Code.OK:
		return result
	if OS.is_debug_build() and result.spent_points + result.next_cost > PerkPointPolicy.total(progression.achievements):
		progression.perks.debug_purchases.append(perk_id)
	progression.perks.known_total = result.total_points
	result.revision = progression.perks.commit_rank(perk_id, result.next_rank)
	result.success = true
	result.current_rank = result.next_rank
	result.spent_points += result.next_cost
	result.available_points -= result.next_cost
	result.next_rank = result.current_rank + 1 if result.current_rank < result.max_rank else 0
	result.next_cost = (_registry.get_definition(perk_id) as PerkDefinition).cost_of_rank(result.next_rank)
	return result

## Called after the player's achievements changed. Announces a new revision once
## when the point total actually changed; the first sighting only records it.
func refresh_budget(progression: PersonalProgressionState) -> bool:
	if progression == null:
		return false
	var total: int = points(progression).total
	var state := progression.perks
	if state.known_total == total:
		return false
	var first := state.known_total < 0
	state.known_total = total
	if first:
		return false
	state.bump()
	return true

## Undo excess purchases on a copy, newest first to preserve prerequisites.
## Earned points can cover an earlier debug purchase before the next save.
func persistable_ranks(personal: PersonalProgressionState) -> PerkState:
	if personal == null:
		return null
	var state := personal.perks
	if not OS.is_debug_build() or state.debug_purchases.is_empty():
		return state
	var excess: int = points(personal).spent - PerkPointPolicy.total(personal.achievements)
	var ranks := state.ranks()
	for i in range(state.debug_purchases.size() - 1, -1, -1):
		if excess <= 0:
			break
		var id := state.debug_purchases[i]
		var perk := _registry.get_definition(id) as PerkDefinition
		excess -= perk.cost_of_rank(ranks[id])
		ranks[id] -= 1
	var saved := PerkState.new()
	saved.restore(ranks)
	return saved
