extends RefCounted

const InputProbe := preload("res://tests/integration/test_inventory_windows.gd")
const F := preload("res://tests/fixtures/quest_achievement_fixtures.gd")
const A := QuestIntentCommand.Action
const T := QuestObjectiveDefinition.ObjectiveType

class DeferredService extends QuestReplicationService:
	var sequence := 0
	var pending: Dictionary[int, QuestIntentCommand] = {}

	func request_talk(target: StringName) -> int:
		sequence += 1
		pending[sequence] = QuestIntentCommand.make(A.TALK, target, 0, sequence, &"settlement", 1)
		return sequence

	func is_intent_pending(value: int) -> bool:
		return pending.has(value)

	func cancel_intent(value: int) -> void:
		if pending.has(value):
			reply(value, &"cancelled")

	func reply(value: int, code: StringName) -> void:
		var command: QuestIntentCommand = pending.get(value)
		if command != null:
			pending.erase(value)
			command_completed.emit(QuestIntentResult.make(command, code == &"ok", code, ""))

func run(t: Node) -> void:
	_controller_contract(t)
	var offered := F.simple_quest(&"step6_personal", QuestDefinition.Scope.PERSONAL)
	offered.title = "A message for Milo"
	offered.objectives.append(F.objective(&"bench", T.UPGRADE_FACILITY, &"workbench", 1, 1))
	offered.start_policy = QuestDefinition.StartPolicy.NPC
	offered.offer_npc_id = &"milo"
	offered.report_required = true
	offered.report_npc_id = &"milo"
	offered.reward_item_ids = [&"berry"]
	offered.reward_amounts = [1]
	var achievement := F.achievement(&"step6_talker", [F.condition(&"talk", F.OCCURRED, T.TALK_TO_NPC, &"milo")])
	achievement.title = "The quiet messenger"
	achievement.hidden = true
	achievement.reward_item_ids = [&"berry"]
	achievement.reward_amounts = [2]
	var gap_quest := F.quest(&"step6_gap_quest", [F.objective(&"scrap", T.COLLECT_ITEM, &"rusty_scrap", 1)],
		QuestDefinition.Scope.PERSONAL)
	var gap_achievement := F.achievement(&"step6_gap_finder", [F.condition(&"scrap", F.OCCURRED, T.COLLECT_ITEM, &"rusty_scrap")])
	var definitions: Array[ContentDefinition] = [offered, achievement, gap_quest, gap_achievement]
	for definition in definitions:
		ContentRegistry._definitions[definition.id] = definition
	var boot := preload("res://core/boot.tscn").instantiate() as AppRoot
	t.add_child(boot)
	await t.get_tree().process_frame
	QuestAchievementFixtures.established_start()
	await InputProbe.click(t, boot.new_game_button)
	var ui := boot.get_node("UILayer/QuestInterface") as QuestInterface
	var service := ui._service
	var actor := NetworkManager.authoritative_actor(1)
	t.assert_true(actor != null, "Quest UI fixture has a living local actor")
	if actor != null:
		await _journey(t, boot, ui, service, actor, offered.id, achievement.id)
		_baseline_gap(t, ui, service, gap_quest.id, gap_achievement.id)
	boot.queue_free()
	await t.get_tree().process_frame
	for definition in definitions:
		ContentRegistry._definitions.erase(definition.id)
	SceneRouter.register_world_layer(null)
	GameSession.start_new_game()

func _controller_contract(t: Node) -> void:
	var service := DeferredService.new()
	var controller := QuestUICommandController.new()
	controller.bind(service)
	var received: Array[StringName] = []
	controller.completed.connect(func(result: QuestIntentResult) -> void: received.append(result.code))
	t.assert_true(controller.submit(A.TALK, &"milo") and controller.busy, "async controller tracks an outstanding request")
	t.assert_true(not controller.submit(A.TALK, &"milo"), "second click while awaiting the reply is ignored")
	var first: QuestIntentCommand = service.pending[1]
	controller.cancel()
	t.assert_true(not controller.busy and received.is_empty(), "closing retires tracking before service cancellation publishes")
	controller.submit(A.TALK, &"milo")
	service.command_completed.emit(QuestIntentResult.make(first, true, &"ok", "late"))
	t.assert_true(controller.busy and received.is_empty(), "old sequence cannot complete a newly opened dialogue")
	service.reply(2, &"timed_out")
	t.assert_true(not controller.busy and received == [&"timed_out"], "timeout restores controls with a structured result")
	controller.submit(A.TALK, &"milo")
	var next_request: Array[bool] = []
	controller.completed.connect(func(_result: QuestIntentResult) -> void:
		next_request.append(controller.submit(A.TALK, &"milo")), CONNECT_ONE_SHOT)
	service.reply(3, &"ok")
	t.assert_true(controller.busy and next_request == [true], "completion can start a distinct next request")
	controller.cancel()
	controller.free()
	service.free()

func _journey(t: Node, boot: AppRoot, ui: QuestInterface, service: QuestReplicationService,
		actor: PlayerActor, quest_id: StringName, achievement_id: StringName) -> void:
	await InputProbe.key(t, KEY_L)
	t.assert_equal(ui._page, QuestInterface.Page.ACHIEVEMENTS, "L opens achievement journal")
	var hidden := service.achievement_view(achievement_id)
	t.assert_true(hidden.concealed and hidden.title.is_empty() and hidden.description.is_empty() \
		and hidden.rewards.is_empty() and hidden.conditions.is_empty() and hidden.progress_ratio == 0.0,
		"hidden display model redacts all clues")
	t.assert_true(LocalInputContext.is_gameplay_blocked() and not t.get_tree().paused, "journal blocks local input without pausing")
	await _capture_page(t, "achievement-hidden")
	await InputProbe.key(t, KEY_ESCAPE)
	t.assert_true(ui._page == QuestInterface.Page.CLOSED and not t.get_tree().paused, "Escape closes only the journal")
	var milo := boot.world_layer.get_child(0).get_node("milo") as InteractionTarget
	actor.global_position = milo.global_position
	actor.velocity = Vector2.ZERO
	for frame in 3:
		await t.get_tree().physics_frame
	var attempts: Array[int] = []
	var on_talk := func(event: GameplayEvent) -> void:
		if event.type == T.TALK_TO_NPC:
			attempts.append(service.request_talk(&"milo"))
	GameSession.subscribe_gameplay_events(on_talk)
	var interact := InputMap.action_get_events(&"interact")[0] as InputEventKey
	await InputProbe.key(t, interact.physical_keycode)
	GameSession.unsubscribe_gameplay_events(on_talk)
	t.assert_equal(attempts, [0], "synchronous TALK observer cannot start duplicate TALK")
	t.assert_true(ui._approved and not ui._commands.busy, "dialogue is approved without a stuck synchronous pending button")
	t.assert_true(service.quest_view(quest_id).run == 0, "opening dialogue leaves acceptance to the player")
	t.assert_true(toasts(ui).any(func(text: String) -> bool: return text.begins_with("Achievement unlocked\n" + _title(achievement_id))) \
		and not ui._feed._toast.is_visible_in_tree(), "live dialogue event queues an achievement toast that waits for the dialogue to close")
	await _capture_page(t, "dialogue")
	var duplicate_accepts: Array[int] = []
	var retry_accept := func(id: StringName) -> void:
		if id == quest_id:
			duplicate_accepts.append(service.request_quest_action(A.ACCEPT, id, 0))
	GameSession.quest_changed.connect(retry_accept)
	var card := _find_card(ui._dialogue, "A message for Milo")
	await _click(t, card, "DIALOGUE_ACCEPT")
	GameSession.quest_changed.disconnect(retry_accept)
	t.assert_equal(duplicate_accepts, [0], "synchronous ACCEPT observer cannot accept again")
	t.assert_equal(service.quest_view(quest_id).run, 1, "dialogue authority starts the first run")
	t.assert_equal(ui._feed.tracked, quest_id, "first accepted quest is tracked locally")
	await InputProbe.key(t, KEY_ESCAPE)
	await InputProbe.key(t, KEY_K)
	t.assert_equal(ui._page, QuestInterface.Page.QUESTS, "K opens quest journal")
	t.assert_true(ui._quests._list.item_count > 0, "active journal lists accepted quest")
	await _capture_page(t, "quest-active")
	var detached := service.quest_view(quest_id)
	detached.objectives[0].progress = 777
	t.assert_true(service.quest_view(quest_id).objectives[0].progress != 777, "view rows cannot mutate canonical progress")
	await InputProbe.key(t, KEY_ESCAPE)
	GameSession.report_quest_event(T.COLLECT_ITEM, &"berry", 1)
	await t.get_tree().process_frame
	var second_stage := service.quest_view(quest_id)
	t.assert_true(second_stage.stage == 1 and second_stage.stage_count == 2 and second_stage.objectives[1].active,
		"quest view advances to the second authored stage")
	t.assert_true(ui._feed._tracker_text.text.contains("Upgrade") and not ui._feed._tracker_text.text.contains("Collect"),
		"tracker switches to the next active objective")
	GameSession.report_quest_event(T.UPGRADE_FACILITY, &"workbench", 1)
	var notices := [ui._feed._toast_text.text] + ui._feed._queue
	t.assert_true(notices.any(func(message: String) -> bool: return message.begins_with("Quest goals completed")),
		"quest completion produces a toast")
	t.assert_equal(service.quest_view(quest_id).status, &"REPORT_REQUIRED", "completed run awaits report")
	await InputProbe.key(t, interact.physical_keycode)
	card = _find_card(ui._dialogue, "A message for Milo")
	await _click(t, card, "DIALOGUE_REPORT")
	t.assert_equal(service.quest_view(quest_id).status, &"REWARD_AVAILABLE", "report action exposes claim")
	var bag := GameSession.get_local_player().inventory
	var before := bag.count(&"berry")
	var duplicate_claims: Array[int] = []
	var retry_claim := func() -> void: duplicate_claims.append(service.request_quest_action(A.CLAIM, quest_id, 1))
	bag.changed.connect(retry_claim, CONNECT_ONE_SHOT)
	card = _find_card(ui._dialogue, "A message for Milo")
	await _click(t, card, "DIALOGUE_CLAIM")
	t.assert_equal(duplicate_claims, [0], "synchronous inventory observer cannot duplicate CLAIM")
	t.assert_equal(bag.count(&"berry"), before + 1, "quest reward paid once into local bag")
	t.assert_equal(ui._feed.tracked, &"", "claim releases tracked quest")
	await InputProbe.key(t, KEY_ESCAPE)
	await InputProbe.key(t, KEY_L)
	for index in ui._achievements._visible_rows.size():
		if ui._achievements._visible_rows[index].id == achievement_id:
			var list := ui._achievements._list
			var at := list.global_position + list.get_item_rect(index).get_center()
			await InputProbe._hover(t, at)
			InputProbe._mouse(t, at, true)
			await t.get_tree().process_frame
			InputProbe._mouse(t, at, false)
			await t.get_tree().process_frame
			t.assert_equal(ui._achievements._selection, achievement_id, "viewport click selects the achievement row")
			break
	var duplicate_achievement: Array[int] = []
	bag.changed.connect(func() -> void:
		duplicate_achievement.append(service.request_achievement_reward(achievement_id)), CONNECT_ONE_SHOT)
	await _click(t, ui._achievements, "ACHIEVEMENT_CLAIM_REWARD")
	t.assert_equal(duplicate_achievement, [0], "synchronous achievement inventory observer cannot claim again")
	t.assert_equal(bag.count(&"berry"), before + 3, "achievement reward paid once into local bag")
	t.assert_equal(service.achievement_view(achievement_id).reward_status, AchievementState.RewardStatus.CLAIMED,
		"achievement journal reads canonical claimed state")
	await InputProbe.key(t, KEY_ESCAPE)
	t.assert_true(service._pending_intents.is_empty() and not LocalInputContext.is_gameplay_blocked(),
		"closing a journal releases command tracking and input")
	var closed_results: Array[QuestIntentResult] = []
	var receive := func(result: QuestIntentResult) -> void: closed_results.append(result)
	service.command_completed.connect(receive)
	var close_during_talk := func(event: GameplayEvent) -> void:
		if event.type == T.TALK_TO_NPC:
			ui.close()
	GameSession.subscribe_gameplay_events(close_during_talk)
	await InputProbe.key(t, interact.physical_keycode)
	GameSession.unsubscribe_gameplay_events(close_during_talk)
	service.command_completed.disconnect(receive)
	t.assert_true(ui._page == QuestInterface.Page.CLOSED and service._local_npc == &"" \
		and not ui._commands.busy, "closing during a synchronous TALK discards the local dialogue generation")
	t.assert_true(closed_results.size() == 1 and closed_results[0].code == &"cancelled",
		"retired TALK publishes cancellation without a late success or follow-up")
	await _capture(t, ui)

## A remote client hears nothing live between its world change and the next
## baseline: the host publishes a return's facts after the world change. The
## same owner's baseline must toast those transitions once; a new session's
## baseline only seeds. The client sync states are driven directly because an
## offline session is always READY.
func _baseline_gap(t: Node, ui: QuestInterface, service: QuestReplicationService,
		quest_id: StringName, achievement_id: StringName) -> void:
	ui._feed.reset()
	ui._reset(false)
	t.assert_true(toasts(ui).is_empty(), "same-owner world change with no new transition makes no toast")
	ui._sync_changed(QuestReplicationService.SyncState.SYNCHRONIZING, "")
	t.assert_true(GameSession.start_quest(quest_id), "gap quest starts while the journal awaits a baseline")
	GameSession.report_quest_event(T.COLLECT_ITEM, &"rusty_scrap", 1)
	t.assert_true(service.quest_view(quest_id).completed and service.achievement_view(achievement_id).unlocked,
		"gap fixture completes the quest and unlocks the achievement")
	t.assert_true(toasts(ui).is_empty(), "updates before the baseline make no toast")
	ui._sync_changed(QuestReplicationService.SyncState.READY, "")
	var shown := toasts(ui)
	for prefix in ["Quest accepted\n", "Quest goals completed\n", "Achievement unlocked\n"]:
		t.assert_equal(shown.filter(func(message: String) -> bool: return message.begins_with(prefix)).size(), 1,
			"same-owner baseline toasts the hidden transition once: " + prefix.strip_edges())
	t.assert_equal(ui._feed.tracked, quest_id, "baseline acceptance is tracked like a live one")
	ui._sync_changed(QuestReplicationService.SyncState.READY, "")
	t.assert_equal(toasts(ui).size(), shown.size(), "a repeated baseline does not replay toasts")
	ui._reset(true)
	t.assert_true(toasts(ui).is_empty() and ui._history_owner == QuestInterface._current_history_owner(),
		"a new session seeds its history silently")

## Every message the feed shows or still holds, in display order.
static func _title(id: StringName) -> String:
	return (ContentRegistry.get_definition(id) as AchievementDefinition).title

static func toasts(ui: QuestInterface) -> Array[String]:
	var result: Array[String] = []
	if ui._feed._toast.visible:
		result.append(ui._feed._toast_text.text)
	result.append_array(ui._feed._queue)
	return result

func _capture_page(t: Node, name: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--quest-ui-evidence="):
			await t.get_tree().process_frame
			await RenderingServer.frame_post_draw
			var path := argument.trim_prefix("--quest-ui-evidence=").path_join(name + ".png")
			t.get_viewport().get_texture().get_image().save_png(path)

func _capture(t: Node, ui: QuestInterface) -> void:
	if DisplayServer.get_name() == "headless":
		return
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--quest-ui-screenshot="):
			await InputProbe.key(t, KEY_L)
			await RenderingServer.frame_post_draw
			t.get_viewport().get_texture().get_image().save_png(argument.trim_prefix("--quest-ui-screenshot="))
			ui.close()

func _click(t: Node, root: Node, caption: String) -> void:
	if root != null:
		for button: Button in root.find_children("*", "Button", true, false):
			if button.text == caption and button.is_visible_in_tree() and not button.disabled:
				var scroll := button.get_parent()
				while scroll != null and not scroll is ScrollContainer:
					scroll = scroll.get_parent()
				if scroll is ScrollContainer:
					scroll.ensure_control_visible(button)
					await t.get_tree().process_frame
				await InputProbe.click(t, button)
				return
	t.assert_true(false, "visible action exists: " + caption)

func _find_card(root: Node, caption: String) -> Node:
	for label: Label in root.find_children("*", "Label", true, false):
		if label.text == caption:
			return label.get_parent()
	return null
