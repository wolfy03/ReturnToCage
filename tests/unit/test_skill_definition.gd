extends RefCounted

func run(t: Node) -> void:
	var before := ContentRegistry.all_definitions()
	var sprint := ContentRegistry.get_skill_by_slot(1)
	var guard := ContentRegistry.get_skill_by_slot(2)
	t.assert_true(sprint != null and guard != null, "both fixed slots resolve")
	if sprint == null or guard == null:
		return
	t.assert_true(ContentRegistry.get_skill_by_slot(0) == null and ContentRegistry.get_skill_by_slot(5) == null,
		"no skill outside the four slots")
	var heal := ContentRegistry.get_skill_by_slot(4)
	t.assert_true(heal != null and heal.id == &"skill_heal" and heal.granted_by_default, "Heal is available from the start")
	for field in [&"mana_cost", &"heal_amount"]:
		for value in [0.0, -5.0, NAN, INF]:
			var invalid := heal.duplicate() as SkillDefinition
			invalid.set(field, value)
			_expect(t, ContentRegistry.validate_batch([invalid]), "%s must be finite and positive" % field)
	var fireball := ContentRegistry.get_skill_by_slot(3)
	t.assert_true(fireball != null and fireball.id == &"skill_fireball" and fireball.granted_by_default, "Fireball is available from the start")
	for field in [&"mana_cost", &"projectile_speed", &"projectile_range", &"projectile_damage"]:
		var broken := fireball.duplicate() as SkillDefinition
		broken.set(field, 0.0)
		_expect(t, ContentRegistry.validate_batch([broken]), "%s must be finite and positive" % field)
	_check_skill(t, sprint, [&"skill_sprint", true, 20.0, 12.0, &"effect_skill_sprint", &"move_speed", 45.0, 4.0])
	_check_skill(t, guard, [&"skill_guard", false, 25.0, 18.0, &"effect_skill_guard", &"defense", 4.0, 5.0])
	_test_slots(t, sprint, guard)
	_test_cost_and_time(t, sprint)
	_test_effects(t, sprint)
	t.assert_equal(ContentRegistry.all_definitions(), before, "batches never replace or register live content")
	t.assert_equal(ContentRegistry.validate_all(), PackedStringArray(), "production content still validates")

func _check_skill(t: Node, skill: SkillDefinition, expected: Array) -> void:
	var effect := ContentRegistry.get_definition(skill.effect_id) as EffectDefinition
	t.assert_true(effect != null, "%s resolves its effect" % skill.id)
	if effect == null:
		return
	t.assert_equal([skill.id, skill.granted_by_default, skill.stamina_cost, skill.cooldown_seconds,
		skill.effect_id, effect.target_stat, effect.magnitude, effect.duration_seconds], expected, "shipped %s" % skill.id)
	t.assert_equal([effect.kind, effect.operation, effect.stack_policy],
		[EffectDefinition.EffectKind.STAT_MODIFIER, EffectDefinition.Operation.ADD, EffectDefinition.StackPolicy.REFRESH],
		"%s grants an additive bonus that refreshes" % skill.id)

func _test_slots(t: Node, sprint: SkillDefinition, guard: SkillDefinition) -> void:
	var extra := sprint.duplicate() as SkillDefinition
	extra.id = &"test_extra_skill"
	_expect(t, ContentRegistry.validate_batch([extra]), "duplicate skill slot 1")
	var misplaced := guard.duplicate() as SkillDefinition
	misplaced.slot = 5
	var errors := ContentRegistry.validate_batch([misplaced])
	_expect(t, errors, "invalid skill slot 5")
	_expect(t, errors, "missing required skill slot 2")

	# Exercise the normal load path on a private registry without changing the autoload.
	var registry := preload("res://autoload/content_registry.gd").new()
	registry._definitions.assign(ContentRegistry._definitions)
	registry._definitions.erase(guard.id)
	_expect(t, registry.validate_all(), "missing required skill slot 2")
	registry._definitions[extra.id] = extra
	_expect(t, registry.validate_all(), "duplicate skill slot 1")
	t.assert_true(registry.get_skill_by_slot(1) == null, "an ambiguous slot never picks the first skill")
	misplaced.slot = 0
	registry._definitions[guard.id] = misplaced
	_expect(t, registry.validate_all(), "invalid skill slot 0")
	t.assert_true(registry.get_skill_by_slot(0) == null, "an out-of-range skill cannot be looked up")
	registry.free()

func _test_cost_and_time(t: Node, sprint: SkillDefinition) -> void:
	for value: float in [INF, NAN, 0.0, -1.0]:
		var skill := sprint.duplicate() as SkillDefinition
		skill.stamina_cost = value
		_expect(t, ContentRegistry.validate_batch([skill]), "stamina_cost must be finite and positive")
		skill.stamina_cost = sprint.stamina_cost
		skill.cooldown_seconds = value
		_expect(t, ContentRegistry.validate_batch([skill]), "cooldown_seconds must be finite and positive")

func _test_effects(t: Node, sprint: SkillDefinition) -> void:
	var skill := sprint.duplicate() as SkillDefinition
	skill.effect_id = &"test_missing_effect"
	_expect(t, ContentRegistry.validate_batch([skill]), "missing or invalid EffectDefinition test_missing_effect")
	skill.effect_id = &"berry"
	_expect(t, ContentRegistry.validate_batch([skill]), "missing or invalid EffectDefinition berry")
	var original := ContentRegistry.get_definition(sprint.effect_id) as EffectDefinition
	if original == null:
		return
	var effect := original.duplicate() as EffectDefinition
	# Only the effect changes. Its registered consumer must still be checked.
	for duration: float in [0.0, -1.0, INF, NAN, sprint.cooldown_seconds + 0.1]:
		effect.duration_seconds = duration
		_expect(t, ContentRegistry.validate_batch([effect]), "skill_sprint: effect_skill_sprint duration_seconds")
	effect.duration_seconds = sprint.cooldown_seconds
	t.assert_equal(ContentRegistry.validate_batch([effect]), PackedStringArray(), "duration may equal cooldown")
	effect.target_stat = &"defense"
	_expect(t, ContentRegistry.validate_batch([effect]), "must target move_speed")
	effect.target_stat = original.target_stat
	effect.kind = EffectDefinition.EffectKind.PERIODIC_HEAL
	_expect(t, ContentRegistry.validate_batch([effect]), "must use STAT_MODIFIER / ADD / REFRESH")
	effect.kind = original.kind
	effect.operation = EffectDefinition.Operation.MULTIPLY
	_expect(t, ContentRegistry.validate_batch([effect]), "must use STAT_MODIFIER / ADD / REFRESH")
	effect.operation = original.operation
	effect.stack_policy = EffectDefinition.StackPolicy.STACK
	_expect(t, ContentRegistry.validate_batch([effect]), "must use STAT_MODIFIER / ADD / REFRESH")
	effect.stack_policy = original.stack_policy
	effect.id = &"test_sprint_effect"
	skill.effect_id = effect.id
	t.assert_equal(ContentRegistry.validate_batch([skill, effect]), PackedStringArray(), "skill resolves its batch effect")
	t.assert_equal([sprint.stamina_cost, sprint.cooldown_seconds, sprint.effect_id, original.duration_seconds],
		[20.0, 12.0, &"effect_skill_sprint", 4.0], "live skill and effect values are unchanged")

func _expect(t: Node, errors: PackedStringArray, reason: String) -> void:
	t.assert_true("\n".join(errors).contains(reason), "expected '%s' in %s" % [reason, errors])
