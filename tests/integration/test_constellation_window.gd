extends RefCounted
## P9: the constellation window offline with a real actor. U opens it, a star
## selection is free, Invest asks first, Cancel spends nothing, Confirm buys one
## rank, and keys pressed inside the window stay ignored after it closes until
## released.

const PLAYER_SCENE := preload("res://gameplay/actors/player/player.tscn")
const WINDOW := preload("res://ui/perks/constellation_window.gd")
const A := &"perk_first_breath"
const C := &"perk_plumage"
const E := &"perk_guard"

func run(t: Node) -> void:
	var was_processing := GameSession.is_processing()
	GameSession.set_process(false)
	NetworkManager.leave_game()
	GameSession.start_new_game()
	var layer := Node2D.new()
	t.add_child(layer)
	var actor := PLAYER_SCENE.instantiate() as PlayerActor
	actor.setup_player(GameSession.get_local_peer_id())
	layer.add_child(actor)
	var window := WINDOW.new() as ConstellationWindow
	t.add_child(window)
	await t.get_tree().process_frame
	actor.set_physics_process(false)
	_test_open_and_cancel(t, window)
	_test_confirm(t, window)
	await _test_guard_path(t, window, actor)
	_test_expedition_and_death(t, window, actor)
	window.queue_free()
	layer.queue_free()
	await t.get_tree().process_frame
	GameSession.set_process(was_processing)
	GameSession.start_new_game()

func _key(window: ConstellationWindow, physical: Key, pressed: bool = true) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = physical
	event.pressed = pressed
	# The viewport's order: _input first; only an event nobody handled reaches
	# _unhandled_key_input (the window handles its own U while open).
	var was_open := window.is_open()
	window._input(event)
	if pressed and not was_open:
		window._unhandled_key_input(event)

func _points() -> Dictionary:
	return GameSession.perks().points(GameSession.progression.get_personal_progression(GameSession.get_local_player_id()))

func _test_open_and_cancel(t: Node, window: ConstellationWindow) -> void:
	t.assert_true(InputMap.has_action(&"open_perks") and InputMap.action_get_events(&"open_perks")[0].physical_keycode == KEY_U, "open_perks is U")
	_key(window, KEY_U)
	t.assert_true(window.is_open() and LocalInputContext.is_gameplay_blocked(), "U opens the window and takes gameplay input")
	t.assert_equal(window.view.selected, A, "the first opening selects A")
	window._tabs[&"constellation_archer"].pressed.emit()
	t.assert_equal(window.view.selected, &"perk_bow_aim", "archer opens at precision aim")
	t.assert_true(window.reason().is_empty(), "aim has no prerequisite")
	window._tabs[&"constellation_lancer"].pressed.emit()
	t.assert_equal(window.view.selected, &"perk_spear_power", "Lancer opens at spear training")
	t.assert_true(window.reason().is_empty(), "spear training is immediately available")
	for id: StringName in [&"perk_spear_breath", &"perk_spear_impact"]:
		window.view.select(id)
		t.assert_true(not window.reason().is_empty(), "advanced spear perks require training")
	window._tabs[&"constellation_archer"].pressed.emit()
	window.view.select(&"perk_bow_power")
	t.assert_true(not window.reason().is_empty(), "power requires aim")
	window._tabs[&"constellation_homebird"].pressed.emit()
	t.assert_equal(window.view.selected, A, "each constellation remembers its selection")
	window.open_confirmation()
	t.assert_true(window._tabs[&"constellation_archer"].disabled, "cannot change tree under a confirmation")
	t.assert_true(window.is_confirming(), "Invest asks for confirmation first")
	t.assert_true(window._confirm_body.text.contains("This cannot be undone."), "the confirmation says it cannot be undone")
	t.assert_true(window._confirm_body.text.contains("0 left"), "the confirmation shows the points left afterwards")
	_key(window, KEY_ESCAPE)
	t.assert_true(window.is_open() and not window.is_confirming(), "Escape closes the confirmation first")
	t.assert_equal(_points().available, 1, "a cancelled confirmation keeps the point")

func _test_confirm(t: Node, window: ConstellationWindow) -> void:
	var finished: Array = []
	var record := func(code: StringName) -> void: finished.append(code)
	window.purchase_finished.connect(record)
	window.open_confirmation()
	window.confirm_purchase()
	window.confirm_purchase()
	window.purchase_finished.disconnect(record)
	t.assert_equal(finished, [GameSession.PERK_OK], "one confirmation sends exactly one purchase")
	t.assert_equal([_points().available, GameSession.progression.get_personal_progression(GameSession.get_local_player_id()).perks.rank(A)], [0, 1],
		"confirming spends the point and raises A to 1")
	t.assert_true(window._invest_button.disabled, "A is at its max rank: Invest is disabled")
	window.view.select(C)
	t.assert_true(window._invest_button.disabled and window._reason.text == "Not enough points", "without points C cannot be invested and says why")
	_key(window, KEY_ESCAPE)
	t.assert_true(not window.is_open() and not LocalInputContext.is_gameplay_blocked(), "Escape closes the window and returns input")

func _test_guard_path(t: Node, window: ConstellationWindow, actor: PlayerActor) -> void:
	var personal := GameSession.progression.get_personal_progression(GameSession.get_local_player_id())
	personal.achievements = AchievementState.new(personal.player_id)
	for id in [&"first_collection", &"safe_return"]:
		personal.achievements.unlock(id, 1_800_000_000, false, AchievementState.Cause.LIVE_EVENT)
	GameSession.achievement_state_changed.emit(personal.player_id, personal.achievements.revision)
	_key(window, KEY_U)
	for perk_id in [C, E]:
		window.view.select(perk_id)
		window.open_confirmation()
		window.confirm_purchase()
	t.assert_equal(personal.perks.ranks(), {A: 1, C: 1, E: 1}, "C and E are bought through the window")
	# 2 is pressed while the window is open, and still held when it closes.
	var input := actor.input
	var slot_two := InputEventKey.new()
	slot_two.physical_keycode = KEY_2
	slot_two.pressed = true
	Input.action_press(&"use_skill_2")
	var used: Array = []
	var record := func(result: SkillUseResult) -> void: used.append(result.code)
	actor.network_skill.skill_request_resolved.connect(record)
	input._unhandled_input(slot_two)
	_key(window, KEY_U)
	t.assert_true(not window.is_open(), "U closes the window again")
	input._unhandled_input(slot_two)
	t.assert_equal(used, [], "a key held from inside the window does not fire after it closes")
	Input.action_release(&"use_skill_2")
	var release := InputEventKey.new()
	release.physical_keycode = KEY_2
	LocalInputContext._input(release)
	Input.action_press(&"use_skill_2")
	actor.combat.combat_runtime.apply_values(100.0, 100.0)
	input._unhandled_input(slot_two)
	Input.action_release(&"use_skill_2")
	LocalInputContext._input(release)
	actor.network_skill.skill_request_resolved.disconnect(record)
	t.assert_equal(used, [SkillUseResult.Code.OK], "a new 2 after closing uses the guard E unlocked")
	await t.get_tree().process_frame

func _test_expedition_and_death(t: Node, window: ConstellationWindow, actor: PlayerActor) -> void:
	t.assert_true(GameSession.request_adventure_from_exit(&"sewer_gate", &"sewer_region") != null, "the player leaves on an expedition")
	t.assert_true(window.open(), "the window opens on an expedition to read")
	window.view.select(&"perk_wingbeat")
	t.assert_true(window._invest_button.disabled and window._reason.text == "Invest in the Settlement", "investing waits for the Settlement")
	var life := GameSession.get_player_life_id(actor.peer_id)
	GameSession.handle_player_death(actor.peer_id, actor.global_position, life)
	t.assert_true(not window.is_open() and not LocalInputContext.is_gameplay_blocked(), "death closes the window and returns input")
