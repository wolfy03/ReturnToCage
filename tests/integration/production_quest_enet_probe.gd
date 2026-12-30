extends "res://tests/integration/production_playthrough_probe.gd"
## STEP 6.2: the shipped quests with 2-4 independent processes over ENet. Every
## participant walks, fights and clicks with its own input; nothing is
## teleported or granted. Role 0 hosts and plays too.
##
##   role 1 accepts the shared survey, fights the first beetle
##   role 0 finds the ladder in the same expedition
##   the last role fights the second beetle, which completes the survey while
##   everyone at home has a journal open
##   all clients report and claim at one barrier; one of each wins
##   role 1 claims a private reward, returns by seed, leaves and rejoins

const A := QuestIntentCommand.Action
const SURVEY := &"sewer_route_survey"
const MOSS := &"moss_supply_request"

var _directory: String
var _index: int
var _players: int
var _last: int
var _results: Array[QuestIntentResult] = []
var _own_moss := 0

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	_directory = args[0]
	_index = int(args[1])
	_players = int(args[2])
	_last = _players - 1
	_reach = 14.0
	var port := int(args[3])
	if OS.get_environment("RTC_PROBE_SHOTS") != "" and DisplayServer.get_name() != "headless":
		_shots = OS.get_environment("RTC_PROBE_SHOTS").path_join("peer-%d" % _index)
		DirAccess.make_dir_recursive_absolute(_shots)
	_boot = preload("res://core/boot.tscn").instantiate() as AppRoot
	add_child(_boot)
	await _frames(2)
	_ui = _boot.get_node("UILayer/QuestInterface") as QuestInterface
	_service = _ui._service
	_service.command_completed.connect(func(result: QuestIntentResult) -> void: _results.append(result))
	if _index == 0:
		QuestAchievementFixtures.established_start()
		_boot._host_game(port)
		_mark("host")
		GameSession.subscribe_gameplay_events(_count_by_player)
	else:
		_boot._join_game("127.0.0.1", port)
	_finished = await _story(port) and not _failed
	for code: int in _held.keys():
		_hold(code, false)
	NetworkManager.leave_game()
	_boot.queue_free()
	await _frames(2)
	await _settle_audio()
	if _finished:
		print("QUEST GUI ENET PASS role=", _index)
	get_tree().quit(0 if _finished else 1)

func _actor() -> PlayerActor:
	return get_tree().get_first_node_in_group(&"local_player") as PlayerActor

func _grounded() -> bool:
	return _actor().movement.mode == MovementComponent.Mode.GROUND

## Host's own tally of who did what, to compare with every mirror.
func _count_by_player(event: GameplayEvent) -> void:
	var key := "%s|%s:%s" % [event.actor_player_id, T.keys()[event.type], event.target_id]
	_facts[key] = _facts.get(key, 0) + event.amount

func _story(port: int) -> bool:
	if not await _wait(func() -> bool: return _service.baseline_complete and _service.supports_intent_results() and _actor() != null and _grounded(), 1200, "joined"):
		return false
	_mark("id-%d" % _index, String(GameSession.get_local_player_id()))
	if not await _together("joined"):
		return false
	# Accept: one shared quest, one personal quest for each client.
	if _index == 1:
		if not await _open_milo() or not await _choose(SURVEY, "DIALOGUE_ACCEPT"):
			return false
		await _shot("accepted")
		await _leave_dialogue()
	if not await _wait(func() -> bool: return _service.quest_view(SURVEY).run == 1, 900, "everyone sees the accepted survey"):
		return false
	for role in range(1, _players):
		if _index == role:
			if not await _open_milo() or not await _choose(MOSS, "DIALOGUE_ACCEPT"):
				return false
			await _leave_dialogue()
		if not await _together("moss-%d" % role):
			return false
	if not _check(_service.quest_view(MOSS).run == (0 if _index == 0 else 1), "a personal quest starts for its own player"):
		return false
	if not await _first_expedition() or not await _second_expedition():
		return false
	if not await _races() or not await _private_reward() or not await _seed():
		return false
	if not await _reconnect(port):
		return false
	return await _together("end")

func _first_expedition() -> bool:
	if _index == 1:
		if not await _enter_sewer() or not await _walk(900.0, 1800):
			return false
		await _fight_all(600.0)
		if not await _wait(func() -> bool: return _unlocked(&"first_hunt"), 600, "the kill is mine"):
			return false
		_check(_toasted(QuestDisplay.name_for(&"first_hunt")), "and toasts here: %s" % [UI_toasts()])
		await _shot("first-hunt")
		await _pick_up_loot()
		_own_moss = _service.quest_view(MOSS).objectives[0].progress
		_mark("beetle-1")
		if not await _file("ladder") or not await _walk(90.0, 1800) or not await _interact(&"sewer_entrance") or not await _home():
			return false
	elif _index == 0:
		if not await _file("beetle-1") or not await _enter_sewer() or not await _walk(1370.0, 2400) or not await _climb(1370.0, 204.0):
			return false
		_hold(KEYS.up, true)
		await _wait(func() -> bool: return _grounded() and _actor().global_position.y < 230.0, 300, "the ladder landing")
		_hold(KEYS.up, false)
		if not await _wait(func() -> bool: return _service.quest_view(SURVEY).objectives[1].completed, 300, "the ladder is found"):
			return false
		_mark("ladder")
		if not await _interact(&"sewer_ladder") or not await _home():
			return false
	if not await _together("first-home"):
		return false
	var view := _service.quest_view(SURVEY)
	_check([view.objectives[0].progress, view.objectives[1].progress, view.completed] == [1, 1, false], "two players' work is one shared progress: %s" % [view.objectives])
	_check(_unlocked(&"first_hunt") == (_index == 1), "only the fighter has First Hunt")
	_check(_index == 1 or not _toasted(QuestDisplay.name_for(&"first_hunt")), "nobody else is told")
	return not _failed

func _second_expedition() -> bool:
	if _index != _last:
		# At home with a journal open when the survey completes.
		await _press(KEY_K)
		_ui._feed.reset()
		_mark("reading-%d" % _index)
		if not await _wait(func() -> bool: return _service.quest_view(SURVEY).completed, 5400, "the last player completes the survey"):
			return false
		await _frames(30)
		_check(_toasted(LocalizationManager.text("QUEST_TOAST_GOALS_COMPLETED")) and not _ui._feed._toast.is_visible_in_tree(), "the news waits behind the journal: %s" % [UI_toasts()])
		await _shot("journal-completed")
		await _press(KEY_ESCAPE)
		_check(_ui._feed._toast.is_visible_in_tree() and _ui._feed._toast_text.text.contains(QuestDisplay.name_for(&"sewer_route_survey")), "and shows when it closes")
		await _shot("held-toast")
	else:
		for role in _last:
			if not await _file("reading-%d" % role):
				return false
		if not await _enter_sewer() or not await _walk(900.0, 1800):
			return false
		await _fight_all(600.0)
		if not await _wait(func() -> bool: return _service.quest_view(SURVEY).completed, 600, "the second beetle completes the survey"):
			return false
		await _pick_up_loot()
		_own_moss = _service.quest_view(MOSS).objectives[0].progress
		_check(_unlocked(&"first_quest"), "finishing it is this player's first quest")
		if not await _walk(90.0, 1800) or not await _interact(&"sewer_entrance") or not await _home():
			return false
	if not await _together("second-home"):
		return false
	if _index != _last:
		_check(not _unlocked(&"first_quest"), "the final contributor alone gets the personal credit")
	_check(_index == 0 or _service.quest_view(MOSS).objectives[0].progress == _own_moss, "personal gathering never mixes")
	if _index == 0:
		for role in range(1, _players):
			var state := GameSession.progression.get_quest_state(MOSS, _id(role), ContentRegistry)
			_check(state.progress_by_objective_id[&"gather_moss"] == mini(5, _facts.get("%s|COLLECT_ITEM:moss_fiber" % _id(role), 0)), "role %d's moss is what role %d picked up" % [role, role])
	return not _failed

func _races() -> bool:
	if _index > 0 and not await _open_milo():
		return false
	var storage := GameSession.settlement.storage
	var before := [storage.count(&"water_drop"), storage.count(&"berry")]
	for entry: Array in [["report", A.REPORT, 1, &""], ["claim", A.CLAIM, 1, &"reward_unavailable"], ["claim-again", A.CLAIM, 0, &"reward_unavailable"]]:
		if not await _race(entry[0], entry[1], entry[2], entry[3]):
			return false
	if not await _wait(func() -> bool: return _service.quest_view(SURVEY).reward_claimed, 600, "everyone sees the claimed reward"):
		return false
	if _index == 0:
		_check([storage.count(&"water_drop") - before[0], storage.count(&"berry") - before[1]] == [2, 2], "shared storage is paid once")
	else:
		_check(_service.quest_view(&"forest_pathfinder").can_accept, "the next main quest opens for everyone")
		await _shot("shared-claimed")
		await _leave_dialogue()
	return await _together("raced")

func _race(name: String, action: QuestIntentCommand.Action, winners: int, refusal: StringName) -> bool:
	if not await _together(name + "-ready"):
		return false
	if _index == 0:
		for role in range(1, _players):
			if not await _file("%s-%d" % [name, role]):
				return false
		var entries := range(1, _players).map(func(role: int) -> Dictionary: return JSON.parse_string(_read("%s-%d" % [name, role])))
		print("QUEST GUI RACE ", name, " ", JSON.stringify(entries))
		var won := entries.filter(func(e: Dictionary) -> bool: return e.success).size()
		return _check(won == winners and entries.all(func(e: Dictionary) -> bool: return e.success or refusal.is_empty() or e.code == String(refusal)), "%s: %d of %d win" % [name, won, _players - 1])
	var asked := _results.size()
	_ui._submit(action, SURVEY, 1)
	if not await _wait(func() -> bool: return _results.size() > asked, 900, name + " is answered"):
		return false
	_mark("%s-%d" % [name, _index], JSON.stringify({"role": _index, "success": _results[-1].success, "code": String(_results[-1].code), "sequence": _results[-1].sequence}))
	return true

func _private_reward() -> bool:
	var bag := GameSession.get_local_player().inventory
	var before := bag.count(&"berry")
	if not await _together("before-reward"):
		return false
	if _index == 1:
		await _press(KEY_L)
		for index in _ui._achievements._visible_rows.size():
			if _ui._achievements._visible_rows[index].id == &"first_hunt":
				_ui._achievements._select(index)
				break
		await _frames(3)
		await _shot("pending-reward")
		for button: Button in _ui._achievements.find_children("*", "Button", true, false):
			if button.text == "ACHIEVEMENT_CLAIM_REWARD":
				await InputProbe.click(self, button)
				break
		if not await _wait(func() -> bool: return bag.count(&"berry") == before + 2, 600, "First Hunt pays its owner"):
			return false
		await _press(KEY_ESCAPE)
	if not await _together("after-reward"):
		return false
	return _check(bag.count(&"berry") == before + (2 if _index == 1 else 0), "nobody else is paid")

func _seed() -> bool:
	if _index == 1:
		if not await _enter_sewer():
			return false
		await _frames(30)
		_tap(KEYS.quick)
		if not await _home(900) or not await _wait(func() -> bool: return _unlocked(&"emergency_escape"), 600, "the spent seed unlocks the hidden achievement"):
			return false
		_check(_toasted(QuestDisplay.name_for(&"emergency_escape")), "after the world change, with its toast: %s" % [UI_toasts()])
		await _shot("seed-return")
	if not await _together("seed"):
		return false
	return _check(_service.achievement_view(&"emergency_escape").concealed == (_index != 1), "others learn nothing about it")

func _reconnect(port: int) -> bool:
	if _index == 1:
		_boot._leave_game()
		if not await _until(func() -> bool: return not _boot._menu_transition_pending and not _boot.multiplayer_panel.join_button.disabled, 900, "back in the menu"):
			return false
		_mark("left")
		if not await _file("rejoin"):
			return false
		_boot._join_game("127.0.0.1", port)
		if not await _until(func() -> bool: return _service.baseline_complete and _service.unlock_causes().has(&"first_hunt") and _actor() != null, 1200, "the record comes back"):
			return false
		_check(_service.achievement_view(&"first_hunt").reward_status == AchievementState.RewardStatus.CLAIMED and _service.quest_view(SURVEY).reward_claimed \
			and _service.quest_view(MOSS).objectives[0].progress == _own_moss, "complete")
		_check(UI_toasts().is_empty(), "without old news: %s" % [UI_toasts()])
	elif _index == 0:
		if not await _file("left") or not await _wait(func() -> bool: return multiplayer.get_peers().size() == _players - 2, 900, "role 1 is gone"):
			return false
		_mark("rejoin")
	return not _failed

# Shared helpers ------------------------------------------------------------------

func _enter_sewer() -> bool:
	if not await _interact(&"sewer_gate"):
		return false
	return await _wait(func() -> bool: return GameSession.get_local_player_world().world_id == &"adventure:sewer_region" and NetworkManager.is_local_world_ready() \
		and _service.baseline_complete and _actor() != null and _grounded(), 900, "entering the sewer")

func _home(limit := 900) -> bool:
	return await _wait(func() -> bool: return GameSession.get_local_player_world().world_id == PlayerWorldState.SETTLEMENT_WORLD_ID and NetworkManager.is_local_world_ready() \
		and _service.baseline_complete and _actor() != null and _grounded(), limit, "coming home")

func UI_toasts() -> Array:
	return ([_ui._feed._toast_text.text] if _ui._feed._toast.visible else []) + Array(_ui._feed._queue)

func _toasted(text: String) -> bool:
	return UI_toasts().any(func(toast: String) -> bool: return toast.contains(text))

func _id(role: int) -> StringName:
	return StringName(_read("id-%d" % role))

func _read(name: String) -> String:
	return FileAccess.get_file_as_string(_directory.path_join(name))

func _mark(name: String, value := "ready") -> void:
	var path := _directory.path_join(name)
	var stream := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	stream.store_string(value)
	stream.close()
	DirAccess.rename_absolute(path + ".tmp", path)

func _file(name: String) -> bool:
	return await _wait(func() -> bool: return FileAccess.file_exists(_directory.path_join(name)), 7200, "peer reaches " + name)

## Everyone arrives at one point before anyone goes on.
func _together(name: String) -> bool:
	_mark("%s-at-%d" % [name, _index])
	return await _wait(func() -> bool: return range(_players).all(func(role: int) -> bool:
		return FileAccess.file_exists(_directory.path_join("%s-at-%d" % [name, role]))), 7200, "everyone reaches " + name)

func _until(condition: Callable, limit: int, label: String) -> bool:
	return await _wait(condition, limit, label)
