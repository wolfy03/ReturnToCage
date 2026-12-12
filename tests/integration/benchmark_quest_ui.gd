extends RefCounted
## Measures real independently authored definitions, state and Control trees.

const F := preload("res://tests/fixtures/quest_achievement_fixtures.gd")
const T := QuestObjectiveDefinition.ObjectiveType

func run(t: Node) -> void:
	var boot := preload("res://core/boot.tscn").instantiate() as AppRoot
	t.add_child(boot)
	await t.get_tree().process_frame
	boot._start_new_game()
	await t.get_tree().process_frame
	var ui := boot.get_node("UILayer/QuestInterface") as QuestInterface
	var original := ContentRegistry._definitions.duplicate()
	for id in ui._service.definition_ids(false) + ui._service.definition_ids(true):
		ContentRegistry._definitions.erase(id)
	var ids: Array[StringName] = []
	for size in [0, 10, 50, 100, 500]:
		for index in range(ids.size() / 2, size):
			var quest := F.quest(StringName("bench_quest_%04d" % index), [
				F.objective(&"collect", T.COLLECT_ITEM, &"berry", index + 1),
				F.objective(&"talk", T.TALK_TO_NPC, &"milo", 2, 1)])
			quest.title = "The settlement expedition record %04d" % index
			quest.description = "Recover supplies and talk to the resident after the expedition."
			var achievement := F.achievement(StringName("bench_achievement_%04d" % index), [
				F.condition(&"berries", F.STAT, T.COLLECT_ITEM, &"berry", index + 1),
				F.condition(&"milo", F.OCCURRED, T.TALK_TO_NPC, &"milo")])
			for definition in [quest, achievement]:
				ContentRegistry._definitions[definition.id] = definition
				ids.append(definition.id)
			GameSession.start_quest(quest.id)
		await t.get_tree().process_frame
		var baseline_nodes := Performance.get_monitor(Performance.OBJECT_NODE_COUNT)
		var started := Time.get_ticks_usec()
		ui._toggle(QuestInterface.Page.QUESTS)
		var quest_open := Time.get_ticks_usec() - started
		t.assert_equal(ui._quests._list.item_count, size, "renders actual quest definitions: %d" % size)
		started = Time.get_ticks_usec()
		ui._refresh()
		var quest_refresh := Time.get_ticks_usec() - started
		started = Time.get_ticks_usec()
		ui._quests._choose_filter(1)
		ui._quests._choose_filter(0)
		var tab_us := Time.get_ticks_usec() - started
		started = Time.get_ticks_usec()
		if size > 0:
			ui._quests._select(size - 1)
		var selection_us := Time.get_ticks_usec() - started
		ui.close()
		started = Time.get_ticks_usec()
		ui._toggle(QuestInterface.Page.ACHIEVEMENTS)
		var achievement_open := Time.get_ticks_usec() - started
		t.assert_equal(ui._achievements._list.item_count, size, "renders actual achievement definitions: %d" % size)
		await t.get_tree().process_frame
		print("QUEST UI BENCH ", JSON.stringify({"size": size, "quest_open_us": quest_open,
			"quest_refresh_us": quest_refresh, "achievement_open_us": achievement_open, "tabs_us": tab_us,
			"selection_us": selection_us, "nodes_delta": Performance.get_monitor(Performance.OBJECT_NODE_COUNT) - baseline_nodes,
			"objects": Performance.get_monitor(Performance.OBJECT_COUNT),
			"static_bytes": Performance.get_monitor(Performance.MEMORY_STATIC),
			"resources": Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)}))
		ui.close()
	# Use the real authored resident for lifecycle testing, with the actor
	# positioned within reach so no automated movement is required.
	var actor := NetworkManager.authoritative_actor(1)
	var resident := boot.world_layer.get_child(0).get_node("milo") as InteractionTarget
	actor.global_position = resident.global_position
	var nodes_before := Performance.get_monitor(Performance.OBJECT_NODE_COUNT)
	# Use the shipped catalog for the repeat case. The large catalog is measured
	# above and need not create 500 dialogue cards across each iteration.
	ContentRegistry._definitions.assign(original)
	for index in 100:
		ui._toggle(QuestInterface.Page.QUESTS)
		ui.close()
		ui._toggle(QuestInterface.Page.ACHIEVEMENTS)
		ui.close()
		ui.open_resident(resident, actor)
		ui.close()
		if index % 10 == 0:
			await t.get_tree().process_frame
	await t.get_tree().process_frame
	var nodes_after := Performance.get_monitor(Performance.OBJECT_NODE_COUNT)
	print("QUEST UI LIFECYCLE nodes_before=", nodes_before, " nodes_after=", nodes_after)
	t.assert_true(nodes_after <= nodes_before + 12, "300 opens and closes leave bounded GUI node count")
	t.assert_true(not LocalInputContext.is_gameplay_blocked() and not ui._commands.busy,
		"lifecycle releases modal input and outstanding requests")
	boot.queue_free()
	await t.get_tree().process_frame
	SceneRouter.register_world_layer(null)
	GameSession.start_new_game()
