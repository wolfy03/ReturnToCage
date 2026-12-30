extends Node
## Measurement only (tools/measure_multiplayer_traffic.py): the host and up to
## three clients in the Forest Trail. For each phase the host records the bytes
## and packets its ENet host sent, and every client counts the NetworkManager
## signals its received RPCs produced (one emission per delivered RPC that
## passed its receive checks). The counts are RPC calls; the bytes are what ENet
## actually sent. Phases: idle, moving (every player walks), combat (every
## player attacks), then scope: the last client returns to the Settlement
## while the others idle in the Forest, so its counts show what reaches a peer
## in another world. Gameplay code has no hooks for this probe.

const SETTLEMENT: StringName = &"settlement"
const FOREST: StringName = &"adventure:forest_region"
const GATE := Vector2(1010, 510)
const PHASES: Array[String] = ["idle", "moving", "combat", "scope"]

var role := ""
var index := 0
var port := NetworkManager.DEFAULT_PORT
var expected_players := 4
var phase_seconds := 5.0
var world_layer: Node
var _server_root: ServerWorldRoot
var _confirmations: Dictionary[String, Dictionary] = {}
var _remote_peers: Array[int] = []
var _finished := false
var _deadline_msec := 0
var _counts: Dictionary[String, int] = {}
var _behavior := ""
var _behavior_clock := 0.0
var _counters: Array[Array] = []
## Host: [stationary, moving] samples of the Forest runtime's enemies this phase.
var _enemy_samples := [0, 0]

func _ready() -> void:
	_parse_arguments()
	_deadline_msec = Time.get_ticks_msec() + int((40.0 + phase_seconds * PHASES.size() * 2.0) * 1000.0)
	world_layer = Node.new()
	world_layer.name = "WorldLayer"
	add_child(world_layer)
	SceneRouter.register_world_layer(world_layer)
	NetworkManager.local_world_assignment_received.connect(_on_world_assignment)
	NetworkManager.connection_failed.connect(_on_connection_failed)
	for entry in NetworkManager.get_signal_list():
		var name: String = entry.name
		var counter := _count.bind(name)
		var argument_count := (entry.args as Array).size()
		if argument_count > 0:
			counter = counter.unbind(argument_count)
		NetworkManager.connect(name, counter)
		_counters.append([name, counter])
	if role == "host":
		_server_root = ServerWorldRoot.new()
		_server_root.name = "ServerWorldRoot"
		add_child(_server_root)
		if NetworkManager.host_game(port, expected_players) != OK or not GameSession.start_new_game() \
				or not SceneRouter.go_to_settlement():
			_fail("host setup failed")
			return
		print("TRAFFIC HOST LISTENING")
		call_deferred("_run_host_scenario")
	elif NetworkManager.join_game("127.0.0.1", port) != OK:
		_fail("client setup failed")

func _exit_tree() -> void:
	for pair in _counters:
		if NetworkManager.is_connected(pair[0], pair[1]):
			NetworkManager.disconnect(pair[0], pair[1])
	if NetworkManager.local_world_assignment_received.is_connected(_on_world_assignment):
		NetworkManager.local_world_assignment_received.disconnect(_on_world_assignment)
	if NetworkManager.connection_failed.is_connected(_on_connection_failed):
		NetworkManager.connection_failed.disconnect(_on_connection_failed)
	_release_inputs()

func _count(signal_name: String) -> void:
	_counts[signal_name] = int(_counts.get(signal_name, 0)) + 1

func _process(delta: float) -> void:
	if _finished:
		return
	if Time.get_ticks_msec() > _deadline_msec:
		_fail("timeout role=%s world=%s" % [role, SceneRouter.current_world_id()])
		return
	_drive(delta)
	if role == "host" and _server_root != null:
		var runtime := _server_root.runtime(FOREST)
		if runtime != null and runtime.enemy_manager() != null:
			for enemy in runtime.enemy_manager()._enemies.values():
				if is_instance_valid(enemy) and enemy is EnemyAgent:
					_enemy_samples[0 if (enemy as EnemyAgent).velocity.length() <= 1.0 else 1] += 1

## Player input as a person would give it, through the real input actions.
func _drive(delta: float) -> void:
	_behavior_clock += delta
	match _behavior:
		"moving":
			var right := int(_behavior_clock / 0.8) % 2 == 0
			if right != Input.is_action_pressed(&"move_right"):
				Input.action_release(&"move_left" if right else &"move_right")
				Input.action_press(&"move_right" if right else &"move_left")
		"combat":
			# Attacks are read from input events, not polled.
			if fmod(_behavior_clock, 0.35) < delta:
				_send_action(&"primary_attack", true)
				_send_action(&"primary_attack", false)

func _send_action(action: StringName, pressed: bool) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = pressed
	Input.parse_input_event(event)

func _set_behavior(behavior: String) -> void:
	_release_inputs()
	_behavior = behavior
	_behavior_clock = 0.0

func _release_inputs() -> void:
	for action in [&"move_left", &"move_right"]:
		if Input.is_action_pressed(action):
			Input.action_release(action)

func _enet_host() -> ENetConnection:
	var peer := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	return peer.host if peer != null else null

func _run_host_scenario() -> void:
	if not await _wait_until(func() -> bool: return NetworkManager.players.size() == expected_players and _all_peers_ready(), 20.0):
		_fail("players did not become ready")
		return
	for peer_id in NetworkManager.players:
		if peer_id != 1:
			_remote_peers.append(peer_id)
	_remote_peers.sort()
	for peer_id in _remote_peers:
		var actor := NetworkManager.authoritative_actor(peer_id)
		if actor != null:
			actor.position = GATE
			actor.velocity = Vector2.ZERO
		_send_command(peer_id, "ENTER", {})
		if not await _wait_until(func() -> bool: return _confirmed("ENTER", peer_id), 12.0):
			_fail("client %d did not enter the Forest" % peer_id)
			return
	NetworkManager.authoritative_actor(1).position = GATE
	if not NetworkManager.request_enter_region(&"forest_gate", &"forest_region").success \
			or not await _wait_until(func() -> bool: return _in_world(FOREST), 10.0):
		_fail("host did not enter the Forest")
		return
	await get_tree().create_timer(1.0).timeout
	var results: Dictionary = {"players": expected_players, "phase_seconds": phase_seconds, "phases": {}}
	for phase in PHASES:
		if phase == "scope":
			var leaving := _remote_peers.back() as int
			var runtime := _server_root.runtime(FOREST)
			var actor := NetworkManager.authoritative_actor(leaving)
			actor.global_position = runtime.interaction_target(&"forest_trail").global_position
			actor.velocity = Vector2.ZERO
			_send_command(leaving, "LEAVE", {})
			if not await _wait_until(func() -> bool: return _confirmed("LEAVE", leaving), 12.0):
				_fail("client %d did not return to the Settlement" % leaving)
				return
			await get_tree().create_timer(1.0).timeout
		var behavior := "idle" if phase == "scope" else phase
		for peer_id in _remote_peers:
			_send_command(peer_id, "BEGIN", {"behavior": behavior})
		if not await _wait_until(func() -> bool: return _all_confirmed("BEGIN"), 5.0):
			_fail("clients did not begin phase %s" % phase)
			return
		_set_behavior(behavior)
		var host := _enet_host()
		host.pop_statistic(ENetConnection.HOST_TOTAL_SENT_DATA)
		host.pop_statistic(ENetConnection.HOST_TOTAL_SENT_PACKETS)
		var moving_before := _moving_snapshots()
		_enemy_samples = [0, 0]
		var started := Time.get_ticks_usec()
		await get_tree().create_timer(phase_seconds).timeout
		var sent_bytes := host.pop_statistic(ENetConnection.HOST_TOTAL_SENT_DATA)
		var sent_packets := host.pop_statistic(ENetConnection.HOST_TOTAL_SENT_PACKETS)
		var seconds := float(Time.get_ticks_usec() - started) / 1_000_000.0
		_set_behavior("")
		for peer_id in _remote_peers:
			_send_command(peer_id, "END", {})
		if not await _wait_until(func() -> bool: return _all_confirmed("END"), 5.0):
			_fail("clients did not end phase %s" % phase)
			return
		var clients: Dictionary = {}
		for peer_id in _remote_peers:
			var data := _confirmation("END", peer_id)
			clients[str(peer_id)] = data
		results.phases[phase] = {"seconds": seconds, "host_sent_bytes": sent_bytes, "host_sent_packets": sent_packets,
			"moving_snapshots_produced": _moving_snapshots() - moving_before,
			"enemy_samples_stationary_moving": _enemy_samples.duplicate(),
			"forest_peers": GameSession.peer_ids_in_world(FOREST), "clients": clients}
	results["recipient_list_usec"] = _recipient_list_cost()
	print("TRAFFIC RESULT " + JSON.stringify(results))
	_finish_success()

## Transform snapshots the authoritative player actors produced while moving.
func _moving_snapshots() -> int:
	var total := 0
	for peer_id in NetworkManager.players:
		var actor := NetworkManager.authoritative_actor(peer_id)
		if actor != null and actor.network != null:
			total += actor.network.snapshots_moving_produced
	return total

## Host CPU cost of building one same-world recipient list, as broadcasts do.
func _recipient_list_cost() -> float:
	var calls := 20000
	var started := Time.get_ticks_usec()
	for _repeat in calls:
		NetworkManager.replication_ready_remote_peer_ids(FOREST)
	return float(Time.get_ticks_usec() - started) / calls

@rpc("authority", "call_remote", "reliable")
func _command(command: String, data: Dictionary) -> void:
	match command:
		"ENTER":
			if not NetworkManager.request_enter_region(&"forest_gate", &"forest_region").success \
					or not await _wait_until(func() -> bool: return _in_world(FOREST), 10.0):
				_fail("client could not enter the Forest")
				return
			_confirm.rpc_id(1, command, {})
		"LEAVE":
			if not NetworkManager.request_escape_at_point(&"forest_trail").success \
					or not await _wait_until(func() -> bool: return _in_world(SETTLEMENT), 10.0):
				_fail("client could not return to the Settlement")
				return
			_confirm.rpc_id(1, command, {})
		"BEGIN":
			_counts.clear()
			_set_behavior(String(data.get("behavior", "")))
			_confirm.rpc_id(1, command, {})
		"END":
			_set_behavior("")
			var counts := _counts.duplicate()
			_confirm.rpc_id(1, command, {"world": String(SceneRouter.current_world_id()), "received": counts})

@rpc("any_peer", "call_remote", "reliable")
func _confirm(command: String, data: Dictionary) -> void:
	if role != "host":
		return
	var sender := multiplayer.get_remote_sender_id()
	if NetworkManager.has_peer(sender):
		_confirmations["%s:%d" % [command, sender]] = data

@rpc("authority", "call_remote", "reliable")
func _finish_remote() -> void:
	if _finished:
		return
	_finished = true
	_release_inputs()
	# Godot retires a stopped playback only on the audio thread's next mix, and
	# quit() frees the tree and closes the driver without waiting for it. Release
	# the presented world first so the ambience is gone before the settle delay ends.
	SceneRouter.clear_presented_world()
	print("TRAFFIC PROBE PASS client=%d" % index)
	SceneRouter.quit_after_world_cleanup(350)

func _send_command(peer_id: int, command: String, data: Dictionary) -> void:
	_confirmations.erase("%s:%d" % [command, peer_id])
	_command.rpc_id(peer_id, command, data)

func _all_confirmed(command: String) -> bool:
	for peer_id in _remote_peers:
		if not _confirmed(command, peer_id):
			return false
	return true

func _confirmed(command: String, peer_id: int) -> bool:
	return _confirmations.has("%s:%d" % [command, peer_id])

func _confirmation(command: String, peer_id: int) -> Dictionary:
	return _confirmations.get("%s:%d" % [command, peer_id], {})

func _in_world(world_id: StringName) -> bool:
	return NetworkManager.is_local_world_ready() and SceneRouter.current_world_id() == world_id

func _all_peers_ready() -> bool:
	for peer_id in NetworkManager.players:
		if not NetworkManager.is_peer_world_ready(peer_id):
			return false
	return true

func _wait_until(predicate: Callable, seconds: float = 5.0) -> bool:
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until:
		if predicate.call():
			return true
		await get_tree().process_frame
	return bool(predicate.call())

func _on_world_assignment(assignment: PlayerWorldAssignment) -> void:
	if not SceneRouter.apply_world_assignment(assignment):
		_fail("cannot apply world assignment: %s" % assignment.world_id)

func _on_connection_failed() -> void:
	_fail(NetworkManager.last_error)

func _finish_success() -> void:
	if _finished:
		return
	_finished = true
	_release_inputs()
	for peer_id in NetworkManager.players:
		if peer_id != 1 and NetworkManager.can_send_to_peer(peer_id):
			_finish_remote.rpc_id(peer_id)
	# Godot retires a stopped playback only on the audio thread's next mix, and
	# quit() frees the tree and closes the driver without waiting for it. Release
	# the presented world first so the ambience is gone before the settle delay ends.
	SceneRouter.clear_presented_world()
	print("TRAFFIC PROBE PASS players=%d" % expected_players)
	SceneRouter.quit_after_world_cleanup()

func _fail(message: String) -> void:
	if _finished:
		return
	_finished = true
	_release_inputs()
	push_error("TRAFFIC PROBE FAIL: %s" % message)
	get_tree().quit(1)

func _parse_arguments() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--role="):
			role = argument.trim_prefix("--role=")
		elif argument.begins_with("--index="):
			index = int(argument.trim_prefix("--index="))
		elif argument.begins_with("--port="):
			port = int(argument.trim_prefix("--port="))
		elif argument.begins_with("--players="):
			expected_players = int(argument.trim_prefix("--players="))
		elif argument.begins_with("--phase-seconds="):
			phase_seconds = float(argument.trim_prefix("--phase-seconds="))
