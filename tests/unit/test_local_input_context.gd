extends RefCounted

const PLAYER_SCENE := preload("res://gameplay/actors/player/player.tscn")
const ACTIONS := [&"jump", &"primary_attack", &"dodge", &"interact", &"use_quick_item"]
const SHORTCUTS := [&"open_inventory", &"open_equipment", &"pause"]

func run(t: Node) -> void:
	await _test_owners(t)
	_test_local_input(t)
	await _test_host_and_remote(t)
	_test_skill_keys(t)
	await _test_offline_skill_actor(t)

func _test_owners(t: Node) -> void:
	var owner_a := Node.new()
	var owner_b := Node.new()
	var unrelated := RefCounted.new()
	var changes: Array[bool] = []
	var record := func(blocked: bool) -> void: changes.append(blocked)
	LocalInputContext.gameplay_input_blocked_changed.connect(record)
	t.assert_true(not LocalInputContext.is_gameplay_blocked(), "no owners leaves input allowed")
	LocalInputContext.acquire(owner_a)
	t.assert_true(LocalInputContext.is_gameplay_blocked(), "first owner blocks input")
	LocalInputContext.acquire(owner_a)
	LocalInputContext.release(unrelated)
	t.assert_equal(changes, [true], "duplicate acquisition and unknown release emit nothing")
	LocalInputContext.acquire(owner_b)
	LocalInputContext.release(owner_a)
	t.assert_true(LocalInputContext.is_gameplay_blocked(), "second owner maintains the block after first release")
	t.assert_equal(changes, [true], "only aggregate state changes emit a signal")
	LocalInputContext.release(owner_b)
	t.assert_true(not LocalInputContext.is_gameplay_blocked(), "last owner release allows input")
	t.assert_equal(changes, [true, false], "last owner emits exactly one unblock")

	t.add_child(owner_a)
	LocalInputContext.acquire(owner_a)
	owner_a.queue_free()
	await t.get_tree().process_frame
	await t.get_tree().process_frame
	t.assert_equal(changes, [true, false, true, false], "deleted owner is pruned and emits without a query")
	t.assert_true(not LocalInputContext.is_gameplay_blocked(), "freed Node cannot hold input blocked")

	var transient := RefCounted.new()
	LocalInputContext.acquire(transient)
	transient = null
	t.assert_true(not LocalInputContext.is_gameplay_blocked(), "query prunes a deleted non-Node owner")
	t.assert_equal(changes, [true, false, true, false, true, false], "weak owner cleanup emits once")
	LocalInputContext.gameplay_input_blocked_changed.disconnect(record)
	owner_b.free()

func _test_local_input(t: Node) -> void:
	var owner := RefCounted.new()
	var local := PlayerInputComponent.new()
	t.add_child(local)
	var seen: Array[StringName] = []
	local.jump_requested.connect(func() -> void: seen.append(&"jump"))
	local.attack_requested.connect(func() -> void: seen.append(&"primary_attack"))
	local.dodge_requested.connect(func(_axis: float) -> void: seen.append(&"dodge"))
	local.interact_requested.connect(func() -> void: seen.append(&"interact"))
	local.quick_item_requested.connect(func() -> void: seen.append(&"use_quick_item"))
	local.inventory_requested.connect(func() -> void: seen.append(&"open_inventory"))
	local.equipment_requested.connect(func() -> void: seen.append(&"open_equipment"))
	local.pause_requested.connect(func() -> void: seen.append(&"pause"))

	Input.action_press(&"move_right")
	Input.action_press(&"move_up")
	local._process(0.0)
	_send(local, ACTIONS)
	t.assert_equal(local.move_vector, Vector2(1, -1), "unblocked local input samples both movement axes")
	t.assert_equal(seen, ACTIONS, "unblocked local input emits all gameplay edges")
	LocalInputContext.acquire(owner)
	t.assert_equal(local.move_vector, Vector2.ZERO, "acquire immediately clears axes before another process tick")
	t.assert_true(not local.take_jump_pressed(), "acquire clears a jump waiting for the network tick")
	# Even stale axes and a pending edge cannot leak at the transport boundary.
	local.move_axis = 1.0
	local.vertical_axis = -1.0
	local._jump_pressed = true
	var neutral := local.take_local_move_command(73)
	t.assert_true(neutral.sequence == 73 and neutral.move_axis == 0.0 and neutral.vertical_axis == 0.0 \
		and not neutral.jump_pressed and not local.take_jump_pressed(), "blocked Client packet advances sequence with neutral input")
	seen.clear()
	for action in ACTIONS:
		Input.action_press(action)
	_send(local, ACTIONS)
	local._process(0.0)
	t.assert_equal(local.move_vector, Vector2.ZERO, "blocked polling ignores held movement")
	t.assert_true(seen.is_empty() and not local.take_jump_pressed(), "blocked gameplay emits no signal and queues no jump")
	local.gameplay_actions_enabled = false
	local.network_intents_enabled = true
	_send(local, ACTIONS)
	t.assert_true(seen.is_empty() and not local.take_jump_pressed(), "blocked Client cannot emit intents")
	_send(local, SHORTCUTS)
	t.assert_equal(seen, SHORTCUTS, "inventory, equipment and pause shortcuts still dispatch")

	seen.clear()
	LocalInputContext.release(owner)
	local._process(0.0)
	_send(local, ACTIONS)
	t.assert_equal(local.move_vector, Vector2.ZERO, "held movement stays neutral after closing the UI")
	t.assert_true(seen.is_empty() and not local.take_jump_pressed(), "held actions do not replay on close")
	var replacement := PlayerInputComponent.new()
	t.add_child(replacement)
	replacement.configure_input(true, true)
	replacement._process(0.0)
	t.assert_equal(replacement.move_vector, Vector2.ZERO, "replacement actor cannot replay keys held across the last UI close")
	replacement.free()
	Input.action_press(&"move_left")
	local._process(0.0)
	t.assert_equal(local.move_axis, -1.0, "a fresh opposite movement key works while the old direction is still held")
	Input.action_release(&"move_left")
	for action in ACTIONS + [&"move_right", &"move_up"]:
		Input.action_release(action)
	# A release observed before the GUI consumes it allows a new press in the same frame.
	var release := InputEventAction.new()
	release.action = &"jump"
	LocalInputContext._input(release)
	Input.action_press(&"move_right")
	local._process(0.0)
	t.assert_equal(local.move_vector, Vector2.RIGHT, "release and new press rearm movement")
	_send(local, ACTIONS)
	t.assert_equal(seen, ACTIONS.slice(1), "Client re-emits fresh combat, interact and quick-item intents")
	t.assert_true(local.take_jump_pressed(), "fresh Client jump is queued for the move command")
	Input.action_release(&"move_right")
	local.free()

func _test_host_and_remote(t: Node) -> void:
	NetworkManager.leave_game()
	var port := 29000 + randi_range(0, 1000)
	t.assert_equal(NetworkManager.host_game(port, 2), OK, "input fixture opens a real local host")
	t.assert_true(GameSession.start_new_game(), "input fixture starts a session")
	var remote_id := &"player_bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
	NetworkManager.players[42] = NetworkPlayerInfo.new(42, remote_id, "B", true)
	NetworkManager.peer_to_player[42] = remote_id
	NetworkManager.player_to_peer[remote_id] = 42
	t.assert_true(GameSession.attach_player(42, remote_id) != null, "fixture attaches a remote PlayerState")
	var worlds := ServerWorldRoot.new()
	t.add_child(worlds)
	await t.get_tree().process_frame
	await t.get_tree().process_frame
	var settlement := worlds.runtime(&"settlement")
	var host := settlement.player_manager().get_actor(1) if settlement != null else null
	var remote := settlement.player_manager().get_actor(42) if settlement != null else null
	t.assert_true(host != null and remote != null, "authoritative runtime has host and remote PlayerActors")
	if host != null and remote != null:
		t.assert_true(not host.input.local_input_enabled and not remote.input.local_input_enabled, "authority receivers do not poll the keyboard")
		host.input.apply_move_command(PlayerMoveCommand.new(1, 1.0, -1.0, false))
		remote.input.apply_move_command(PlayerMoveCommand.new(1, -1.0, 1.0, false))
		for actor in [host, remote]:
			t.assert_true(actor.combat_action.begin_attack(), "actor starts an attack before the block")
			t.assert_equal(actor.input_buffer.submit_attack(2, 1.0), CombatInputBufferComponent.SubmitResult.BUFFERED,
				"actor has a follow-up queued before the block")
		var owner := RefCounted.new()
		LocalInputContext.acquire(owner)
		t.assert_equal(host.input.move_vector, Vector2.ZERO, "the Host authority clears its old local movement")
		t.assert_true(not host.input_buffer.has_pending() and host.combat_action.is_attacking(),
			"blocking drops the Host's pending follow-up while keeping its active attack")
		t.assert_equal(remote.input.move_vector, Vector2(-1, 1), "host UI does not erase remote movement")
		t.assert_true(remote.input_buffer.has_pending() and remote.combat_action.is_attacking(),
			"host UI does not clear the remote attack or follow-up")
		var received_jumps := [0, 0]
		host.input.jump_requested.connect(func() -> void: received_jumps[0] += 1)
		remote.input.jump_requested.connect(func() -> void: received_jumps[1] += 1)
		host.input.apply_move_command(PlayerMoveCommand.new(2, 1.0, 0.0, true))
		remote.input.apply_move_command(PlayerMoveCommand.new(2, 1.0, 0.0, true))
		t.assert_equal(host.input.move_vector, Vector2.ZERO, "blocked Host command receiver stays neutral")
		t.assert_equal(remote.input.move_vector, Vector2.RIGHT, "remote move commands still apply while the Host is blocked")
		t.assert_equal(received_jumps, [0, 1], "remote jump is still delivered and the Host jump is blocked")
		LocalInputContext.release(owner)
		host.input.apply_move_command(PlayerMoveCommand.new(3, 1.0, 0.0, true))
		t.assert_equal(received_jumps, [1, 1], "Host command receiver resumes on release")
		# S5: skill keys stay closed in multiplayer until S8, and a remote
		# presentation/authority receiver never turns a key into a skill.
		var used := [0]
		var count_use := func(_peer_id: int, _result: SkillUseResult) -> void: used[0] += 1
		GameSession.player_skill_used.connect(count_use)
		for actor in [host, remote]:
			t.assert_true(not actor.network_skill.accepts_local_requests(), "multiplayer actors do not accept skill keys yet")
			var stamina_before: float = actor.combat.current_stamina()
			actor.input.skill_requested.emit(1)
			t.assert_true(actor.combat.current_stamina() == stamina_before \
				and actor.player_state().skills.active_skill_ids().is_empty(), "a skill key changes nothing in multiplayer")
		GameSession.player_skill_used.disconnect(count_use)
		t.assert_equal(used[0], 0, "no multiplayer skill use was committed")
	worlds.queue_free()
	await t.get_tree().process_frame
	NetworkManager.leave_game()

func _send(target: PlayerInputComponent, actions: Array) -> void:
	for action in actions:
		var event := InputEventAction.new()
		event.action = action
		event.pressed = true
		target._unhandled_input(event)

## S5: the number-row skill keys share the gameplay input rules.
func _test_skill_keys(t: Node) -> void:
	t.assert_true(InputMap.has_action(&"use_skill_1") and InputMap.has_action(&"use_skill_2"), "both skill actions are defined in project.godot")
	t.assert_true(LocalInputContext.GAMEPLAY_ACTIONS.has(&"use_skill_1") and LocalInputContext.GAMEPLAY_ACTIONS.has(&"use_skill_2"),
		"skill actions are gameplay actions")
	t.assert_equal([_physical_key(&"use_skill_1"), _physical_key(&"use_skill_2")], [KEY_1, KEY_2], "skills use the number-row 1 and 2")
	for action in [&"primary_attack", &"dodge", &"use_quick_item", &"interact", &"open_inventory", &"open_equipment"]:
		t.assert_true(not [KEY_1, KEY_2].has(_physical_key(action)), "%s keeps its own key" % action)
	var local := PlayerInputComponent.new()
	t.add_child(local)
	local.configure_input(true, true)
	var slots: Array[int] = []
	local.skill_requested.connect(func(slot: int) -> void: slots.append(slot))

	_key(local, &"use_skill_1", true)
	t.assert_equal(slots, [1] as Array[int], "a fresh 1 requests slot 1")
	for repeat in 5:
		_key(local, &"use_skill_1", true, true)
	t.assert_equal(slots, [1] as Array[int], "holding 1 (key repeat) requests nothing more")
	_key(local, &"use_skill_1", false)
	_key(local, &"use_skill_1", true)
	_key(local, &"use_skill_2", true)
	t.assert_equal(slots, [1, 1, 2] as Array[int], "releasing and pressing again retries, 2 requests slot 2")
	_key(local, &"use_skill_1", false)
	_key(local, &"use_skill_2", false)

	# Two window owners: input stays blocked until the last one closes.
	slots.clear()
	var window_a := RefCounted.new()
	var window_b := RefCounted.new()
	LocalInputContext.acquire(window_a)
	LocalInputContext.acquire(window_b)
	_key(local, &"use_skill_1", true)
	LocalInputContext.release(window_a)
	_key(local, &"use_skill_1", true, true)
	t.assert_equal(slots, [] as Array[int], "no skill while either window is open")
	# The key is still held when the last window closes: it must not fire.
	LocalInputContext.release(window_b)
	_key(local, &"use_skill_1", true)
	var replacement := PlayerInputComponent.new()
	t.add_child(replacement)
	replacement.configure_input(true, true)
	var replacement_slots: Array[int] = []
	replacement.skill_requested.connect(func(slot: int) -> void: replacement_slots.append(slot))
	_key(replacement, &"use_skill_1", true)
	t.assert_equal([slots, replacement_slots], [[] as Array[int], [] as Array[int]],
		"a key held across the close fires neither on the old nor on a replacement actor")
	_key(local, &"use_skill_1", false)
	_key(local, &"use_skill_1", true)
	_key(replacement, &"use_skill_1", true, true)
	t.assert_equal([slots, replacement_slots], [[1] as Array[int], [] as Array[int]], "after a release the next press works once")
	_key(local, &"use_skill_1", false)

	# Focus loss: the platform releases held keys; nothing fires until a new press.
	slots.clear()
	Input.action_press(&"use_skill_2")
	Input.action_release(&"use_skill_2")
	t.assert_equal(slots, [] as Array[int], "losing focus with 2 held requests nothing")
	_key(local, &"use_skill_2", true)
	t.assert_equal(slots, [2] as Array[int], "pressing 2 after focus returns requests once")
	_key(local, &"use_skill_2", false)

	# A Client receiver without local gameplay actions sends nothing yet (S8).
	slots.clear()
	local.gameplay_actions_enabled = false
	local.network_intents_enabled = false
	_key(local, &"use_skill_1", true)
	t.assert_equal(slots, [] as Array[int], "a receiver with gameplay actions disabled requests nothing")
	_key(local, &"use_skill_1", false)
	replacement.free()
	local.free()

## The real player actor: 1 uses sprint once, 2 is refused while locked, and a
## refusal leaves the attack combo and the dodge buffer exactly as they were.
func _test_offline_skill_actor(t: Node) -> void:
	NetworkManager.leave_game()
	GameSession.start_new_game()
	var was_processing := GameSession.is_processing()
	GameSession.set_process(false)
	var layer := Node2D.new()
	t.add_child(layer)
	var actor := PLAYER_SCENE.instantiate() as PlayerActor
	actor.setup_player(GameSession.get_local_peer_id())
	layer.add_child(actor)
	await t.get_tree().process_frame
	actor.set_physics_process(false)
	var resolved: Array = []
	actor.network_skill.skill_request_resolved.connect(func(result: SkillUseResult) -> void: resolved.append(result.code))
	var state := actor.player_state()
	t.assert_true(actor.network_skill.accepts_local_requests(), "the offline local actor accepts skill keys")

	_key(actor.input, &"use_skill_1", true)
	for repeat in 10:
		_key(actor.input, &"use_skill_1", true, true)
	t.assert_equal(resolved, [SkillUseResult.Code.OK], "holding 1 uses sprint exactly once")
	t.assert_equal([actor.combat.current_stamina(), state.skills.remaining(&"skill_sprint")], [80.0, 12.0], "one cost and one cooldown")
	_key(actor.input, &"use_skill_1", false)
	_key(actor.input, &"use_skill_1", true)
	t.assert_equal(resolved, [SkillUseResult.Code.OK, SkillUseResult.Code.COOLDOWN], "a new press retries and meets the cooldown")
	_key(actor.input, &"use_skill_1", false)

	_key(actor.input, &"use_skill_2", true)
	t.assert_equal(resolved.back(), SkillUseResult.Code.LOCKED, "2 is refused while guard is locked")
	_key(actor.input, &"use_skill_2", false)
	t.assert_true(actor.combat_action.begin_attack(), "an attack combo starts")
	t.assert_equal(actor.input_buffer.submit_dodge(7, 1.0), CombatInputBufferComponent.SubmitResult.BUFFERED, "a dodge waits in the buffer")
	var before := [actor.combat_action.current_state(), actor.input_buffer.pending_intent(), actor.input_buffer.pending_sequence(),
		actor.combat.current_stamina(), state.skills.active_skill_ids(), state.effects.to_array()]
	_key(actor.input, &"use_skill_2", true)
	t.assert_true(not resolved.back() == SkillUseResult.Code.OK, "2 is refused during the combo")
	t.assert_equal([actor.combat_action.current_state(), actor.input_buffer.pending_intent(), actor.input_buffer.pending_sequence(),
		actor.combat.current_stamina(), state.skills.active_skill_ids(), state.effects.to_array()], before,
		"the refused key keeps the combo, the buffered dodge, stamina, cooldowns and effects")
	_key(actor.input, &"use_skill_2", false)
	actor.input_buffer.clear()
	actor.combat_action.transition_to(CombatActionController.State.IDLE)

	var owner := RefCounted.new()
	LocalInputContext.acquire(owner)
	state.skills.reset()
	var count := resolved.size()
	_key(actor.input, &"use_skill_1", true)
	t.assert_equal(resolved.size(), count, "an open window blocks the skill key on the real actor")
	LocalInputContext.release(owner)
	_key(actor.input, &"use_skill_1", false)
	layer.queue_free()
	await t.get_tree().process_frame
	GameSession.set_process(was_processing)
	GameSession.start_new_game()

func _physical_key(action: StringName) -> Key:
	for event in InputMap.action_get_events(action):
		if event is InputEventKey:
			return (event as InputEventKey).physical_keycode
	return KEY_NONE

## Delivers a key event for the action's own physical key, keeping the global
## Input state in step so the release/re-arm rules see what a player would.
func _key(target: PlayerInputComponent, action: StringName, pressed: bool, echo: bool = false) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = _physical_key(action)
	event.pressed = pressed
	event.echo = echo
	if pressed:
		Input.action_press(action)
	else:
		Input.action_release(action)
		LocalInputContext._input(event)
	target._unhandled_input(event)
