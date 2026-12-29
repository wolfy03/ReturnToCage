extends RefCounted
## Measures real independently authored definitions, state and Control trees.

const F := preload("res://tests/fixtures/quest_achievement_fixtures.gd")
const T := QuestObjectiveDefinition.ObjectiveType

func run(t: Node) -> void:
	var boot := preload("res://core/boot.tscn").instantiate() as AppRoot
	t.add_child(boot)
	await t.get_tree().process_frame
	QuestAchievementFixtures.established_start()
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
		var quest_refresh := _samples(ui._refresh)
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
		ui.close()
		await t.get_tree().process_frame
		# One statistics change while no journal is open: the toast check and the
		# tracker, then the whole event with its domain work.
		var local := GameSession.get_local_player_id()
		var closed_ui := _samples(func() -> void:
			ui._achievement_changed(local, 0)
			ui._refresh())
		var kill_event := _samples(func() -> void: GameSession.report_quest_event(T.KILL_ENEMY, &"frog", 1))
		var survival_event := _samples(func() -> void:
			GameSession.report_gameplay_event(GameplayEvent.new(T.SURVIVE_DURATION, local, &"survive_seconds", 10)))
		var dialogue := _samples(func() -> void:
			ui._dialogue.discard()
			ui._dialogue.display(&"milo", true, false, ui._rows(false)), 3)
		ui._dialogue.discard()
		await t.get_tree().process_frame
		print("QUEST UI BENCH ", JSON.stringify({"size": size, "quest_open_us": quest_open,
			"quest_refresh_us": quest_refresh, "closed_ui_us": closed_ui, "kill_event_us": kill_event,
			"survival_event_us": survival_event, "dialogue_us": dialogue, "achievement_open_us": achievement_open, "tabs_us": tab_us,
			"selection_us": selection_us, "nodes_delta": Performance.get_monitor(Performance.OBJECT_NODE_COUNT) - baseline_nodes,
			"objects": Performance.get_monitor(Performance.OBJECT_COUNT),
			"static_bytes": Performance.get_monitor(Performance.MEMORY_STATIC),
			"resources": Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)}))
	# Every size-500 achievement with a berry threshold up to 500 unlocks at once.
	var unlock_started := Time.get_ticks_usec()
	GameSession.report_quest_event(T.COLLECT_ITEM, &"berry", 500)
	GameSession.report_quest_event(T.TALK_TO_NPC, &"milo", 1)
	print("QUEST UI MASS UNLOCK us=", Time.get_ticks_usec() - unlock_started, " queued=", ui._feed._queue.size())
	ui._feed.reset()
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

## [median, max] microseconds after one warm-up call.
static func _samples(work: Callable, count := 15) -> Array[int]:
	work.call()
	var times: Array[int] = []
	for index in count:
		var started := Time.get_ticks_usec()
		work.call()
		times.append(Time.get_ticks_usec() - started)
	times.sort()
	return [times[count / 2], times[-1]]
