extends RefCounted
## P2: the perk prerequisite graph. Reach costs count a common ancestor once,
## the Homebird design yields the expected allocations, and broken graphs in
## temporary batches are refused with the perk IDs and paths named.

const BUDGET := 6

func run(t: Node) -> void:
	var before := ContentRegistry.all_definitions()
	var perks := _perks(ContentRegistry.all_definitions())
	_test_reach(t, perks)
	_test_design(t, perks)
	_test_broken_graphs(t)
	t.assert_equal(ContentRegistry.all_definitions(), before, "temporary batches register nothing")
	t.assert_equal(PerkGraphValidator.validate(ContentRegistry.all_definitions(), BUDGET), PackedStringArray(),
		"the shipped constellation passes with a budget of 6")

func _perks(definitions: Array[ContentDefinition]) -> Dictionary:
	var perks := {}
	for definition in definitions:
		if definition is PerkDefinition:
			perks[definition.id] = definition
	return perks

func _test_reach(t: Node, perks: Dictionary) -> void:
	var expected := {&"perk_first_breath": 1, &"perk_wingbeat": 2, &"perk_plumage": 2, &"perk_light_step": 4, &"perk_guard": 3, &"perk_deep_breath": 4,
		&"perk_mana_flow": 2, &"perk_mana_pool": 2,
		&"perk_bow_aim": 1, &"perk_bow_breath": 2, &"perk_bow_power": 2, &"perk_bow_impact": 4,
		&"perk_spear_power": 1, &"perk_spear_breath": 2, &"perk_spear_impact": 2}
	for id in expected:
		t.assert_equal(PerkGraphValidator.minimum_reach(id, perks).cost, expected[id], "%s is reached for %d points" % [id, expected[id]])
	var deep := PerkGraphValidator.minimum_reach(&"perk_deep_breath", perks)
	t.assert_equal(deep.path, [[&"perk_deep_breath", 1], [&"perk_first_breath", 1], [&"perk_plumage", 1], [&"perk_wingbeat", 1]],
		"F's path holds A once, with B 1 and C 1")
	t.assert_equal(PerkGraphValidator.minimum_reach(&"perk_light_step", perks).path,
		[[&"perk_first_breath", 1], [&"perk_light_step", 1], [&"perk_wingbeat", 2]], "D's path needs B at rank 2")
	t.assert_equal(PerkGraphValidator.minimum_reach(&"perk_missing", perks).cost, -1, "an unknown perk has no reach")

func _test_design(t: Node, perks: Dictionary) -> void:
	var homebird := ContentRegistry.get_definition(&"constellation_homebird") as ConstellationDefinition
	var allocations := PerkGraphValidator.allocations(homebird, perks, BUDGET)
	t.assert_equal(allocations.size(), 124, "124 allocations fit a budget of 6, the empty one included")
	var full := allocations.filter(func(ranks: Dictionary) -> bool: return _spent(ranks, perks) == BUDGET)
	t.assert_equal(full.size(), 49, "49 allocations spend all 6 points")
	for id in homebird.perk_ids():
		t.assert_true(allocations.any(func(ranks: Dictionary) -> bool: return ranks.has(id)), "%s appears in some allocation" % id)
	t.assert_true(allocations.has({}), "the empty allocation is valid")
	t.assert_true(not allocations.has({&"perk_deep_breath": 1}), "F alone is not an allocation")

func _spent(ranks: Dictionary, perks: Dictionary) -> int:
	var total := 0
	for id in ranks:
		total += (perks[id] as PerkDefinition).cost_up_to(ranks[id])
	return total

func _copy(id: StringName, new_id: StringName = &"") -> PerkDefinition:
	var perk := ContentRegistry.get_definition(id) as PerkDefinition
	var copy := perk.duplicate() as PerkDefinition
	var prerequisites: Array[PerkPrerequisite] = []
	for prerequisite in perk.prerequisites:
		prerequisites.append(prerequisite.duplicate() as PerkPrerequisite)
	var effects: Array[PerkEffect] = []
	for effect in perk.effects:
		effects.append(effect.duplicate() as PerkEffect)
	copy.prerequisites = prerequisites
	copy.effects = effects
	if not new_id.is_empty():
		copy.id = new_id
	return copy

func _prerequisite(perk_id: StringName, rank: int) -> PerkPrerequisite:
	var prerequisite := PerkPrerequisite.new()
	prerequisite.perk_id = perk_id
	prerequisite.min_rank = rank
	return prerequisite

func _constellation(id: StringName, stars: Dictionary) -> ConstellationDefinition:
	var constellation := (ContentRegistry.get_definition(&"constellation_homebird") as ConstellationDefinition).duplicate() as ConstellationDefinition
	constellation.id = id
	var positions: Dictionary[StringName, Vector2] = {}
	positions.assign(stars)
	constellation.star_positions = positions
	return constellation

func _homebird_with(changes: Dictionary) -> ConstellationDefinition:
	var homebird := ContentRegistry.get_definition(&"constellation_homebird") as ConstellationDefinition
	var stars := homebird.star_positions.duplicate()
	stars.merge(changes, true)
	return _constellation(&"constellation_homebird", stars)

func _test_broken_graphs(t: Node) -> void:
	# A -> B -> A: A now also needs B.
	var cyclic_a := _copy(&"perk_first_breath")
	cyclic_a.prerequisites = [_prerequisite(&"perk_wingbeat", 1)] as Array[PerkPrerequisite]
	var cycle := ContentRegistry.validate_batch([cyclic_a])
	_expect(t, cycle, "cycle", "a prerequisite cycle")
	_expect(t, cycle, "perk_first_breath", "the cycle names A")
	_expect(t, cycle, "perk_wingbeat", "the cycle names B")
	_expect(t, cycle, "no root star", "a constellation whose root vanished")

	var impossible := _copy(&"perk_guard")
	impossible.prerequisites[0].min_rank = 3
	_expect(t, ContentRegistry.validate_batch([impossible]), "requires perk_plumage rank 3 but its max rank is 2", "an impossible prerequisite rank")

	_expect(t, ContentRegistry.validate_batch([_homebird_with({&"perk_guard": Vector2(1.5, 0.2)})]), "outside 0..1", "a star off the map")
	_expect(t, ContentRegistry.validate_batch([_homebird_with({&"perk_guard": Vector2(0.09, 0.22)})]), "share position", "two stars on one spot")

	var orphan := _copy(&"perk_guard", &"test_perk_orphan")
	_expect(t, ContentRegistry.validate_batch([orphan]), "test_perk_orphan: perk belongs to no constellation", "a perk outside every constellation")
	var second := _constellation(&"test_constellation_second", {&"perk_guard": Vector2(0.5, 0.5)})
	_expect(t, ContentRegistry.validate_batch([second]), "perk_guard: perk belongs to two constellations", "a perk in two constellations")

	var foreign := _copy(&"perk_guard", &"test_perk_foreign")
	foreign.prerequisites[0].perk_id = &"perk_first_breath"
	var other_sky := _constellation(&"test_constellation_other", {&"test_perk_foreign": Vector2(0.5, 0.5)})
	var cross := ContentRegistry.validate_batch([foreign, other_sky])
	_expect(t, cross, "test_perk_foreign: prerequisite perk_first_breath is in another constellation", "a prerequisite in another constellation")
	_expect(t, cross, "test_constellation_other: constellation has no root star", "a constellation without a root")

	# Budget: injected here, the point policy connects it in P3.
	var overlay := ContentOverlayRegistry.new(ContentRegistry, [])
	var tight := PerkGraphValidator.validate(overlay.all_definitions(), 3)
	overlay.free()
	_expect(t, tight, "perk_light_step: minimum reach cost 4 exceeds the largest budget 3 (path perk_first_breath 1, perk_light_step 1, perk_wingbeat 2)",
		"a star beyond the budget names its path")
	_expect(t, tight, "perk_deep_breath: minimum reach cost 4 exceeds", "F beyond a budget of 3")
	t.assert_true(not Array(tight).any(func(error: String) -> bool: return error.begins_with("perk_guard")), "E (3 points) fits a budget of 3")
	var sevens := PerkGraphValidator.validate(ContentRegistry.all_definitions(), 4)
	t.assert_equal(sevens, PackedStringArray(), "completing everything may cost more than the budget (12 > 4) as long as every star is reachable")

func _expect(t: Node, errors: PackedStringArray, fragment: String, label: String) -> void:
	var found := false
	for error in errors:
		found = found or error.contains(fragment)
	t.assert_true(found, "%s is refused (%s) in %s" % [label, fragment, errors])
