extends RefCounted
## STEP 4-0: validate_batch() and candidates that replace a registered id.
## Before the fix only the candidates were validated, so a replacement that
## broke registered content (sewer_supplies collecting a "rusty_scrap" that is
## no longer an item) passed. Registered definitions outside the batch are now
## validated again against the combined view, and a change of kind is refused.

const F := preload("res://tests/fixtures/quest_achievement_fixtures.gd")
const T := QuestObjectiveDefinition.ObjectiveType

func run(t: Node) -> void:
	var count_before := ContentRegistry.all_definitions().size()
	var scrap_before := ContentRegistry.get_definition(&"rusty_scrap")
	var sword_before := ContentRegistry.get_item(&"twig_sword") as EquipmentDefinition
	var sword_durability := sword_before.max_durability

	# A different kind under an existing item id.
	var impostor := F.quest(&"rusty_scrap", [F.objective(&"collect_berry", T.COLLECT_ITEM, &"berry", 1)], QuestDefinition.Scope.PERSONAL)
	var errors := ContentRegistry.validate_batch([impostor])
	t.assert_true(_has(errors, "content id rusty_scrap would replace a registered ItemDefinition with a QuestDefinition"),
		"a change of kind is refused and names the id: %s" % [errors])
	t.assert_true(_has(errors, "registered sewer_supplies breaks when the batch replaces rusty_scrap"),
		"the registered quest that collects the item is reported: %s" % [errors])

	# Same kind, but a value registered content depends on.
	var weaker := sword_before.duplicate() as EquipmentDefinition
	weaker.max_durability = sword_durability - 30
	errors = ContentRegistry.validate_batch([weaker])
	t.assert_true(_has(errors, "registered default_game_start breaks when the batch replaces twig_sword"),
		"a same-kind replacement that breaks the starting equipment is reported: %s" % [errors])
	t.assert_true(not _has(errors, "would replace a registered"), "a same-kind replacement is not refused for its kind")

	# Same kind and compatible: allowed.
	var tuned := sword_before.duplicate() as EquipmentDefinition
	tuned.max_durability = sword_durability + 10
	t.assert_equal(ContentRegistry.validate_batch([tuned]), PackedStringArray(), "a compatible replacement passes")

	# New candidates still reference each other, and cycles are still found.
	var parent := F.simple_quest(&"test_replace_parent")
	var child := F.simple_quest(&"test_replace_child")
	child.prerequisite_quest_ids = [parent.id]
	t.assert_equal(ContentRegistry.validate_batch([parent, child]), PackedStringArray(), "candidates that reference each other pass")
	parent.prerequisite_quest_ids = [child.id]
	t.assert_true(_has(ContentRegistry.validate_batch([parent, child]), "quest dependency cycle"), "a cycle in the batch is still found")

	# Nothing was registered or changed, pass or fail.
	t.assert_equal(ContentRegistry.all_definitions().size(), count_before, "validation registers nothing")
	t.assert_true(ContentRegistry.get_definition(&"rusty_scrap") == scrap_before, "the registered item is untouched")
	t.assert_equal((ContentRegistry.get_item(&"twig_sword") as EquipmentDefinition).max_durability, sword_durability,
		"the registered sword is untouched")
	t.assert_equal(ContentRegistry.validate_all(), PackedStringArray(), "registered content still validates")

func _has(errors: PackedStringArray, text: String) -> bool:
	for error in errors:
		if error.contains(text):
			return true
	return false
