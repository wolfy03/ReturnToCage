extends Node
## Real AppRoot and actual ENet, with viewport input on each participant.

const F := preload("res://tests/fixtures/quest_achievement_fixtures.gd")
const InputProbe := preload("res://tests/integration/test_inventory_windows.gd")
const T := QuestObjectiveDefinition.ObjectiveType
const QUEST := &"gui_probe_shared"
const ACHIEVEMENT := &"gui_probe_personal"
const RETURNED := &"gui_probe_returned"
const LIMIT := 12000

var _directory: String
var _index: int
var _players: int
var _boot: AppRoot
var _ui: QuestInterface
var _failed := false

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	_directory = args[0]
	_index = int(args[1])
	_players = int(args[2])
	var port := int(args[3])
	var quest := F.quest(QUEST, [F.objective(&"pickup", T.COLLECT_ITEM, &"berry", 2)], QuestDefinition.Scope.PARTY)
	quest.offer_npc_id = &"milo"
	quest.start_policy = QuestDefinition.StartPolicy.NPC
	quest.report_required = true
	quest.report_npc_id = &"milo"
	quest.reward_item_ids = [&"mushroom_stew"]
	quest.reward_amounts = [1]
	var achievement := F.achievement(ACHIEVEMENT, [F.condition(&"pickup", F.OCCURRED, T.COLLECT_ITEM, &"berry")])
	achievement.hidden = true
	achievement.reward_item_ids = [&"berry"]
	achievement.reward_amounts = [2]
	var returned := F.achievement(RETURNED, [F.condition(&"return", F.OCCURRED, T.COMPLETE_ADVENTURE, &"sewer_region")])
	returned.title = "Back from the sewer"
	ContentRegistry._definitions[QUEST] = quest
	ContentRegistry._definitions[ACHIEVEMENT] = achievement
	ContentRegistry._definitions[RETURNED] = returned
	_boot = preload("res://core/boot.tscn").instantiate() as AppRoot
	add_child(_boot)
	await get_tree().process_frame
	_ui = _boot.get_node("UILayer/QuestInterface") as QuestInterface
	if _index == 0:
		_boot._host_game(port)
		if not _check(NetworkManager.is_server(), "host starts through AppRoot"):
			return
		_mark("host")
	else:
		_boot._join_game("127.0.0.1", port)
	if not await _wait(func() -> bool: return _ui._service.baseline_complete \
			and _ui._service.supports_intent_results() and _boot.world_layer.get_child_count() > 0, "journal baseline and v21 capability"):
		return
	var resident := _boot.world_layer.get_child(0).get_node_or_null("milo") as InteractionTarget
	var actor := get_tree().get_first_node_in_group(&"local_player") as PlayerActor
	if not _check(resident != null and actor != null, "display world exposes actor and resident"):
		return
	_widen_fixture(resident)
	if _index == 0:
		var runtime_actor := NetworkManager.authoritative_actor(1)
		var authority_milo := runtime_actor.get_parent().get_node("milo") as InteractionTarget
		_widen_fixture(authority_milo)
	await InputProbe.key(self, KEY_K)
	if not _check(_ui._quests.visible and LocalInputContext.is_gameplay_blocked() and not get_tree().paused,
			"actual journal input leaves ENet simulation running"):
		return
	await InputProbe.key(self, KEY_ESCAPE)
	_mark("ready-%d" % _index, String(GameSession.get_local_player_id()))
	if not await _wait(func() -> bool: return _everyone("ready"), "all journals open and close"):
		return
	if _index > 0:
		if not await _open_dialogue():
			return
		_mark("offer-%d" % _index)
		if not await _wait(func() -> bool: return _everyone("offer", 1), "all remote dialogue offers approved"):
			return
		if _ui._service.quest_view(QUEST).run == 0 and not await _click_choice("Accept quest"):
			return
	if not await _wait(func() -> bool: return _ui._service.quest_view(QUEST).get("run", 0) == 1, "shared run visible to all"):
		return
	if _index > 0:
		if not await _wait(func() -> bool: return not _ui._commands.busy and not _ui._notice.is_empty(), "correlated remote accept response"):
			return
		_mark("accept-%d" % _index, _ui._notice)
		await InputProbe.key(self, KEY_ESCAPE)
	if _index == 0:
		if not await _wait(func() -> bool: return _everyone("accept", 1), "every remote acceptance gets a response"):
			return
		var contributor := StringName(FileAccess.get_file_as_string(_path("ready-1")))
		GameSession.report_quest_event(T.COLLECT_ITEM, &"berry", 2, contributor)
	if not await _wait(func() -> bool: return _ui._service.quest_view(QUEST).get("status") == &"REPORT_REQUIRED", "shared objectives replicated"):
		return
	var before := GameSession.get_local_player().inventory.count(&"berry")
	if _index == 1:
		if not await _wait(func() -> bool: return _ui._service.achievement_view(ACHIEVEMENT).reward_available, "private pending reward"):
			return
		await InputProbe.key(self, KEY_L)
		for index in _ui._achievements._visible_rows.size():
			if _ui._achievements._visible_rows[index].id == ACHIEVEMENT:
				_ui._achievements._select(index)
				break
		if not await _click_button(_ui._achievements, "Claim reward"):
			return
		if not await _wait(func() -> bool: return not _ui._commands.busy and GameSession.get_local_player().inventory.count(&"berry") == before + 2,
			"remote achievement reward updates local inventory"):
			return
		await InputProbe.key(self, KEY_ESCAPE)
		if not await _open_dialogue():
			return
		if not await _click_choice("Report completion"):
			return
	else:
		if not _check(_ui._service.achievement_view(ACHIEVEMENT).concealed, "other users cannot see owner's achievement"):
			return
	if not await _wait(func() -> bool: return _ui._service.quest_view(QUEST).get("reported", false),
			"shared report confirmed"):
		return
	if _index > 0:
		if _index != 1 and not await _open_dialogue():
			return
		if not await _wait(func() -> bool:
			return _ui._service.quest_view(QUEST).get("reward_claimed", false) \
				or (not _ui._commands.busy and _quest_button("Claim quest reward") != null),
			"report result and deferred claim UI are visible"):
			return
		var claim := _quest_button("Claim quest reward")
		if is_instance_valid(claim):
			_ui._dialogue.ensure_control_visible(claim)
			await get_tree().process_frame
			if is_instance_valid(claim) and claim.is_visible_in_tree():
				await InputProbe.click(self, claim)
	if not await _wait(func() -> bool: return _ui._service.quest_view(QUEST).get("reward_claimed", false),
			"all participants see shared reward claimed"):
		return
	var expected := before + (2 if _index == 1 else 0)
	if not _check(GameSession.get_local_player().inventory.count(&"berry") == expected, "private reward is isolated"):
		return
	if _index == 0:
		if not _check(GameSession.settlement.storage.count(&"mushroom_stew") == 1, "shared storage pays exactly once"):
			return
		if not _check(SaveManager.save_game("user://quest_gui_probe.json"), "host can save the completed transaction"):
			return
	_mark("done-%d" % _index)
	if _index == 0:
		if not await _wait(func() -> bool: return _everyone("done"), "all participants finish"):
			return
		if not await _host_return_trip():
			return
		_mark("reconnect-start")
		if not await _wait(func() -> bool: return multiplayer.get_peers().size() == _players - 2,
				"host observes the reconnecting peer depart"):
			return
		_mark("reconnect-join")
		if not await _wait(func() -> bool: return FileAccess.file_exists(_path("reconnect-done")),
				"reconnecting peer validates its fresh baseline"):
			return
		for peer_index in range(1, _players):
			_mark("leave-%d" % peer_index)
			if not await _wait(func() -> bool:
				return multiplayer.get_peers().size() == _players - peer_index - 1,
				"host observes completed disconnect before the next peer leaves"):
				return
	else:
		if _index == 1:
			if not await _client_return_trip():
				return
			if not await _check_reconnect(port):
				return
		# Role 1's expedition and reconnect run first; the other peers idle meanwhile.
		if not await _wait(func() -> bool: return FileAccess.file_exists(_path("leave-%d" % _index)), "host confirms transaction",
				LIMIT * 4):
			return
	NetworkManager.leave_game()
	_ui.close()
	if _index == 0:
		if not _check(SaveManager.load_game("user://quest_gui_probe.json"), "host restores shared transaction from Save v6"):
			return
		var restored := GameSession.get_shared_quest_states().get(QUEST) as QuestState
		if not _check(restored != null and restored.reward_claimed and GameSession.settlement.storage.count(&"mushroom_stew") == 1,
				"saved report and unique shared reward survive restoration"):
			return
	_boot.queue_free()
	await get_tree().process_frame
	if not _check(not LocalInputContext.is_gameplay_blocked(), "exit releases local input"):
		return
	print("QUEST GUI ENET PASS role=", _index)
	get_tree().quit()

## Host side of role 1's expedition: only authoritative fixture geometry is
## arranged; the production transition RPCs still decide access.
func _host_return_trip() -> bool:
	var peer := NetworkManager.peer_id_for_player(StringName(FileAccess.get_file_as_string(_path("ready-1"))))
	var sewer := PlayerWorldState.adventure_world_id(&"sewer_region")
	_place(peer, Vector2(865, 510))
	_mark("travel-out")
	if not await _wait(func() -> bool: return GameSession.get_peer_world_id(peer) == sewer \
			and NetworkManager.is_peer_world_ready(peer) and FileAccess.file_exists(_path("travel-entered")),
			"remote peer enters the Sewer"):
		return false
	_place(peer, Vector2(70, 510))
	_mark("travel-back")
	return await _wait(func() -> bool: return FileAccess.file_exists(_path("travel-returned")),
		"remote peer validates its return toast")

func _place(peer: int, position: Vector2) -> void:
	var actor := NetworkManager.authoritative_actor(peer)
	if actor != null:
		actor.position = position
		actor.velocity = Vector2.ZERO

## The host publishes a return's COMPLETE_ADVENTURE fact after the world change,
## so the client never receives it live: the Settlement baseline is the only
## place the unlock appears, and its toast must still show exactly once.
func _client_return_trip() -> bool:
	if not _check(not _ui._service.achievement_view(RETURNED).get("unlocked", true), "return achievement starts locked"):
		return false
	if not await _wait(func() -> bool: return FileAccess.file_exists(_path("travel-out")), "host arranges the exit"):
		return false
	var entered := NetworkManager.request_enter_region(&"sewer_gate", &"sewer_region")
	if not _check(entered.success, "remote peer requests the Sewer: " + entered.message):
		return false
	var sewer := PlayerWorldState.adventure_world_id(&"sewer_region")
	if not await _wait(func() -> bool: return GameSession.get_local_player_world().world_id == sewer \
			and NetworkManager.is_local_world_ready() and _ui._service.baseline_complete, "Sewer baseline is ready"):
		return false
	_mark("travel-entered")
	if not await _wait(func() -> bool: return FileAccess.file_exists(_path("travel-back")), "host arranges the escape"):
		return false
	var escaped := NetworkManager.request_escape_at_point(&"sewer_entrance")
	if not _check(escaped.success, "remote peer requests the return: " + escaped.message):
		return false
	if not await _wait(func() -> bool: return GameSession.get_local_player_world().world_id == PlayerWorldState.SETTLEMENT_WORLD_ID \
			and _ui._service.baseline_complete, "Settlement baseline after return is ready"):
		return false
	var toasts: Array[String] = []
	if _ui._feed._toast.visible:
		toasts.append(_ui._feed._toast_text.text)
	toasts.append_array(_ui._feed._queue)
	var unlocked := toasts.filter(func(message: String) -> bool:
		return message.begins_with("Achievement unlocked\nBack from the sewer"))
	if not _check(_ui._service.achievement_view(RETURNED).get("unlocked", false) and unlocked.size() == 1,
			"return unlock reaches the remote journal and toasts once: %s" % [toasts]):
		return false
	_mark("travel-returned")
	return true

func _check_reconnect(port: int) -> bool:
	if not await _wait(func() -> bool: return FileAccess.file_exists(_path("reconnect-start")), "host authorizes reconnect"):
		return false
	var owner := GameSession.get_local_player_id()
	_boot._leave_game()
	if not _check(_ui._page == QuestInterface.Page.CLOSED and not _ui._commands.busy,
			"disconnect closes dialogue and cancels local tracking"):
		return false
	if not await _wait(func() -> bool: return FileAccess.file_exists(_path("reconnect-join")) \
			and not _boot._menu_transition_pending and not _boot.multiplayer_panel.join_button.disabled,
			"host observes disconnect and local menu is ready"):
		return false
	_boot._join_game("127.0.0.1", port)
	if not await _wait(func() -> bool: return _ui._service.baseline_complete and _ui._service.supports_intent_results(),
			"reconnecting player receives a fresh baseline"):
		return false
	await InputProbe.key(self, KEY_L)
	var view := _ui._service.achievement_view(ACHIEVEMENT)
	if not _check(_ui._achievements.visible and GameSession.get_local_player_id() == owner \
			and view.get("reward_status") == AchievementState.RewardStatus.CLAIMED \
			and _ui._service.quest_view(QUEST).get("reward_claimed", false),
			"journal restores private and shared records on the new transport"):
		return false
	if not _check(_ui._feed._queue.is_empty() and not _ui._feed._toast.visible \
			and _ui._feed.tracked.is_empty(), "reconnect baseline does not replay toasts or tracker"):
		return false
	await InputProbe.key(self, KEY_ESCAPE)
	_mark("reconnect-done")
	return true

func _widen_fixture(target: InteractionTarget) -> void:
	target.interaction_priority = 100
	for node in target.get_children():
		if node is CollisionShape2D:
			var shape := RectangleShape2D.new()
			shape.size = Vector2(1400, 180)
			node.shape = shape

func _open_dialogue() -> bool:
	var actor := get_tree().get_first_node_in_group(&"local_player") as PlayerActor
	if not await _wait(func() -> bool: return actor.interaction.current_target != null \
			and actor.interaction.current_target.interaction_id == &"milo", "Milo is selected by World interaction"):
		return false
	var input := InputMap.action_get_events(&"interact")[0] as InputEventKey
	await InputProbe.key(self, input.physical_keycode)
	var approved := await _wait(func() -> bool: return _ui._approved and not _ui._commands.busy,
		"actual interaction receives authoritative TALK approval (" + _ui._notice + ")")
	await get_tree().process_frame
	await get_tree().process_frame
	return approved

func _quest_button(caption: String) -> Button:
	for button: Button in _ui._dialogue.find_children("*", "Button", true, false):
		if button.text != caption or button.disabled or not button.is_visible_in_tree():
			continue
		for label: Label in button.get_parent().find_children("*", "Label", false, false):
			if label.text == QuestDisplay.name_for(QUEST):
				return button
	return null

func _click_choice(caption: String) -> bool:
	var button := _quest_button(caption)
	if not _check(button != null, "dialogue button is available: " + caption):
		return false
	_ui._dialogue.ensure_control_visible(button)
	await get_tree().process_frame
	await InputProbe.click(self, button)
	return true

func _click_button(root: Control, caption: String) -> bool:
	for button: Button in root.find_children("*", "Button", true, false):
		if button.text == caption and not button.disabled and button.is_visible_in_tree():
			await InputProbe.click(self, button)
			return true
	return _check(false, "journal button is available: " + caption)

func _path(name: String) -> String:
	return _directory.path_join(name)

func _mark(name: String, value := "ready") -> void:
	var path := _path(name)
	var stream := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	stream.store_string(value)
	stream.close()
	DirAccess.rename_absolute(path + ".tmp", path)

func _everyone(prefix: String, first := 0) -> bool:
	for index in range(first, _players):
		if not FileAccess.file_exists(_path("%s-%d" % [prefix, index])):
			return false
	return true

func _wait(condition: Callable, label: String, limit := LIMIT) -> bool:
	var deadline := Time.get_ticks_msec() + limit
	while not condition.call() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	return _check(condition.call(), label)

func _check(value: bool, label: String) -> bool:
	if not value and not _failed:
		_failed = true
		push_error("QUEST GUI ENET role=%d: %s" % [_index, label])
		get_tree().quit(1)
	return value
