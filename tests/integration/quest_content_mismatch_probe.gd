extends Node
## One role of a pair that speaks the same protocol (v22) and ships different
## quests and achievements (tools/test_quest_v21_compat.py --content). It also
## runs inside the v22 checkout from before the STEP 6.2 content (STEP 6.1 UI),
## so it names nothing newer than that.
## Arguments: directory, role, port, host and client generation (gui: this
## build, v22base: before the STEP 6.2 content).

const SHARED := &"sewer_route_survey"
const PERSONAL := &"frog_hunter"
const OLD := &"sewer_supplies"
const T := QuestObjectiveDefinition.ObjectiveType
const A := QuestIntentCommand.Action
const SYNC := QuestReplicationService.SyncState
const LIMIT := 15000

var _directory: String
var _role: String
var _same: bool
var _new_host: bool
var _new_client: bool
var _boot: AppRoot
var _ui: QuestInterface
var _service: QuestReplicationService
var _results: Array[QuestIntentResult] = []
var _failed := false

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	_directory = args[0]
	_role = args[1]
	_new_host = args[3] == "gui"
	_new_client = args[4] == "gui"
	_same = args[3] == args[4]
	_boot = preload("res://core/boot.tscn").instantiate() as AppRoot
	add_child(_boot)
	await get_tree().process_frame
	_ui = _boot.get_node("UILayer/QuestInterface") as QuestInterface
	_service = _ui._service
	_service.command_completed.connect(func(result: QuestIntentResult) -> void: _results.append(result))
	var mine := _new_host if _role == "host" else _new_client
	if not _check(ContentRegistry.has_id(SHARED) == mine and ContentRegistry.has_id(&"first_hunt") == mine, "this checkout has the content it claims"):
		return
	var passed := false
	if _role == "host":
		passed = await _host(int(args[2]))
	else:
		passed = await _client(int(args[2]))
	if passed:
		_boot.queue_free()
		await get_tree().process_frame
		print("QUEST V21 COMPAT PASS role=", _role)
		get_tree().quit()

# Host --------------------------------------------------------------------------

func _host(port: int) -> bool:
	# This probe is copied into older worktrees without the prologue fixture.
	var fixtures: Variant = load("res://tests/fixtures/quest_achievement_fixtures.gd")
	if fixtures.has_method("established_start"):
		fixtures.established_start()
	_boot._host_game(port)
	if not _check(NetworkManager.is_server(), "host starts"):
		return false
	_widen(NetworkManager.authoritative_actor(1).get_parent().get_node("milo"))
	_mark("host")
	if not await _file("joined"):
		return false
	var remote := StringName(FileAccess.get_file_as_string(_directory.path_join("identity")))
	if not _new_host:
		return await _old_host(remote)
	# The remote player's own unlock and pending reward.
	GameSession.report_quest_event(T.KILL_ENEMY, &"sewer_beetle", 1, remote)
	if not _check(GameSession.get_achievement_system().state_for(remote).is_unlocked(&"first_hunt"), "the host unlocks the remote player's achievement"):
		return false
	_mark("unlocked")
	if not await _file("unlock-seen"):
		return false
	# A quest the older client does not know, accepted while it is connected.
	var local := GameSession.get_local_player_id()
	if not _check(GameSession.start_quest_command(SHARED, local, QuestInteractionContext.new(&"milo", local), 0).success, "the host accepts a new shared quest"):
		return false
	_mark("live")
	if not await _file("live-seen") or not await _file("left") or not await _wait(func() -> bool: return multiplayer.get_peers().is_empty(), "the client leaves"):
		return false
	GameSession.start_quest_command(PERSONAL, remote, QuestInteractionContext.new(&"milo", remote), 0)
	GameSession.report_quest_event(T.KILL_ENEMY, &"sewer_beetle", 1)
	var before := _quest_record()
	# The same world through a save: the next join is a restored one.
	if not _check(SaveManager.save_game("user://mismatch.json") and SaveManager.load_game("user://mismatch.json"), "the host saves and restores its world"):
		return false
	if not _check(_quest_record() == before, "the restored quest is the same"):
		return false
	SceneRouter.go_to_settlement()
	for frame in 10:
		await get_tree().process_frame
	_widen(NetworkManager.authoritative_actor(1).get_parent().get_node("milo"))
	_mark("rejoin")
	if not await _file("rejoined"):
		return false
	if not _check(_quest_record() == before and GameSession.get_achievement_system().state_for(remote).unlock_record(&"first_hunt").reward_status == AchievementState.RewardStatus.PENDING,
			"whatever the client can read, the host's records stay as they were"):
		return false
	if _same:
		# This build as the one with less content (the client drops a definition):
		# a live quest it cannot read must not leave its journal READY.
		GameSession.start_quest_command(&"moss_supply_request", remote, QuestInteractionContext.new(&"milo", remote), 0)
		if not await _file("unreadable-seen"):
			return false
	_mark("done")
	if not await _wait(func() -> bool: return multiplayer.get_peers().is_empty(), "the client leaves again"):
		return false
	_boot._leave_game()
	return true

func _quest_record() -> Dictionary:
	return QuestSaveCodec.to_v6(GameSession.progression.get_quest_state(SHARED, &"", ContentRegistry))

## STEP 6.1 as host: it never heard of the new quests and must refuse them.
func _old_host(remote: StringName) -> bool:
	if not await _file("asked"):
		return false
	var personal := GameSession.progression.get_personal_progression(remote)
	if not _check(GameSession.get_shared_quest_states().keys() == [OLD] and personal.quest_states.is_empty(), "an older host creates no state for an unknown quest"):
		return false
	_mark("done")
	if not await _wait(func() -> bool: return multiplayer.get_peers().is_empty(), "the client leaves"):
		return false
	_boot._leave_game()
	return true

# Client ------------------------------------------------------------------------

func _client(port: int) -> bool:
	if not await _join(port, true):
		return false
	_mark("identity", String(GameSession.get_local_player_id()))
	_mark("joined")
	if not _new_host:
		return await _ask_old_host()
	if not await _file("unlocked") or not await _wait(func() -> bool: return _service.unlock_causes().has(&"first_hunt"), "the private record arrives"):
		return false
	var rows := _service.definition_ids(true)
	var toasts := ([_ui._feed._toast_text.text] + _ui._feed._queue).filter(func(text: String) -> bool: return text.begins_with("Achievement unlocked") or text.begins_with(tr("ACHIEVEMENT_TOAST_UNLOCKED")))
	if not _check(_service.sync_state() == SYNC.READY and rows.has(&"first_hunt") == _new_client and toasts.is_empty() != _new_client,
			"an unknown achievement is kept as data and never shown: %s" % [toasts]):
		return false
	_mark("unlock-seen")
	if not await _file("live"):
		return false
	if _new_client:
		if not await _wait(func() -> bool: return _service.quest_view(SHARED).get("run", 0) == 1, "the new quest arrives live"):
			return false
	else:
		await get_tree().create_timer(1.5).timeout
		if not _check(GameSession.get_shared_quest_states().is_empty(), "an unknown live quest creates no state"):
			return false
	_mark("live-seen")
	_boot._leave_game()
	if not await _wait(func() -> bool: return not _boot._menu_transition_pending and not _boot.multiplayer_panel.join_button.disabled, "menu after leaving"):
		return false
	_mark("left")
	if not await _file("rejoin") or not await _join(port, _new_client):
		return false
	if _new_client:
		ContentRegistry._definitions.erase(&"moss_supply_request")
		if not _check(_service.quest_view(SHARED).objectives[0].progress == 1 and _service.quest_view(PERSONAL).run == 1 \
				and _service.achievement_view(&"first_hunt").reward_available, "the same content reads the whole restored record"):
			return false
	else:
		await _press(KEY_K)
		print("CONTENT MISMATCH journal: ", _ui._status.text)
		if not _check(_ui._status.visible and (_ui._status.text.begins_with("Synchronization failed") or _ui._status.text.begins_with(tr("QUEST_SYNC_FAILED").format({"reason": ""}).strip_edges())) and not _ui._quests.visible, "the older journal says that it could not synchronize"):
			return false
		await _press(KEY_ESCAPE)
		var personal := GameSession.progression.get_personal_progression(GameSession.get_local_player_id())
		if not _check(GameSession.get_shared_quest_states().is_empty() and personal.quest_states.is_empty() \
				and (personal.achievements == null or personal.achievements.is_empty()), "and applies no part of the batch"):
			return false
		if not _check(_service.request_quest_action(A.ACCEPT, OLD, 0) == 0, "nor sends commands on it"):
			return false
	_mark("rejoined")
	if _same:
		if not await _wait(func() -> bool: return _service.sync_state() == SYNC.FAILED, "a live quest without a definition ends the READY state"):
			return false
		print("CONTENT MISMATCH live: ", _service.sync_failure_reason())
		if not _check(GameSession.get_shared_quest_states().has(SHARED), "what was already read stays"):
			return false
		_mark("unreadable-seen")
	if not await _file("done"):
		return false
	_boot._leave_game()
	return true

func _ask_old_host() -> bool:
	if not _check(_service.definition_ids(false).size() == 9, "this build lists its own quests"):
		return false
	if not await _wait(func() -> bool: return _service.supports_intent_results(), "structured results"):
		return false
	for step: Array in [[A.TALK, &"milo", true], [A.ACCEPT, SHARED, false], [A.ACCEPT, PERSONAL, false], [A.ACCEPT, OLD, true]]:
		var asked := _results.size()
		if step[0] == A.TALK:
			_service.request_talk(step[1])
		else:
			_service.request_quest_action(step[0], step[1], 0)
		if not await _wait(func() -> bool: return _results.size() > asked, "%s is answered" % step[1]):
			return false
		print("CONTENT MISMATCH %s: %s %s" % [step[1], _results[-1].success, _results[-1].message])
		if not _check(_results[-1].success == step[2], "an older host answers %s with %s" % [step[1], step[2]]):
			return false
	if not await _wait(func() -> bool: return _service.quest_view(OLD).run == 1, "the quest both builds know still works"):
		return false
	if not _check(_service.quest_view(SHARED).run == 0 and _service.quest_view(PERSONAL).run == 0 and _service.unlock_causes().is_empty() \
			and _service.sync_state() == SYNC.READY, "the client invents nothing the host did not confirm"):
		return false
	_mark("asked")
	if not await _file("done"):
		return false
	_boot._leave_game()
	return true

func _join(port: int, readable: bool) -> bool:
	_boot._join_game("127.0.0.1", port)
	var wanted := SYNC.READY if readable else SYNC.FAILED
	if not await _wait(func() -> bool: return _service.sync_state() == wanted and NetworkManager.is_local_world_ready() \
			and get_tree().get_first_node_in_group(&"local_player") != null, "the baseline ends %s" % SYNC.keys()[wanted]):
		return false
	_widen(_boot.world_layer.get_child(0).get_node("milo"))
	return true

func _press(key: Key) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.physical_keycode = key
		event.keycode = key
		event.pressed = pressed
		get_viewport().push_input(event, true)
	for frame in 3:
		await get_tree().process_frame

func _widen(target: InteractionTarget) -> void:
	target.interaction_priority = 100
	for node in target.get_children():
		if node is CollisionShape2D:
			var shape := RectangleShape2D.new()
			shape.size = Vector2(1400, 180)
			node.shape = shape

func _mark(name: String, value := "ready") -> void:
	var path := _directory.path_join(name)
	var stream := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	stream.store_string(value)
	stream.close()
	DirAccess.rename_absolute(path + ".tmp", path)

func _file(name: String) -> bool:
	return await _wait(func() -> bool: return FileAccess.file_exists(_directory.path_join(name)), "peer reaches: " + name, LIMIT * 2)

func _wait(condition: Callable, label: String, limit := LIMIT) -> bool:
	var deadline := Time.get_ticks_msec() + limit
	while not condition.call() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	return _check(condition.call(), label)

func _check(value: bool, label: String) -> bool:
	if not value and not _failed:
		_failed = true
		push_error("QUEST CONTENT MISMATCH role=%s: %s [sync=%s %s]" % [_role, label, _service.sync_state(), _service.sync_failure_reason()])
		get_tree().quit(1)
	return value
