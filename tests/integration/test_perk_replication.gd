extends RefCounted
## P7 without sockets: PerkReplicationService on a real local host with the
## authoritative world runtime; sends to the fake peers are recorded. The client
## side is driven through its handlers on detached snapshots.

const PLAYER_TWO: StringName = &"player_22222222222222222222222222222222"
const PLAYER_THREE: StringName = &"player_33333333333333333333333333333333"
const A := &"perk_first_breath"
const C := &"perk_plumage"
const E := &"perk_guard"

var _results: Array = []
var _states: Array = []

func run(t: Node) -> void:
	var was_processing := GameSession.is_processing()
	GameSession.set_process(false)
	NetworkManager.leave_game()
	var port := 32000 + randi_range(0, 1000)
	t.assert_equal(NetworkManager.host_game(port, 3), OK, "a local host")
	t.assert_true(GameSession.start_new_game(), "a host session")
	for entry in [[42, PLAYER_TWO], [43, PLAYER_THREE]]:
		NetworkManager.players[entry[0]] = NetworkPlayerInfo.new(entry[0], entry[1], "P%d" % entry[0], false)
		NetworkManager.peer_to_player[entry[0]] = entry[1]
		NetworkManager.player_to_peer[entry[1]] = entry[0]
		GameSession.attach_player(entry[0], entry[1])
	var worlds := ServerWorldRoot.new()
	t.add_child(worlds)
	await t.get_tree().process_frame
	await t.get_tree().process_frame
	var service := PerkReplicationService.new()
	t.add_child(service)
	service.send_result_to = func(peer_id: int, result: PerkPurchaseResult) -> bool:
		_results.append([peer_id, result.to_payload()])
		return true
	service.send_state_to = func(snapshot: PerkStateSnapshot) -> bool:
		_states.append([NetworkManager.peer_id_for_player(snapshot.player_id), snapshot.to_payload()])
		return true
	_grant(PLAYER_TWO, [&"first_collection", &"safe_return"])

	_test_ready_and_scope(t, service)
	_test_purchases(t, service)
	_test_context(t, service)
	_test_deferred_and_reconnect(t, service)
	_test_client_mirror(t, service)

	service.queue_free()
	worlds.queue_free()
	await t.get_tree().process_frame
	NetworkManager.leave_game()
	GameSession.set_process(was_processing)
	GameSession.start_new_game()

func _grant(player_id: StringName, ids: Array[StringName]) -> void:
	var personal := GameSession.progression.ensure_personal_progression(player_id)
	if personal.achievements == null:
		personal.achievements = AchievementState.new(player_id)
	for id in ids:
		personal.achievements.unlock(id, 1_800_000_000, false, AchievementState.Cause.LIVE_EVENT)
	GameSession.achievement_state_changed.emit(player_id, personal.achievements.revision)

func _ready_call(peers: Array, call: Callable) -> void:
	for peer_id in peers:
		var world := GameSession.get_peer_world(peer_id)
		NetworkManager.world_ready_peers[peer_id] = PeerWorldReadyState.new(world.world_id, world.revision)
	call.call()
	for peer_id in peers:
		NetworkManager.world_ready_peers.erase(peer_id)

func _intent(service: PerkReplicationService, peer_id: int, perk_id: StringName, sequence: int) -> PerkPurchaseIntent:
	var personal := GameSession.progression.get_personal_progression(GameSession.get_player_id(peer_id))
	var world := GameSession.get_peer_world(peer_id)
	return PerkPurchaseIntent.make(perk_id, personal.perks.rank(perk_id), personal.perks.revision, sequence, GameSession.session_id,
		service.connection_of(peer_id), world.world_id, world.revision)

func _send(service: PerkReplicationService, peer_id: int, intent: PerkPurchaseIntent) -> void:
	_ready_call([peer_id], func() -> void: service._on_intent(peer_id, PerkPurchaseIntent.from_payload(intent.to_payload())))

func _test_ready_and_scope(t: Node, service: PerkReplicationService) -> void:
	_send(service, 42, _intent(service, 42, A, 1))
	t.assert_equal(_results, [], "a request before the connection is ready is dropped")
	_ready_call([42, 43], func() -> void:
		service._on_peer_world_ready(42)
		service._on_peer_world_ready(43))
	t.assert_equal(_states.map(func(entry: Array) -> int: return entry[0]), [42, 43], "each ready peer receives its own perk state")
	for entry in _states:
		var parsed := PerkStateSnapshot.from_payload(entry[1], ContentRegistry, NetworkManager.player_id_for_peer(entry[0]))
		t.assert_equal(parsed.error_message, "", "the sent state is valid for its owner")
	t.assert_equal([int(_states[0][1].total_points), _states[0][1].ranks, int(_states[1][1].total_points)], [3, [], 1],
		"an empty rank list still completes the sync; points are per player")
	_states.clear()

func _test_purchases(t: Node, service: PerkReplicationService) -> void:
	_send(service, 42, _intent(service, 42, A, 1))
	t.assert_true(_results.size() == 1 and _results[0][0] == 42 and _results[0][1].code == "ok", "B's purchase is answered to B only")
	t.assert_true(_states.size() == 1 and _states[0][0] == 42, "B's new state goes to B only")
	t.assert_equal([int(_states[0][1].available_points), _states[0][1].ranks], [2, [{"perk_id": String(A), "rank": 1}]], "B's state shows the rank")
	t.assert_equal(GameSession.progression.get_personal_progression(PLAYER_THREE).perks.ranks(), {}, "C is untouched")
	var repeat := _intent(service, 42, A, 1)
	_send(service, 42, repeat)
	t.assert_equal(_results.size(), 1, "the same sequence again is ignored")
	var stale := _intent(service, 42, C, 2)
	stale.expected_revision = 0
	_send(service, 42, stale)
	t.assert_equal(_results[1][1].code, "stale", "a request from an older screen is refused as stale")
	_send(service, 42, _intent(service, 42, C, 2))
	t.assert_equal(_results.size(), 2, "the refused number cannot be reused")
	_send(service, 42, _intent(service, 42, C, 3))
	_send(service, 42, _intent(service, 42, E, 4))
	t.assert_equal([_results[2][1].code, _results[3][1].code], ["ok", "ok"], "B buys C and then E")
	var b_access := GameSession.resolve_skill_access(PLAYER_TWO, &"skill_guard")
	var c_access := GameSession.resolve_skill_access(PLAYER_THREE, &"skill_guard")
	t.assert_equal([b_access.granted, c_access.granted], [true, false], "E opens slot 2 for B only")
	var malformed := _intent(service, 42, A, 5).to_payload()
	malformed.perk_id = "BAD"
	_ready_call([42], func() -> void: service._on_intent(42, PerkPurchaseIntent.from_payload(malformed)))
	t.assert_equal([_results[4][1].code, service.last_sequence_of(42)], ["invalid", 5], "a malformed request is answered invalid and its number consumed")
	_results.clear()
	_states.clear()

func _test_context(t: Node, service: PerkReplicationService) -> void:
	var base := service.last_sequence_of(43)
	var cases := {
		"old session": func(i: PerkPurchaseIntent) -> void: i.session_id = "an-old-session",
		"old connection": func(i: PerkPurchaseIntent) -> void: i.connection += 100,
		"past world": func(i: PerkPurchaseIntent) -> void: i.world_revision += 1,
	}
	var offset := 1
	for name in cases:
		var intent := _intent(service, 43, A, base + offset)
		cases[name].call(intent)
		_send(service, 43, intent)
		t.assert_equal(_results.back()[1].code if not _results.is_empty() else "", "invalid", "%s is refused" % name)
		offset += 1
	var no_ready := _intent(service, 43, A, base + offset)
	service._on_intent(43, PerkPurchaseIntent.from_payload(no_ready.to_payload()))
	t.assert_equal(_results.back()[1].code, "transition", "a peer whose world is loading cannot buy")
	t.assert_equal(GameSession.progression.get_personal_progression(PLAYER_THREE).perks.ranks(), {}, "no context refusal bought anything")
	t.assert_true(_states.is_empty(), "no refusal sent a state")
	_results.clear()

func _test_deferred_and_reconnect(t: Node, service: PerkReplicationService) -> void:
	var personal := GameSession.progression.get_personal_progression(PLAYER_THREE)
	personal.perks.restore({A: 1} as Dictionary[StringName, int])
	GameSession.perk_state_changed.emit(PLAYER_THREE, personal.perks.bump())
	t.assert_true(_states.is_empty(), "a change while C's world is loading is held")
	_ready_call([43], func() -> void: service._on_peer_world_ready(43))
	t.assert_true(_states.size() == 1 and _states[0][1].ranks == [{"perk_id": String(A), "rank": 1}], "the latest full state follows the ready")
	var old := service.connection_of(43)
	service._on_peer_left(43)
	_states.clear()
	_ready_call([43], func() -> void: service._on_peer_world_ready(43))
	t.assert_true(service.connection_of(43) > old and int(_states[0][1].revision) == 1, "a reconnect starts a new connection and revision line")
	t.assert_equal(int(_states[0][1].connection), service.connection_of(43), "the state names the new connection")
	_states.clear()

## The client side: handlers on a non-server view of the same service.
func _test_client_mirror(t: Node, service: PerkReplicationService) -> void:
	var local_id := GameSession.get_local_player_id()
	var make_state := func(connection: int, revision: int, perk_revision: int, ranks: Array, total: int, available: int) -> PerkStateSnapshot:
		return PerkStateSnapshot.from_payload({"session_id": GameSession.session_id, "player_id": String(local_id), "connection": connection,
			"revision": revision, "perk_revision": perk_revision, "total_points": total, "available_points": available, "ranks": ranks},
			ContentRegistry, local_id)
	service._on_state_received(make_state.call(service.client_connection + 1, 1, 0, [], 1, 1))
	var newer: PerkStateSnapshot = make_state.call(service.client_connection, 3, 2, [{"perk_id": String(A), "rank": 1}], 1, 0)
	var older: PerkStateSnapshot = make_state.call(service.client_connection, 2, 1, [], 1, 1)
	service._on_state_received(newer)
	service._on_state_received(older)
	t.assert_equal([service.mirror.perk_revision, service.mirrored_points().available], [2, 0], "an older state after a newer one is ignored")
	var foreign := PerkStateSnapshot.new()
	foreign.session_id = GameSession.session_id
	foreign.player_id = PLAYER_TWO
	foreign.connection = service.client_connection
	foreign.revision = 9
	service._on_state_received(foreign)
	t.assert_equal(service.client_revision, 3, "a state of another owner is ignored")
	var pending_before := service.is_pending()
	service._on_result_received(PerkPurchaseResult.make(999, A, &"ok", 5))
	t.assert_equal(service.is_pending(), pending_before, "a reply for no pending request is ignored")
	service._on_state_received(make_state.call(service.client_connection + 5, 1, 0, [], 1, 1))
	t.assert_equal([service.client_revision, service.is_pending()], [1, false], "a new connection resets the revision line and pending request")
