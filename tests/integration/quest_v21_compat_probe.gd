extends Node
## One role of a generation pair (tools/test_quest_v21_compat.py). This file also
## runs inside the older checkouts, so it names no class or member they lack: the
## quest screen and the structured-result API are looked up at run time.
## Arguments: directory, role (host/client), port, host and client generation
## (plain: v21 before structured results, structured: v21 STEP 5.2, v22base:
## protocol v22 with the STEP 6.1 screen, v23base to v48base, gui: current v49). A pair
## of the same protocol runs the quest journey; any older peer and the current
## one must be refused at the handshake, in either role.

const F := preload("res://tests/fixtures/quest_achievement_fixtures.gd")
const InputProbe := preload("res://tests/integration/test_inventory_windows.gd")
const T := QuestObjectiveDefinition.ObjectiveType
const QUEST := &"sewer_supplies"
const ACHIEVEMENT := &"compat_achievement"
const LIMIT := 12000

var _directory: String
var _role: String
var _host_kind: String
var _client_kind: String
var _boot: AppRoot
var _service: Node
var _screen: Node
var _failed := false

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	_directory = args[0]
	_role = args[1]
	_host_kind = args[3]
	_client_kind = args[4]
	var achievement := F.achievement(ACHIEVEMENT, [F.condition(&"scrap", F.OCCURRED, T.COLLECT_ITEM, &"rusty_scrap")])
	achievement.reward_item_ids = [&"berry"]
	achievement.reward_amounts = [2]
	ContentRegistry._definitions[ACHIEVEMENT] = achievement
	_boot = preload("res://core/boot.tscn").instantiate() as AppRoot
	add_child(_boot)
	await get_tree().process_frame
	_service = get_tree().get_first_node_in_group(&"quest_replication_service")
	_screen = _boot.get_node_or_null("UILayer/QuestInterface")
	# All builds from v22 onward have the quest screen.
	if not _check((_screen != null) == (_kind() not in ["plain", "structured"]) and _service.has_method("supports_intent_results") == (_kind() != "plain"),
			"this checkout is the generation it claims: " + _kind()):
		return
	var passed := false
	var refused := (_host_kind == "gui") != (_client_kind == "gui")
	if _role == "host" and refused:
		passed = await _host_refuses(int(args[2]))
	elif _role == "host":
		passed = await _host(int(args[2]))
	elif refused:
		passed = await _client_refused(int(args[2]))
	else:
		passed = await _client(int(args[2]))
	if passed:
		print("QUEST V21 COMPAT PASS role=", _role)
		if SceneRouter.has_method("quit_after_world_cleanup"):
			SceneRouter.call("quit_after_world_cleanup")
		else:
			_boot.queue_free()
			await get_tree().process_frame
			get_tree().quit()

func _kind() -> String:
	return _host_kind if _role == "host" else _client_kind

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
	if not await _file("accepted"):
		return false
	var remote := StringName(FileAccess.get_file_as_string(_directory.path_join("identity")))
	var state := _quest()
	if not _check(state != null and state.run_id == 1 and not state.completed, "the client's accept started one run"):
		return false
	var storage := GameSession.settlement.storage.count(&"mushroom_stew")
	GameSession.report_quest_event(T.COLLECT_ITEM, &"rusty_scrap", 3, remote)
	GameSession.report_quest_event(T.UPGRADE_FACILITY, &"workbench", 1, remote)
	if not await _file("claimed"):
		return false
	if not _check(state.reward_claimed and state.claimed_count == 1 and GameSession.settlement.storage.count(&"mushroom_stew") == storage + 1,
			"the shared reward is paid once"):
		return false
	_mark("host-checked")
	if not await _file("done"):
		return false
	var paid := GameSession.get_achievement_system().state_for(remote).unlock_record(ACHIEVEMENT).reward_status
	var claimable := _client_kind != "gui" or _host_kind != "plain"
	if not _check(paid == (AchievementState.RewardStatus.CLAIMED if claimable else AchievementState.RewardStatus.PENDING),
			"the achievement reward follows the pair's command support"):
		return false
	_mark("leave")
	if not await _wait(func() -> bool: return multiplayer.get_peers().is_empty(), "the client leaves"):
		return false
	_boot._leave_game()
	return true

## Mixed protocol: the host never attaches the other generation.
func _host_refuses(port: int) -> bool:
	_boot._host_game(port)
	if not _check(NetworkManager.is_server(), "host starts"):
		return false
	_mark("host")
	if not await _file("refused"):
		return false
	if not _check(NetworkManager.players.size() == 1 and GameSession.players.size() == 1,
			"the other protocol generation was never attached"):
		return false
	_boot._leave_game()
	return true

## Mixed protocol: the join ends at the handshake with the protocol message and
## no quest state ever arrives.
func _client_refused(port: int) -> bool:
	_boot._join_game("127.0.0.1", port)
	if not await _wait(func() -> bool: return NetworkManager.last_error == "Incompatible multiplayer protocol version" \
			and not NetworkManager.is_session_connected(), "the handshake refuses the other protocol generation"):
		return false
	if not _check(not _service.baseline_complete and _quest() == null, "no baseline or quest mirror crosses generations"):
		return false
	_mark("refused")
	return true

func _client(port: int) -> bool:
	if not await _join(port):
		return false
	_mark("identity", String(GameSession.get_local_player_id()))
	if not await _interact(["DIALOGUE_ACCEPT", "Accept quest"]) or not await _wait(func() -> bool: return _quest() != null and _quest().run_id == 1, "the accepted run is replicated"):
		return false
	_mark("accepted")
	if not await _wait(func() -> bool: return _quest().completed and _record() != null, "progress and the private achievement are replicated"):
		return false
	if _screen != null and not await _check_journals():
		return false
	if not await _interact(["DIALOGUE_CLAIM", "Claim quest reward"]) or not await _wait(func() -> bool: return _quest().reward_claimed, "the claim is replicated"):
		return false
	_mark("claimed")
	if not await _file("host-checked"):
		return false
	var bag := GameSession.get_local_player().inventory.count(&"berry")
	var claimable := _client_kind != "gui" or _host_kind != "plain"
	var sent: Variant = _service.request_achievement_reward(ACHIEVEMENT)
	if claimable:
		if not await _wait(func() -> bool: return GameSession.get_local_player().inventory.count(&"berry") == bag + 2 \
				and _record().reward_status == AchievementState.RewardStatus.CLAIMED, "the achievement reward reaches its owner"):
			return false
	elif not _check(sent == 0, "a host without structured results gets no GUI command"):
		return false
	_boot._leave_game()
	if not await _wait(func() -> bool: return not _boot._menu_transition_pending and not _boot.multiplayer_panel.join_button.disabled, "menu after leaving"):
		return false
	# The host retires the old attachment before the same player returns.
	await get_tree().create_timer(1.0).timeout
	if not await _join(port):
		return false
	# A reconnect is a new connection: it receives a new baseline with the records.
	if not await _wait(func() -> bool: return _quest() != null and _quest().run_id == 1 and _quest().reward_claimed and _record() != null,
			"a reconnect restores shared and private records"):
		return false
	_mark("done")
	if not await _file("leave"):
		return false
	_boot._leave_game()
	return true

func _join(port: int) -> bool:
	_boot._join_game("127.0.0.1", port)
	if not await _wait(func() -> bool: return _service.baseline_complete and NetworkManager.is_local_world_ready() \
			and get_tree().get_first_node_in_group(&"local_player") != null, "baseline completes"):
		return false
	# The capability notice follows the baseline on the same channel.
	if _client_kind != "plain":
		if _host_kind == "plain":
			await get_tree().create_timer(1.0).timeout
			if not _check(not _service.supports_intent_results(), "an older host is not mistaken for a structured one"):
				return false
		elif not await _wait(func() -> bool: return _service.supports_intent_results(), "the host announces structured results"):
			return false
	_widen(_boot.world_layer.get_child(0).get_node("milo"))
	return true

## The player's E key at Milo. With the dialogue the player also chooses; every
## other pair runs the original one-press shortcut.
## Older generations of this source run the same probe: they have no
## localization classes and show English captions, the current one shows
## translation keys (and its own language), so both forms are accepted.
func _interact(captions: Array) -> bool:
	var actor := get_tree().get_first_node_in_group(&"local_player") as PlayerActor
	if not await _wait(func() -> bool: return actor.interaction.current_target != null and actor.interaction.current_target.interaction_id == &"milo", "Milo is selected"):
		return false
	await InputProbe.key(self, (InputMap.action_get_events(&"interact")[0] as InputEventKey).physical_keycode)
	if _screen == null or _host_kind == "plain":
		return _check(_screen == null or _screen._page == 0, "the shortcut opens no dialogue")
	if not await _wait(func() -> bool: return _screen._approved and not _screen._commands.busy, "dialogue is approved"):
		return false
	for frame in 2:
		await get_tree().process_frame
	for button: Button in _screen._dialogue.find_children("*", "Button", true, false):
		# Newer builds offer more than this quest.
		if button.text in captions and not button.disabled \
				and (button.get_parent().find_children("*", "Label", false, false)[0] as Label).text \
					in [(ContentRegistry.get_definition(QUEST) as QuestDefinition).title, tr("QUEST_SEWER_SUPPLIES_TITLE")]:
			_screen._dialogue.ensure_control_visible(button)
			await get_tree().process_frame
			await InputProbe.click(self, button)
			await InputProbe.key(self, KEY_ESCAPE)
			return true
	return _check(false, "dialogue offers: %s" % [captions])

func _check_journals() -> bool:
	await InputProbe.key(self, KEY_K)
	var shown: bool = _screen._quests.visible and _screen._quests._list.item_count == 1
	var read_only: bool = _screen._status.visible and (_screen._status.text.contains("Read-only") or _screen._status.text == tr("QUEST_READ_ONLY"))
	await InputProbe.key(self, KEY_L)
	var claim: Button
	for button: Button in _screen._achievements.find_children("*", "Button", true, false):
		if button.text in ["ACHIEVEMENT_CLAIM_REWARD", "Claim reward"]:
			claim = button
	var live := claim != null and not claim.disabled
	await InputProbe.key(self, KEY_ESCAPE)
	return _check(shown and read_only == (_host_kind == "plain") and live == (_host_kind != "plain"),
		"journal is readable and offers commands only to a structured host: %s" % [[shown, read_only, live]])

func _quest() -> QuestState:
	return GameSession.get_shared_quest_states().get(QUEST) as QuestState

func _record() -> AchievementState.Unlock:
	var personal := GameSession.progression.get_personal_progression(GameSession.get_local_player_id())
	return personal.achievements.unlock_record(ACHIEVEMENT) if personal != null and personal.achievements != null else null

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
		push_error("QUEST V21 COMPAT role=%s host=%s client=%s: %s" % [_role, _host_kind, _client_kind, label])
		get_tree().quit(1)
	return value
