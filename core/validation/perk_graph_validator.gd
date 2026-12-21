class_name PerkGraphValidator
extends RefCounted
## Cross-definition checks of perks and constellations (P2) that a single
## validate_definition() cannot make. Runs on a whole definition set, like
## QuestAchievementGraphValidator: validate_all() passes every registered
## definition, validate_batch() the overlay of candidates on the registry.
##
## The graph is PerkDefinition.prerequisites, the same records the rules and the
## constellation map read. An edge "B needs A at rank r" means A is reached
## before B.
##
## Minimum reach cost: to buy rank 1 of a perk, every prerequisite must be held at
## its required rank, recursively. A common ancestor is counted once, at the
## highest rank any path needs (F needs A through both B and C: A is paid once).
## A perk whose minimum cost exceeds the largest possible budget can never be
## reached and is an error; a constellation whose full completion costs more than
## the budget is a deliberate choice and allowed.

## [errors] for the set. max_budget < 0 skips the budget check (no point policy).
static func validate(definitions: Array[ContentDefinition], max_budget: int = -1) -> PackedStringArray:
	var errors := PackedStringArray()
	var perks: Dictionary[StringName, PerkDefinition] = {}
	var constellations: Dictionary[StringName, ConstellationDefinition] = {}
	for definition in definitions:
		if definition is PerkDefinition and not definition.id.is_empty():
			perks[definition.id] = definition as PerkDefinition
		elif definition is ConstellationDefinition and not definition.id.is_empty():
			constellations[definition.id] = definition as ConstellationDefinition
	var home := _membership(perks, constellations, errors)
	_check_edges(perks, home, errors)
	var cyclic := _find_cycles(perks, errors)
	for constellation_id in _sorted(constellations.keys()):
		_check_constellation(constellations[constellation_id], perks, cyclic, errors)
	if max_budget >= 0:
		for perk_id in _sorted(perks.keys()):
			if cyclic.has(perk_id):
				continue
			var reach := minimum_reach(perk_id, perks)
			if reach.cost > max_budget:
				errors.append("%s: minimum reach cost %d exceeds the largest budget %d (path %s)" % [
					perk_id, reach.cost, max_budget, path_text(reach.path)])
	return errors

## {cost, path, error}: the cheapest set of ranks that lets rank 1 of perk_id be
## bought, perk_id itself included. path is [[perk_id, rank], ...] in ID order.
## An unknown perk or a cycle gives cost -1 and an error message.
static func minimum_reach(perk_id: StringName, perks: Dictionary) -> Dictionary:
	var required: Dictionary[StringName, int] = {}
	var error := _require(perk_id, 1, perks, required, [])
	if not error.is_empty():
		return {"cost": -1, "path": [], "error": error}
	var cost := 0
	var path: Array = []
	for id in _sorted(required.keys()):
		cost += (perks[id] as PerkDefinition).cost_up_to(required[id])
		path.append([id, required[id]])
	return {"cost": cost, "path": path, "error": ""}

static func _require(perk_id: StringName, rank: int, perks: Dictionary, required: Dictionary[StringName, int],
		stack: Array) -> String:
	if not perks.has(perk_id):
		return "unknown perk %s" % perk_id
	if stack.has(perk_id):
		return "cycle %s" % " -> ".join((stack + [perk_id]).map(func(id: StringName) -> String: return String(id)))
	if required.get(perk_id, 0) >= rank:
		return ""
	var first_visit := not required.has(perk_id)
	required[perk_id] = rank
	if not first_visit:
		return ""
	for prerequisite: PerkPrerequisite in (perks[perk_id] as PerkDefinition).prerequisites:
		if prerequisite == null:
			continue
		var error := _require(prerequisite.perk_id, prerequisite.min_rank, perks, required, stack + [perk_id])
		if not error.is_empty():
			return error
	return ""

static func path_text(path: Array) -> String:
	return ", ".join(path.map(func(step: Array) -> String: return "%s %d" % [step[0], step[1]]))

## Every allocation of ranks inside one constellation that respects the
## prerequisites and the budget, the empty one included. Used to check a design.
static func allocations(constellation: ConstellationDefinition, perks: Dictionary, budget: int) -> Array[Dictionary]:
	var ids := constellation.perk_ids()
	var result: Array[Dictionary] = []
	_enumerate(ids, 0, {}, perks, budget, result)
	return result

static func _enumerate(ids: Array[StringName], index: int, ranks: Dictionary, perks: Dictionary, budget: int,
		result: Array[Dictionary]) -> void:
	if index == ids.size():
		var spent := 0
		for id in ranks:
			spent += (perks[id] as PerkDefinition).cost_up_to(ranks[id])
		if spent > budget:
			return
		for id in ranks:
			for prerequisite: PerkPrerequisite in (perks[id] as PerkDefinition).prerequisites:
				if int(ranks.get(prerequisite.perk_id, 0)) < prerequisite.min_rank:
					return
		result.append(ranks.duplicate())
		return
	var perk := perks[ids[index]] as PerkDefinition
	for rank in range(0, perk.max_rank + 1):
		var next := ranks.duplicate()
		if rank > 0:
			next[ids[index]] = rank
		_enumerate(ids, index + 1, next, perks, budget, result)

static func _membership(perks: Dictionary[StringName, PerkDefinition],
		constellations: Dictionary[StringName, ConstellationDefinition], errors: PackedStringArray) -> Dictionary[StringName, StringName]:
	var home: Dictionary[StringName, StringName] = {}
	for constellation_id in _sorted(constellations.keys()):
		for perk_id in constellations[constellation_id].perk_ids():
			if not perks.has(perk_id):
				continue # Reported by ConstellationDefinition.
			if home.has(perk_id):
				errors.append("%s: perk belongs to two constellations (%s, %s)" % [perk_id, home[perk_id], constellation_id])
				continue
			home[perk_id] = constellation_id
	for perk_id in _sorted(perks.keys()):
		if not home.has(perk_id):
			errors.append("%s: perk belongs to no constellation" % perk_id)
	return home

static func _check_edges(perks: Dictionary[StringName, PerkDefinition], home: Dictionary[StringName, StringName],
		errors: PackedStringArray) -> void:
	for perk_id in _sorted(perks.keys()):
		var seen: Dictionary[StringName, bool] = {}
		for prerequisite in perks[perk_id].prerequisites:
			if prerequisite == null:
				continue
			var target := prerequisite.perk_id
			if target == perk_id:
				errors.append("%s: perk requires itself" % perk_id)
				continue
			if seen.has(target):
				errors.append("%s: duplicate prerequisite edge to %s" % [perk_id, target])
				continue
			seen[target] = true
			if not perks.has(target):
				continue # Reported by PerkPrerequisite.
			if prerequisite.min_rank > perks[target].max_rank:
				errors.append("%s: requires %s rank %d but its max rank is %d" % [perk_id, target, prerequisite.min_rank, perks[target].max_rank])
			if home.has(perk_id) and home.has(target) and home[perk_id] != home[target]:
				errors.append("%s: prerequisite %s is in another constellation (%s, %s)" % [perk_id, target, home[perk_id], home[target]])

## Returns the perks on a cycle; each cycle is reported once with its path.
static func _find_cycles(perks: Dictionary[StringName, PerkDefinition], errors: PackedStringArray) -> Dictionary[StringName, bool]:
	var state: Dictionary[StringName, int] = {} # 1 visiting, 2 done
	var cyclic: Dictionary[StringName, bool] = {}
	for perk_id in _sorted(perks.keys()):
		_visit(perk_id, perks, state, [], cyclic, errors)
	return cyclic

static func _visit(perk_id: StringName, perks: Dictionary[StringName, PerkDefinition], state: Dictionary[StringName, int],
		stack: Array, cyclic: Dictionary[StringName, bool], errors: PackedStringArray) -> void:
	if state.get(perk_id, 0) == 2:
		return
	if state.get(perk_id, 0) == 1:
		var start := stack.find(perk_id)
		var loop: Array = stack.slice(start) + [perk_id]
		for id in loop:
			cyclic[id] = true
		errors.append("perk prerequisite cycle: %s" % " -> ".join(loop.map(func(id: StringName) -> String: return String(id))))
		return
	state[perk_id] = 1
	for prerequisite in perks[perk_id].prerequisites:
		if prerequisite != null and perks.has(prerequisite.perk_id) and prerequisite.perk_id != perk_id:
			_visit(prerequisite.perk_id, perks, state, stack + [perk_id], cyclic, errors)
	state[perk_id] = 2

static func _check_constellation(constellation: ConstellationDefinition, perks: Dictionary[StringName, PerkDefinition],
		cyclic: Dictionary[StringName, bool], errors: PackedStringArray) -> void:
	var ids := constellation.perk_ids()
	var has_root := false
	var positions: Dictionary[Vector2, StringName] = {}
	for perk_id in ids:
		var position: Vector2 = constellation.star_positions[perk_id]
		if not position.is_finite() or position.x < 0.0 or position.x > 1.0 or position.y < 0.0 or position.y > 1.0:
			errors.append("%s: star %s position %s is outside 0..1" % [constellation.id, perk_id, position])
		else:
			for other: Vector2 in positions:
				if other.is_equal_approx(position):
					errors.append("%s: stars %s and %s share position %s" % [constellation.id, positions[other], perk_id, position])
			positions[position] = perk_id
		if perks.has(perk_id) and perks[perk_id].prerequisites.is_empty():
			has_root = true
	if not ids.is_empty() and not has_root:
		errors.append("%s: constellation has no root star (every star needs another)" % constellation.id)
	for perk_id in ids:
		if perks.has(perk_id) and not cyclic.has(perk_id) and minimum_reach(perk_id, perks).cost < 0:
			errors.append("%s: star %s cannot be reached: %s" % [constellation.id, perk_id, minimum_reach(perk_id, perks).error])

static func _sorted(values: Array) -> Array[StringName]:
	var result: Array[StringName] = []
	result.assign(values)
	result.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return result
