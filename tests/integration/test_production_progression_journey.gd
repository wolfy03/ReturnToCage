extends RefCounted
## STEP 6.2: the shipped content on the real screens, through viewport input.
## The whole story on foot is tools/test_production_playthrough.py.

const InputProbe := preload("res://tests/integration/test_inventory_windows.gd")
const UIProbe := preload("res://tests/integration/test_quest_achievement_ui.gd")
const T := QuestObjectiveDefinition.ObjectiveType

var _t: Node
var _boot: AppRoot
var _ui: QuestInterface
var _service: QuestReplicationService

func run(t: Node) -> void:
	_t = t
	_boot = preload("res://core/boot.tscn").instantiate() as AppRoot
	t.add_child(_boot)
	await _frame()
	QuestAchievementFixtures.established_start()
	_boot.new_game_button.pressed.emit()
	await _frame()
	_ui = _boot.get_node("UILayer/QuestInterface") as QuestInterface
	_service = _ui._service
	await _test_dialogue()
	await _test_dropped_items()
	await _test_explicit_report()
	await _test_journals()
	_boot.queue_free()
	await _frame()
	SceneRouter.register_world_layer(null)
	GameSession.start_new_game()

func _frame() -> void:
	await _t.get_tree().process_frame

func _talk() -> void:
	var actor := NetworkManager.authoritative_actor(1)
	actor.global_position = (_boot.world_layer.get_child(0).get_node("milo") as InteractionTarget).global_position
	actor.velocity = Vector2.ZERO
	for frame in 3:
		await _t.get_tree().physics_frame
	await InputProbe.key(_t, (InputMap.action_get_events(&"interact")[0] as InputEventKey).physical_keycode)
	await _frame()

func _cards() -> Array:
	return _ui._dialogue._body.get_children().filter(func(node: Node) -> bool: return node is PanelContainer and not node.is_queued_for_deletion()) \
		.map(func(card: Node) -> String: return (card.find_children("*", "Label", true, false)[0] as Label).text)

func _press(title: String, caption: String) -> bool:
	for button: Button in _ui._dialogue.find_children("*", "Button", true, false):
		if button.text != caption or not button.is_visible_in_tree() \
				or (button.get_parent().find_children("*", "Label", false, false)[0] as Label).text != title:
			continue
		for attempt in 10:
			if _ui._dialogue.get_global_rect().encloses(button.get_global_rect()):
				break
			_ui._dialogue.ensure_control_visible(button)
			await _frame()
			await _frame()
		await InputProbe.click(_t, button)
		await _frame()
		return true
	return false

func _test_dialogue() -> void:
	await _talk()
	_t.assert_equal(_cards(), ["Beyond the Drain", "Food for the Road", "Trouble in the Hollow", "Small Supplies", "A Bench Worth Using", "The Forest Pathfinder", "The Torn Address Label"],
		"Milo lists the main quest first and the locked one last")
	_t.assert_true(UIProbe.toasts(_ui).any(func(text: String) -> bool: return text.contains("A Friendly Face")), "meeting Milo is an achievement")
	for title in ["Beyond the Drain", "Food for the Road"]:
		_t.assert_true(await _press(title, "DIALOGUE_ACCEPT"), "Milo offers " + title)
	_t.assert_equal([_service.quest_view(&"sewer_route_survey").status, _service.quest_view(&"berry_supplies").status, _service.quest_view(&"forest_pathfinder").status],
		[&"IN_PROGRESS", &"IN_PROGRESS", &"LOCKED"], "two quests start, the forest waits")
	_t.assert_true(not await _press("The Forest Pathfinder", "DIALOGUE_ACCEPT"), "a locked quest has no button")
	_ui.close()

## Dropping what one already owns and picking it up again is not gathering.
func _test_dropped_items() -> void:
	var player := GameSession.get_local_player()
	var bag := player.inventory
	var service := _t.get_tree().get_first_node_in_group(&"player_item_replication_service") as PlayerItemReplicationService
	var slot := -1
	for index in bag.slots().size():
		if bag.get_slot(index) != null and bag.get_slot(index).item_id == &"berry":
			slot = index
	var owned := bag.count(&"berry")
	for cycle in 3:
		var command := service.make_slot_intent(PlayerItemCommandService.SlotAction.DROP, PlayerItemCommandService.SlotInventory.MAIN, slot, -1, owned)
		_t.assert_true(GameSession.execute_slot_command(1, command).success and bag.count(&"berry") == 0, "drop every berry, cycle %d" % cycle)
		var loot: LootActor
		for node in _boot.world_layer.get_child(0).get_children():
			if node is LootActor and not node.is_queued_for_deletion():
				loot = node
		var manager := _boot.world_layer.get_child(0).get_node("LootSpawnManager") as LootSpawnManager
		var actor := NetworkManager.authoritative_actor(1)
		actor.global_position = loot.global_position
		_t.assert_true(manager.server_try_pickup(1, loot.network_entity_id).success and bag.count(&"berry") == owned, "pick them up again")
		await _frame()
		for index in bag.slots().size():
			if bag.get_slot(index) != null and bag.get_slot(index).item_id == &"berry":
				slot = index
	_t.assert_equal(_service.quest_view(&"berry_supplies").objectives[0].progress, 0, "the berry quest does not move")
	_t.assert_true(not _service.unlock_causes().has(&"first_collection"), "and nothing was gathered")

func _test_explicit_report() -> void:
	GameSession.report_quest_event(T.COLLECT_ITEM, &"berry", 5)
	await _talk()
	_t.assert_equal(_cards()[0], "Food for the Road", "what can be handed in comes first")
	_t.assert_true(await _press("Food for the Road", "DIALOGUE_REPORT"), "an EXPLICIT quest is reported to Milo")
	var before := GameSession.get_local_player().inventory.count(&"mushroom_stew")
	_t.assert_true(await _press("Food for the Road", "DIALOGUE_CLAIM"), "and claimed there")
	_t.assert_true(_service.quest_view(&"berry_supplies").reward_claimed and GameSession.get_local_player().inventory.count(&"mushroom_stew") == before + 1,
		"into the personal bag")
	_ui.close()

func _labels(panel: QuestJournalPanel) -> Array:
	return panel._details.find_children("*", "Label", true, false).map(func(label: Label) -> String: return label.text)

func _test_journals() -> void:
	await InputProbe.key(_t, KEY_L)
	var rows := _ui._achievements._visible_rows
	_t.assert_equal(rows.size(), 13, "the journal lists thirteen achievements")
	var texts := []
	for index in _ui._achievements._list.item_count:
		texts.append(_ui._achievements._list.get_item_text(index))
		texts.append(_ui._achievements._list.get_item_tooltip(index))
	_t.assert_true(texts.has("???  ·  Hidden") and not texts.any(func(text: String) -> bool: return text.contains("Homeward") or text.contains("Seed")),
		"the hidden one gives no clue in the list")
	for index in rows.size():
		if rows[index].id in [&"emergency_escape", &"jaywalking"]:
			var journal := _ui._achievements
			_t.assert_equal(journal._list.get_item_text(index), "???  ·  Hidden", "hidden title")
			_t.assert_equal(journal._list.get_item_tooltip(index), "???  ·  Hidden", "hidden tooltip")
			journal._select(index)
			_t.assert_equal(_labels(journal), ["???", "ACHIEVEMENT_HIDDEN_HINT"], "hidden details")
	for index in rows.size():
		if rows[index].id == &"field_veteran":
			_ui._achievements._select(index)
	var veteran := _labels(_ui._achievements)
	_t.assert_true(veteran.any(func(text: String) -> bool: return text.contains("Sewer Beetle") and text.contains("0 / 5")) \
		and veteran.any(func(text: String) -> bool: return text.contains("0 / 3")), "the veteran shows every condition: %s" % [veteran])
	for index in rows.size():
		if rows[index].id == &"expedition_survivor":
			_ui._achievements._select(index)
	_t.assert_true(_labels(_ui._achievements).any(func(text: String) -> bool: return text.contains("10m 00s")), "survival time reads as minutes")
	_ui.close()
