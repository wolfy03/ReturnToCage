extends Node
## Real AppRoot and actual ENet, with viewport input on each participant.

const F := preload("res://tests/fixtures/quest_achievement_fixtures.gd")
const InputProbe := preload("res://tests/integration/test_inventory_windows.gd")
const UIProbe := preload("res://tests/integration/test_quest_achievement_ui.gd")
const T := QuestObjectiveDefinition.ObjectiveType
const QUEST := &"gui_probe_shared"
const ACHIEVEMENT := &"gui_probe_personal"
const RETURNED := &"gui_probe_returned"
const LATE := &"gui_probe_late"
const RACE := &"gui_probe_race"
const A := QuestIntentCommand.Action
const LIMIT := 12000

var _directory: String
var _index: int
var _players: int
var _boot: AppRoot
var _ui: QuestInterface
var _failed := false
## Every structured result this participant received, in order.
var _results: Array[QuestIntentResult] = []
var _race_changes := 0
## Baseline batches this participant completed on its current connection.
var _baselines := 0
## Sync-state changes seen during the expedition trip (protocol v22 keeps READY).
var _trip_sync_changes: Array[int] = []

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
	var race := F.quest(RACE, [F.objective(&"fiber", T.COLLECT_ITEM, &"moss_fiber")], QuestDefinition.Scope.PARTY)
	race.reward_item_ids = [&"mushroom_stew"]
	race.reward_amounts = [1]
	ContentRegistry._definitions[RACE] = race
	_boot = preload("res://core/boot.tscn").instantiate() as AppRoot
	add_child(_boot)
	await get_tree().process_frame
	_ui = _boot.get_node("UILayer/QuestInterface") as QuestInterface
	_ui._service.command_completed.connect(func(result: QuestIntentResult) -> void: _results.append(result))
	_ui._service.baseline_completed.connect(func(_batch: int) -> void: _baselines += 1)
	_ui._service.sync_state_changed.connect(func(state: int, _reason: String) -> void: _trip_sync_changes.append(state))
	GameSession.quest_state_changed.connect(func(id: StringName, _scope: int, _owner: StringName, _revision: int) -> void:
		_race_changes += int(id == RACE))
	if _index == 0:
		QuestAchievementFixtures.established_start()
		_boot._host_game(port)
		if not _check(NetworkManager.is_server(), "host starts through AppRoot"):
			return
		_mark("host")
	else:
		_boot._join_game("127.0.0.1", port)
	if not await _wait(func() -> bool: return _ui._service.baseline_complete \
			and _ui._service.supports_intent_results() and _boot.world_layer.get_child_count() > 0, "journal baseline and intent capability"):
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
	var clicked := false
	if _index > 0:
		if not await _open_dialogue():
			return
		_mark("offer-%d" % _index)
		if not await _wait(func() -> bool: return _everyone("offer", 1), "all remote dialogue offers approved"):
			return
		# The first accept a peer sees removes its button, so not every peer clicks.
		clicked = await _click_if_offered("DIALOGUE_ACCEPT")
	if not await _wait(func() -> bool: return _ui._service.quest_view(QUEST).get("run", 0) == 1, "shared run visible to all"):
		return
	if _index > 0:
		if clicked:
			if not await _wait(func() -> bool: return _result(A.ACCEPT, QUEST) != null, "the sent accept gets its own result"):
				return
		elif not await _wait(func() -> bool: return _quest_button("DIALOGUE_ACCEPT") == null, "a shared accept removes the other peers' button"):
			return
		_mark("accept-%d" % _index, JSON.stringify(_evidence(_result(A.ACCEPT, QUEST))))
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
		if not await _click_button(_ui._achievements, "ACHIEVEMENT_CLAIM_REWARD"):
			return
		if not await _wait(func() -> bool: return not _ui._commands.busy and GameSession.get_local_player().inventory.count(&"berry") == before + 2,
			"remote achievement reward updates local inventory"):
			return
		await InputProbe.key(self, KEY_ESCAPE)
		if not await _open_dialogue():
			return
		if not await _click_choice("DIALOGUE_REPORT"):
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
				or (not _ui._commands.busy and _quest_button("DIALOGUE_CLAIM") != null),
			"report result and deferred claim UI are visible"):
			return
		var claim := _quest_button("DIALOGUE_CLAIM")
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
		var accepts := _collect("accept").filter(func(entry: Dictionary) -> bool: return not entry.is_empty())
		if not _check(accepts.filter(func(entry: Dictionary) -> bool: return entry.success).size() == 1, "one clicked accept succeeds: %s" % [accepts]):
			return
	if not await _race():
		return
	if not await _late_unlock():
		return
	if _index == 0:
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
		if not _check(restored != null and restored.reward_claimed and GameSession.settlement.storage.count(&"mushroom_stew") == 2,
				"saved report and unique shared reward survive restoration"):
			return
		var raced := GameSession.get_shared_quest_states().get(RACE) as QuestState
		if not _check(raced.claimed_count == 1 and not GameSession.claim_quest_reward_command(RACE, GameSession.get_local_player_id(), 1).success \
				and GameSession.settlement.storage.count(&"mushroom_stew") == 2, "a restored raced reward cannot be paid again"):
			return
	_boot.queue_free()
	await get_tree().process_frame
	# The world is already freed; give the audio thread one mix to retire its
	# playbacks before quit() closes the driver (docs/testing.md).
	await get_tree().create_timer(0.15).timeout
	if not _check(not LocalInputContext.is_gameplay_blocked(), "exit releases local input"):
		return
	print("QUEST GUI ENET PASS role=", _index)
	get_tree().quit()

## Every remote peer submits the same command for the same known run at one
## barrier, whatever snapshot it has meanwhile. The GUI controller, ENet and the
## host's intent path are the shipped ones; only the moment is arranged.
func _race() -> bool:
	if _index > 0 and (_ui._page != QuestInterface.Page.DIALOGUE or not _ui._approved) and not await _open_dialogue():
		return false
	var bag := GameSession.get_local_player().inventory.count(&"mushroom_stew")
	var storage := GameSession.settlement.storage.count(&"mushroom_stew")
	if not await _submit_together("race-accept", A.ACCEPT, 0):
		return false
	if _index == 0:
		if not _check_race("race-accept", &"quest_already_started") \
				or not _check(_race_changes == 1 and GameSession.get_shared_quest_states()[RACE].run_id == 1, "the race created one run"):
			return false
		GameSession.report_quest_event(T.COLLECT_ITEM, &"moss_fiber", 1, StringName(FileAccess.get_file_as_string(_path("ready-1"))))
	if not await _wait(func() -> bool: return _ui._service.quest_view(RACE).get("claim_available", false), "the raced quest is claimable"):
		return false
	for attempt in ["race-claim", "race-claim-again"]:
		if not await _submit_together(attempt, A.CLAIM, 1):
			return false
		if _index == 0 and not _check_race(attempt, &"reward_unavailable", 1 if attempt == "race-claim" else 0):
			return false
	if not await _wait(func() -> bool: return _ui._service.quest_view(RACE).get("claimed_count", 0) == 1, "every peer sees one claim"):
		return false
	if _index == 0 and not _check(GameSession.settlement.storage.count(&"mushroom_stew") == storage + 1, "the raced reward is paid once into shared storage"):
		return false
	return _check(GameSession.get_local_player().inventory.count(&"mushroom_stew") == bag, "a shared reward never enters a personal bag")

func _submit_together(name: String, action: QuestIntentCommand.Action, run: int) -> bool:
	_mark("%s-ready-%d" % [name, _index])
	if _index == 0:
		if not await _wait(func() -> bool: return _everyone(name + "-ready"), name + ": all peers are ready"):
			return false
		_mark(name + "-go")
		return await _wait(func() -> bool: return _everyone(name, 1), name + ": every submission gets its result")
	if not await _wait(func() -> bool: return FileAccess.file_exists(_path(name + "-go")), name + ": barrier opens"):
		return false
	_ui._submit(action, RACE, run)
	if not _check(_ui._commands.busy, name + ": the command is sent"):
		return false
	var sequence := _ui._commands._request.sequence
	if not await _wait(func() -> bool: return _result(action, RACE, sequence) != null, name + ": the result names this sequence"):
		return false
	_mark("%s-%d" % [name, _index], JSON.stringify(_evidence(_result(action, RACE, sequence))))
	return true

func _check_race(name: String, refusal: StringName, winners := 1) -> bool:
	var entries := _collect(name)
	print("QUEST GUI RACE ", name, " ", JSON.stringify(entries))
	var won := entries.filter(func(entry: Dictionary) -> bool: return entry.success).size()
	var refused := entries.filter(func(entry: Dictionary) -> bool: return entry.code == String(refusal)).size()
	return _check(entries.size() == _players - 1 and won == winners and refused == _players - 1 - winners,
		"%s: %d of %d commands win" % [name, winners, _players - 1])

func _result(action: QuestIntentCommand.Action, target: StringName, sequence := 0) -> QuestIntentResult:
	for result in _results:
		if result.action == action and result.target_id == target and (sequence == 0 or result.sequence == sequence):
			return result
	return null

func _evidence(result: QuestIntentResult) -> Dictionary:
	return {} if result == null else {"player_id": String(GameSession.get_local_player_id()), "sequence": result.sequence, "action": int(result.action),
		"target_id": String(result.target_id), "expected_run": result.expected_run, "success": result.success, "code": String(result.code),
		"run_now": _ui._service.quest_view(result.target_id).get("run", -1)}

func _collect(name: String) -> Array:
	return range(1, _players).map(func(index: int) -> Dictionary:
		return JSON.parse_string(FileAccess.get_file_as_string(_path("%s-%d" % [name, index]))))

## Content that stored statistics already satisfy, over the real achievement
## snapshot: recorded on the owner's client, but nobody just earned it.
func _late_unlock() -> bool:
	var late := F.achievement(LATE, [F.condition(&"pickup", F.OCCURRED, T.COLLECT_ITEM, &"berry")])
	late.title = "Earned long ago"
	ContentRegistry._definitions[LATE] = late
	_mark("late-%d" % _index)
	if not await _wait(func() -> bool: return _everyone("late"), "late content reaches every peer"):
		return false
	if _index == 0:
		var system := GameSession.get_achievement_system()
		system.rebuild_index()
		system.publish_changes(system.reevaluate_owner(StringName(FileAccess.get_file_as_string(_path("ready-1")))))
	elif _index == 1:
		if not await _wait(func() -> bool: return _ui._service.achievement_view(LATE).get("unlocked", false), "the re-evaluated unlock is replicated"):
			return false
		return _check(not UIProbe.toasts(_ui).any(func(text: String) -> bool: return text.contains("Earned long ago")),
			"a re-evaluated unlock makes no toast on a client")
	return true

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

## Protocol v22: the baseline belongs to the connection. Going to the Sewer and
## back sends no new batch, sync stays READY, and the host publishes the
## return's COMPLETE_ADVENTURE fact while the client is still loading the
## Settlement; that live change must arrive and its toast show exactly once.
func _client_return_trip() -> bool:
	var baselines := _baselines
	_trip_sync_changes.clear()
	if not _check(not _ui._service.achievement_view(RETURNED).get("unlocked", true), "return achievement starts locked"):
		return false
	if not await _wait(func() -> bool: return FileAccess.file_exists(_path("travel-out")), "host arranges the exit"):
		return false
	_ui._feed.reset()
	for index in 3:
		_ui._feed.notify("Earlier", str(index))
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
	var toasts := UIProbe.toasts(_ui)
	var unlocked := toasts.filter(func(message: String) -> bool:
		return message.begins_with(LocalizationManager.text("ACHIEVEMENT_TOAST_UNLOCKED") + "\n" + QuestDisplay.name_for(RETURNED)))
	if not _check(_ui._service.achievement_view(RETURNED).get("unlocked", false) and unlocked.size() == 1,
			"return unlock reaches the remote journal and toasts once: %s" % [toasts]):
		return false
	if not _check(toasts.has("Earlier\n2"), "toasts queued before the expedition survive both world changes: %s" % [toasts]):
		return false
	if not _check(baselines == 1 and _baselines == 1 and _trip_sync_changes.is_empty(),
			"one baseline per connection across Settlement -> Sewer -> Settlement: before=%d after=%d sync=%s" \
			% [baselines, _baselines, _trip_sync_changes]):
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

## A snapshot can remove the button between looking and clicking.
func _click_if_offered(caption: String) -> bool:
	var button := _quest_button(caption)
	if button == null:
		return false
	_ui._dialogue.ensure_control_visible(button)
	await get_tree().process_frame
	if not is_instance_valid(button) or not button.is_visible_in_tree():
		return false
	await InputProbe.click(self, button)
	# A button that disappeared under the cursor sent nothing.
	return _ui._commands.busy or _result(A.ACCEPT, QUEST) != null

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
