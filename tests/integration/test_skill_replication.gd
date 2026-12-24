extends RefCounted
## S8 without sockets: the host side of PlayerSkillReplicationService with its
## sends recorded, and the client mirror applied to a detached PlayerState.

const PLAYER_SCENE := preload("res://gameplay/actors/player/player.tscn")
const PLAYER_ONE: StringName = &"player_11111111111111111111111111111111"
const PLAYER_TWO: StringName = &"player_22222222222222222222222222222222"
const PLAYER_THREE: StringName = &"player_33333333333333333333333333333333"
const Code := SkillUseResult.Code

var _results: Array = []
var _states: Array = []
var _presented: Array = []

func run(t: Node) -> void:
	var was_processing := GameSession.is_processing()
	GameSession.set_process(false)
	NetworkManager.leave_game()
	# A real local host (no clients connect) and the authoritative world
	# runtime, so NetworkManager.authoritative_actor() finds the actors.
	var port := 30000 + randi_range(0, 1000)
	t.assert_equal(NetworkManager.host_game(port, 3), OK, "the fixture opens a local host")
	t.assert_true(GameSession.start_new_game(), "the host session starts")
	for entry in [[42, PLAYER_TWO], [43, PLAYER_THREE]]:
		NetworkManager.players[entry[0]] = NetworkPlayerInfo.new(entry[0], entry[1], "P%d" % entry[0], false)
		NetworkManager.peer_to_player[entry[0]] = entry[1]
		NetworkManager.player_to_peer[entry[1]] = entry[0]
		GameSession.attach_player(entry[0], entry[1])
	var worlds := ServerWorldRoot.new()
	t.add_child(worlds)
	await t.get_tree().process_frame
	await t.get_tree().process_frame
	var actors := {}
	for peer_id in [42, 43]:
		actors[peer_id] = NetworkManager.authoritative_actor(peer_id)
	t.assert_true(actors[42] != null and actors[43] != null, "the settlement runtime holds both remote actors")
	if actors[42] == null or actors[43] == null:
		worlds.queue_free()
		NetworkManager.leave_game()
		GameSession.set_process(was_processing)
		return
	var service := PlayerSkillReplicationService.new()
	t.add_child(service)
	service.send_result_to = func(peer_id: int, result: PlayerSkillResult) -> bool:
		_results.append([peer_id, result.to_payload()])
		return true
	service.send_state_to = func(snapshot: PlayerSkillStateSnapshot) -> bool:
		_states.append([NetworkManager.peer_id_for_player(snapshot.player_id), snapshot.to_payload()])
		return true
	service.broadcast_presentation = func(peer_id: int, skill_id: StringName, sequence: int, _aim: Vector2) -> void:
		_presented.append([peer_id, skill_id, sequence])

	_test_connection(t, service)
	_test_use_and_scope(t, service, actors[42])
	_test_sequences(t, service, actors[42])
	await _test_events(t, service, actors[42])
	_test_reconnect(t, service)
	# Last: the death retires B's actor.
	_test_context(t, service, actors[42])
	_test_client_mirror(t)

	service.queue_free()
	worlds.queue_free()
	await t.get_tree().process_frame
	NetworkManager.leave_game()
	GameSession.set_process(was_processing)
	GameSession.start_new_game()

func _command(service: PlayerSkillReplicationService, peer_id: int, slot: int, sequence: int) -> PlayerSkillCommand:
	var world := GameSession.get_peer_world(peer_id)
	return PlayerSkillCommand.make(slot, sequence, GameSession.session_id, service.connection_of(peer_id), world.world_id,
		world.revision, GameSession.get_player_life_id(peer_id))

## The fake peers have no transport. They count as world-ready only inside one
## synchronous call, so no frame's replication tries to reach them.
func _ready_call(peers: Array, call: Callable) -> void:
	for peer_id in peers:
		var world := GameSession.get_peer_world(peer_id)
		NetworkManager.world_ready_peers[peer_id] = PeerWorldReadyState.new(world.world_id, world.revision)
	call.call()
	for peer_id in peers:
		NetworkManager.world_ready_peers.erase(peer_id)

func _send(service: PlayerSkillReplicationService, peer_id: int, command: PlayerSkillCommand) -> void:
	_ready_call([peer_id], func() -> void: service._on_command(peer_id, PlayerSkillCommand.from_payload(command.to_payload())))

func _test_connection(t: Node, service: PlayerSkillReplicationService) -> void:
	_send(service, 42, _command(service, 42, 1, 1))
	t.assert_equal(_results, [], "a request before the connection is ready is dropped")
	_ready_call([42, 43], func() -> void:
		service._on_peer_world_ready(42)
		service._on_peer_world_ready(43))
	t.assert_true(service.connection_of(42) > 0 and service.connection_of(43) > service.connection_of(42), "each ready peer gets its own connection serial")
	t.assert_equal(_states.map(func(entry: Array) -> int: return entry[0]), [42, 43], "each ready peer receives its own owner state")
	for entry in _states:
		var parsed := PlayerSkillStateSnapshot.from_payload(entry[1], ContentRegistry, NetworkManager.player_id_for_peer(entry[0]))
		t.assert_equal(parsed.error_message, "", "a sent owner state is valid for its owner")
	_states.clear()
	_ready_call([42], func() -> void: service._on_peer_world_ready(42))
	t.assert_equal(_states.size(), 1, "a re-entry sends the whole state again")
	t.assert_equal(int(_states[0][1].revision), 2, "the owner revision grows on the same connection")
	_states.clear()

func _test_use_and_scope(t: Node, service: PlayerSkillReplicationService, actor: PlayerActor) -> void:
	var stamina_43 := GameSession.get_player_stamina(43)
	_send(service, 42, _command(service, 42, 1, 1))
	t.assert_equal(_results.size(), 1, "one reply")
	t.assert_true(_results[0][0] == 42 and int(_results[0][1].code) == Code.OK, "the reply goes to the requester only")
	t.assert_equal([GameSession.get_player_stamina(42), GameSession.get_player_stamina(43)], [80.0, stamina_43], "only the requester pays")
	t.assert_equal(_presented, [[42, &"skill_sprint", 1]], "one same-world presentation of the success")
	t.assert_true(_states.size() == 1 and _states[0][0] == 42, "the new state goes to the owner only")
	var state: Dictionary = _states[0][1]
	t.assert_equal([float(state.slots[0].cooldown), float(state.slots[0].effect) > 0.0, bool(state.slots[1].granted)],
		[12.0, true, false], "the owner state carries the cooldown, the effect and the locked slot")
	_results.clear()
	_states.clear()
	_presented.clear()

func _test_sequences(t: Node, service: PlayerSkillReplicationService, actor: PlayerActor) -> void:
	_send(service, 42, _command(service, 42, 1, 1))
	_send(service, 42, _command(service, 42, 1, 0))
	t.assert_equal(_results, [], "a duplicate or older sequence is ignored without a reply")
	_send(service, 42, _command(service, 42, 2, 2))
	t.assert_equal(int(_results[0][1].code), Code.LOCKED, "a locked slot is refused")
	actor.player_state().skills.reset()
	_send(service, 42, _command(service, 42, 1, 2))
	t.assert_equal(_results.size(), 1, "a refused number cannot be retried for another slot")
	var malformed := _command(service, 42, 1, 3).to_payload()
	malformed.slot = 7
	_ready_call([42], func() -> void: service._on_command(42, PlayerSkillCommand.from_payload(malformed)))
	t.assert_equal([int(_results[1][1].code), service.last_sequence_of(42)], [Code.INVALID_SLOT, 3], "a malformed command is refused and its number consumed")
	_send(service, 42, _command(service, 42, 1, 3))
	t.assert_equal(_results.size(), 2, "the consumed number cannot be reused")
	t.assert_equal(_presented, [], "no refusal is presented")
	_results.clear()
	_states.clear()

func _test_context(t: Node, service: PlayerSkillReplicationService, actor: PlayerActor) -> void:
	var base := service.last_sequence_of(42)
	var stale_session := _command(service, 42, 1, base + 1)
	stale_session.session_id = "old-session"
	_send(service, 42, stale_session)
	var stale_connection := _command(service, 42, 1, base + 2)
	stale_connection.connection = service.connection_of(42) + 100
	_send(service, 42, stale_connection)
	var stale_world := _command(service, 42, 1, base + 3)
	stale_world.world_revision += 1
	_send(service, 42, stale_world)
	var stale_life := _command(service, 42, 1, base + 4)
	stale_life.life_id += 1
	_send(service, 42, stale_life)
	t.assert_equal(_results.map(func(entry: Array) -> int: return int(entry[1].code)),
		[Code.INVALID_SESSION, Code.INVALID_SESSION, Code.INVALID_ACTOR, Code.NOT_ALIVE],
		"an old session, connection, world or life is refused")
	# A packet sent before the player died arrives after the death.
	var before_death := _command(service, 42, 1, base + 5)
	t.assert_true(GameSession.handle_player_death(42, Vector2(300, 400), GameSession.get_player_life_id(42)).success, "B dies")
	_send(service, 42, before_death)
	t.assert_equal(int(_results[4][1].code), Code.NOT_ALIVE, "a request from before the death is refused")
	GameSession.arm_player_life(42)
	var stale_after_respawn := before_death.to_payload()
	stale_after_respawn.sequence = base + 6
	_ready_call([42], func() -> void: service._on_command(42, PlayerSkillCommand.from_payload(stale_after_respawn)))
	t.assert_equal(int(_results[5][1].code), Code.NOT_ALIVE, "the old life's context stays refused after the respawn")
	service._on_command(42, PlayerSkillCommand.from_payload(_command(service, 42, 1, base + 7).to_payload()))
	t.assert_equal(int(_results[6][1].code), Code.INVALID_ACTOR, "a peer whose world is not ready is refused")
	t.assert_equal(_presented, [], "nothing in this block was presented")
	t.assert_equal(actor.player_state().skills.active_skill_ids(), [] as Array[StringName], "nothing in this block started a cooldown")
	_results.clear()
	_states.clear()

func _test_events(t: Node, service: PlayerSkillReplicationService, actor: PlayerActor) -> void:
	actor.combat.combat_runtime.apply_values(100.0, 100.0)
	_send(service, 42, _command(service, 42, 1, 20))
	t.assert_equal(int(_results[0][1].code), Code.OK, "a fresh sprint for the event checks")
	_states.clear()
	GameSession._process(1.0)
	await t.get_tree().process_frame
	t.assert_equal(_states, [], "time passing alone sends nothing")
	GameSession._process(3.0)
	await t.get_tree().process_frame
	t.assert_equal(_states.size(), 1, "the effect ending sends one correction")
	t.assert_true(float(_states[0][1].slots[0].effect) == 0.0 and float(_states[0][1].slots[0].cooldown) == 8.0, "the correction shows no effect and 8 s")
	GameSession._process(8.0)
	await t.get_tree().process_frame
	t.assert_equal(_states.size(), 2, "the cooldown ending sends one correction")
	t.assert_equal(float(_states[1][1].slots[0].cooldown), 0.0, "the correction shows the skill ready")
	_results.clear()
	_states.clear()
	_presented.clear()

func _test_reconnect(t: Node, service: PlayerSkillReplicationService) -> void:
	var old_connection := service.connection_of(42)
	service._on_peer_left(42)
	t.assert_equal([service.connection_of(42), service.last_sequence_of(42)], [0, 0], "leaving forgets the connection")
	_ready_call([42], func() -> void: service._on_peer_world_ready(42))
	t.assert_true(service.connection_of(42) > old_connection, "a reconnect gets a new connection serial")
	t.assert_equal(int(_states[0][1].revision), 1, "the new connection starts its own revision line")
	var old := PlayerSkillCommand.make(1, 99, GameSession.session_id, old_connection, GameSession.get_peer_world(42).world_id,
		GameSession.get_peer_world(42).revision, GameSession.get_player_life_id(42))
	_send(service, 42, old)
	t.assert_equal(int(_results[0][1].code), Code.INVALID_SESSION, "a request of the old connection is refused")
	_results.clear()
	_states.clear()

func _test_client_mirror(t: Node) -> void:
	var state := PlayerState.new(Callable(ContentRegistry, "get_item"), func() -> bool: return false)
	state.reset(GameSession.get_start_definition(), ContentRegistry)
	var food := ContentRegistry.get_definition(&"quick_paws") as EffectDefinition
	state.effects.apply_effect(food, ItemDefinition.FoodSlot.SNACK)
	var speed := state.stats.value(&"move_speed")
	var preview_before := state.preview_equipment_stats(null)
	var effects_model := state.effects
	var stats_model := state.stats
	var snapshot := PlayerSkillStateSnapshot.from_payload({
		"session_id": "s", "player_id": String(PLAYER_TWO), "connection": 1, "revision": 1, "perk_revision": 0,
		"slots": [
			{"slot": 1, "skill_id": "skill_sprint", "stamina_cost": 20.0, "granted": true, "cooldown": 10.0, "effect": 2.0},
			{"slot": 2, "skill_id": "skill_guard", "stamina_cost": 25.0, "granted": false, "cooldown": 0.0, "effect": 0.0},
			{"slot": 3, "skill_id": "skill_fireball", "stamina_cost": 0.0, "granted": true, "cooldown": 0.0, "effect": 0.0},
			{"slot": 4, "skill_id": "skill_heal", "stamina_cost": 0.0, "granted": true, "cooldown": 0.0, "effect": 0.0},
		],
	}, ContentRegistry, PLAYER_TWO)
	t.assert_true(PlayerSkillReplicationService.apply_mirror(state, snapshot), "a client mirror applies")
	t.assert_true(state.effects == effects_model and state.stats == stats_model, "the mirror keeps the model objects")
	t.assert_equal(state.skills.remaining(&"skill_sprint"), 10.0, "the cooldown is mirrored")
	t.assert_true(state.stats.value(&"move_speed") > speed and state.effects.active_effects.has(&"skill:skill_sprint/effect_skill_sprint"),
		"the sprint effect is mirrored into the same stats")
	t.assert_true(state.effects.active_effects.has(&"quick_paws"), "a food effect is untouched")
	snapshot.slots[1].effect = 0.0
	snapshot.slots[1].cooldown = 8.0
	PlayerSkillReplicationService.apply_mirror(state, snapshot)
	t.assert_equal([state.skills.remaining(&"skill_sprint"), state.stats.value(&"move_speed")], [8.0, speed], "the ended effect is removed")
	t.assert_true(state.effects.active_effects.has(&"quick_paws"), "the food effect survives the removal")
	t.assert_equal(preview_before, null, "preview of no candidate stays empty")
	var bad := PlayerSkillStateSnapshot.new()
	bad.slots[1] = PlayerSkillStateSnapshot.SlotState.new()
	bad.slots[1].skill_id = &"berry"
	var before := [state.skills.active_skill_ids(), state.effects.to_array()]
	t.assert_true(not PlayerSkillReplicationService.apply_mirror(state, bad), "a snapshot naming no skill is refused")
	t.assert_equal([state.skills.active_skill_ids(), state.effects.to_array()], before, "a refused mirror changes nothing")
