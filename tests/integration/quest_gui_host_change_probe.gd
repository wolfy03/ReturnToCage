extends "res://tests/integration/quest_gui_enet_probe.gd"
## Three processes replace their host twice: A hosts a new game, B hosts another
## one, then A hosts its saved first session again (same session ID). Every host
## change ends the session; there is no live migration. Each peer must drop the
## old session's GUI state and work normally in the next one.

const PRIVATE := &"gui_probe_private"

## Longest pause between rendered frames: tells a stalled window from a late packet.
class FrameMeter extends RefCounted:
	var last := Time.get_ticks_usec()
	var count := 0
	var longest := 0.0
	func tick() -> void:
		var now := Time.get_ticks_usec()
		longest = maxf(longest, (now - last) / 1000.0)
		last = now
		count += 1
	func _to_string() -> String:
		return "frames=%d longest_ms=%.0f" % [count, longest]

var _phase := 0
var _port := 0
var _old_command: QuestIntentCommand

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	_directory = args[0]
	_index = int(args[1])
	_players = int(args[2])
	_port = int(args[3])
	_register_content()
	_boot = preload("res://core/boot.tscn").instantiate() as AppRoot
	add_child(_boot)
	await get_tree().process_frame
	_ui = _boot.get_node("UILayer/QuestInterface") as QuestInterface
	_ui._service.command_completed.connect(func(result: QuestIntentResult) -> void: _results.append(result))
	if await _first_session() and await _second_session() and await _restored_session():
		_boot.queue_free()
		await get_tree().process_frame
		# The world is already freed; give the audio thread one mix to retire its
		# playbacks before quit() closes the driver (docs/testing.md).
		await get_tree().create_timer(0.15).timeout
		if _check(not LocalInputContext.is_gameplay_blocked(), "exit releases local input"):
			print("QUEST GUI ENET PASS role=", _index)
			get_tree().quit()

func _register_content() -> void:
	var shared := F.quest(QUEST, [F.objective(&"pickup", T.COLLECT_ITEM, &"berry", 2)], QuestDefinition.Scope.PARTY)
	shared.report_required = true
	shared.report_npc_id = &"milo"
	var private := F.quest(PRIVATE, [F.objective(&"fiber", T.COLLECT_ITEM, &"moss_fiber", 2)], QuestDefinition.Scope.PERSONAL)
	private.reward_item_ids = [&"berry"]
	private.reward_amounts = [1]
	var achievement := F.achievement(ACHIEVEMENT, [F.condition(&"pickup", F.OCCURRED, T.COLLECT_ITEM, &"moss_fiber")])
	achievement.hidden = true
	achievement.reward_item_ids = [&"berry"]
	achievement.reward_amounts = [2]
	for definition: ContentDefinition in [shared, private, achievement]:
		ContentRegistry._definitions[definition.id] = definition

func _step(name: String) -> String:
	return "p%d-%s" % [_phase, name]

## All three reach the same point of the same phase.
func _together(name: String, limit := LIMIT) -> bool:
	_mark("%s-%d" % [_step(name), _index])
	return await _wait(func() -> bool: return _everyone(_step(name)), _step(name) + " reached by every process", limit)

func _identity(index: int) -> StringName:
	return StringName(FileAccess.get_file_as_string(_path("%s-%d" % [_step("identity"), index])))

func _enter(host: int, start: Callable) -> bool:
	_phase += 1
	if _index == host:
		start.call()
		if not _check(NetworkManager.is_host_session_ready(), "role %d hosts phase %d: %s" % [host, _phase, NetworkManager.last_error]):
			return false
		_mark(_step("host"))
	else:
		if not await _wait(func() -> bool: return FileAccess.file_exists(_path(_step("host"))) and _menu_ready(), "next host is ready"):
			return false
		_boot._join_game("127.0.0.1", _port + _phase)
	if not await _wait(func() -> bool: return _ui._service.baseline_complete and _ui._service.supports_intent_results() \
			and NetworkManager.is_local_world_ready() and get_tree().get_first_node_in_group(&"local_player") != null, "phase %d baseline" % _phase):
		return false
	_widen_fixture(_boot.world_layer.get_child(0).get_node("milo") as InteractionTarget)
	if _index == host:
		_widen_fixture(NetworkManager.authoritative_actor(1).get_parent().get_node("milo") as InteractionTarget)
	_mark("%s-%d" % [_step("identity"), _index], String(GameSession.get_local_player_id()))
	return await _together("entered")

func _menu_ready() -> bool:
	return not _boot._menu_transition_pending and not _boot.multiplayer_panel.join_button.disabled

func _leave(host: int) -> bool:
	if _index == host:
		_boot._leave_game()
	if not await _wait(func() -> bool: return NetworkManager.state == NetworkManager.ConnectionState.OFFLINE and _menu_ready(), "phase %d ends" % _phase):
		return false
	await get_tree().process_frame
	return _check_clean("phase %d" % _phase) and await _together("left")

## Nothing of the ended session may remain on any screen or in any request.
func _check_clean(label: String) -> bool:
	var presenter := _boot.get_node("UILayer/GameHUD").inventory_presenter as InventoryPresenter
	var left: Dictionary = {
		"page": _ui._page != QuestInterface.Page.CLOSED, "busy": _ui._commands.busy, "pending": not _ui._service._pending_intents.is_empty(),
		"npc": _ui._service._local_npc != &"" or _ui._npc != &"" or _ui._approved, "notice": not _ui._notice.is_empty(),
		"tracked": _ui._feed.tracked != &"" or _ui._feed._tracker.visible, "toasts": not UIProbe.toasts(_ui).is_empty(),
		"history": _ui._quest_history.values().any(func(stamp: Dictionary) -> bool: return stamp.run > 0) or not _ui._known_unlocks.is_empty(),
		"mirror": not _ui._service.quest_view(QUEST).is_empty() or not _ui._service.quest_view(PRIVATE).is_empty() \
			or not _ui._service.achievement_view(ACHIEVEMENT).is_empty(),
		"tooltip": presenter.tooltip.visible, "input": LocalInputContext.is_gameplay_blocked()}
	return _check(not left.values().has(true), "%s leaves no GUI state: %s" % [label, left])

func _shot(name: String) -> void:
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(_path(name + ".png"))

func _accept(id: StringName) -> bool:
	_ui._submit(A.ACCEPT, id, 0)
	return await _wait(func() -> bool: return _ui._service.quest_view(id).run == 1 and not _ui._commands.busy, "%s accepted in phase %d" % [id, _phase])

func _first_session() -> bool:
	if not await _enter(0, func() -> void:
		QuestAchievementFixtures.established_start()
		_boot._host_game(_port + 1)
	):
		return false
	if _index > 0:
		if not await _open_dialogue() or not await _accept(PRIVATE):
			return false
		if _index == 1 and not await _accept(QUEST):
			return false
		await InputProbe.key(self, KEY_ESCAPE)
	if not await _together("accepted"):
		return false
	if _index == 0:
		GameSession.report_quest_event(T.COLLECT_ITEM, &"moss_fiber", 1, _identity(1))
	if _index == 1 and not await _wait(func() -> bool: return _ui._service.achievement_view(ACHIEVEMENT).unlocked, "private achievement in phase 1"):
		return false
	if _index > 0 and (not _check(_ui._feed.tracked in [PRIVATE, QUEST], "an accepted quest is tracked") or not await _open_dialogue()):
		return false
	if not await _together("talking"):
		return false
	if _index == 0:
		if not _check(SaveManager.save_game("user://host_change.json"), "phase 1 is saved"):
			return false
		# The host stops answering, so the next request is certainly unanswered.
		get_tree().multiplayer_poll = false
		_mark("silent")
		if not await _wait(func() -> bool: return FileAccess.file_exists(_path("unanswered-1")) and FileAccess.file_exists(_path("unanswered-2")), "requests wait"):
			return false
		get_tree().multiplayer_poll = true
	else:
		if not await _wait(func() -> bool: return FileAccess.file_exists(_path("silent")), "host stops answering"):
			return false
		if _index == 1:
			_ui._submit(A.CLAIM_ACHIEVEMENT, ACHIEVEMENT, 0)
		else:
			_ui._submit(A.ACCEPT, RETURNED, 0)
		if not _check(_ui._commands.busy and _ui._service._pending_intents.size() == 1, "a request is outstanding when the host goes"):
			return false
		_old_command = _ui._service._pending_intents.values()[0].command
		_ui._feed.notify("Old session", "waiting toast")
		_mark("unanswered-%d" % _index)
	return await _leave(0)

func _second_session() -> bool:
	if not await _enter(1, func() -> void:
		QuestAchievementFixtures.established_start()
		_boot._host_game(_port + 2)
	):
		return false
	var view := _ui._service.quest_view(PRIVATE)
	if not _check(view.run == 0 and _ui._service.quest_view(QUEST).run == 0 and _ui._service.achievement_view(ACHIEVEMENT).concealed \
			and _ui._feed.tracked == &"" and UIProbe.toasts(_ui).is_empty(), "the new host's baseline shows none of the old progress"):
		return false
	if _index > 0 and not _check_late_reply():
		return false
	if not await _load_spike():
		return false
	# Role 2 keeps its journal open while the others play on.
	if _index == 2:
		await InputProbe.key(self, KEY_K)
	if not await _together("watching"):
		return false
	var played := false
	match _index:
		0:
			played = await _expedition()
		1:
			played = await _move()
		2:
			played = await _watch_movement()
	if not played:
		return false
	if not await _together("moved", LIMIT * 2):
		return false
	if _index == 2:
		await InputProbe.key(self, KEY_ESCAPE)
		if not await _own_input_returns():
			return false
		_widen_fixture(_boot.world_layer.get_child(0).get_node("milo") as InteractionTarget)
		if not await _open_dialogue() or not _check_late_reply() or not await _accept(PRIVATE):
			return false
		await InputProbe.key(self, KEY_ESCAPE)
	if not await _together("ready-to-claim"):
		return false
	if _index == 1:
		GameSession.report_quest_event(T.COLLECT_ITEM, &"moss_fiber", 2, _identity(2))
	if _index == 2:
		if not await _wait(func() -> bool: return _ui._service.quest_view(PRIVATE).get("claim_available", false) \
				and _ui._service.achievement_view(ACHIEVEMENT).get("reward_available", false), "phase 2 rewards are ready"):
			return false
		var before := GameSession.get_local_player().inventory.count(&"berry")
		if not await _open_dialogue():
			return false
		_ui._submit(A.CLAIM, PRIVATE, 1)
		if not await _wait(func() -> bool: return _ui._service.quest_view(PRIVATE).reward_claimed and not _ui._commands.busy, "quest reward from the new host"):
			return false
		_ui._submit(A.CLAIM_ACHIEVEMENT, ACHIEVEMENT, 0)
		if not await _wait(func() -> bool: return GameSession.get_local_player().inventory.count(&"berry") == before + 3, "both rewards reach the bag once"):
			return false
	if not await _together("claimed"):
		return false
	return await _leave(1)

## A reply addressed to the previous session's request.
func _check_late_reply() -> bool:
	if _old_command == null:
		return true
	var before := [_results.size(), _ui._approved, _ui._notice, _ui._commands.busy, _ui._service.quest_view(PRIVATE)]
	_ui._service.accept_intent_reply(true, QuestIntentResult.make(_old_command, true, &"ok", "late").encode())
	return _check([_results.size(), _ui._approved, _ui._notice, _ui._commands.busy, _ui._service.quest_view(PRIVATE)] == before,
		"a late reply from the old session changes nothing")

## A peer that answers late (a world load) must not lose the movement packets
## sent after it: ENet's congestion control lets 1 of 32 through for seconds.
func _load_spike() -> bool:
	if not await _together("spike"):
		return false
	if _index == 2:
		OS.delay_msec(900)
	elif _index == 1:
		for frame in 45:
			GameSession.notifications.notify_player(_identity(2), "world data %d" % frame)
			await get_tree().process_frame
	if not await _together("spiked"):
		return false
	if _index != 1:
		return true
	var link := _throttle(2)
	print("QUEST GUI THROTTLE after a late peer: [share of 32, rtt] = ", link)
	return _check(link[0] == 32.0, "a late peer keeps every unreliable update: %s" % [link])

func _display_actor(peer: int) -> PlayerActor:
	var manager := _boot.world_layer.get_child(0).get_node_or_null("PlayerSpawnManager") as PlayerSpawnManager
	return manager.get_actor(peer) if manager != null else null

func _move() -> bool:
	if not await _wait(func() -> bool: return FileAccess.file_exists(_path("observing")), "the observer is ready"):
		return false
	var key := (InputMap.action_get_events(&"move_left").filter(func(event: InputEvent) -> bool: return event is InputEventKey)[0] as InputEventKey).physical_keycode
	var started := NetworkManager.authoritative_actor(1).global_position.x
	var throttle := _throttle(2)
	InputProbe._parse_key(key, true)
	var frames := FrameMeter.new()
	var seen := await _wait(func() -> bool:
		frames.tick()
		return FileAccess.file_exists(_path("observed")), "the observer sees the movement")
	print("QUEST GUI MOVER ", frames, " throttle_start=", throttle, " throttle_end=", _throttle(2))
	InputProbe._parse_key(key, false)
	_place(NetworkManager.peer_id_for_player(_identity(0)), Vector2(865, 510))
	_mark("gate")
	return seen and _check(absf(NetworkManager.authoritative_actor(1).global_position.x - started) > 120.0, "the moving host really moved")

func _watch_movement() -> bool:
	if not _check(_ui._page == QuestInterface.Page.QUESTS and LocalInputContext.is_gameplay_blocked(), "the observer's journal is open"):
		return false
	var actor := _display_actor(1)
	if not _check(actor != null, "the observer displays the host"):
		return false
	# A freshly entered world still shows the spawn landing. Observe from rest, or
	# a first-frame render stall can hide the whole run.
	var shown := func() -> StringName:
		var presenter := actor.find_children("*", "PlayerAnimationPresenter", true, false)
		return presenter[0].current_animation() if not presenter.is_empty() else &""
	if not await _wait(func() -> bool: return shown.call() == &"idle", "the displayed host is at rest"):
		return false
	var start := actor.global_position.x
	_mark("observing")
	var clips: Dictionary = {}
	var trail: Array[String] = []
	var began := Time.get_ticks_msec()
	var frames := FrameMeter.new()
	var moved := await _wait(func() -> bool:
		frames.tick()
		var clip: StringName = shown.call()
		if trail.is_empty() or not trail[-1].begins_with(clip + "@"):
			trail.append("%s@%d %s" % [clip, Time.get_ticks_msec() - began, actor.global_position.round()])
		clips[clip] = true
		return absf(actor.global_position.x - start) > 120.0, "another player moves under an open journal")
	await _shot("journal-while-others-move")
	print("QUEST GUI OBSERVED ", trail, " end=", actor.global_position.round(), " ", frames)
	_mark("observed")
	return moved and _check(clips.has(&"run"), "the moving player is animated under an open journal: %s" % [trail]) \
		and _check(not get_tree().paused and _ui._page == QuestInterface.Page.QUESTS, "the journal stays open and nothing pauses")

func _expedition() -> bool:
	var sewer := PlayerWorldState.adventure_world_id(&"sewer_region")
	if not await _wait(func() -> bool: return FileAccess.file_exists(_path("gate")), "the host arranges the exit"):
		return false
	if not _check(NetworkManager.request_enter_region(&"sewer_gate", &"sewer_region").success, "the former host starts an expedition as a client"):
		return false
	if not await _wait(func() -> bool: return GameSession.get_local_player_world().world_id == sewer and _ui._service.baseline_complete, "expedition beside an open journal"):
		return false
	return await _wait(func() -> bool: return not _boot.world_layer.get_child(0).find_children("*", "EnemyAgent", true, false).is_empty(),
		"the new host's enemies reach the expedition")

func _own_input_returns() -> bool:
	var actor := _display_actor(NetworkManager.local_peer_id())
	var start := actor.global_position.x
	var key := (InputMap.action_get_events(&"move_left").filter(func(event: InputEvent) -> bool: return event is InputEventKey)[0] as InputEventKey).physical_keycode
	InputProbe._parse_key(key, true)
	var moved := await _wait(func() -> bool: return absf(actor.global_position.x - start) > 30.0, "closing the journal returns movement")
	InputProbe._parse_key(key, false)
	return moved

## The saved first session: same session ID, new transport.
func _restored_session() -> bool:
	if not await _enter(0, func() -> void: _boot._host_saved_game("user://host_change.json", _port + 3)):
		return false
	var mine := _index > 0
	if not _check(_ui._service.quest_view(PRIVATE).run == int(mine) and _ui._service.quest_view(QUEST).run == 1 \
			and _ui._service.achievement_view(ACHIEVEMENT).unlocked == (_index == 1), "the restored host shows each player its own saved progress"):
		return false
	if not _check(UIProbe.toasts(_ui).is_empty() and _ui._feed.tracked == &"", "restored progress is not announced again"):
		return false
	await InputProbe.key(self, KEY_K)
	await _shot("restored-host-%d" % _index)
	await InputProbe.key(self, KEY_ESCAPE)
	if mine and not _check_late_reply():
		return false
	if _index == 1:
		var before := GameSession.get_local_player().inventory.count(&"berry")
		_ui._submit(A.CLAIM_ACHIEVEMENT, ACHIEVEMENT, 0)
		if not await _wait(func() -> bool: return GameSession.get_local_player().inventory.count(&"berry") == before + 2, "the unanswered claim is still payable once"):
			return false
	if not await _together("restored"):
		return false
	return await _leave(0)

## ENet's share (of 32) of unreliable packets it currently lets through, and RTT.
func _throttle(index: int) -> Array:
	var peer := (multiplayer.multiplayer_peer as ENetMultiplayerPeer).get_peer(NetworkManager.peer_id_for_player(_identity(index)))
	return [peer.get_statistic(ENetPacketPeer.PEER_PACKET_THROTTLE), peer.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME)]
