extends RefCounted
## P1: the eight Homebird stars and their constellation are static content that
## matches the design table, and malformed perk data is refused in a batch
## without touching the registry.

const K := PerkEffect.Kind
const IDS: Array[StringName] = [&"perk_deep_breath", &"perk_first_breath", &"perk_guard", &"perk_light_step", &"perk_mana_flow", &"perk_mana_pool", &"perk_plumage", &"perk_wingbeat"]

func run(t: Node) -> void:
	var before := ContentRegistry.all_definitions()
	_test_shipped(t)
	_test_rejections(t)
	t.assert_equal(ContentRegistry.all_definitions(), before, "batches never register or replace live content")
	t.assert_equal(ContentRegistry.validate_all(), PackedStringArray(), "production content still validates")

func _perk(id: StringName) -> PerkDefinition:
	return ContentRegistry.get_definition(id) as PerkDefinition

func _check(t: Node, id: StringName, max_rank: int, prerequisites: Array, effect: Array) -> void:
	var perk := _perk(id)
	t.assert_true(perk != null, "%s is a PerkDefinition" % id)
	if perk == null:
		return
	var actual_prerequisites := perk.prerequisites.map(func(p: PerkPrerequisite) -> Array: return [p.perk_id, p.min_rank])
	t.assert_equal([perk.max_rank, Array(perk.rank_costs), actual_prerequisites], [max_rank, [1, 1] if max_rank == 2 else [1], prerequisites],
		"%s rank, cost 1 per rank and prerequisites" % id)
	t.assert_equal(perk.effects.size(), 1, "%s has one effect" % id)
	if perk.effects.size() == 1:
		var e := perk.effects[0]
		t.assert_equal([e.kind, e.stat_id, e.skill_id, e.amount_per_rank], effect, "%s effect" % id)

func _test_shipped(t: Node) -> void:
	_check(t, &"perk_first_breath", 1, [], [K.STAT_ADD, &"stamina_regen", &"", 2.0])
	_check(t, &"perk_mana_pool", 2, [[&"perk_first_breath", 1]], [K.STAT_ADD, &"max_mana", &"", 20.0])
	_check(t, &"perk_mana_flow", 2, [[&"perk_first_breath", 1]], [K.STAT_ADD, &"mana_regen", &"", 1.0])
	_check(t, &"perk_wingbeat", 2, [[&"perk_first_breath", 1]], [K.STAT_ADD, &"attack_power", &"", 1.0])
	_check(t, &"perk_plumage", 2, [[&"perk_first_breath", 1]], [K.STAT_ADD, &"defense", &"", 1.0])
	_check(t, &"perk_light_step", 1, [[&"perk_wingbeat", 2]], [K.SKILL_COST_REDUCTION, &"", &"skill_sprint", 5.0])
	_check(t, &"perk_guard", 1, [[&"perk_plumage", 1]], [K.UNLOCK_SKILL, &"", &"skill_guard", 0.0])
	_check(t, &"perk_deep_breath", 1, [[&"perk_wingbeat", 1], [&"perk_plumage", 1]], [K.STAT_ADD, &"max_stamina", &"", 15.0])
	var homebird := ContentRegistry.get_definition(&"constellation_homebird") as ConstellationDefinition
	t.assert_true(homebird != null, "the Homebird constellation is registered")
	if homebird == null:
		return
	t.assert_equal(homebird.perk_ids(), IDS, "the constellation holds exactly the eight stars")
	var expected := {
		&"perk_first_breath": Vector2(0.50, 0.85), &"perk_wingbeat": Vector2(0.30, 0.56), &"perk_plumage": Vector2(0.70, 0.56),
		&"perk_mana_pool": Vector2(0.18, 0.85), &"perk_mana_flow": Vector2(0.82, 0.85),
		&"perk_light_step": Vector2(0.09, 0.22), &"perk_guard": Vector2(0.91, 0.22), &"perk_deep_breath": Vector2(0.50, 0.12),
	}
	for id in expected:
		t.assert_true(homebird.star_positions[id].is_equal_approx(expected[id]), "%s sits at %s" % [id, expected[id]])
	var total_ranks := 0
	for id in IDS:
		total_ranks += _perk(id).max_rank
	t.assert_equal(total_ranks, 12, "the constellation has twelve ranks in all")
	t.assert_equal(_perk(&"perk_wingbeat").cost_up_to(2), 2, "two ranks of B cost two points")
	t.assert_true(not ContentText.key(_perk(&"perk_guard"), &"display_name").is_empty() \
		and not ContentText.key(homebird, &"description").is_empty(), "perks and constellations have translation keys")

## Each case changes one duplicated resource and validates the batch.
func _test_rejections(t: Node) -> void:
	var cases := {
		"zero cost": [&"perk_first_breath", func(p: PerkDefinition) -> void: p.rank_costs = [0] as Array[int], "at least 1 point"],
		"rank count mismatch": [&"perk_wingbeat", func(p: PerkDefinition) -> void: p.rank_costs = [1] as Array[int], "rank_costs has 1 entries"],
		"max rank 0": [&"perk_first_breath", func(p: PerkDefinition) -> void:
			p.max_rank = 0
			p.rank_costs = [] as Array[int], "max_rank must be at least 1"],
		"NaN amount": [&"perk_first_breath", func(p: PerkDefinition) -> void: p.effects[0].amount_per_rank = NAN, "must be finite"],
		"infinite amount": [&"perk_plumage", func(p: PerkDefinition) -> void: p.effects[0].amount_per_rank = INF, "must be finite"],
		"unknown stat": [&"perk_plumage", func(p: PerkDefinition) -> void: p.effects[0].stat_id = &"luck", "unknown or unsupported stat"],
		"max_health not yet": [&"perk_plumage", func(p: PerkDefinition) -> void: p.effects[0].stat_id = &"max_health", "unknown or unsupported stat"],
		"zero stat amount": [&"perk_plumage", func(p: PerkDefinition) -> void: p.effects[0].amount_per_rank = 0.0, "must not be 0"],
		"skill is an effect": [&"perk_guard", func(p: PerkDefinition) -> void: p.effects[0].skill_id = &"effect_skill_guard", "is not a SkillDefinition"],
		"skill missing": [&"perk_light_step", func(p: PerkDefinition) -> void: p.effects[0].skill_id = &"skill_missing", "is not a SkillDefinition"],
		"unlock with amount": [&"perk_guard", func(p: PerkDefinition) -> void: p.effects[0].amount_per_rank = 1.0, "takes no amount"],
		"negative reduction": [&"perk_light_step", func(p: PerkDefinition) -> void: p.effects[0].amount_per_rank = -5.0, "must be positive"],
		"stat on skill effect": [&"perk_light_step", func(p: PerkDefinition) -> void: p.effects[0].stat_id = &"defense", "take no stat_id"],
		"no effects": [&"perk_first_breath", func(p: PerkDefinition) -> void: p.effects = [] as Array[PerkEffect], "at least one effect"],
		"self prerequisite": [&"perk_wingbeat", func(p: PerkDefinition) -> void: p.prerequisites[0].perk_id = &"perk_wingbeat", "cannot require itself"],
		"prerequisite not a perk": [&"perk_wingbeat", func(p: PerkDefinition) -> void: p.prerequisites[0].perk_id = &"skill_sprint", "is not a PerkDefinition"],
		"prerequisite rank too high": [&"perk_guard", func(p: PerkDefinition) -> void: p.prerequisites[0].min_rank = 3, "outside 1..2"],
		"duplicate prerequisite": [&"perk_deep_breath", func(p: PerkDefinition) -> void: p.prerequisites[1].perk_id = &"perk_wingbeat", "duplicate prerequisite"],
		"empty name": [&"perk_guard", func(p: PerkDefinition) -> void: p.display_name = " ", "display name"],
	}
	for name in cases:
		var entry: Array = cases[name]
		var copy := _copy(_perk(entry[0]))
		entry[1].call(copy)
		_expect(t, ContentRegistry.validate_batch([copy]), entry[2], name)
	var homebird := ContentRegistry.get_definition(&"constellation_homebird") as ConstellationDefinition
	var outside := homebird.duplicate(true) as ConstellationDefinition
	outside.star_positions[&"perk_guard"] = Vector2(1.2, 0.5)
	_expect(t, ContentRegistry.validate_batch([outside]), "outside 0..1", "a star outside the map")
	var not_perk := homebird.duplicate(true) as ConstellationDefinition
	not_perk.star_positions[&"skill_sprint"] = Vector2(0.5, 0.5)
	_expect(t, ContentRegistry.validate_batch([not_perk]), "is not a PerkDefinition", "a constellation star that is not a perk")
	var original := _perk(&"perk_first_breath")
	t.assert_equal([Array(original.rank_costs), original.effects[0].amount_per_rank], [[1], 2.0], "the shared resources were never changed")
	var guard := _perk(&"perk_guard")
	t.assert_equal([guard.effects[0].skill_id, guard.prerequisites[0].min_rank], [&"skill_guard", 1], "embedded resources were never changed")

## A copy whose embedded prerequisites and effects are copies too, so a case can
## change them without touching the registered resources.
func _copy(perk: PerkDefinition) -> PerkDefinition:
	var copy := perk.duplicate() as PerkDefinition
	var prerequisites: Array[PerkPrerequisite] = []
	for prerequisite in perk.prerequisites:
		prerequisites.append(prerequisite.duplicate() as PerkPrerequisite)
	var effects: Array[PerkEffect] = []
	for effect in perk.effects:
		effects.append(effect.duplicate() as PerkEffect)
	copy.prerequisites = prerequisites
	copy.effects = effects
	copy.rank_costs = perk.rank_costs.duplicate()
	return copy

func _expect(t: Node, errors: PackedStringArray, fragment: String, label: String) -> void:
	var found := false
	for error in errors:
		found = found or error.contains(fragment)
	t.assert_true(found, "%s is refused (%s)" % [label, fragment])
