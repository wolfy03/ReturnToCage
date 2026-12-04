extends RefCounted
## STEP 3-1: cross-definition graph checks and batch validation.

const F := preload("res://tests/fixtures/quest_achievement_fixtures.gd")
const T := QuestObjectiveDefinition.ObjectiveType
const G := preload("res://core/validation/quest_achievement_graph_validator.gd")

func run(t: Node) -> void:
	t.assert_equal(G.validate(ContentRegistry.all_definitions()), PackedStringArray(), "shipped content has no graph errors")
	_test_relations(t)
	_test_cycles(t)
	_test_scope_and_flags(t)
	_test_overlay(t)
	_test_batch(t)

func _with(definitions: Array[ContentDefinition]) -> PackedStringArray:
	var overlay := ContentOverlayRegistry.new(ContentRegistry, definitions)
	var errors := G.validate(overlay.all_definitions())
	overlay.free()
	return errors

func _test_relations(t: Node) -> void:
	var self_ref := F.simple_quest(&"test_self")
	self_ref.prerequisite_quest_ids = [&"test_self"]
	self_ref.follow_up_quest_ids = [&"test_self"]
	var errors := _with([self_ref])
	t.assert_true(_has(errors, "test_self: quest references itself as prerequisite"), "self prerequisite reported")
	t.assert_true(_has(errors, "test_self: quest references itself as follow-up"), "self follow-up reported")
	t.assert_true(not _has(errors, "cycle"), "a self reference is not reported a second time as a cycle")

	var parent := F.simple_quest(&"test_parent")
	var child := F.simple_quest(&"test_child")
	parent.follow_up_quest_ids = [child.id, child.id]
	errors = _with([parent, child])
	t.assert_true(_has(errors, "test_parent: duplicate follow-up relation test_child"), "duplicate entry in one list reported")

	# The same ordering declared from both sides is one logical edge.
	parent.follow_up_quest_ids = [child.id]
	child.prerequisite_quest_ids = [parent.id]
	t.assert_equal(_with([parent, child]), PackedStringArray(), "prerequisite + follow-up for the same pair is one edge, not an error")

func _test_cycles(t: Node) -> void:
	var a := F.simple_quest(&"test_a")
	var b := F.simple_quest(&"test_b")
	a.prerequisite_quest_ids = [b.id]
	b.prerequisite_quest_ids = [a.id]
	var errors := _with([a, b])
	t.assert_true(_has(errors, "quest dependency cycle (prerequisite): test_a -> test_b -> test_a"), "prerequisite cycle reported with its path")
	t.assert_equal(_count(errors, "cycle"), 1, "one cycle is reported once")

	a.prerequisite_quest_ids = []
	b.prerequisite_quest_ids = []
	a.follow_up_quest_ids = [b.id]
	b.follow_up_quest_ids = [a.id]
	t.assert_true(_has(_with([a, b]), "quest dependency cycle (follow-up): test_a -> test_b -> test_a"), "follow-up cycle reported")

	var c := F.simple_quest(&"test_c")
	a.follow_up_quest_ids = [b.id]
	b.follow_up_quest_ids = []
	b.prerequisite_quest_ids = []
	c.prerequisite_quest_ids = [b.id]
	a.prerequisite_quest_ids = [c.id]
	errors = _with([a, b, c])
	t.assert_true(_has(errors, "quest dependency cycle (follow-up+prerequisite): test_a -> test_b -> test_c -> test_a"), "mixed cycle names both edge kinds")

	# COMPLETE_QUEST objectives are not allowed in quests today; the graph still
	# treats them as ordering edges so widening the allowlist cannot hide a loop.
	var x := F.quest(&"test_x", [F.objective(&"finish_y", T.COMPLETE_QUEST, &"test_y")])
	var y := F.quest(&"test_y", [F.objective(&"finish_x", T.COMPLETE_QUEST, &"test_x")])
	t.assert_true(_has(_with([x, y]), "quest dependency cycle (completion objective): test_x -> test_y -> test_x"), "completion-objective cycle reported")
	var z := F.quest(&"test_z", [F.objective(&"finish_z", T.COMPLETE_QUEST, &"test_z")])
	t.assert_true(_has(_with([z]), "test_z: quest references itself as completion objective"), "completing yourself is reported")

	var chain_a := F.simple_quest(&"test_chain_a")
	var chain_b := F.simple_quest(&"test_chain_b")
	var chain_c := F.simple_quest(&"test_chain_c")
	chain_a.follow_up_quest_ids = [chain_b.id]
	chain_c.prerequisite_quest_ids = [chain_a.id, chain_b.id]
	t.assert_equal(_with([chain_a, chain_b, chain_c]), PackedStringArray(), "a diamond without a cycle passes")

func _test_scope_and_flags(t: Node) -> void:
	var personal := F.simple_quest(&"test_personal_gate", QuestDefinition.Scope.PERSONAL)
	var facility := (ContentRegistry.get_definition(&"workbench") as FacilityDefinition).duplicate(true) as FacilityDefinition
	facility.id = &"test_bench"
	facility.prerequisite_quest_ids = [personal.id]
	t.assert_true(_has(_with([personal, facility]), "test_bench: facility prerequisite test_personal_gate is a PERSONAL quest"),
		"facility gated on a PERSONAL quest can never open")
	var shared := F.simple_quest(&"test_shared_gate")
	facility.prerequisite_quest_ids = [shared.id]
	t.assert_equal(_with([shared, facility]), PackedStringArray(), "facility gated on a PARTY quest passes")

	var granter := F.simple_quest(&"test_flag_granter")
	granter.unlock_flags = [&"field_route_unlocked"]
	t.assert_equal(_with([granter]), PackedStringArray(), "flag required by field_gate may be granted")
	granter.unlock_flags = [&"nothing_reads_this"]
	t.assert_true(_has(_with([granter]), "unlock flag nothing_reads_this is not required by any exit, region or recipe"), "dead quest flag reported")

func _test_overlay(t: Node) -> void:
	var replacement := (ContentRegistry.get_definition(&"berry") as ItemDefinition).duplicate() as ItemDefinition
	replacement.display_name = "Overlay Berry"
	var extra := F.simple_quest(&"test_overlay_only")
	var overlay := ContentOverlayRegistry.new(ContentRegistry, [replacement, extra])
	t.assert_true(overlay.get_item(&"berry") == replacement and ContentRegistry.get_item(&"berry") != replacement, "overlay shadows without changing the base")
	t.assert_true(overlay.has_id(extra.id) and not ContentRegistry.has_id(extra.id), "overlay adds without registering")
	t.assert_equal(overlay.all_definitions().size(), ContentRegistry.all_definitions().size() + 1, "shadowed IDs are listed once")
	overlay.free()

func _test_batch(t: Node) -> void:
	var before := ContentRegistry.all_definitions().size()
	var parent := F.simple_quest(&"test_batch_parent")
	var child := F.simple_quest(&"test_batch_child")
	parent.follow_up_quest_ids = [child.id]
	child.prerequisite_quest_ids = [parent.id]
	var award := F.achievement(&"test_batch_award", [F.condition(&"done", AchievementConditionDefinition.Kind.EVENT_OCCURRED, T.COMPLETE_QUEST, child.id)])
	t.assert_equal(ContentRegistry.validate_batch([parent, child, award]), PackedStringArray(),
		"candidates that reference each other validate together")
	var looping := F.simple_quest(&"test_batch_loop")
	looping.prerequisite_quest_ids = [parent.id]
	parent.prerequisite_quest_ids = [looping.id]
	var errors := ContentRegistry.validate_batch([parent, child, looping])
	t.assert_true(_has(errors, "quest dependency cycle"), "a batch that adds a cycle is rejected")
	var orphan := F.simple_quest(&"test_batch_orphan")
	orphan.prerequisite_quest_ids = [&"test_not_in_batch"]
	t.assert_true(_has(ContentRegistry.validate_batch([orphan]), "missing quest reference test_not_in_batch"), "a reference outside registry and batch is still missing")
	t.assert_equal(ContentRegistry.all_definitions().size(), before, "batch validation never registers candidates")
	for id in [parent.id, child.id, award.id, looping.id, orphan.id]:
		t.assert_true(not ContentRegistry.has_id(id), "registry does not contain %s after batch validation" % id)
	t.assert_equal(ContentRegistry.validate_all(), PackedStringArray(), "registry still validates after rejected batches")

func _has(errors: PackedStringArray, fragment: String) -> bool:
	return _count(errors, fragment) > 0

func _count(errors: PackedStringArray, fragment: String) -> int:
	var count := 0
	for error in errors:
		if error.contains(fragment):
			count += 1
	return count
