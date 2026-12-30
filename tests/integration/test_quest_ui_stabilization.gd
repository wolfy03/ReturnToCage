extends RefCounted
## STEP 6.1: accept policy, toast lifetime, unlock causes, stage order, archive
## status and modal input, through the real AppRoot, viewport input and scenes.

const InputProbe := preload("res://tests/integration/test_inventory_windows.gd")
const UIProbe := preload("res://tests/integration/test_quest_achievement_ui.gd")
const F := preload("res://tests/fixtures/quest_achievement_fixtures.gd")
const A := QuestIntentCommand.Action
const T := QuestObjectiveDefinition.ObjectiveType
const P := QuestDefinition.StartPolicy
const PERSONAL := QuestDefinition.Scope.PERSONAL
const SYNC := QuestReplicationService.SyncState
const OTHER := &"player_cccccccccccccccccccccccccccccccc"

var _t: Node
var _boot: AppRoot
var _ui: QuestInterface
var _service: QuestReplicationService
var _registered: Array[StringName] = []

func run(t: Node) -> void:
	_t = t
	_register_content()
	_boot = preload("res://core/boot.tscn").instantiate() as AppRoot
	t.add_child(_boot)
	await _frame()
	# The menu is not under test, and a real cursor over a rendered window can
	# take this first click.
	QuestAchievementFixtures.established_start()
	_boot.new_game_button.pressed.emit()
	await _frame()
	_ui = _boot.get_node("UILayer/QuestInterface") as QuestInterface
	_service = _ui._service
	await _test_accept_policy()
	await _test_stage_order()
	await _test_archive_status()
	_test_unlock_cause()
	_test_repeat_history()
	await _test_modal_input()
	await _test_modal_focus()
	await _test_held_toasts()
	await _test_toast_worlds()
	await _test_lifecycle()
	_boot.queue_free()
	await _frame()
	for id in _registered:
		ContentRegistry._definitions.erase(id)
	SceneRouter.register_world_layer(null)
	GameSession.start_new_game()

func _frame() -> void:
	await _t.get_tree().process_frame

func _quest(id: StringName, policy: QuestDefinition.StartPolicy, offer := &"", report := &"",
		objectives: Array[QuestObjectiveDefinition] = []) -> QuestDefinition:
	if objectives.is_empty():
		objectives = [F.objective(&"drop", T.COLLECT_ITEM, &"water_drop")]
	var quest := F.quest(id, objectives, PERSONAL)
	quest.start_policy = policy
	quest.offer_npc_id = offer
	quest.report_npc_id = report
	quest.report_required = not report.is_empty()
	_register(quest)
	return quest

func _register(definition: ContentDefinition) -> void:
	ContentRegistry._definitions[definition.id] = definition
	_registered.append(definition.id)

func _register_content() -> void:
	_quest(&"s61_plain", P.EXPLICIT)
	_quest(&"s61_report", P.EXPLICIT, &"", &"milo").repeatable = true
	_quest(&"s61_npc", P.NPC, &"milo")
	_quest(&"s61_npc_split", P.NPC, &"milo", &"pip")
	_quest(&"s61_npc_other", P.NPC, &"pip", &"milo")
	var never := _quest(&"s61_never", P.NPC, &"pip")
	_quest(&"s61_auto", P.AUTO).prerequisite_quest_ids = [never.id]
	_quest(&"s61_locked", P.EXPLICIT, &"", &"milo").prerequisite_quest_ids = [never.id]
	_quest(&"s61_child", P.EXPLICIT, &"", &"milo")
	never.follow_up_quest_ids = [&"s61_child"]
	_quest(&"s61_stages", P.EXPLICIT, &"", &"", [
		F.objective(&"a", T.COLLECT_ITEM, &"berry", 1, 0), F.objective(&"b", T.TALK_TO_NPC, &"milo", 1, 1),
		F.objective(&"c", T.COLLECT_ITEM, &"moss_fiber", 1, 0), F.objective(&"d", T.KILL_ENEMY, &"sewer_beetle", 1, 2)])
	_quest(&"s61_gap", P.EXPLICIT).repeatable = true
	for name in ["paid", "unpaid", "repeat_lost", "repeat_resumed", "other_owner", "limit"]:
		_quest(StringName("s61_archive_" + name), P.EXPLICIT).repeatable = name.begins_with("repeat") or name == "limit"
	_quest(&"s61_archive_shared", P.EXPLICIT).scope = QuestDefinition.Scope.PARTY
	for entry: Array in [[&"s62_frog", T.KILL_ENEMY, &"frog"], [&"s62_talk", T.TALK_TO_NPC, &"milo"]]:
		var earned := F.achievement(entry[0], [F.condition(&"once", F.OCCURRED, entry[1], entry[2])])
		earned.title = String(entry[0])
		_register(earned)
	var returned := F.achievement(&"s61_returned", [F.condition(&"return", F.OCCURRED, T.COMPLETE_ADVENTURE, &"sewer_region")])
	returned.title = "s61_returned"
	_register(returned)

## Real engine screens for the report; nothing in a headless or default run.
func _shot(name: String) -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--quest-ui-evidence=") and DisplayServer.get_name() != "headless":
			await _frame()
			await RenderingServer.frame_post_draw
			_t.get_viewport().get_texture().get_image().save_png(argument.trim_prefix("--quest-ui-evidence=").path_join(name + ".png"))

func _evidence() -> bool:
	return Array(OS.get_cmdline_user_args()).any(func(argument: String) -> bool: return argument.begins_with("--quest-ui-evidence="))

func _toasts(prefix := "") -> Array:
	return UIProbe.toasts(_ui).filter(func(text: String) -> bool: return text.begins_with(prefix))

func _reach_milo() -> void:
	var actor := NetworkManager.authoritative_actor(1)
	actor.global_position = (_boot.world_layer.get_child(0).get_node("milo") as InteractionTarget).global_position
	actor.velocity = Vector2.ZERO
	for frame in 3:
		await _t.get_tree().physics_frame

func _talk() -> void:
	await _reach_milo()
	await InputProbe.key(_t, (InputMap.action_get_events(&"interact")[0] as InputEventKey).physical_keycode)
	await _frame()

## The dialogue button of one quest, found the way a player sees it.
func _choice(quest_id: StringName, caption: String) -> Button:
	for button: Button in _ui._dialogue.find_children("*", "Button", true, false):
		if button.text == caption and button.is_visible_in_tree() and not button.disabled:
			for label: Label in button.get_parent().find_children("*", "Label", false, false):
				if label.text == String(quest_id):
					return button
	return null

## A scroll is laid out a frame later. A click sent before that lands outside the
## list, or outside the dialogue and closes it.
func _scroll_to(button: Button) -> bool:
	for attempt in 10:
		if _ui._dialogue.get_global_rect().encloses(button.get_global_rect()):
			return true
		_ui._dialogue.ensure_control_visible(button)
		await _frame()
		await _frame()
	return false

func _press(quest_id: StringName, caption: String) -> bool:
	var button := _choice(quest_id, caption)
	if button == null:
		return false
	if not await _scroll_to(button):
		return false
	await InputProbe.click(_t, button)
	await _frame()
	return true

func _test_accept_policy() -> void:
	await _talk()
	_t.assert_true(_ui._approved, "S6.1 accept fixture opens an approved conversation")
	for id in [&"s61_plain", &"s61_report", &"s61_npc", &"s61_npc_split"]:
		_t.assert_true(_choice(id, "DIALOGUE_ACCEPT") != null, "Milo offers %s" % id)
	_t.assert_true(await _scroll_to(_choice(&"s61_report", "DIALOGUE_ACCEPT")), "the reported quest's button can be scrolled into view")
	await _shot("explicit-report-accept")
	for id in [&"s61_npc_other", &"s61_auto", &"s61_locked", &"s61_child"]:
		_t.assert_true(_choice(id, "DIALOGUE_ACCEPT") == null, "Milo does not offer %s" % id)
	for id in [&"s61_plain", &"s61_npc", &"s61_npc_split"]:
		_t.assert_true(await _press(id, "DIALOGUE_ACCEPT") and _service.quest_view(id).run == 1, "the button starts run 1 of %s" % id)
	# The reported repeatable quest goes through both runs on dialogue buttons.
	for run in [1, 2]:
		var pressed := await _press(&"s61_report", "DIALOGUE_ACCEPT" if run == 1 else "DIALOGUE_ACCEPT_AGAIN")
		_t.assert_true(pressed and _service.quest_view(&"s61_report").run == run,
			"EXPLICIT quest with a report NPC is accepted at the resident, run %d" % run)
		GameSession.report_quest_event(T.COLLECT_ITEM, &"water_drop", 1)
		await _frame()
		_t.assert_true(await _press(&"s61_report", "DIALOGUE_REPORT"), "run %d is reported to Milo" % run)
		_t.assert_true(await _press(&"s61_report", "DIALOGUE_CLAIM"), "run %d is claimed" % run)
	var results: Array[QuestIntentResult] = []
	var record := func(result: QuestIntentResult) -> void: results.append(result)
	_service.command_completed.connect(record)
	_service.request_quest_action(A.ACCEPT, &"s61_report", 1)
	_t.assert_true(results.size() == 1 and results[0].code == &"run_changed" and _service.quest_view(&"s61_report").run == 2,
		"an outdated expected run cannot start another run")
	_service.request_quest_action(A.ACCEPT, &"s61_npc_other", 0)
	_t.assert_true(not results[-1].success and _service.quest_view(&"s61_npc_other").run == 0, "the authority refuses another resident's offer")
	_service.request_quest_action(A.ACCEPT, &"s61_auto", 0)
	_t.assert_true(not results[-1].success, "the authority refuses a manual AUTO start")
	NetworkManager.authoritative_actor(1).global_position.x += 400
	for frame in 3:
		await _t.get_tree().physics_frame
	_service.request_quest_action(A.ACCEPT, &"s61_report", 2)
	_t.assert_true(not results[-1].success and _service.quest_view(&"s61_report").run == 2, "the authority refuses an accept out of reach")
	_service.command_completed.disconnect(record)
	_ui.close()

func _test_stage_order() -> void:
	var definition := ContentRegistry.get_definition(&"s61_stages") as QuestDefinition
	var authored := definition.objectives.map(func(o: QuestObjectiveDefinition) -> StringName: return o.objective_id)
	GameSession.start_quest(definition.id)
	var state := GameSession.progression.get_quest_state(definition.id, GameSession.get_local_player_id(), ContentRegistry)
	var before := QuestSaveCodec.to_v6(state)
	_ui._quests._selection = definition.id
	await InputProbe.key(_t, KEY_K)
	var lines := _details()
	var order := ["Stage 1 / 3 · Current", "Collect · Wild Berry", "Collect · Moss", "Stage 2 / 3", "Talk to", "Stage 3 / 3", "Defeat"]
	var at := -1
	var ordered := true
	for expected in order:
		var next := -1
		for index in range(at + 1, lines.size()):
			if lines[index].contains(expected):
				next = index
				break
		ordered = ordered and next > at
		at = next
	_t.assert_true(ordered, "objectives are grouped by stage in authored order: %s" % [lines])
	_t.assert_equal(lines.filter(func(line: String) -> bool: return line.begins_with("Stage ")).size(), 3, "each stage has one heading")
	_t.assert_equal(definition.objectives.map(func(o: QuestObjectiveDefinition) -> StringName: return o.objective_id), authored,
		"display leaves the authored objective order alone")
	_t.assert_equal(QuestSaveCodec.to_v6(state), before, "display leaves the quest record alone")
	_ui._track(definition.id)
	await _frame()
	var tracker := _ui._feed._tracker_text.text
	_t.assert_true(tracker.find("Berry") > 0 and tracker.find("Moss") > tracker.find("Berry") and not tracker.contains("Talk to"),
		"the tracker shows only the active stage in the same order")
	GameSession.report_quest_event(T.COLLECT_ITEM, &"berry", 1)
	GameSession.report_quest_event(T.COLLECT_ITEM, &"moss_fiber", 1)
	await _frame()
	_t.assert_true(_details().has("Stage 2 / 3 · Current") and _details().has("Stage 1 / 3"), "a finished stage stays listed and the next is current")
	GameSession.report_quest_event(T.TALK_TO_NPC, &"milo", 1)
	GameSession.report_quest_event(T.KILL_ENEMY, &"sewer_beetle", 1)
	await _frame()
	_t.assert_true(not _details().any(func(line: String) -> bool: return line.contains("Current")), "a completed quest has no current stage")
	_ui.close()

func _details() -> Array:
	return _ui._quests._details.find_children("*", "Label", true, false).map(func(label: Label) -> String: return label.text)

func _record(id: StringName, run: int, paid: bool) -> Dictionary:
	return {"quest_id": String(id), "run_id": run, "completion_count": run if paid else run - 1, "claimed_count": run if paid else run - 1,
		"completed": paid, "reported": paid, "reward_claimed": paid, "progress_by_objective_id": {"drop": 1 if paid else 0}}

func _archive(name: String, run: int, paid: bool) -> Dictionary:
	var id := StringName("s61_archive_" + name)
	return QuestSaveCodec.archive_entry(String(id), QuestSaveCodec.ARCHIVE_DEFINITION_REMOVED, 6, _record(id, run, paid))

func _test_archive_status() -> void:
	var progression := GameSession.progression
	var local := GameSession.get_local_player_id()
	var own := progression.get_personal_progression(local)
	own.archived_quests.append_array([_archive("paid", 1, true), _archive("unpaid", 1, false), _archive("repeat_lost", 4, true),
		_archive("repeat_resumed", 3, true)])
	progression.ensure_personal_progression(OTHER).archived_quests.append(_archive("other_owner", 1, true))
	progression.archived_shared_quests.append(_archive("shared", 1, true))
	for name in ["repeat_resumed", "limit"]:
		var id := StringName("s61_archive_" + name)
		var state := QuestState.new(id)
		state.initialize(ContentRegistry.get_definition(id))
		state.apply_record(_record(id, 3 if name == "repeat_resumed" else QuestObjectiveDefinition.MAX_AMOUNT, true))
		own.quest_states[id] = state
	var expected := {
		"paid": [&"PROTECTED_HISTORY", false, 2], "unpaid": [&"AVAILABLE", true, 1],
		"repeat_lost": [&"PROTECTED_HISTORY", false, 2], "repeat_resumed": [&"REPEATABLE_AVAILABLE", true, 1],
		"other_owner": [&"AVAILABLE", true, 1], "shared": [&"PROTECTED_HISTORY", false, 2], "limit": [&"REWARD_CLAIMED", false, 2]}
	await _talk()
	for name: String in expected:
		var id := StringName("s61_archive_" + name)
		var view := _service.quest_view(id)
		_t.assert_equal([view.status, view.can_accept, QuestJournalPanel.quest_tab(view)], expected[name], "archive status agrees with eligibility: " + name)
		var button := _choice(id, "DIALOGUE_ACCEPT_AGAIN" if view.run > 0 else "DIALOGUE_ACCEPT")
		_t.assert_equal(button != null, expected[name][1], "dialogue button agrees with eligibility: " + name)
		var run: int = view.run
		var accepted := GameSession.start_quest_command(id, local, QuestInteractionContext.new(&"milo", local), run)
		_t.assert_equal(accepted.success, expected[name][1], "the authority agrees with the display: " + name)
	_t.assert_equal([GameSession.can_start_quest(&"s61_archive_paid").code, GameSession.can_start_quest(&"s61_archive_repeat_lost").code,
		GameSession.can_start_quest(&"s61_archive_limit").code, GameSession.can_start_quest(&"s61_locked").code],
		[&"reward_already_claimed", &"archived_history_protected", &"run_limit_reached", &"prerequisite_incomplete"],
		"eligibility refusals carry a reason code")
	# A client mirror has no archive: its button may be live while the host refuses.
	var command := QuestIntentCommand.make(A.ACCEPT, &"s61_archive_repeat_lost", 0, 1, &"settlement", 1)
	var refusal := GameSession.can_start_quest(&"s61_archive_repeat_lost")
	_ui._command_completed(QuestIntentResult.make(command, false, refusal.code, refusal.message))
	await _frame()
	_t.assert_true(_ui._status.visible and _ui._status.text.contains("history"), "a host refusal shows its archive reason")
	_ui.close()
	await InputProbe.key(_t, KEY_K)
	_ui._quests._selection = &"s61_archive_paid"
	await InputProbe.click(_t, _ui._quests.get_child(1).get_child(2))
	_t.assert_true(_ui._quests._selection == &"s61_archive_paid" and _details().any(func(line: String) -> bool: return line.begins_with("Protected history")),
		"the Completed tab lists the protected quest")
	await _shot("archive-protected")
	await InputProbe.click(_t, _ui._quests.get_child(1).get_child(0))
	_t.assert_true(progression.get_quest_state(&"s61_archive_repeat_lost", local, ContentRegistry) == null, "the refusal changes no canonical state")
	_ui.close()
	var path := "user://s61_archive_%d.json" % Time.get_ticks_usec()
	_t.assert_true(SaveManager.save_game(path) and SaveManager.load_game(path) and SceneRouter.go_to_settlement(), "archives survive Save v6")
	_t.assert_equal([_service.quest_view(&"s61_archive_paid").status, _service.quest_view(&"s61_archive_shared").status],
		[&"PROTECTED_HISTORY", &"PROTECTED_HISTORY"], "protection is the same after a load")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func _test_unlock_cause() -> void:
	_ui._reset(true)
	var state := GameSession.get_achievement_system().state_for(GameSession.get_local_player_id())
	var live := F.achievement(&"s61_live", [F.condition(&"never", F.STAT, T.KILL_ENEMY, &"frog", 99)])
	var derived := F.achievement(&"s61_derived", [F.condition(&"never", F.STAT, T.KILL_ENEMY, &"frog", 99)])
	for definition in [live, derived]:
		_register(definition)
	state.unlock(live.id, 1, false, AchievementState.Cause.LIVE_EVENT)
	state.unlock(derived.id, 1, false, AchievementState.Cause.REEVALUATION)
	_ui._live_achievements()
	_t.assert_equal([_toasts("Achievement unlocked\nS 61 Live").size() + _toasts("Achievement unlocked\nS61 Live").size(),
		_toasts("Achievement unlocked").size()], [1, 1], "only the live unlock toasts: %s" % [_toasts()])
	_t.assert_true(_service.achievement_view(derived.id).unlocked, "a re-evaluated unlock is still shown as earned")
	_ui._live_achievements()
	_t.assert_equal(_toasts("Achievement unlocked").size(), 1, "known unlocks never toast again")

func _gap_toasts() -> Array:
	return _toasts().filter(func(text: String) -> bool: return text.ends_with("\ns61_gap")) \
		.map(func(text: String) -> String: return text.get_slice("\n", 0))

## Several facts between two baselines: totals tell what happened.
func _test_repeat_history() -> void:
	var id := &"s61_gap"
	var local := GameSession.get_local_player_id()
	GameSession.start_quest(id)
	_ui._feed.reset()
	_ui._sync_changed(SYNC.SYNCHRONIZING, "")
	GameSession.report_quest_event(T.COLLECT_ITEM, &"water_drop", 1)
	GameSession.claim_quest_reward_command(id, local, 1)
	_t.assert_true(GameSession.start_quest(id) and _service.quest_view(id).run == 2, "gap fixture closes run 1 and opens run 2")
	_ui._sync_changed(SYNC.READY, "")
	_t.assert_equal(_gap_toasts(),
		["Quest goals completed", "Quest reward claimed", "Quest accepted"], "the hidden run is told once, in order")
	_ui._feed.reset()
	_ui._sync_changed(SYNC.READY, "")
	_t.assert_true(_toasts().is_empty(), "the same baseline adds nothing")
	_ui._sync_changed(SYNC.SYNCHRONIZING, "")
	for run in [2, 3]:
		GameSession.report_quest_event(T.COLLECT_ITEM, &"water_drop", 1)
		GameSession.claim_quest_reward_command(id, local, run)
		GameSession.start_quest(id)
	_ui._sync_changed(SYNC.READY, "")
	_t.assert_equal(_gap_toasts(),
		["Quest goals completed ×2", "Quest reward claimed ×2", "Quest accepted"], "several hidden runs are summed, not invented")
	_ui._feed.reset()

func _test_modal_input() -> void:
	var hud := _boot.get_node("UILayer/GameHUD")
	var items := hud.inventory_presenter as InventoryPresenter
	var blocked: Array[bool] = []
	var watch := func(value: bool) -> void: blocked.append(value)
	await InputProbe.key(_t, KEY_I)
	await InputProbe.key(_t, KEY_P)
	_t.assert_true(items.inventory_window.visible and items.equipment_window.visible, "inventory and equipment stay open together")
	var view := items.inventory_window.slots[0]
	view.item_hovered.emit(view)
	LocalInputContext.gameplay_input_blocked_changed.connect(watch)
	await InputProbe.key(_t, KEY_K)
	_t.assert_true(_ui._page == QuestInterface.Page.QUESTS and not items.inventory_window.visible and not items.equipment_window.visible \
		and not items.tooltip.visible, "a journal replaces the item windows and their tooltip")
	await _shot("journal-replaced-inventory")
	await InputProbe.key(_t, KEY_L)
	_t.assert_equal(_ui._page, QuestInterface.Page.ACHIEVEMENTS, "L switches journals")
	await InputProbe.key(_t, KEY_I)
	await InputProbe.key(_t, KEY_P)
	_t.assert_true(not items.inventory_window.visible and not items.equipment_window.visible, "item shortcuts do nothing under a journal")
	_t.assert_equal(blocked, [], "gameplay input never reopens while screens switch")
	await InputProbe.key(_t, KEY_ESCAPE)
	_t.assert_true(_ui._page == QuestInterface.Page.CLOSED and not _t.get_tree().paused and blocked == [false],
		"one Escape closes the journal and nothing else")
	LocalInputContext.gameplay_input_blocked_changed.disconnect(watch)
	# A held attack stays disarmed until it is released after the last screen closes.
	await InputProbe.key(_t, KEY_K)
	InputProbe._parse_key(KEY_J, true)
	await _frame()
	_ui.close()
	_t.assert_true(Input.is_action_pressed(&"primary_attack") and not LocalInputContext.is_action_rearmed(&"primary_attack"),
		"an attack held through a journal is not rearmed by closing it")
	InputProbe._parse_key(KEY_J, false)
	await _frame()
	_t.assert_true(LocalInputContext.is_action_rearmed(&"primary_attack"), "releasing the attack rearms it")
	# Amount entry keeps the keyboard.
	await InputProbe.key(_t, KEY_I)
	items.inventory_window._split_dialog.popup_centered(Vector2i(250, 110))
	items.inventory_window._split_amount.grab_focus()
	await _frame()
	await InputProbe.key(_t, KEY_K, 107)
	await InputProbe.key(_t, KEY_L, 108)
	_t.assert_true(_ui._page == QuestInterface.Page.CLOSED and items.inventory_window._split_dialog.visible,
		"journal shortcuts do not interrupt amount entry")
	await InputProbe.key(_t, KEY_ESCAPE)
	_t.assert_true(not items.inventory_window._split_dialog.visible and items.inventory_window.visible, "Escape closes only the amount dialog")
	await InputProbe.key(_t, KEY_ESCAPE)
	_t.assert_true(not items.inventory_window.visible and not _t.get_tree().paused, "the next Escape closes the inventory")
	# Focus left on a covered button must not answer the keyboard.
	var covered := Button.new()
	covered.text = "covered"
	covered.position = Vector2(500, 300)
	var presses: Array[bool] = []
	covered.pressed.connect(func() -> void: presses.append(true))
	hud.add_child(covered)
	covered.grab_focus()
	await InputProbe.key(_t, KEY_K)
	await InputProbe.key(_t, KEY_ENTER)
	await InputProbe.key(_t, KEY_SPACE)
	covered.grab_focus()
	await InputProbe.key(_t, KEY_ENTER)
	_t.assert_true(presses.is_empty(), "a covered button receives neither Enter nor Space")
	if _ui._page == QuestInterface.Page.CLOSED:
		await InputProbe.key(_t, KEY_K)
	await InputProbe.key(_t, KEY_TAB)
	var focus := _t.get_viewport().gui_get_focus_owner()
	_t.assert_true(focus != null and _ui._modal.is_ancestor_of(focus), "Tab stays inside the modal")
	_ui.close()
	covered.queue_free()
	await InputProbe.key(_t, KEY_K)
	InputProbe._mouse(_t, Vector2(4, 300), true)
	InputProbe._mouse(_t, Vector2(4, 300), false)
	await _frame()
	_t.assert_true(_ui._page == QuestInterface.Page.CLOSED and not LocalInputContext.is_gameplay_blocked(), "an outside click closes the journal")
	await _talk()
	for key in [KEY_K, KEY_L, KEY_I, KEY_P]:
		await InputProbe.key(_t, key)
	_t.assert_true(_ui._page == QuestInterface.Page.DIALOGUE and not items.inventory_window.visible and not items.equipment_window.visible,
		"shortcuts do not replace a conversation")
	await InputProbe.key(_t, KEY_ESCAPE)
	_t.assert_true(_ui._page == QuestInterface.Page.CLOSED and not LocalInputContext.is_gameplay_blocked() \
		and _service._pending_intents.is_empty(), "leaving the conversation releases input and requests")

## STEP 6.2: only the modal's own controls keep focus while a screen is open.
func _test_modal_focus() -> void:
	await InputProbe.key(_t, KEY_K)
	var launcher := _ui._launcher.get_child(0) as Button
	var presses: Array[bool] = []
	var record := func() -> void: presses.append(true)
	launcher.pressed.connect(record)
	# The launcher shares the modal's canvas layer, so only its position below the
	# modal says that it is covered.
	_ui._launcher.show()
	launcher.grab_focus()
	await _frame()
	await InputProbe.key(_t, KEY_SPACE)
	_t.assert_true(presses.is_empty(), "a covered launcher button does not answer the keyboard")
	var focus := _t.get_viewport().gui_get_focus_owner()
	_t.assert_true(focus == null or _ui._modal.is_ancestor_of(focus), "focus returns to the modal from the same layer")
	launcher.pressed.disconnect(record)
	if _ui._page == QuestInterface.Page.CLOSED:
		await InputProbe.key(_t, KEY_K)
	_ui._close_button.grab_focus()
	var outside := 0
	var visited := {}
	for step in 30:
		await InputProbe.key(_t, KEY_TAB)
		await _frame()
		focus = _t.get_viewport().gui_get_focus_owner()
		outside += int(focus == null or not _ui._modal.is_ancestor_of(focus))
		visited[focus] = true
	_t.assert_true(outside == 0 and visited.size() > 2, "thirty Tabs walk the modal and never leave it: %d outside, %d controls" % [outside, visited.size()])
	# A redirect requested for one screen must not choose a control of the next.
	var covered := Button.new()
	_boot.get_node("UILayer/GameHUD").add_child(covered)
	_t.get_viewport().gui_release_focus()
	covered.grab_focus()
	_ui._toggle(QuestInterface.Page.ACHIEVEMENTS)
	await _frame()
	_t.assert_true(_ui._page == QuestInterface.Page.ACHIEVEMENTS and _t.get_viewport().gui_get_focus_owner() == null,
		"a deferred redirect belongs to the screen that asked for it")
	covered.grab_focus()
	_ui.close()
	await _frame()
	_t.assert_true(_t.get_viewport().gui_get_focus_owner() == null, "closing leaves no focus behind")
	# A dialog above the journal keeps its own focus.
	await InputProbe.key(_t, KEY_K)
	var above := CanvasLayer.new()
	above.layer = _ui.layer + 1
	var confirm := Button.new()
	above.add_child(confirm)
	_boot.add_child(above)
	confirm.grab_focus()
	await _frame()
	_t.assert_equal(_t.get_viewport().gui_get_focus_owner(), confirm, "a screen above the journal keeps its focus")
	above.queue_free()
	covered.queue_free()
	_ui.close()
	await _frame()

func _wait_seconds(seconds: float) -> void:
	var until := Time.get_ticks_msec() + int(seconds * 1000)
	while Time.get_ticks_msec() < until:
		await _frame()

## STEP 6.2: a toast under an open journal or conversation waits with the time
## it had left; nobody can read it there.
func _test_held_toasts() -> void:
	var feed := _ui._feed
	feed.reset()
	var held := 10.5 if _evidence() else 4.0
	feed.notify("Held", "shown")
	feed.notify("Held", "waiting")
	await _wait_seconds(0.6)
	await InputProbe.key(_t, KEY_K)
	await _shot("toast-held-by-journal")
	var elapsed := feed._animation.get_total_elapsed_time()
	GameSession.report_quest_event(T.KILL_ENEMY, &"frog", 1)
	_t.assert_equal(_toasts("Achievement unlocked\ns62_frog").size(), 1, "an unlock under an open journal is queued: %s" % [_toasts()])
	for cycle in 6:
		_ui._toggle(QuestInterface.Page.ACHIEVEMENTS if cycle % 2 == 0 else QuestInterface.Page.QUESTS)
		await _frame()
	await _wait_seconds(held)
	_t.assert_equal(_toasts().slice(0, 2), ["Held\nshown", "Held\nwaiting"], "no toast is spent behind an open journal")
	_t.assert_true(feed._animation != null and is_equal_approx(feed._animation.get_total_elapsed_time(), elapsed)
		and not feed._toast.is_visible_in_tree(), "the covered toast is hidden and its time stands still")
	_ui.close()
	_t.assert_true(feed._toast.is_visible_in_tree() and feed._toast_text.text == "Held\nshown", "closing the journal shows the same toast again")
	await _shot("toast-resumed")
	await _wait_seconds(1.0)
	_t.assert_true(feed._toast_text.text == "Held\nshown" and feed._animation.get_total_elapsed_time() < 2.5, "with the time it had left, not a new turn")
	await _wait_seconds(2.4)
	_t.assert_equal(feed._toast_text.text, "Held\nwaiting", "then the next one")
	# A conversation: the talk itself earns the unlock.
	feed.reset()
	GameSession.get_achievement_system().state_for(GameSession.get_local_player_id()).unlocked.erase(&"s62_talk")
	_ui._known_unlocks.erase(&"s62_talk")
	await _talk()
	_t.assert_equal(_toasts("Achievement unlocked\ns62_talk").size(), 1, "talking to Milo earns an unlock: %s" % [_toasts()])
	_t.assert_true(_ui._approved and not feed._toast.is_visible_in_tree(), "the conversation covers it")
	for index in 20:
		feed.notify("Overflow", str(index))
	_t.assert_equal(feed._queue.size(), QuestHUDFeed.MAX_QUEUED, "a held queue keeps its bound")
	await InputProbe.key(_t, KEY_ESCAPE)
	_t.assert_true(feed._toast.is_visible_in_tree() and feed._toast_text.text.begins_with("Achievement unlocked"), "leaving the conversation shows it")
	# A new session while a screen is open starts empty and unheld.
	await InputProbe.key(_t, KEY_L)
	feed.notify("Held", "old session")
	GameSession.start_new_game()
	await _frame()
	_t.assert_true(_ui._page == QuestInterface.Page.CLOSED and _toasts().is_empty() and feed._animation == null, "a new session drops held toasts")
	feed.notify("Fresh", "toast")
	_t.assert_true(feed._toast.is_visible_in_tree(), "and shows its own at once")
	feed.reset()
	SceneRouter.go_to_settlement()
	await _frame()

## Real offline expeditions. Queued toasts belong to the session, not the world.
func _test_toast_worlds() -> void:
	_ui._feed.reset()
	for index in 3:
		_ui._feed.notify("Earlier", str(index))
	# A load longer than a whole toast.
	SceneRouter.transition_started.connect(func(_id: StringName) -> void: OS.delay_msec(4000), CONNECT_ONE_SHOT)
	_t.assert_true(NetworkManager.request_enter_region(&"sewer_gate", &"sewer_region").success, "toast fixture enters the roadside")
	_t.assert_equal(_toasts("Earlier").size(), 3, "entering an expedition keeps the shown and queued toasts")
	for index in 4:
		await _frame()
	_t.assert_equal(_toasts("Earlier"), ["Earlier\n0", "Earlier\n1", "Earlier\n2"], "the load itself does not spend toast time")
	_t.assert_true(_ui._feed._animation != null and _ui._feed._animation.is_running(), "the shown toast continues in the new world")
	for road in ExpeditionRoute.ROADS:
		var traveler := NetworkManager.authoritative_actor(1)
		var passage := ExpeditionRoute.forward_passage(road)
		traveler.global_position = (traveler.get_parent().get_node(NodePath(passage)) as InteractionTarget).global_position
		_t.assert_true(NetworkManager.request_enter_region(passage, ExpeditionRoute.destination(road, passage)).success, "cross " + road)
	NetworkManager.request_return_to_settlement()
	_t.assert_equal(SceneRouter.current_world_id(), &"settlement", "toast fixture returns by an escape")
	_t.assert_equal([_toasts("Earlier").size(), _toasts("Achievement unlocked\ns61_returned").size()], [3, 1], "the return adds its unlock behind the waiting toasts")
	for index in 30:
		await _frame()
	await _shot("toast-after-return")
	GameSession.get_local_player().inventory.add_item(&"return_seed", 1)
	NetworkManager.request_enter_region(&"sewer_gate", &"sewer_region")
	_t.assert_true(NetworkManager._finish_offline_return(AdventureSession.Result.RETURN_ITEM_ESCAPE, true).success, "toast fixture returns by a seed")
	_t.assert_equal([_toasts("Earlier").size(), _toasts("Achievement unlocked\ns61_returned").size()], [3, 1], "a second return repeats nothing")
	for index in 20:
		_ui._feed.notify("Overflow", str(index))
	_t.assert_equal(_ui._feed._queue.size(), QuestHUDFeed.MAX_QUEUED, "the queue stays bounded")
	var path := "user://s61_toasts_%d.json" % Time.get_ticks_usec()
	_t.assert_true(SaveManager.save_game(path), "toast fixture saves")
	_t.assert_true(SaveManager.load_game(path) and _toasts().is_empty(), "a load drops the previous session's toasts")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	_ui._feed.notify("Earlier", "again")
	GameSession.start_new_game()
	_t.assert_true(_toasts().is_empty() and _ui._feed._animation == null, "a new game drops them too")
	for cycle in 100:
		_ui._feed.notify("Cycle", str(cycle))
		_ui._feed.reset()
	_t.assert_true(_ui._feed._animation == null and _toasts().is_empty(), "repeated resets leave no animation behind")

## Screens, worlds and sessions again and again: nothing may pile up.
func _test_lifecycle() -> void:
	var items := _boot.get_node("UILayer/GameHUD").inventory_presenter as InventoryPresenter
	await _frame()
	await _frame()
	var connections := func() -> Array:
		return [GameSession.quest_state_changed, GameSession.player_world_changed, GameSession.session_reset, _service.command_completed,
			_t.get_viewport().gui_focus_changed].map(func(event: Signal) -> int: return event.get_connections().size())
	var before: Array = connections.call()
	var nodes := Performance.get_monitor(Performance.OBJECT_NODE_COUNT)
	for cycle in 100:
		items._toggle(items.inventory_window)
		_ui._toggle(QuestInterface.Page.QUESTS if cycle % 2 == 0 else QuestInterface.Page.ACHIEVEMENTS)
		_ui.close()
		if cycle % 10 == 0:
			await _frame()
	for cycle in 5:
		NetworkManager.request_enter_region(&"sewer_gate", &"sewer_region")
		await _frame()
		NetworkManager.request_return_to_settlement()
		await _frame()
	for cycle in 20:
		_ui._feed.notify("Cycle", str(cycle))
		GameSession.start_new_game()
		SceneRouter.go_to_settlement()
		await _frame()
	await _frame()
	await _frame()
	_t.assert_equal(connections.call(), before, "repeated screens, worlds and sessions leave no extra connections")
	_t.assert_true(Performance.get_monitor(Performance.OBJECT_NODE_COUNT) <= nodes + 12, "and no extra nodes: %d -> %d" % [
		nodes, Performance.get_monitor(Performance.OBJECT_NODE_COUNT)])
	_t.assert_true(not LocalInputContext.is_gameplay_blocked() and not _ui._commands.busy and _service._pending_intents.is_empty() \
		and _toasts().is_empty() and _ui._feed._animation == null, "and no input owner, request or toast")
