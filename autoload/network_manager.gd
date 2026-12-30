extends Node

signal client_connecting
signal hosting_started
signal connected_to_server
signal connection_failed
signal server_disconnected
signal peer_joined(peer_id: int)
signal peer_left(peer_id: int)
signal session_synchronized
signal peer_world_ready(peer_id: int)
signal local_world_assignment_received(assignment: PlayerWorldAssignment)
signal world_roster_player_received(peer_id: int, assignment: PlayerWorldAssignment, position: Vector2)
signal world_roster_player_removed(peer_id: int)
signal local_world_roster_complete(world_id: StringName, revision: int)
signal world_transition_failed(message: String)
signal multiplayer_session_ended(reason: String)
signal player_move_command_received(peer_id: int, sequence: int, move_axis: float, vertical_axis: float, jump_pressed: bool)
signal player_transform_snapshot_received(peer_id: int, position: Vector2, velocity: Vector2, facing: float, movement_mode: int, sequence: int, depth_motion: Vector2, weapon_id: StringName)
signal player_runtime_snapshot_received(payload: Dictionary)
signal player_combat_runtime_snapshot_received(payload: Dictionary)
signal player_attack_command_received(peer_id: int, sequence: int, target: Vector2)
signal player_attack_presented_received(
	peer_id: int,
	sequence: int,
	facing: float,
	combo_step: int,
	presentation_key: StringName,
	startup_seconds: float,
	active_seconds: float,
	recovery_seconds: float,
	bow_angle: float
)
signal player_dodge_command_received(peer_id: int, sequence: int, direction: float)
signal player_dodge_presented_received(peer_id: int, sequence: int, direction: float, duration_seconds: float)
## Skill channel (protocol v23, S7). The host receives a parsed command (also a
## malformed one, so its sequence can be consumed); a client receives only
## validated results, its own state and same-world presentations.
signal player_skill_command_received(peer_id: int, command: PlayerSkillCommand)
signal player_skill_result_received(result: PlayerSkillResult)
signal player_skill_state_received(snapshot: PlayerSkillStateSnapshot)
signal player_skill_presented_received(event: PlayerSkillPresentation)
## Perk channel (protocol v24, P7): parsed intent on the host, validated result
## and owner state on a client.
signal perk_intent_received(peer_id: int, intent: PerkPurchaseIntent)
signal perk_result_received(result: PerkPurchaseResult)
signal perk_state_received(snapshot: PerkStateSnapshot)
signal player_hurt_presented_received(peer_id: int, sequence: int, duration_seconds: float, stun: int)
signal player_respawn_received(world_id: StringName, peer_id: int, position: Vector2)
signal enemy_spawn_received(world_id: StringName, payload: Dictionary)
signal enemy_despawn_received(world_id: StringName, entity_id: int)
signal enemy_snapshot_received(world_id: StringName, payload: Dictionary, reliable: bool)
signal player_arrow_received(peer_id: int, weapon_id: StringName, origin: Vector3, facing: float, heading: Vector3)
signal enemy_projectile_received(world_id: StringName, entity_id: int, origin: Vector3, direction: Vector3)
signal loot_spawn_received(world_id: StringName, payload: Dictionary)
signal loot_despawn_received(world_id: StringName, entity_id: int, collector_peer_id: int, collector_position: Vector2)
signal loot_pickup_requested(peer_id: int, world_id: StringName, entity_id: int)
signal loot_pickup_result_received(success: bool, item_id: StringName, quantity: int, message: String)
signal return_channel_received(active: bool, progress: float)
signal death_drop_state_received(world_id: StringName, payload: Dictionary)
signal gather_requested(peer_id: int, world_id: StringName, interaction_id: StringName)
signal gather_consumed_received(world_id: StringName, interaction_id: StringName)

enum ConnectionState { OFFLINE, HOSTING_RESTORING, HOSTING, CONNECTING, CONNECTED }

const DEFAULT_PORT := 7777
const MAX_PLAYERS := 4
const NETWORK_PROTOCOL_VERSION := NetworkProtocol.VERSION
const END_REASON_MANUAL := "manual_leave"
const END_REASON_CONNECTION_FAILED := "connection_failed"
const END_REASON_SERVER_DISCONNECTED := "server_disconnected"
const PROFILE_PATH_ARGUMENT := "--local-profile-path="
const REPLICATION_ACTOR_GRACE_MSEC := 150
const MAX_COMBAT_PRESENTATION_SECONDS := 10.0

var state: ConnectionState = ConnectionState.OFFLINE
var last_error: String = ""
var players: Dictionary[int, NetworkPlayerInfo] = {}
var peer_to_player: Dictionary[int, StringName] = {}
var player_to_peer: Dictionary[StringName, int] = {}
var world_ready_peers: Dictionary[int, PeerWorldReadyState] = {}
var _peer: ENetMultiplayerPeer
var _local_peer_id: int = 1
var _session_entered: bool = false
var _received_session_snapshot: bool = false
var _received_private_player_state: bool = false
var _received_spawn_assignment: bool = false
var _received_world_assignment: bool = false
var _accepting_handshakes: bool = false
var _pending_host_port: int = 0
var _returning_peers: Dictionary[int, bool] = {}
var _spawn_assignments: Dictionary[int, PlayerSpawnAssignment] = {}
var _pending_world_transitions: Dictionary[int, PlayerWorldAssignment] = {}
# A reliable world-roster actor creation is sent before scene-node snapshots.
# Unreliable transforms are admitted only after this short transport grace.
var _replication_ready_after_msec: Dictionary[int, int] = {}
# A rejected peer belongs only to the current transport generation. SceneTree
# timers cannot be cancelled by clearing this cache, so delayed callbacks also
# capture and validate the generation that scheduled them.
var _rejected_handshake_peers: Dictionary[int, bool] = {}
var _transport_generation: int = 0
# Narrow one-shot debug seam for deterministic bind-failure lifecycle tests.
var _host_transport_error_for_test: Error = OK
# Narrow debug seam for deterministic delayed-disconnect lifecycle tests.
var _rejected_disconnect_hook_for_test: Callable = Callable()
var _local_profile: LocalPlayerProfile

var _notification_channel: GameplayNotificationChannel
var _skill_channel: PlayerSkillChannel
var _perk_channel: PerkChannel
var _arrow_channel: PlayerArrowChannel

func _ready() -> void:
	_ensure_local_profile()
	_notification_channel = GameplayNotificationChannel.new()
	_notification_channel.name = GameplayNotificationChannel.NODE_NAME
	add_child(_notification_channel)
	_skill_channel = PlayerSkillChannel.new()
	_skill_channel.name = PlayerSkillChannel.NODE_NAME
	add_child(_skill_channel)
	_perk_channel = PerkChannel.new()
	_perk_channel.name = PerkChannel.NODE_NAME
	add_child(_perk_channel)
	_arrow_channel = PlayerArrowChannel.new()
	_arrow_channel.name = PlayerArrowChannel.NODE_NAME
	add_child(_arrow_channel)
	multiplayer.peer_connected.connect(_on_transport_peer_connected)
	multiplayer.peer_disconnected.connect(_on_transport_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)

# Application shutdown: autoloads leave the tree after the boot scene, so by
# now the session UI and GameSession are already leaving too. Close the
# transport quietly, without the session-end path and with the transport
# callbacks released first, so a peer that is still connected cannot drive
# gameplay or UI callbacks while the engine tears the tree down. A release
# Windows host quitting with a connected client crashed (0xC0000005) after a
# passing validation without this.
func _exit_tree() -> void:
	for binding: Array in [
		[multiplayer.peer_connected, _on_transport_peer_connected],
		[multiplayer.peer_disconnected, _on_transport_peer_disconnected],
		[multiplayer.connected_to_server, _on_connected_to_server],
		[multiplayer.connection_failed, _on_connection_failed],
		[multiplayer.server_disconnected, _on_server_disconnected],
	]:
		var source_signal: Signal = binding[0]
		if source_signal.is_connected(binding[1]):
			source_signal.disconnect(binding[1])
	_transport_generation += 1
	_accepting_handshakes = false
	if _peer != null:
		_peer.close()
	_peer = null
	multiplayer.multiplayer_peer = null

func host_game(port: int = DEFAULT_PORT, max_players: int = MAX_PLAYERS) -> Error:
	if not GameSession.can_replace_gameplay_state():
		last_error = "Cannot host during gameplay event delivery"
		return ERR_BUSY
	if port < 1 or port > 65535 or max_players < 2 or max_players > MAX_PLAYERS:
		last_error = "Invalid host port or player limit"
		return ERR_INVALID_PARAMETER
	var profile_error := _ensure_local_profile()
	if profile_error != OK:
		return profile_error
	if not is_local_identity_activated():
		last_error = "Local player identity is not activated"
		return ERR_UNCONFIGURED
	_reset_transport()
	var result := _open_host_transport(port, max_players)
	if result != OK:
		return result
	result = _finalize_host_session(false)
	if result != OK:
		_reset_transport()
	return result

# Saved hosting opens a real ENet server while protocol handshakes remain
# disabled. The caller must apply its already-staged SessionSnapshot and then
# call finalize_host_restore(). This function never mutates GameSession.
func begin_host_restore(port: int = DEFAULT_PORT, max_players: int = MAX_PLAYERS) -> Error:
	if not GameSession.can_replace_gameplay_state():
		last_error = "Cannot restore a host session during gameplay event delivery"
		return ERR_BUSY
	if state != ConnectionState.OFFLINE:
		last_error = "Cannot restore a hosted session while networking is active"
		return ERR_ALREADY_IN_USE
	if port < 1 or port > 65535 or max_players < 2 or max_players > MAX_PLAYERS:
		last_error = "Invalid host port or player limit"
		return ERR_INVALID_PARAMETER
	var profile_error := _ensure_local_profile()
	if profile_error != OK:
		return profile_error
	if not is_local_identity_activated():
		last_error = "Local player identity is not activated"
		return ERR_UNCONFIGURED
	_reset_transport_only()
	return _open_host_transport(port, max_players)

func finalize_host_restore() -> Error:
	return _finalize_host_session(true)

func abort_host_restore() -> void:
	if state == ConnectionState.HOSTING_RESTORING:
		_reset_transport_only()

func join_game(address: String, port: int = DEFAULT_PORT) -> Error:
	if not GameSession.can_replace_gameplay_state():
		last_error = "Cannot join during gameplay event delivery"
		return ERR_BUSY
	var target := address.strip_edges()
	if target.is_empty() or port < 1 or port > 65535:
		last_error = "Invalid server address or port"
		return ERR_INVALID_PARAMETER
	var profile_error := _ensure_local_profile()
	if profile_error != OK:
		return profile_error
	if not is_local_identity_activated():
		last_error = "Local player identity is not activated"
		return ERR_UNCONFIGURED
	_reset_transport()
	_peer = ENetMultiplayerPeer.new()
	var result := _peer.create_client(target, port)
	if result != OK:
		last_error = "Cannot connect to %s:%d: %s" % [target, port, error_string(result)]
		_peer = null
		return result
	multiplayer.multiplayer_peer = _peer
	state = ConnectionState.CONNECTING
	client_connecting.emit()
	last_error = ""
	print("[NET] Connecting to %s:%d" % [target, port])
	return OK

func leave_game() -> void:
	if not GameSession.can_replace_gameplay_state():
		last_error = "Cannot leave during gameplay event delivery"
		return
	_finish_network_session(END_REASON_MANUAL)
	last_error = ""

func is_server() -> bool:
	# Transport role only. A restoring host owns the ENet server but is not yet
	# allowed to run authoritative gameplay simulation.
	return state in [ConnectionState.HOSTING_RESTORING, ConnectionState.HOSTING] and multiplayer.is_server()

func is_session_connected() -> bool:
	return state in [ConnectionState.HOSTING, ConnectionState.CONNECTED]

func is_multiplayer_active() -> bool:
	return state != ConnectionState.OFFLINE

func is_authoritative_simulation() -> bool:
	# Gameplay mutation authority starts only at completed host finalization.
	return state == ConnectionState.OFFLINE or is_host_session_ready()

func is_host_session_ready() -> bool:
	return state == ConnectionState.HOSTING and multiplayer.is_server() \
			and _accepting_handshakes and _session_entered

func is_host_restoring() -> bool:
	return state == ConnectionState.HOSTING_RESTORING

func is_accepting_handshakes() -> bool:
	return is_server() and _accepting_handshakes

func local_peer_id() -> int:
	return _local_peer_id

func has_peer(peer_id: int) -> bool:
	return players.has(peer_id)

func player_id_for_peer(peer_id: int) -> StringName:
	return peer_to_player.get(peer_id, &"")

func peer_id_for_player(player_id: StringName) -> int:
	return player_to_peer.get(player_id, 0)

func has_player_id(player_id: StringName) -> bool:
	return not player_id.is_empty() and player_to_peer.has(player_id)

func is_returning_peer(peer_id: int) -> bool:
	return bool(_returning_peers.get(peer_id, false))

func world_assignment_for_peer(peer_id: int) -> PlayerWorldAssignment:
	return PlayerWorldAssignment.from_world_state(GameSession.session_id, GameSession.get_peer_world(peer_id))

func is_peer_world_ready(peer_id: int) -> bool:
	var ready: PeerWorldReadyState = world_ready_peers.get(peer_id)
	return ready != null and ready.matches(GameSession.get_peer_world(peer_id))

func is_peer_replication_ready(peer_id: int) -> bool:
	if not is_peer_world_ready(peer_id):
		return false
	return Time.get_ticks_msec() >= int(_replication_ready_after_msec.get(peer_id, 0))

func is_local_world_ready() -> bool:
	return is_peer_world_ready(local_peer_id()) if is_server() else _session_entered and is_peer_world_ready(local_peer_id())

func register_authoritative_spawn_assignment(peer_id: int, assignment: PlayerSpawnAssignment) -> bool:
	if not is_authoritative_simulation() or assignment == null or not assignment.error_message.is_empty() \
			or not players.has(peer_id) or not GameSession.has_player(peer_id) \
			or assignment.player_id != player_id_for_peer(peer_id) \
			or assignment.session_id != GameSession.session_id:
		return false
	_spawn_assignments[peer_id] = assignment
	return true

func spawn_assignment_for_peer(peer_id: int) -> PlayerSpawnAssignment:
	return _spawn_assignments.get(peer_id)

func ensure_authoritative_spawn_assignment(peer_id: int) -> PlayerSpawnAssignment:
	if not is_authoritative_simulation() or not players.has(peer_id) or not GameSession.has_player(peer_id):
		return null
	var existing: PlayerSpawnAssignment = _spawn_assignments.get(peer_id)
	if existing != null and existing.session_id == GameSession.session_id \
			and existing.player_id == player_id_for_peer(peer_id) and existing.position.is_finite():
		return existing
	var assignment := _make_spawn_assignment_for_current_world(peer_id, is_returning_peer(peer_id))
	if assignment != null and assignment.error_message.is_empty():
		register_authoritative_spawn_assignment(peer_id, assignment)
	return assignment

func peek_local_spawn_assignment() -> PlayerSpawnAssignment:
	if is_server() or not _session_entered and not _received_spawn_assignment:
		return null
	return _spawn_assignments.get(local_peer_id())

func consume_local_spawn_assignment() -> PlayerSpawnAssignment:
	var result := peek_local_spawn_assignment()
	if result == null:
		return null
	_spawn_assignments.erase(local_peer_id())
	return result

func local_profile_player_id() -> StringName:
	return _local_profile.get_player_id() if _local_profile != null and _local_profile.is_valid() else &""

func local_profile_display_name() -> String:
	return _local_profile.get_display_name() if _local_profile != null and _local_profile.is_valid() else ""

func has_valid_local_profile() -> bool:
	return _local_profile != null and _local_profile.is_valid()

func local_profile_load_status() -> int:
	return _local_profile.load_status if _local_profile != null else LocalPlayerProfile.LoadStatus.NONE

func is_local_identity_activated() -> bool:
	return has_valid_local_profile() and GameSession.get_local_player() != null \
		and GameSession.get_local_player_id() == local_profile_player_id()

func commit_local_profile_identity(
	player_id: StringName,
	display_name: String = "Player"
) -> CommandResult:
	if _local_profile == null:
		return CommandResult.make(false, "Local player profile is unavailable")
	if _local_profile.load_status != LocalPlayerProfile.LoadStatus.IDENTITY_RECOVERY_REQUIRED:
		return CommandResult.make(false, "Local profile is not awaiting identity recovery")
	if not LocalPlayerProfile.is_valid_player_id(player_id):
		return CommandResult.make(false, "Invalid local player identity")
	var commit_error := _local_profile.commit_identity(player_id, display_name)
	if commit_error != OK:
		last_error = _local_profile.last_error
		return CommandResult.make(false, "Profile identity commit failed: %s" % last_error)
	last_error = ""
	return CommandResult.make(true, "Local player identity recovered")

func create_new_local_identity(display_name: String = "Player") -> CommandResult:
	if _local_profile == null:
		return CommandResult.make(false, "Local player profile is unavailable")
	if _local_profile.load_status != LocalPlayerProfile.LoadStatus.IDENTITY_RECOVERY_REQUIRED:
		return CommandResult.make(false, "Local profile is not awaiting identity recovery")
	var create_error := _local_profile.create_new_identity(display_name)
	if create_error != OK:
		last_error = _local_profile.last_error
		return CommandResult.make(false, "New profile identity creation failed: %s" % last_error)
	last_error = ""
	return CommandResult.make(true, "New local player identity created")

# Narrow debug-test seam: production callers use the read-only queries above
# and commit_local_profile_identity(), never a mutable profile object.
func _load_local_profile_for_test(path: String, failure_hook: Callable = Callable()) -> Error:
	if not OS.is_debug_build():
		return ERR_UNAUTHORIZED
	_local_profile = LocalPlayerProfile.new(path, failure_hook)
	var result := _local_profile.load_or_create()
	last_error = _local_profile.last_error if result != OK else ""
	return result

func _restore_local_profile_after_test() -> Error:
	if not OS.is_debug_build():
		return ERR_UNAUTHORIZED
	_local_profile = null
	return _ensure_local_profile()

func _set_identity(peer_id: int, player_id: StringName) -> bool:
	if peer_id <= 0 or not LocalPlayerProfile.is_valid_player_id(player_id) \
			or peer_to_player.has(peer_id) or player_to_peer.has(player_id):
		return false
	peer_to_player[peer_id] = player_id
	player_to_peer[player_id] = peer_id
	return true

func _remove_identity(peer_id: int) -> void:
	var player_id := player_id_for_peer(peer_id)
	peer_to_player.erase(peer_id)
	if not player_id.is_empty() and player_to_peer.get(player_id, 0) == peer_id:
		player_to_peer.erase(player_id)

func can_send_to_peer(peer_id: int) -> bool:
	if not is_server() or _peer == null or not multiplayer.get_peers().has(peer_id):
		return false
	var packet_peer := _peer.get_peer(peer_id)
	return packet_peer != null and packet_peer.is_active() and packet_peer.get_state() == ENetPacketPeer.STATE_CONNECTED

func mark_peer_world_ready(peer_id: int) -> void:
	if not is_server() or not players.has(peer_id):
		return
	var world := GameSession.get_peer_world(peer_id)
	if world == null:
		return
	var pending: PlayerWorldAssignment = _pending_world_transitions.get(peer_id)
	if pending != null and (pending.world_id != world.world_id or pending.revision != world.revision):
		return
	var previous: PeerWorldReadyState = world_ready_peers.get(peer_id)
	if previous != null and previous.matches(world):
		return
	world_ready_peers[peer_id] = PeerWorldReadyState.new(world.world_id, world.revision)
	_replication_ready_after_msec[peer_id] = Time.get_ticks_msec() + REPLICATION_ACTOR_GRACE_MSEC \
			if peer_id != local_peer_id() else 0
	_pending_world_transitions.erase(peer_id)
	for node in get_tree().get_nodes_in_group(&"player_spawn_manager"):
		var manager := node as PlayerSpawnManager
		if manager != null:
			manager.reconcile_peer_world(peer_id)
	# Existing same-world clients must instantiate the actor before scene-bound
	# runtime/item/quest components send follow-up RPCs for this ready peer.
	_broadcast_world_arrival(peer_id)
	get_tree().create_timer(0.05).timeout.connect(
		_emit_peer_world_ready.bind(peer_id, world.world_id, world.revision, _transport_generation),
		CONNECT_ONE_SHOT
	)

func _emit_peer_world_ready(peer_id: int, world_id: StringName, revision: int, generation: int) -> void:
	if generation != _transport_generation:
		return
	var ready: PeerWorldReadyState = world_ready_peers.get(peer_id)
	if ready != null and ready.world_id == world_id and ready.revision == revision:
		peer_world_ready.emit(peer_id)

func begin_world_sync() -> void:
	if is_server():
		world_ready_peers.erase(1)
		_replication_ready_after_msec.erase(1)

func ready_remote_peer_ids(world_id: StringName = &"") -> Array[int]:
	if world_id.is_empty() and is_server():
		world_id = GameSession.get_peer_world_id(local_peer_id())
	var result: Array[int] = []
	for peer_id in world_ready_peers:
		var ready: PeerWorldReadyState = world_ready_peers[peer_id]
		if peer_id != 1 and players.has(peer_id) and is_peer_world_ready(peer_id) \
				and (world_id.is_empty() or ready.world_id == world_id):
			result.append(peer_id)
	result.sort()
	return result

func all_ready_remote_peer_ids() -> Array[int]:
	var result: Array[int] = []
	for peer_id in world_ready_peers:
		if peer_id != local_peer_id() and players.has(peer_id) and is_peer_world_ready(peer_id):
			result.append(peer_id)
	result.sort()
	return result

func replication_ready_remote_peer_ids(world_id: StringName = &"") -> Array[int]:
	var result: Array[int] = []
	for peer_id in ready_remote_peer_ids(world_id):
		if is_peer_replication_ready(peer_id):
			result.append(peer_id)
	return result

## Everyone a world broadcast currently reaches: its replication-ready remote
## peers, plus 1 when the host's own presentation is loaded in that world. A
## change here means a receiver may lack the latest snapshot (StationarySnapshotGate).
func snapshot_audience(world_id: StringName) -> Array[int]:
	var result := replication_ready_remote_peer_ids(world_id)
	if GameSession.get_peer_world_id(local_peer_id()) == world_id and is_local_world_ready():
		result.append(1)
	return result

func world_revision_for_peer(peer_id: int) -> int:
	var world := GameSession.get_peer_world(peer_id)
	return world.revision if world != null else 0

func submit_player_move_input(
	peer_id: int,
	sequence: int,
	move_axis: float,
	vertical_axis: float,
	jump_pressed: bool
) -> void:
	if is_server():
		if peer_id == local_peer_id() and is_peer_world_ready(peer_id):
			player_move_command_received.emit(peer_id, sequence, move_axis, vertical_axis, jump_pressed)
	elif is_session_connected() and peer_id == local_peer_id() and is_local_world_ready():
		_request_player_move_input.rpc_id(1, sequence, move_axis, vertical_axis, jump_pressed)

@rpc("any_peer", "call_remote", "unreliable_ordered", 0)
func _request_player_move_input(sequence: int, move_axis: float, vertical_axis: float, jump_pressed: bool) -> void:
	if not is_host_session_ready():
		return
	var sender := multiplayer.get_remote_sender_id()
	if NetworkProtocol.valid_command_sender(sender, sender, has_peer(sender) and GameSession.has_player(sender) \
			and is_peer_world_ready(sender)):
		player_move_command_received.emit(sender, sequence, move_axis, vertical_axis, jump_pressed)

func broadcast_player_transform(
	source_peer_id: int,
	position: Vector2,
	velocity: Vector2,
	facing: float,
	movement_mode: int,
	sequence: int,
	depth_motion: Vector2,
	weapon_id: StringName
) -> void:
	if not is_host_session_ready():
		return
	var world_id := GameSession.get_peer_world_id(source_peer_id)
	if world_id.is_empty():
		return
	for peer_id in replication_ready_remote_peer_ids(world_id):
		var ready: PeerWorldReadyState = world_ready_peers.get(peer_id)
		_receive_player_transform.rpc_id(
			peer_id, world_id, ready.revision, source_peer_id,
			position, velocity, facing, movement_mode, sequence, depth_motion, weapon_id
		)
	if GameSession.get_peer_world_id(local_peer_id()) == world_id and is_local_world_ready():
		player_transform_snapshot_received.emit(source_peer_id, position, velocity, facing, movement_mode, sequence, depth_motion, weapon_id)

@rpc("authority", "call_remote", "unreliable_ordered", 1)
func _receive_player_transform(
	world_id: StringName,
	world_revision: int,
	peer_id: int,
	position: Vector2,
	velocity: Vector2,
	facing: float,
	movement_mode: int,
	sequence: int,
	depth_motion: Vector2,
	weapon_id: StringName
) -> void:
	if _accept_current_world_packet(world_id, world_revision):
		player_transform_snapshot_received.emit(peer_id, position, velocity, facing, movement_mode, sequence, depth_motion, weapon_id)

func broadcast_player_runtime(source_peer_id: int, payload: Dictionary) -> void:
	if not is_host_session_ready():
		return
	var world_id := GameSession.get_peer_world_id(source_peer_id)
	for peer_id in ready_remote_peer_ids(world_id):
		var ready: PeerWorldReadyState = world_ready_peers.get(peer_id)
		_receive_player_runtime.rpc_id(peer_id, world_id, ready.revision, payload)
	if GameSession.get_peer_world_id(local_peer_id()) == world_id and is_local_world_ready():
		player_runtime_snapshot_received.emit(payload)

func send_player_runtime_to_peer(source_peer_id: int, target_peer_id: int, payload: Dictionary) -> void:
	var world_id := GameSession.get_peer_world_id(source_peer_id)
	if target_peer_id == local_peer_id() and GameSession.get_peer_world_id(target_peer_id) == world_id:
		player_runtime_snapshot_received.emit(payload)
	elif can_send_to_peer(target_peer_id) and GameSession.get_peer_world_id(target_peer_id) == world_id:
		var ready: PeerWorldReadyState = world_ready_peers.get(target_peer_id)
		if ready != null:
			_receive_player_runtime.rpc_id(target_peer_id, world_id, ready.revision, payload)

@rpc("authority", "call_remote", "reliable")
func _receive_player_runtime(world_id: StringName, world_revision: int, payload: Dictionary) -> void:
	if _accept_current_world_packet(world_id, world_revision):
		player_runtime_snapshot_received.emit(payload)

## Throttled stamina mirror. Unlike the reliable runtime snapshot above this is
## sent continuously while stamina changes, so it uses its own unreliable ordered
## channel and is never emitted locally: the host reads its authoritative
## CombatRuntimeState directly and needs no round trip.
func broadcast_player_combat_runtime(source_peer_id: int, payload: Dictionary) -> void:
	if not is_host_session_ready():
		return
	var world_id := GameSession.get_peer_world_id(source_peer_id)
	if world_id.is_empty():
		return
	for peer_id in replication_ready_remote_peer_ids(world_id):
		var ready: PeerWorldReadyState = world_ready_peers.get(peer_id)
		_receive_player_combat_runtime.rpc_id(peer_id, world_id, ready.revision, payload)

@rpc("authority", "call_remote", "unreliable_ordered", 3)
func _receive_player_combat_runtime(world_id: StringName, world_revision: int, payload: Dictionary) -> void:
	if _accept_current_world_packet(world_id, world_revision):
		player_combat_runtime_snapshot_received.emit(payload)

func submit_player_attack(peer_id: int, sequence: int, target: Vector2 = Vector2.ZERO) -> void:
	if is_server():
		if peer_id == local_peer_id() and is_peer_world_ready(peer_id):
			player_attack_command_received.emit(peer_id, sequence, target)
	elif is_session_connected() and peer_id == local_peer_id() and is_local_world_ready():
		_request_player_attack.rpc_id(1, sequence, target)

@rpc("any_peer", "call_remote", "reliable")
func _request_player_attack(sequence: int, target: Vector2) -> void:
	if not is_host_session_ready():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender > 1 and has_peer(sender) and GameSession.has_player(sender) and is_peer_world_ready(sender):
		player_attack_command_received.emit(sender, sequence, target)

## Dodge is an edge-triggered intent, so it travels as its own reliable command
## instead of riding the unreliable movement packet where a dropped frame would
## silently eat the input.
func submit_player_dodge(peer_id: int, sequence: int, direction: float) -> void:
	if is_server():
		if peer_id == local_peer_id() and is_peer_world_ready(peer_id):
			player_dodge_command_received.emit(peer_id, sequence, direction)
	elif is_session_connected() and peer_id == local_peer_id() and is_local_world_ready():
		_request_player_dodge.rpc_id(1, sequence, direction)

@rpc("any_peer", "call_remote", "reliable")
func _request_player_dodge(sequence: int, direction: float) -> void:
	if not is_host_session_ready():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender > 1 and has_peer(sender) and GameSession.has_player(sender) and is_peer_world_ready(sender):
		player_dodge_command_received.emit(sender, sequence, direction)

# Skill channel (protocol v23, S7) ---------------------------------------------
# The RPCs live on PlayerSkillChannel (child node) so this node's RPC table, and
# with it the clean refusal of older peers, stays unchanged. The sender of a
# request is the connection, never a field. A result goes only to its
# requester, the owner state only to the peer authenticated as that player_id,
# and a presentation only to ready peers of the user's world.

func submit_player_skill(command: PlayerSkillCommand) -> bool:
	if command == null or is_server() or not is_session_connected() or not is_local_world_ready():
		return false
	_skill_channel._request.rpc_id(1, command.to_payload())
	return true

func _on_player_skill_request(sender: int, payload: Variant) -> void:
	if not is_host_session_ready():
		return
	if sender > 1 and has_peer(sender) and GameSession.has_player(sender):
		player_skill_command_received.emit(sender, PlayerSkillCommand.from_payload(payload))

func send_player_skill_result(peer_id: int, result: PlayerSkillResult) -> bool:
	if not is_server() or result == null or peer_id <= 1 or not players.has(peer_id) or not can_send_to_peer(peer_id):
		return false
	_skill_channel._receive_result.rpc_id(peer_id, result.to_payload())
	return true

func _receive_player_skill_result(payload: Variant) -> void:
	if is_server() or not _session_entered:
		return
	var result := PlayerSkillResult.from_payload(payload, ContentRegistry)
	if result.error_message.is_empty():
		player_skill_result_received.emit(result)

func send_player_skill_state(snapshot: PlayerSkillStateSnapshot) -> bool:
	if not is_server() or snapshot == null or snapshot.player_id.is_empty():
		return false
	var peer_id := peer_id_for_player(snapshot.player_id)
	if peer_id <= 1 or not players.has(peer_id) or not can_send_to_peer(peer_id):
		return false
	_skill_channel._receive_state.rpc_id(peer_id, snapshot.to_payload())
	return true

func _receive_player_skill_state(payload: Variant) -> void:
	if is_server() or not _session_entered:
		return
	var snapshot := PlayerSkillStateSnapshot.from_payload(payload, ContentRegistry, local_profile_player_id())
	if snapshot.error_message.is_empty():
		player_skill_state_received.emit(snapshot)

# Perk channel (protocol v24, P7) -----------------------------------------------
# The sender of a request is the connection. A result goes only to the
# requester and the owner state only to the peer authenticated as that player.

func submit_perk_intent(intent: PerkPurchaseIntent) -> bool:
	if intent == null or is_server() or not is_session_connected() or not is_local_world_ready():
		return false
	_perk_channel._request.rpc_id(1, intent.to_payload())
	return true

func _on_perk_request(sender: int, payload: Variant) -> void:
	if not is_host_session_ready():
		return
	if sender > 1 and has_peer(sender) and GameSession.has_player(sender):
		perk_intent_received.emit(sender, PerkPurchaseIntent.from_payload(payload))

func send_perk_result(peer_id: int, result: PerkPurchaseResult) -> bool:
	if not is_server() or result == null or peer_id <= 1 or not players.has(peer_id) or not can_send_to_peer(peer_id):
		return false
	_perk_channel._receive_result.rpc_id(peer_id, result.to_payload())
	return true

func _receive_perk_result(payload: Variant) -> void:
	if is_server() or not _session_entered:
		return
	var result := PerkPurchaseResult.from_payload(payload)
	if result.error_message.is_empty():
		perk_result_received.emit(result)

func send_perk_state(snapshot: PerkStateSnapshot) -> bool:
	if not is_server() or snapshot == null or snapshot.player_id.is_empty():
		return false
	var peer_id := peer_id_for_player(snapshot.player_id)
	if peer_id <= 1 or not players.has(peer_id) or not can_send_to_peer(peer_id):
		return false
	_perk_channel._receive_state.rpc_id(peer_id, snapshot.to_payload())
	return true

func _receive_perk_state(payload: Variant) -> void:
	if is_server() or not _session_entered:
		return
	var snapshot := PerkStateSnapshot.from_payload(payload, ContentRegistry, local_profile_player_id())
	if snapshot.error_message.is_empty():
		perk_state_received.emit(snapshot)

func broadcast_player_skill_presentation(source_peer_id: int, skill_id: StringName, sequence: int) -> void:
	if not is_host_session_ready() or not ContentRegistry.get_definition(skill_id) is SkillDefinition or sequence <= 0:
		return
	var world_id := GameSession.get_peer_world_id(source_peer_id)
	var event := PlayerSkillPresentation.make(world_id, 0, source_peer_id, skill_id, sequence)
	var skill := ContentRegistry.get_definition(skill_id) as SkillDefinition
	if skill.slot == SkillDefinition.FIREBALL_SLOT:
		var actor := authoritative_actor(source_peer_id)
		if actor == null:
			return
		event.origin = actor.global_position
		event.depth = actor.movement.depth
		event.facing = -1.0 if actor.facing < 0.0 else 1.0
	for peer_id in ready_remote_peer_ids(world_id):
		var ready: PeerWorldReadyState = world_ready_peers.get(peer_id)
		event.world_revision = ready.revision
		_skill_channel._receive_presented.rpc_id(peer_id, event.to_payload())
	var local_world := GameSession.get_local_player_world()
	if local_world != null and local_world.world_id == world_id and is_local_world_ready():
		event.world_revision = local_world.revision
		player_skill_presented_received.emit(event)

func _receive_player_skill_presented(payload: Variant) -> void:
	var event := PlayerSkillPresentation.from_payload(payload, ContentRegistry)
	if event.error_message.is_empty() and _accept_current_world_packet(event.world_id, event.world_revision):
		player_skill_presented_received.emit(event)

func broadcast_player_dodge(
	source_peer_id: int, sequence: int, direction: float, duration_seconds: float
) -> void:
	if not is_host_session_ready() \
			or not valid_dodge_presentation(sequence, direction, duration_seconds):
		return
	var world_id := GameSession.get_peer_world_id(source_peer_id)
	for peer_id in ready_remote_peer_ids(world_id):
		var ready: PeerWorldReadyState = world_ready_peers.get(peer_id)
		_receive_player_dodge.rpc_id(
			peer_id, world_id, ready.revision, source_peer_id, sequence, direction, duration_seconds
		)
	if GameSession.get_peer_world_id(local_peer_id()) == world_id and is_local_world_ready():
		player_dodge_presented_received.emit(source_peer_id, sequence, direction, duration_seconds)

@rpc("authority", "call_remote", "reliable")
func _receive_player_dodge(
	world_id: StringName,
	world_revision: int,
	peer_id: int,
	sequence: int,
	direction: float,
	duration_seconds: float
) -> void:
	if _accept_current_world_packet(world_id, world_revision) \
			and valid_dodge_presentation(sequence, direction, duration_seconds):
		player_dodge_presented_received.emit(peer_id, sequence, direction, duration_seconds)

func broadcast_player_attack(
	source_peer_id: int,
	sequence: int,
	facing: float,
	combo_step: int,
	presentation_key: StringName,
	startup_seconds: float,
	active_seconds: float,
	recovery_seconds: float,
	bow_angle: float
) -> void:
	if not is_host_session_ready() or not valid_attack_presentation(
		sequence,
		facing,
		combo_step,
		presentation_key,
		startup_seconds,
		active_seconds,
		recovery_seconds,
		bow_angle
	):
		return
	var world_id := GameSession.get_peer_world_id(source_peer_id)
	for peer_id in ready_remote_peer_ids(world_id):
		var ready: PeerWorldReadyState = world_ready_peers.get(peer_id)
		_receive_player_attack.rpc_id(
			peer_id,
			world_id,
			ready.revision,
			source_peer_id,
			sequence,
			facing,
			combo_step,
			presentation_key,
			startup_seconds,
			active_seconds,
			recovery_seconds,
			bow_angle
		)
	if GameSession.get_peer_world_id(local_peer_id()) == world_id and is_local_world_ready():
		player_attack_presented_received.emit(
			source_peer_id,
			sequence,
			facing,
			combo_step,
			presentation_key,
			startup_seconds,
			active_seconds,
			recovery_seconds,
			bow_angle
		)

func broadcast_player_hurt(source_peer_id: int, sequence: int, duration_seconds: float, stun: int) -> void:
	if not is_host_session_ready() or not valid_hurt_presentation(sequence, duration_seconds):
		return
	var world_id := GameSession.get_peer_world_id(source_peer_id)
	for peer_id in ready_remote_peer_ids(world_id):
		var ready: PeerWorldReadyState = world_ready_peers.get(peer_id)
		_receive_player_hurt.rpc_id(
			peer_id, world_id, ready.revision, source_peer_id, sequence, duration_seconds, stun
		)
	if GameSession.get_peer_world_id(local_peer_id()) == world_id and is_local_world_ready():
		player_hurt_presented_received.emit(source_peer_id, sequence, duration_seconds, stun)

func broadcast_player_respawn(world_id: StringName, source_peer_id: int, position: Vector2) -> void:
	if not is_host_session_ready() or world_id.is_empty() or not position.is_finite():
		return
	for peer_id in ready_remote_peer_ids(world_id):
		var ready: PeerWorldReadyState = world_ready_peers.get(peer_id)
		_receive_player_respawn.rpc_id(peer_id, world_id, ready.revision, source_peer_id, position)
	if GameSession.get_peer_world_id(local_peer_id()) == world_id and is_local_world_ready():
		player_respawn_received.emit(world_id, source_peer_id, position)

@rpc("authority", "call_remote", "reliable")
func _receive_player_respawn(
	world_id: StringName, world_revision: int, peer_id: int, position: Vector2
) -> void:
	if position.is_finite() and _accept_current_world_packet(world_id, world_revision):
		player_respawn_received.emit(world_id, peer_id, position)

@rpc("authority", "call_remote", "reliable")
func _receive_player_attack(
	world_id: StringName,
	world_revision: int,
	peer_id: int,
	sequence: int,
	facing: float,
	combo_step: int,
	presentation_key: StringName,
	startup_seconds: float,
	active_seconds: float,
	recovery_seconds: float,
	bow_angle: float
) -> void:
	if _accept_current_world_packet(world_id, world_revision) and valid_attack_presentation(
		sequence,
		facing,
		combo_step,
		presentation_key,
		startup_seconds,
		active_seconds,
		recovery_seconds,
		bow_angle
	):
		player_attack_presented_received.emit(
			peer_id,
			sequence,
			facing,
			combo_step,
			presentation_key,
			startup_seconds,
			active_seconds,
			recovery_seconds,
			bow_angle
		)

@rpc("authority", "call_remote", "reliable")
func _receive_player_hurt(
	world_id: StringName,
	world_revision: int,
	peer_id: int,
	sequence: int,
	duration_seconds: float,
	stun: int
) -> void:
	if _accept_current_world_packet(world_id, world_revision) \
			and stun in [DamageContext.Reaction.NONE, DamageContext.Reaction.STARS, DamageContext.Reaction.CHICKS] \
			and valid_hurt_presentation(sequence, duration_seconds):
		player_hurt_presented_received.emit(peer_id, sequence, duration_seconds, stun)

func valid_attack_presentation(
	sequence: int,
	facing: float,
	combo_step: int,
	presentation_key: StringName,
	startup_seconds: float,
	active_seconds: float,
	recovery_seconds: float,
	bow_angle: float = 0.0
) -> bool:
	return sequence >= 0 and (facing == -1.0 or facing == 1.0) and combo_step >= 0 \
		and not presentation_key.is_empty() \
		and _valid_presentation_duration(startup_seconds) \
		and _valid_presentation_duration(active_seconds) \
		and _valid_presentation_duration(recovery_seconds) \
		and is_finite(bow_angle) and absf(bow_angle) <= PI + 0.00001

func valid_dodge_presentation(sequence: int, direction: float, duration_seconds: float) -> bool:
	return sequence >= 0 and (direction == -1.0 or direction == 1.0) \
		and _valid_presentation_duration(duration_seconds)

func valid_hurt_presentation(sequence: int, duration_seconds: float) -> bool:
	return sequence >= 0 and _valid_presentation_duration(duration_seconds)

func _valid_presentation_duration(value: float) -> bool:
	return is_finite(value) and value > 0.0 and value <= MAX_COMBAT_PRESENTATION_SECONDS

func broadcast_enemy_spawn(world_id: StringName, payload: Dictionary) -> void:
	_broadcast_world_payload(world_id, &"enemy_spawn", payload)

func broadcast_enemy_snapshot(world_id: StringName, payload: Dictionary, reliable: bool) -> void:
	if not is_host_session_ready():
		return
	for peer_id in (ready_remote_peer_ids(world_id) if reliable else replication_ready_remote_peer_ids(world_id)):
		var ready: PeerWorldReadyState = world_ready_peers.get(peer_id)
		if reliable:
			_receive_enemy_runtime.rpc_id(peer_id, world_id, ready.revision, payload)
		else:
			_receive_enemy_transform.rpc_id(peer_id, world_id, ready.revision, payload)
	if GameSession.get_peer_world_id(local_peer_id()) == world_id and is_local_world_ready():
		enemy_snapshot_received.emit(world_id, payload, reliable)

func broadcast_player_arrow(peer_id: int, weapon_id: StringName, origin: Vector3, facing: float, heading: Vector3) -> void:
	_broadcast_world_payload(GameSession.get_peer_world_id(peer_id), &"player_arrow",
		{"peer_id": peer_id, "weapon_id": weapon_id, "origin": origin, "facing": facing, "heading": heading})

func _receive_player_arrow(world_id: StringName, revision: int, peer_id: int, weapon_id: StringName, origin: Vector3, facing: float, heading: Vector3) -> void:
	if _accept_current_world_packet(world_id, revision) and peer_id > 0 and origin.is_finite() \
			and GroundSpace.valid_depth(origin.z) and facing in [-1.0, 1.0] and heading.is_finite() and heading.is_normalized() \
			and Vector2(heading.x, heading.y + heading.z * sin(GroundSpace.PITCH)).length_squared() > 0.000001:
		player_arrow_received.emit(peer_id, weapon_id, origin, facing, heading)

func broadcast_enemy_projectile(world_id: StringName, entity_id: int, origin: Vector3, direction: Vector3) -> void:
	_broadcast_world_payload(world_id, &"enemy_arrow", {"entity_id": entity_id, "origin": origin, "direction": direction})

@rpc("authority", "call_remote", "reliable")
func _receive_enemy_arrow(world_id: StringName, revision: int, entity_id: int, origin: Vector3, direction: Vector3) -> void:
	if _accept_current_world_packet(world_id, revision) and entity_id > 0 and origin.is_finite() \
			and direction.is_finite() and direction.is_normalized():
		enemy_projectile_received.emit(world_id, entity_id, origin, direction)

func broadcast_enemy_despawn(world_id: StringName, entity_id: int) -> void:
	_broadcast_world_payload(world_id, &"enemy_despawn", {"entity_id": entity_id})

func send_enemy_roster(peer_id: int, world_id: StringName, payloads: Array[Dictionary]) -> void:
	if not is_host_session_ready() or not is_peer_world_ready(peer_id) or GameSession.get_peer_world_id(peer_id) != world_id:
		return
	# The host's own presentation is a mirror too: entering an occupied world
	# late must restore the enemies already alive there, exactly like loot.
	if peer_id == local_peer_id():
		for payload in payloads:
			enemy_spawn_received.emit(world_id, payload)
		return
	if not can_send_to_peer(peer_id):
		return
	var ready: PeerWorldReadyState = world_ready_peers.get(peer_id)
	for payload in payloads:
		_receive_enemy_spawn.rpc_id(peer_id, world_id, ready.revision, payload)

@rpc("authority", "call_remote", "reliable")
func _receive_enemy_spawn(world_id: StringName, revision: int, payload: Dictionary) -> void:
	if _accept_current_world_packet(world_id, revision):
		enemy_spawn_received.emit(world_id, payload)

@rpc("authority", "call_remote", "unreliable_ordered", 2)
func _receive_enemy_transform(world_id: StringName, revision: int, payload: Dictionary) -> void:
	if _accept_current_world_packet(world_id, revision):
		enemy_snapshot_received.emit(world_id, payload, false)

@rpc("authority", "call_remote", "reliable")
func _receive_enemy_runtime(world_id: StringName, revision: int, payload: Dictionary) -> void:
	if _accept_current_world_packet(world_id, revision):
		enemy_snapshot_received.emit(world_id, payload, true)

@rpc("authority", "call_remote", "reliable")
func _receive_enemy_despawn(world_id: StringName, revision: int, entity_id: int) -> void:
	if _accept_current_world_packet(world_id, revision):
		enemy_despawn_received.emit(world_id, entity_id)

func broadcast_loot_spawn(world_id: StringName, payload: Dictionary) -> void:
	_broadcast_world_payload(world_id, &"loot_spawn", payload)

func broadcast_loot_despawn(
	world_id: StringName, entity_id: int, collector_peer_id: int = 0, collector_position: Vector2 = Vector2.ZERO
) -> void:
	_broadcast_world_payload(world_id, &"loot_despawn", {
		"entity_id": entity_id, "collector_peer_id": collector_peer_id, "collector_position": collector_position,
	})

func send_loot_roster(peer_id: int, world_id: StringName, payloads: Array[Dictionary]) -> void:
	if not is_host_session_ready() or not is_peer_world_ready(peer_id) or GameSession.get_peer_world_id(peer_id) != world_id:
		return
	if peer_id == local_peer_id():
		for payload in payloads:
			loot_spawn_received.emit(world_id, payload)
		return
	if not can_send_to_peer(peer_id):
		return
	var ready: PeerWorldReadyState = world_ready_peers.get(peer_id)
	for payload in payloads:
		_receive_loot_spawn.rpc_id(peer_id, world_id, ready.revision, payload)

func request_loot_pickup(entity_id: int) -> void:
	if entity_id <= 0 or not is_local_world_ready():
		return
	if is_server():
		loot_pickup_requested.emit(local_peer_id(), GameSession.get_peer_world_id(local_peer_id()), entity_id)
	elif is_session_connected():
		_request_world_loot_pickup.rpc_id(1, entity_id)

@rpc("any_peer", "call_remote", "reliable")
func _request_world_loot_pickup(entity_id: int) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if is_host_session_ready() and entity_id > 0 and has_peer(sender) and is_peer_world_ready(sender) \
			and player_id_for_peer(sender) == GameSession.get_player_id(sender) and not _pending_world_transitions.has(sender):
		loot_pickup_requested.emit(sender, GameSession.get_peer_world_id(sender), entity_id)

func send_loot_pickup_result(peer_id: int, success: bool, item_id: StringName, quantity: int, message: String) -> void:
	if peer_id == local_peer_id():
		loot_pickup_result_received.emit(success, item_id, quantity, message)
	elif can_send_to_peer(peer_id):
		_receive_world_loot_pickup_result.rpc_id(peer_id, success, item_id, quantity, message)

@rpc("authority", "call_remote", "reliable")
func _receive_world_loot_pickup_result(success: bool, item_id: StringName, quantity: int, message: String) -> void:
	loot_pickup_result_received.emit(success, item_id, quantity, message)

@rpc("authority", "call_remote", "reliable")
func _receive_loot_spawn(world_id: StringName, revision: int, payload: Dictionary) -> void:
	if _accept_current_world_packet(world_id, revision):
		loot_spawn_received.emit(world_id, payload)

@rpc("authority", "call_remote", "reliable")
func _receive_loot_despawn(
	world_id: StringName, revision: int, entity_id: int, collector_peer_id: int, collector_position: Vector2
) -> void:
	if entity_id > 0 and collector_peer_id >= 0 and collector_position.is_finite() \
			and _accept_current_world_packet(world_id, revision):
		loot_despawn_received.emit(world_id, entity_id, collector_peer_id, collector_position)

func request_gather(interaction_id: StringName) -> void:
	if interaction_id.is_empty() or not is_local_world_ready():
		return
	if is_server():
		gather_requested.emit(local_peer_id(), GameSession.get_peer_world_id(local_peer_id()), interaction_id)
	elif is_session_connected():
		_request_world_gather.rpc_id(1, interaction_id)

func broadcast_gather_consumed(world_id: StringName, interaction_id: StringName) -> void:
	if not is_host_session_ready() or world_id.is_empty() or interaction_id.is_empty():
		return
	for peer_id in ready_remote_peer_ids(world_id):
		var ready: PeerWorldReadyState = world_ready_peers.get(peer_id)
		_receive_gather_consumed.rpc_id(peer_id, world_id, ready.revision, interaction_id)
	if GameSession.get_peer_world_id(local_peer_id()) == world_id and is_local_world_ready():
		gather_consumed_received.emit(world_id, interaction_id)

# Private gameplay text for one persistent player. Only the host sends it, and
# only to the peer currently authenticated as that player_id; other players,
# including the host HUD, never receive it.
func send_gameplay_notification(player_id: StringName, message: String) -> bool:
	if not is_server() or player_id.is_empty() or not NetworkProtocol.valid_notification(message):
		return false
	var peer_id := peer_id_for_player(player_id)
	if peer_id <= 1 or not players.has(peer_id) or not can_send_to_peer(peer_id):
		return false
	_notification_channel._receive.rpc_id(peer_id, message)
	return true

# Settlement-wide text for every session peer except the actor, who already
# receives its own command result.
func broadcast_shared_notification(message: String, exclude_player_id: StringName = &"") -> void:
	if not is_server() or not NetworkProtocol.valid_notification(message):
		return
	for peer_id in all_ready_remote_peer_ids():
		if not exclude_player_id.is_empty() and player_id_for_peer(peer_id) == exclude_player_id:
			continue
		if can_send_to_peer(peer_id):
			_notification_channel._receive.rpc_id(peer_id, message)

# Receive side of GameplayNotificationChannel's authority-only RPC (the RPC
# lives on that child node so NetworkManager's own RPC table is unchanged).
func _receive_gameplay_notification(message: String) -> void:
	if is_server() or not _session_entered or not NetworkProtocol.valid_notification(message):
		return
	GameSession.notifications.receive_remote(message)

func send_gather_state(peer_id: int, world_id: StringName, consumed_ids: Array[StringName]) -> void:
	if not can_send_to_peer(peer_id) or GameSession.get_peer_world_id(peer_id) != world_id:
		return
	var ready: PeerWorldReadyState = world_ready_peers.get(peer_id)
	if ready == null:
		return
	for interaction_id in consumed_ids:
		_receive_gather_consumed.rpc_id(peer_id, world_id, ready.revision, interaction_id)

@rpc("authority", "call_remote", "reliable")
func _receive_gather_consumed(world_id: StringName, revision: int, interaction_id: StringName) -> void:
	if not interaction_id.is_empty() and _accept_current_world_packet(world_id, revision):
		gather_consumed_received.emit(world_id, interaction_id)

@rpc("any_peer", "call_remote", "reliable")
func _request_world_gather(interaction_id: StringName) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if is_host_session_ready() and not interaction_id.is_empty() and has_peer(sender) and is_peer_world_ready(sender):
		gather_requested.emit(sender, GameSession.get_peer_world_id(sender), interaction_id)

func _broadcast_world_payload(world_id: StringName, kind: StringName, payload: Dictionary) -> void:
	if not is_host_session_ready() or world_id.is_empty():
		return
	for peer_id in ready_remote_peer_ids(world_id):
		var ready: PeerWorldReadyState = world_ready_peers.get(peer_id)
		match kind:
			&"player_arrow": _arrow_channel.receive.rpc_id(peer_id, world_id, ready.revision, payload.peer_id, payload.weapon_id, payload.origin, payload.facing, payload.heading)
			&"enemy_arrow": _receive_enemy_arrow.rpc_id(peer_id, world_id, ready.revision, payload.entity_id, payload.origin, payload.direction)
			&"enemy_spawn": _receive_enemy_spawn.rpc_id(peer_id, world_id, ready.revision, payload)
			&"enemy_despawn": _receive_enemy_despawn.rpc_id(peer_id, world_id, ready.revision, int(payload.get("entity_id", 0)))
			&"loot_spawn": _receive_loot_spawn.rpc_id(peer_id, world_id, ready.revision, payload)
			&"loot_despawn":
				_receive_loot_despawn.rpc_id(peer_id, world_id, ready.revision, payload.entity_id,
					payload.collector_peer_id, payload.collector_position)
	if GameSession.get_peer_world_id(local_peer_id()) == world_id and is_local_world_ready():
		match kind:
			&"player_arrow": player_arrow_received.emit(payload.peer_id, payload.weapon_id, payload.origin, payload.facing, payload.heading)
			&"enemy_arrow": enemy_projectile_received.emit(world_id, payload.entity_id, payload.origin, payload.direction)
			&"enemy_spawn": enemy_spawn_received.emit(world_id, payload)
			&"enemy_despawn": enemy_despawn_received.emit(world_id, int(payload.get("entity_id", 0)))
			&"loot_spawn": loot_spawn_received.emit(world_id, payload)
			&"loot_despawn":
				loot_despawn_received.emit(world_id, payload.entity_id, payload.collector_peer_id, payload.collector_position)

func _accept_current_world_packet(world_id: StringName, revision: int) -> bool:
	if is_server() or not _session_entered or not is_local_world_ready():
		return false
	var local_world := GameSession.get_local_player_world()
	return local_world != null and local_world.world_id == world_id and local_world.revision == revision

func _near_passage(actor: PlayerActor, passage: StringName) -> bool:
	if actor == null or actor.is_death_handled() or actor.hurt.is_active() or actor.dodge.is_active():
		return false
	var target := actor.get_parent().get_node_or_null(NodePath(passage)) as InteractionTarget
	return target != null and target.can_interact(actor) and target.is_in_range(actor)

func _travel_offline(passage: StringName, region_id: StringName) -> CommandResult:
	var peer := local_peer_id()
	var world := GameSession.get_local_player_world()
	var session := GameSession.adventure.active_session
	if session == null or world == null or region_id.is_empty() \
			or ExpeditionRoute.destination(world.region_id, passage) != region_id \
			or not _near_passage(authoritative_actor(peer), passage):
		return CommandResult.make(false, "Passage unavailable")
	var entry := ExpeditionRoute.arrival(world.region_id, passage)
	var previous := session.context
	var context := AdventureContext.new(region_id, previous.settlement_exit_id, entry, previous.difficulty_id, previous.game_session_id)
	context.prepared_inventory = previous.prepared_inventory
	var moved := GameSession.move_player_to_world(peer, PlayerWorldState.WorldKind.ADVENTURE,
		PlayerWorldState.adventure_world_id(region_id), region_id, entry)
	if not moved.success:
		return moved
	session.context = context
	if not SceneRouter.go_to_adventure(context):
		session.context = previous
		GameSession.move_player_to_world(peer, world.world_kind, world.world_id, world.region_id, world.entry_point_id)
		return CommandResult.make(false, "Cannot load destination map")
	return moved

func request_enter_region(exit_id: StringName, region_id: StringName) -> CommandResult:
	if not is_multiplayer_active():
		if exit_id in ExpeditionRoute.PASSAGE_MARKERS:
			return _travel_offline(exit_id, region_id)
		region_id = ExpeditionRoute.entrance(exit_id, region_id)
		var context := GameSession.request_adventure_from_exit(exit_id, region_id)
		if context == null:
			return CommandResult.make(false, GameSession.last_message)
		return CommandResult.make(true, "World transition assigned") \
				if SceneRouter.go_to_adventure(context) else CommandResult.make(false, "Cannot load adventure world")
	if is_authoritative_simulation():
		return _begin_player_world_transition(local_peer_id(), exit_id, region_id)
	if not is_session_connected() or not is_local_world_ready():
		return CommandResult.make(false, "Local world is not ready")
	var world := GameSession.get_local_player_world()
	_request_enter_region.rpc_id(1, exit_id, region_id, world.world_id, world.revision)
	return CommandResult.make(true, "World transition requested")

func request_return_to_settlement(
	result: AdventureSession.Result = AdventureSession.Result.NORMAL_ESCAPE
) -> CommandResult:
	if not is_multiplayer_active():
		# Offline return items complete through complete_return_item().
		if result == AdventureSession.Result.RETURN_ITEM_ESCAPE:
			return CommandResult.make(false, "Return items require a completed channel")
		return _finish_offline_return(result, false)
	# Multiplayer callers submit a point intent. A result is never authorization.
	if result != AdventureSession.Result.NORMAL_ESCAPE:
		return CommandResult.make(false, "Return items require a server channel")
	var actor := authoritative_actor(local_peer_id()) if is_server() else _local_presentation_actor()
	if actor != null:
		for child in actor.get_parent().get_children():
			if child is EscapePoint2D and child.is_in_range(actor):
				return request_escape_at_point(child.interaction_id)
	return CommandResult.make(false, "No nearby escape point")

## Offline return: the model transition (GameSession.finish_adventure) and the
## Settlement scene are separate results. A refused transition changes nothing,
## seed included. Once the transition has committed it stands: a scene that
## then fails to load is reported as its own failure, and the seed it paid
## stays consumed with its use recorded, as the saved data says.
func _finish_offline_return(result: AdventureSession.Result, consume_return_item: bool) -> CommandResult:
	var message := GameSession.finish_adventure(result, consume_return_item)
	if GameSession.phase != GameSession.Phase.SETTLEMENT or GameSession.adventure.active_session != null:
		return CommandResult.make(false, message)
	return CommandResult.make(true, message) if SceneRouter.go_to_settlement() \
		else CommandResult.make(false, "Returned to the Settlement, but its scene could not be loaded")

func request_escape_at_point(point_id: StringName) -> CommandResult:
	var world := GameSession.get_local_player_world()
	if not is_multiplayer_active():
		var region := ContentRegistry.get_definition(world.region_id) as RegionDefinition if world != null else null
		if region == null or point_id not in region.escape_point_ids:
			return CommandResult.make(false, "Unknown escape point")
		return request_return_to_settlement(AdventureSession.Result.NORMAL_ESCAPE)
	if is_authoritative_simulation():
		return _escape_at_point(local_peer_id(), point_id)
	if not is_local_world_ready():
		return CommandResult.make(false, "Local world is not ready")
	_request_escape_at_point.rpc_id(1, point_id, world.world_id, world.revision)
	return CommandResult.make(true, "Escape intent requested")

@rpc("any_peer", "call_remote", "reliable")
func _request_escape_at_point(point_id: StringName, world_id: StringName, revision: int) -> void:
	if not is_host_session_ready():
		return
	var sender := multiplayer.get_remote_sender_id()
	var check := _validate_intent_world(sender, world_id, revision)
	if check.success:
		check = _escape_at_point(sender, point_id)
	if not check.success:
		_send_world_transition_failure(sender, check.message)

func _validate_intent_world(peer_id: int, world_id: StringName, revision: int) -> CommandResult:
	var world := GameSession.get_peer_world(peer_id)
	return CommandResult.make(world != null and world.world_id == world_id and world.revision == revision,
		"Stale or wrong-world intent")

func server_world_runtime(world_id: StringName) -> ServerWorldRuntime:
	var root := get_tree().get_first_node_in_group(&"server_world_root") as ServerWorldRoot
	return root.runtime(world_id) if root != null else null

func authoritative_actor(peer_id: int) -> PlayerActor:
	var world_id := GameSession.get_peer_world_id(peer_id)
	if is_multiplayer_active():
		var runtime := server_world_runtime(world_id)
		return runtime.player_manager().get_actor(peer_id) if runtime != null and runtime.player_manager() != null else null
	for actor in get_tree().get_nodes_in_group(&"authoritative_player"):
		if actor is PlayerActor and actor.peer_id == peer_id and actor.is_simulation_authority():
			return actor
	return null

func _local_presentation_actor() -> PlayerActor:
	for actor in get_tree().get_nodes_in_group(&"local_player"):
		if actor is PlayerActor:
			return actor
	return null

func _escape_at_point(peer_id: int, point_id: StringName) -> CommandResult:
	return _return_player_to_settlement(peer_id, AdventureSession.Result.NORMAL_ESCAPE, point_id)

func _validate_escape_point(peer_id: int, point_id: StringName) -> CommandResult:
	if not GameSession.is_peer_in_adventure(peer_id):
		return CommandResult.make(false, "Escape requires an Adventure world")
	var runtime := server_world_runtime(GameSession.get_peer_world_id(peer_id))
	var actor := authoritative_actor(peer_id)
	var definition := ContentRegistry.get_definition(GameSession.get_peer_world(peer_id).region_id) as RegionDefinition
	if runtime == null or actor == null or definition == null:
		return CommandResult.make(false, "Escape world is unavailable")
	# Internal compatibility callers may ask for the nearby authored point.
	if point_id.is_empty():
		for child in runtime.runtime_scene.get_children():
			if child is EscapePoint2D and child.is_in_range(actor) and child.can_interact(actor):
				point_id = child.interaction_id
				break
	var target := runtime.interaction_target(point_id) as EscapePoint2D
	if not definition.escape_point_ids.has(point_id) or target == null \
			or not target.can_interact(actor) or not target.is_in_range(actor):
		return CommandResult.make(false, "Escape point unavailable or outside interaction range")
	return CommandResult.make(true)

@rpc("any_peer", "call_remote", "reliable")
func _request_enter_region(exit_id: StringName, region_id: StringName, world_id: StringName = &"", revision: int = -1) -> void:
	if not is_host_session_ready():
		return
	var sender := multiplayer.get_remote_sender_id()
	var result := _validate_intent_world(sender, world_id, revision)
	if result.success:
		result = _begin_player_world_transition(sender, exit_id, region_id)
	if not result.success:
		_send_world_transition_failure(sender, result.message)

@rpc("any_peer", "call_remote", "reliable")
func _request_return_to_settlement(result_value: int) -> void:
	if not is_host_session_ready():
		return
	var sender := multiplayer.get_remote_sender_id()
	# Kept as a rejecting endpoint so a forged legacy result cannot bypass intent checks.
	_send_world_transition_failure(sender, "Client-selected adventure results are not accepted")

## Local call only. Never interpret a client's exit, region or point as a debug request.
func debug_travel_host(destination: StringName) -> bool:
	if not is_host_session_ready() or not GameSession.debug_map_warp or not GameSession.can_replace_gameplay_state():
		return false
	var peer := local_peer_id()
	if not _validate_authoritative_world_interaction(peer).success:
		return false
	if destination == PlayerWorldState.SETTLEMENT_WORLD_ID:
		return GameSession.is_peer_in_adventure(peer) and _commit_settlement_return(peer, AdventureSession.Result.NORMAL_ESCAPE).success
	var region := ContentRegistry.get_definition(destination) as RegionDefinition
	if region == null or region.entry_point_ids.is_empty() or GameSession.get_peer_world(peer).region_id == destination:
		return false
	return _commit_region_entry(peer, &"", destination, region.entry_point_ids[0], false, true).success

func _begin_player_world_transition(
	peer_id: int,
	exit_id: StringName,
	region_id: StringName
) -> CommandResult:
	var interaction_check := _validate_authoritative_world_interaction(peer_id)
	if not interaction_check.success:
		return interaction_check
	if _pending_world_transitions.has(peer_id):
		return CommandResult.make(false, "A world transition is already pending")
	var actor := authoritative_actor(peer_id)
	var entry_id: StringName
	var passage := exit_id in ExpeditionRoute.PASSAGE_MARKERS
	if passage:
		var world := GameSession.get_peer_world(peer_id)
		if region_id.is_empty() or ExpeditionRoute.destination(world.region_id, exit_id) != region_id \
				or GameSession.adventure_session_for_peer(peer_id) == null or not _near_passage(actor, exit_id):
			return CommandResult.make(false, "Passage unavailable")
		entry_id = ExpeditionRoute.arrival(world.region_id, exit_id)
	else:
		var exit := ContentRegistry.get_definition(exit_id) as SettlementExitDefinition
		region_id = ExpeditionRoute.entrance(exit_id, region_id)
		var check := GameSession.can_peer_use_exit(peer_id, exit_id, region_id)
		if not check.success or exit == null:
			return check if not check.success else CommandResult.make(false, "Unknown world destination")
		var source_runtime := server_world_runtime(PlayerWorldState.SETTLEMENT_WORLD_ID)
		var target := source_runtime.interaction_target(exit_id) if source_runtime != null else null
		if target == null or actor == null or not target.can_interact(actor) or not target.is_in_range(actor):
			return CommandResult.make(false, "Settlement exit unavailable or outside interaction range")
		entry_id = exit.entry_point_id
	return _commit_region_entry(peer_id, exit_id, region_id, entry_id, passage)

func _commit_region_entry(peer_id: int, exit_id: StringName, region_id: StringName,
		entry_id: StringName, passage: bool, debug_host := false) -> CommandResult:
	var actor := authoritative_actor(peer_id)
	if actor == null or (debug_host and peer_id != local_peer_id()):
		return CommandResult.make(false, "Invalid transition owner")
	var destination_world := PlayerWorldState.adventure_world_id(region_id)
	var root := get_tree().get_first_node_in_group(&"server_world_root") as ServerWorldRoot
	var destination := root.preflight(PlayerWorldState.adventure(player_id_for_peer(peer_id), region_id, entry_id,
		GameSession.get_peer_world(peer_id).revision + 1)) if root != null else null
	if destination == null:
		return CommandResult.make(false, "Destination server runtime unavailable")
	var spawn := destination.player_manager().transition_spawn(peer_id, entry_id)
	if not spawn.error_message.is_empty():
		root.release_preflight(destination_world)
		return CommandResult.make(false, spawn.error_message)
	var old_world := GameSession.get_peer_world_id(peer_id)
	var previous_spawn: PlayerSpawnAssignment = _spawn_assignments.get(peer_id)
	if not register_authoritative_spawn_assignment(peer_id, spawn):
		root.release_preflight(destination_world)
		return CommandResult.make(false, "Cannot prepare the destination spawn")
	var moved: CommandResult
	if debug_host:
		moved = GameSession.debug_move_host(region_id, entry_id)
	elif passage:
		moved = GameSession.move_player_to_world(peer_id, PlayerWorldState.WorldKind.ADVENTURE,
				destination_world, region_id, entry_id)
	else:
		moved = GameSession.begin_player_adventure(peer_id, exit_id, region_id)
	if not moved.success:
		_restore_spawn_assignment(peer_id, previous_spawn)
		root.release_preflight(destination_world)
		return moved
	root.release_preflight(destination_world)
	actor.cancel_return_channel_for_combat()
	_place_player_in_loaded_host_world(peer_id, spawn)
	return _dispatch_world_assignment(peer_id, old_world)

func _return_player_to_settlement(peer_id: int, result: AdventureSession.Result, point_id: StringName = &"", channel_actor: PlayerActor = null) -> CommandResult:
	if not GameSession.can_replace_gameplay_state():
		return CommandResult.make(false, "An expedition return or gameplay event is already committing")
	var interaction_check := _validate_authoritative_world_interaction(peer_id)
	if not interaction_check.success:
		return interaction_check
	if _pending_world_transitions.has(peer_id):
		return CommandResult.make(false, "A world transition is already pending")
	if result == AdventureSession.Result.NORMAL_ESCAPE:
		var escape_check := _validate_escape_point(peer_id, point_id)
		if not escape_check.success:
			return escape_check
	elif result == AdventureSession.Result.RETURN_ITEM_ESCAPE:
		var item_check := _validate_return_item(peer_id, false)
		if not item_check.success:
			return item_check
		var actor := authoritative_actor(peer_id)
		if channel_actor == null or channel_actor != actor or not actor.is_return_channel_complete():
			return CommandResult.make(false, "Return requires a completed authoritative channel")
	else:
		return CommandResult.make(false, "Invalid escape method")
	return _commit_settlement_return(peer_id, result)

func _commit_settlement_return(peer_id: int, result: AdventureSession.Result) -> CommandResult:
	var actor := authoritative_actor(peer_id)
	var root := get_tree().get_first_node_in_group(&"server_world_root") as ServerWorldRoot
	var destination := root.preflight(PlayerWorldState.settlement(player_id_for_peer(peer_id),
		GameSession.get_peer_world(peer_id).revision + 1)) if root != null else null
	if destination == null:
		return CommandResult.make(false, "Settlement server runtime unavailable")
	var spawn := destination.player_manager().transition_spawn(peer_id)
	if not spawn.error_message.is_empty():
		root.release_preflight(&"settlement")
		return CommandResult.make(false, spawn.error_message)
	var old_world := GameSession.get_peer_world_id(peer_id)
	var previous_spawn: PlayerSpawnAssignment = _spawn_assignments.get(peer_id)
	if not register_authoritative_spawn_assignment(peer_id, spawn):
		root.release_preflight(&"settlement")
		return CommandResult.make(false, "Cannot prepare the Settlement spawn")
	var finished := GameSession.finish_player_adventure(peer_id, result, result == AdventureSession.Result.RETURN_ITEM_ESCAPE, spawn.position)
	if not finished.success:
		_restore_spawn_assignment(peer_id, previous_spawn)
		root.release_preflight(&"settlement")
		return finished
	root.release_preflight(&"settlement")
	actor.cancel_return_channel_for_combat()
	_place_player_in_loaded_host_world(peer_id, spawn)
	return _dispatch_world_assignment(peer_id, old_world)

func request_use_return_item() -> CommandResult:
	if is_authoritative_simulation():
		return _start_return_item(local_peer_id())
	if not is_local_world_ready():
		return CommandResult.make(false, "Local world is not ready")
	var world := GameSession.get_local_player_world()
	_request_use_return_item.rpc_id(1, world.world_id, world.revision)
	return CommandResult.make(true, "Return item intent requested")

func request_recover_death_drop(drop_id: String) -> CommandResult:
	if is_authoritative_simulation():
		return _recover_death_drop(local_peer_id(), drop_id)
	if not is_local_world_ready():
		return CommandResult.make(false, "Local world is not ready")
	var world := GameSession.get_local_player_world()
	_request_recover_death_drop.rpc_id(1, drop_id, world.world_id, world.revision)
	return CommandResult.make(true, "Death drop recovery requested")

@rpc("any_peer", "call_remote", "reliable")
func _request_recover_death_drop(drop_id: String, world_id: StringName, revision: int) -> void:
	if not is_host_session_ready():
		return
	var sender := multiplayer.get_remote_sender_id()
	var check := _validate_intent_world(sender, world_id, revision)
	if check.success:
		check = _recover_death_drop(sender, drop_id)
	if not check.success:
		_send_world_transition_failure(sender, check.message)

func _recover_death_drop(peer_id: int, drop_id: String) -> CommandResult:
	var check := _validate_authoritative_world_interaction(peer_id) if is_multiplayer_active() else CommandResult.make(is_authoritative_simulation())
	if not check.success:
		return check
	var session := GameSession.adventure_session_for_peer(peer_id) if is_multiplayer_active() else GameSession.adventure.active_session
	var actor := authoritative_actor(peer_id)
	if session == null or actor == null or actor.hurt.is_active() or actor.dodge.is_active() or actor.is_death_handled():
		return CommandResult.make(false, "Death drop world unavailable")
	var manager := actor.get_parent().get_node_or_null("DeathDropManager") as DeathDropManager
	var target := manager.target(drop_id) if manager != null else null
	if target == null or not target.can_interact(actor) or not target.is_in_range(actor):
		return CommandResult.make(false, "Death drop unavailable or outside interaction range")
	for record in GameSession.adventure.death_drops:
		if record.id != drop_id or record.recovered or record.region_id != GameSession.get_peer_world(peer_id).region_id:
			continue
		if not record.owner_player_id.is_empty() and record.owner_player_id != GameSession.get_player_id(peer_id):
			return CommandResult.make(false, "Death drop belongs to another player")
		var result := GameSession.adventure.recover_drop(drop_id, peer_id, GameSession.get_player_id(peer_id))
		manager.update_record(record)
		return result
	return CommandResult.make(false, "Death drop unavailable")

func broadcast_death_drop_state(world_id: StringName, payload: Dictionary) -> void:
	if not is_host_session_ready():
		return
	for peer_id in ready_remote_peer_ids(world_id):
		if can_send_to_peer(peer_id):
			send_death_drop_state(peer_id, world_id, payload)
	if GameSession.get_peer_world_id(local_peer_id()) == world_id and is_local_world_ready():
		death_drop_state_received.emit(world_id, payload)

func send_death_drop_state(peer_id: int, world_id: StringName, payload: Dictionary) -> void:
	var ready: PeerWorldReadyState = world_ready_peers.get(peer_id)
	if ready == null or GameSession.get_peer_world_id(peer_id) != world_id:
		return
	if peer_id == local_peer_id():
		death_drop_state_received.emit(world_id, payload)
	elif can_send_to_peer(peer_id):
		_receive_death_drop_state.rpc_id(peer_id, world_id, ready.revision, payload)

@rpc("authority", "call_remote", "reliable")
func _receive_death_drop_state(world_id: StringName, revision: int, payload: Dictionary) -> void:
	if _accept_current_world_packet(world_id, revision):
		death_drop_state_received.emit(world_id, payload)

@rpc("any_peer", "call_remote", "reliable")
func _request_use_return_item(world_id: StringName, revision: int) -> void:
	if not is_host_session_ready():
		return
	var sender := multiplayer.get_remote_sender_id()
	var check := _validate_intent_world(sender, world_id, revision)
	if check.success:
		check = _start_return_item(sender)
	if not check.success:
		_send_world_transition_failure(sender, check.message)

func _validate_return_item(peer_id: int, starting: bool = true) -> CommandResult:
	var check := _validate_authoritative_world_interaction(peer_id) if is_multiplayer_active() else CommandResult.make(is_authoritative_simulation())
	if not check.success:
		return check
	var actor := authoritative_actor(peer_id)
	var world := GameSession.get_peer_world(peer_id)
	var region := ContentRegistry.get_definition(world.region_id) as RegionDefinition if world != null else null
	if actor == null or actor.is_death_handled() or actor.hurt.is_active() or actor.dodge.is_active() \
			or actor.movement.mode == MovementComponent.Mode.CLIMB \
			or world == null or world.world_kind != PlayerWorldState.WorldKind.ADVENTURE \
			or region == null or not region.allow_return_item:
		return CommandResult.make(false, "Return item unavailable in this state or world")
	if GameSession.get_player(peer_id).inventory.count(&"return_seed") < 1:
		return CommandResult.make(false, "No return_seed available")
	if starting and actor.return_channel > 0.0:
		return CommandResult.make(false, "Return channel already active")
	return CommandResult.make(true)

func _start_return_item(peer_id: int) -> CommandResult:
	var check := _validate_return_item(peer_id)
	if not check.success:
		return check
	return CommandResult.make(authoritative_actor(peer_id).begin_return_channel(), "Server return channel started")

func complete_return_item(actor: PlayerActor) -> CommandResult:
	if actor == null or not actor.is_return_channel_complete():
		return CommandResult.make(false, "Server return channel incomplete")
	if not is_multiplayer_active():
		var check := _validate_return_item(actor.peer_id, false)
		if not check.success:
			return check
		# The seed is consumed inside the same transaction as the return and its
		# facts (GameSession.finish_adventure), never ahead of it.
		return _finish_offline_return(AdventureSession.Result.RETURN_ITEM_ESCAPE, true)
	return _return_player_to_settlement(actor.peer_id, AdventureSession.Result.RETURN_ITEM_ESCAPE, &"", actor)

func publish_return_channel(actor: PlayerActor, active: bool, progress: float) -> void:
	if actor == null or not actor.is_simulation_authority() or not is_multiplayer_active():
		return
	var world := GameSession.get_peer_world(actor.peer_id)
	if world == null or world.world_id != actor.world_id:
		return
	if actor.peer_id == local_peer_id():
		return_channel_received.emit(active, progress)
	elif can_send_to_peer(actor.peer_id):
		_receive_return_channel.rpc_id(actor.peer_id, world.world_id, world.revision, active, progress)

@rpc("authority", "call_remote", "reliable")
func _receive_return_channel(world_id: StringName, revision: int, active: bool, progress: float) -> void:
	if _accept_current_world_packet(world_id, revision) and is_finite(progress) and progress >= 0.0 and progress <= 1.0:
		return_channel_received.emit(active, progress)

## Final server-authoritative guard for gameplay-mutating world interactions.
## A remote presentation actor does not replicate HURT or DODGE and is never
## consulted; the actor must belong to this peer's current authoritative world
## simulation.
func _validate_authoritative_world_interaction(peer_id: int) -> CommandResult:
	if not is_authoritative_simulation() or not players.has(peer_id) \
			or not GameSession.has_player(peer_id) or not is_peer_world_ready(peer_id):
		return CommandResult.make(false, "Player world is not ready for transition")
	if player_id_for_peer(peer_id) != GameSession.get_player_id(peer_id) or _pending_world_transitions.has(peer_id):
		return CommandResult.make(false, "Invalid attachment or pending transition")
	var runtime := GameSession.get_player_runtime(peer_id)
	if runtime == null or runtime.life_phase != PlayerRuntimeState.LifePhase.ALIVE:
		return CommandResult.make(false, "Only a living player can change worlds")
	var world_id := GameSession.get_peer_world_id(peer_id)
	var actor: PlayerActor
	for candidate in get_tree().get_nodes_in_group(&"authoritative_player"):
		if candidate is PlayerActor and candidate.peer_id == peer_id \
				and candidate.world_id == world_id and candidate.is_simulation_authority():
			actor = candidate
			break
	if actor == null or actor.is_death_handled():
		return CommandResult.make(false, "Authoritative player actor is unavailable")
	if actor.hurt.is_active():
		return CommandResult.make(false, "Cannot change worlds while hurt")
	if actor.dodge.is_active():
		return CommandResult.make(false, "Cannot change worlds while dodging")
	return CommandResult.make(true, "Player may change worlds")

func _restore_spawn_assignment(peer_id: int, previous: PlayerSpawnAssignment) -> void:
	if previous == null:
		_spawn_assignments.erase(peer_id)
	else:
		_spawn_assignments[peer_id] = previous

func _dispatch_world_assignment(peer_id: int, old_world_id: StringName) -> CommandResult:
	var assignment := world_assignment_for_peer(peer_id)
	if not assignment.error_message.is_empty():
		return CommandResult.make(false, assignment.error_message)
	_pending_world_transitions[peer_id] = assignment
	world_ready_peers.erase(peer_id)
	_replication_ready_after_msec.erase(peer_id)
	_apply_world_roster_remove(peer_id, assignment)
	for ready_peer_id in ready_remote_peer_ids(old_world_id):
		if ready_peer_id != peer_id and can_send_to_peer(ready_peer_id):
			_receive_world_roster_remove.rpc_id(ready_peer_id, peer_id, assignment.to_payload())
	# Destination peers can instantiate the committed actor while the owner is
	# loading. Scene-bound follow-up RPCs then cannot outrun roster creation.
	_broadcast_world_arrival(peer_id)
	if peer_id == local_peer_id():
		local_world_assignment_received.emit(assignment)
	elif can_send_to_peer(peer_id):
		var spawn: PlayerSpawnAssignment = _spawn_assignments.get(peer_id)
		_receive_spawn_assignment.rpc_id(peer_id, spawn.to_payload())
		_receive_world_assignment.rpc_id(peer_id, assignment.to_payload())
	return CommandResult.make(true, "World transition assigned")

func request_local_world_roster() -> void:
	var local_world := GameSession.get_local_player_world()
	if is_server():
		if local_world == null:
			return
		for peer_id in GameSession.peer_ids_in_world(local_world.world_id):
			apply_local_world_roster_player(peer_id)
		local_world_roster_complete.emit(local_world.world_id, local_world.revision)
	elif is_session_connected() and multiplayer.get_unique_id() != 1:
		_request_world_roster.rpc_id(1)

## The Host consumes the same validated roster as RPC recipients, without a
## loopback ENet RPC or letting a presentation spawner invent an assignment.
func apply_local_world_roster_player(peer_id: int) -> bool:
	if not is_host_session_ready():
		return false
	var spawn := _roster_spawn_assignment(peer_id)
	return spawn != null and _apply_world_roster_player(peer_id, world_assignment_for_peer(peer_id), spawn.position)

func _roster_spawn_assignment(peer_id: int) -> PlayerSpawnAssignment:
	var spawn: PlayerSpawnAssignment = _spawn_assignments.get(peer_id)
	if spawn == null or not spawn.error_message.is_empty() or not spawn.position.is_finite() \
			or spawn.session_id != GameSession.session_id or not GameSession.has_player(peer_id) \
			or spawn.player_id != GameSession.get_player_id(peer_id) or spawn.player_id != player_id_for_peer(peer_id):
		return null
	return spawn

func _valid_roster_world(peer_id: int, assignment: PlayerWorldAssignment) -> bool:
	return assignment != null and assignment.error_message.is_empty() and assignment.to_world_state().is_valid() \
		and assignment.session_id == GameSession.session_id and GameSession.has_player(peer_id) \
		and assignment.player_id == GameSession.get_player_id(peer_id) and assignment.player_id == player_id_for_peer(peer_id)

func _apply_roster_world(peer_id: int, assignment: PlayerWorldAssignment) -> bool:
	if not _valid_roster_world(peer_id, assignment):
		return false
	if not is_server() and peer_id != local_peer_id() and not GameSession.apply_remote_player_world_mirror(assignment):
		return false
	var current := GameSession.get_peer_world(peer_id)
	return current != null and current.world_id == assignment.world_id and current.revision == assignment.revision

func _apply_world_roster_player(peer_id: int, assignment: PlayerWorldAssignment, position: Vector2) -> bool:
	var local_world := GameSession.get_local_player_world()
	if local_world == null or not position.is_finite() or not _valid_roster_world(peer_id, assignment) \
			or assignment.world_id != local_world.world_id or not _apply_roster_world(peer_id, assignment):
		return false
	world_roster_player_received.emit(peer_id, assignment, position)
	return true

func _apply_world_roster_remove(peer_id: int, assignment: PlayerWorldAssignment) -> bool:
	var local_world := GameSession.get_local_player_world()
	if local_world == null or peer_id == local_peer_id() or not _apply_roster_world(peer_id, assignment) \
			or assignment.world_id == local_world.world_id:
		return false
	world_roster_player_removed.emit(peer_id)
	return true

func confirm_local_world_ready() -> void:
	var local_world := GameSession.get_local_player_world()
	if local_world == null:
		return
	if is_server():
		mark_peer_world_ready(local_peer_id())
	elif is_session_connected():
		world_ready_peers[local_peer_id()] = PeerWorldReadyState.new(local_world.world_id, local_world.revision)
		_confirm_world_ready.rpc_id(1, local_world.world_id, local_world.revision)

@rpc("any_peer", "call_remote", "reliable")
func _request_world_roster() -> void:
	if not is_host_session_ready():
		return
	var sender := multiplayer.get_remote_sender_id()
	var sender_world := GameSession.get_peer_world(sender)
	var pending: PlayerWorldAssignment = _pending_world_transitions.get(sender)
	if sender_world == null or pending == null or pending.world_id != sender_world.world_id \
			or pending.revision != sender_world.revision:
		return
	for peer_id in GameSession.peer_ids_in_world(sender_world.world_id):
		var spawn := _roster_spawn_assignment(peer_id)
		var assignment := world_assignment_for_peer(peer_id)
		if spawn != null and spawn.position.is_finite() and assignment.error_message.is_empty():
			_receive_world_roster_player.rpc_id(sender, peer_id, assignment.to_payload(), [spawn.position.x, spawn.position.y])
	_receive_world_roster_complete.rpc_id(sender, sender_world.world_id, sender_world.revision)

@rpc("authority", "call_remote", "reliable")
func _receive_world_roster_player(peer_id: int, world_payload: Dictionary, coordinates: Array) -> void:
	if is_server() or coordinates.size() != 2 \
			or not coordinates[0] is float and not coordinates[0] is int \
			or not coordinates[1] is float and not coordinates[1] is int:
		return
	var position := Vector2(float(coordinates[0]), float(coordinates[1]))
	var assignment := PlayerWorldAssignment.from_payload(world_payload, GameSession.session_id)
	_apply_world_roster_player(peer_id, assignment, position)

@rpc("authority", "call_remote", "reliable")
func _receive_world_roster_remove(peer_id: int, world_payload: Dictionary) -> void:
	if is_server():
		return
	var assignment := PlayerWorldAssignment.from_payload(world_payload, GameSession.session_id)
	_apply_world_roster_remove(peer_id, assignment)

@rpc("authority", "call_remote", "reliable")
func _receive_world_roster_complete(world_id: StringName, revision: int) -> void:
	if is_server():
		return
	var local_world := GameSession.get_local_player_world()
	if local_world != null and local_world.world_id == world_id and local_world.revision == revision:
		local_world_roster_complete.emit(world_id, revision)

@rpc("any_peer", "call_remote", "reliable")
func _confirm_world_ready(world_id: StringName, revision: int) -> void:
	if not is_host_session_ready():
		return
	var sender := multiplayer.get_remote_sender_id()
	var world := GameSession.get_peer_world(sender)
	if world != null and world.world_id == world_id and world.revision == revision \
			and _pending_world_transitions.has(sender):
		mark_peer_world_ready(sender)

func _broadcast_world_arrival(peer_id: int) -> void:
	var world := GameSession.get_peer_world(peer_id)
	var spawn := _roster_spawn_assignment(peer_id)
	var assignment := world_assignment_for_peer(peer_id)
	if world == null or spawn == null or not spawn.position.is_finite() or not assignment.error_message.is_empty():
		return
	apply_local_world_roster_player(peer_id)
	for ready_peer_id in ready_remote_peer_ids(world.world_id):
		if ready_peer_id != peer_id and can_send_to_peer(ready_peer_id):
			_receive_world_roster_player.rpc_id(
				ready_peer_id, peer_id, assignment.to_payload(), [spawn.position.x, spawn.position.y]
			)

func _send_world_transition_failure(peer_id: int, message: String) -> void:
	if can_send_to_peer(peer_id):
		_receive_world_transition_failure.rpc_id(peer_id, message)

@rpc("authority", "call_remote", "reliable")
func _receive_world_transition_failure(message: String) -> void:
	if not is_server():
		world_transition_failed.emit(message.left(256))

func _configured_world_spawn(scene_path: String, entry_point_id: StringName, slot_index: int) -> Vector2:
	var packed := ResourceLoader.load(scene_path) as PackedScene if ResourceLoader.exists(scene_path) else null
	if packed == null:
		return Vector2.INF
	var scene := packed.instantiate()
	var result := Vector2.INF
	var spawn_points: Array[PlayerSpawnPoint] = []
	for child in scene.get_children():
		if child is PlayerSpawnPoint:
			spawn_points.append(child)
	spawn_points.sort_custom(func(a: PlayerSpawnPoint, b: PlayerSpawnPoint) -> bool: return a.spawn_index < b.spawn_index)
	# The first arrival uses the authored entry marker. Additional arrivals use
	# deterministic world-local slots so two peers never enter on one collider.
	if slot_index > 0 and not spawn_points.is_empty():
		result = spawn_points[slot_index % spawn_points.size()].position
	elif not entry_point_id.is_empty():
		var region_points: Array[RegionPoint] = []
		RegionPoint.collect(scene, region_points)
		for point in region_points:
			if point.kind == RegionPoint.Kind.ENTRY and point.point_id == entry_point_id:
				result = point.position
				break
	if not result.is_finite():
		if not spawn_points.is_empty():
			result = spawn_points[slot_index % spawn_points.size()].position
	scene.free()
	return result

func _make_spawn_assignment_for_current_world(peer_id: int, returning: bool) -> PlayerSpawnAssignment:
	var world := GameSession.get_peer_world(peer_id)
	var player_state := GameSession.get_player(peer_id)
	if world == null or player_state == null:
		return null
	var position := Vector2.INF
	var kind := PlayerSpawnAssignment.SpawnKind.FRESH_SLOT
	var world_peers := GameSession.peer_ids_in_world(world.world_id)
	var slot_index := maxi(0, world_peers.find(peer_id))
	if world.world_kind == PlayerWorldState.WorldKind.SETTLEMENT:
		if returning and player_state.last_safe_position.is_finite():
			position = player_state.last_safe_position
			kind = PlayerSpawnAssignment.SpawnKind.RETURNING_SAFE_POSITION
		else:
			position = _configured_world_spawn(SceneRouter.SETTLEMENT_SCENE, &"", slot_index)
	elif world.world_kind == PlayerWorldState.WorldKind.ADVENTURE:
		var region := ContentRegistry.get_definition(world.region_id) as RegionDefinition
		if region != null:
			position = _configured_world_spawn(region.scene_path, world.entry_point_id, slot_index)
	return PlayerSpawnAssignment.create(GameSession.session_id, world.player_id, kind, position)

func _place_player_in_loaded_host_world(peer_id: int, assignment: PlayerSpawnAssignment) -> void:
	var world_id := GameSession.get_peer_world_id(peer_id)
	for node in get_tree().get_nodes_in_group(&"player_spawn_manager"):
		var manager := node as PlayerSpawnManager
		if manager != null and manager.authoritative_runtime and manager.world_id == world_id:
			manager.apply_authoritative_world_arrival(peer_id, assignment)
			return

# Read-only lifecycle audit used by integration probes and debug diagnostics.
# Detached canonical players intentionally have no entry in these runtime maps.
func validate_runtime_invariants() -> PackedStringArray:
	var errors := PackedStringArray()
	for peer_id in players:
		var player_id := player_id_for_peer(peer_id)
		if player_id.is_empty():
			errors.append("active peer %d has no player identity" % peer_id)
		elif player_to_peer.get(player_id, 0) != peer_id:
			errors.append("active peer %d has an asymmetric reverse identity mapping" % peer_id)
		if not GameSession.has_player(peer_id):
			errors.append("active peer %d has no GameSession attachment" % peer_id)
		elif GameSession.get_player_id(peer_id) != player_id:
			errors.append("active peer %d differs from its GameSession identity" % peer_id)
	for peer_id in peer_to_player:
		if not players.has(peer_id):
			errors.append("identity mapping references inactive peer %d" % peer_id)
	for player_id in player_to_peer:
		var peer_id: int = player_to_peer[player_id]
		if peer_to_player.get(peer_id, &"") != player_id:
			errors.append("player identity %s has an asymmetric peer mapping" % player_id)
	for peer_id in world_ready_peers:
		if not players.has(peer_id):
			errors.append("world-ready cache references inactive peer %d" % peer_id)
		elif not is_peer_world_ready(peer_id):
			errors.append("world-ready cache differs from peer %d assignment" % peer_id)
	for peer_id in _spawn_assignments:
		var assignment: PlayerSpawnAssignment = _spawn_assignments[peer_id]
		if not players.has(peer_id) or assignment == null \
				or assignment.player_id != player_id_for_peer(peer_id) \
				or assignment.session_id != GameSession.session_id:
			errors.append("spawn assignment cache is stale for peer %d" % peer_id)
	return errors

func _on_transport_peer_connected(peer_id: int) -> void:
	_keep_unreliable_delivery(peer_id)
	if is_server():
		print("[NET] Transport connected peer %d; awaiting protocol handshake" % peer_id)

## ENet answers a late acknowledgement by dropping unreliable packets, down to 1
## of 32, and recovers over many seconds. Here a late answer means the peer was
## loading a world, not a congested link: afterwards it saw everyone else move
## about once a second. Traffic is a few small packets per tick for at most four
## players, so the share never decreases. ENet sends this setting to the other
## end as well, which covers both directions and older v21 peers.
func _keep_unreliable_delivery(peer_id: int) -> void:
	# A client also hears about the other clients, but only links to the host.
	if _peer == null or not is_server() and peer_id != 1:
		return
	var link := _peer.get_peer(peer_id)
	if link != null:
		link.throttle_configure(int(link.get_statistic(ENetPacketPeer.PEER_PACKET_THROTTLE_INTERVAL)),
			int(link.get_statistic(ENetPacketPeer.PEER_PACKET_THROTTLE_ACCELERATION)), 0)

func _on_transport_peer_disconnected(peer_id: int) -> void:
	# Clear quarantine even when a late disconnect signal arrives after the
	# transport state has already moved offline.
	_rejected_handshake_peers.erase(peer_id)
	if not is_server():
		return
	var was_active := players.has(peer_id) or peer_to_player.has(peer_id) or GameSession.has_player(peer_id)
	if GameSession.has_player(peer_id):
		GameSession.detach_player(peer_id)
	players.erase(peer_id)
	world_ready_peers.erase(peer_id)
	_replication_ready_after_msec.erase(peer_id)
	_spawn_assignments.erase(peer_id)
	_pending_world_transitions.erase(peer_id)
	_returning_peers.erase(peer_id)
	_remove_identity(peer_id)
	if was_active:
		for remaining_peer_id in multiplayer.get_peers():
			if can_send_to_peer(remaining_peer_id):
				_client_remove_peer.rpc_id(remaining_peer_id, peer_id)
		print("[NET] Disconnected peer %d" % peer_id)
		peer_left.emit(peer_id)

func _on_connected_to_server() -> void:
	if state != ConnectionState.CONNECTING:
		return
	state = ConnectionState.CONNECTED
	_local_peer_id = multiplayer.get_unique_id()
	print("[NET] Joined server; validating protocol")
	connected_to_server.emit()
	if not has_valid_local_profile():
		last_error = "Persistent local player profile is unavailable"
		_finish_network_session(END_REASON_CONNECTION_FAILED)
		connection_failed.emit()
		return
	_request_handshake.rpc_id(1, NETWORK_PROTOCOL_VERSION, local_profile_player_id(), local_profile_display_name())

func _on_connection_failed() -> void:
	if state != ConnectionState.CONNECTING \
			or _peer != null and _peer.get_connection_status() != MultiplayerPeer.CONNECTION_DISCONNECTED:
		return
	last_error = "Connection failed"
	_finish_network_session(END_REASON_CONNECTION_FAILED)
	print("[NET] Connection failed")
	connection_failed.emit()

func _on_server_disconnected() -> void:
	if state != ConnectionState.CONNECTED \
			or _peer != null and _peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		return
	last_error = "Server disconnected"
	_finish_network_session(END_REASON_SERVER_DISCONNECTED)
	print("[NET] Server disconnected")
	server_disconnected.emit()

func _finish_network_session(reason: String) -> void:
	var notify_session_end := _session_entered
	_reset_transport()
	if notify_session_end:
		multiplayer_session_ended.emit(reason)

func _reset_transport() -> void:
	var previous_local_peer_id := local_peer_id()
	_reset_transport_only()
	GameSession.reset_to_offline_local_player(previous_local_peer_id)

func _reset_transport_only() -> void:
	# Invalidate every delayed callback from the transport being closed before
	# replacing its MultiplayerPeer. This is a lifecycle token, not a packet or
	# gameplay revision.
	_transport_generation += 1
	if _peer != null:
		_peer.close()
	_peer = null
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	state = ConnectionState.OFFLINE
	_local_peer_id = 1
	_session_entered = false
	_received_session_snapshot = false
	_received_private_player_state = false
	_received_spawn_assignment = false
	_received_world_assignment = false
	_accepting_handshakes = false
	_pending_host_port = 0
	players.clear()
	peer_to_player.clear()
	player_to_peer.clear()
	world_ready_peers.clear()
	_replication_ready_after_msec.clear()
	_returning_peers.clear()
	_spawn_assignments.clear()
	_pending_world_transitions.clear()
	_rejected_handshake_peers.clear()

func _open_host_transport(port: int, max_players: int) -> Error:
	_accepting_handshakes = false
	if OS.is_debug_build() and _host_transport_error_for_test != OK:
		var injected_error := _host_transport_error_for_test
		_host_transport_error_for_test = OK
		last_error = "Cannot host on port %d: %s" % [port, error_string(injected_error)]
		return injected_error
	_peer = ENetMultiplayerPeer.new()
	var result := _peer.create_server(port, max_players - 1)
	if result != OK:
		last_error = "Cannot host on port %d: %s" % [port, error_string(result)]
		_peer = null
		return result
	multiplayer.multiplayer_peer = _peer
	state = ConnectionState.HOSTING_RESTORING
	_local_peer_id = 1
	_session_entered = false
	_pending_host_port = port
	return OK

func _finalize_host_session(require_restored_session: bool) -> Error:
	if state != ConnectionState.HOSTING_RESTORING or _peer == null or not multiplayer.is_server():
		last_error = "Host transport is not awaiting session finalization"
		return ERR_UNCONFIGURED
	var host_player_id := local_profile_player_id()
	if GameSession.get_local_player() == null or GameSession.get_local_player_id() != host_player_id:
		last_error = "Cannot attach the host local player profile"
		return ERR_INVALID_DATA
	if require_restored_session and (GameSession.phase != GameSession.Phase.SETTLEMENT \
			or GameSession.session_id.is_empty() or GameSession.players.size() != 1):
		last_error = "Restored host session is not ready"
		return ERR_INVALID_DATA
	if not players.is_empty() or not peer_to_player.is_empty() or not player_to_peer.is_empty() \
			or not world_ready_peers.is_empty() or not _set_identity(1, host_player_id):
		last_error = "Cannot initialize the host network roster"
		return ERR_INVALID_DATA
	players[1] = NetworkPlayerInfo.new(1, host_player_id, local_profile_display_name(), true)
	var host_world := GameSession.get_peer_world(1)
	if host_world == null:
		last_error = "Cannot initialize the host world state"
		_remove_identity(1)
		players.clear()
		return ERR_INVALID_DATA
	world_ready_peers[1] = PeerWorldReadyState.new(host_world.world_id, host_world.revision)
	_returning_peers[1] = require_restored_session
	_accepting_handshakes = true
	state = ConnectionState.HOSTING
	_session_entered = true
	last_error = ""
	print("[NET] Hosting on port %d" % _pending_host_port)
	_pending_host_port = 0
	hosting_started.emit()
	return OK

@rpc("any_peer", "call_remote", "reliable")
func _request_handshake(protocol_version: int, player_id: StringName, display_name: String) -> void:
	if not is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if _rejected_handshake_peers.has(sender):
		return
	if not _accepting_handshakes:
		_reject_remote_handshake(sender, "Server is restoring session")
		return
	if sender <= 1 or protocol_version != NETWORK_PROTOCOL_VERSION:
		_reject_remote_handshake(sender, "Incompatible multiplayer protocol version")
		print("[NET] Protocol mismatch for peer %d" % sender)
		return
	if players.has(sender):
		return
	var identity_error := _handshake_identity_error(sender, player_id)
	if not identity_error.is_empty():
		_reject_remote_handshake(sender, identity_error)
		return
	var safe_name := display_name.strip_edges().left(24)
	var was_persistent := GameSession.has_persistent_player(player_id)
	if not _set_identity(sender, player_id):
		_reject_remote_handshake(sender, "Cannot attach persistent player identity")
		return
	players[sender] = NetworkPlayerInfo.new(sender, player_id, safe_name if not safe_name.is_empty() else "Player", true)
	_returning_peers[sender] = was_persistent
	# Existing clients must register the peer before PlayerSpawnManager reacts to
	# the domain attachment and sends that actor's spawn RPC.
	_client_add_peer.rpc(sender, player_id, players[sender].display_name)
	var attached_state := GameSession.attach_player(sender, player_id)
	if attached_state == null:
		_rollback_peer_attachment(sender, player_id, was_persistent)
		_reject_remote_handshake(sender, "Cannot attach persistent player state")
		return
	# Resolve the owner from the accepted sender mapping. Clients never request
	# another identity's private state and this payload is never broadcast.
	var private_snapshot := GameSession.make_player_private_snapshot(sender)
	if private_snapshot == null or not private_snapshot.error_message.is_empty():
		_rollback_peer_attachment(sender, player_id, was_persistent)
		_reject_remote_handshake(sender, "Cannot build owner-private player state")
		return
	var spawn_assignment := spawn_assignment_for_peer(sender)
	if spawn_assignment == null:
		spawn_assignment = _make_spawn_assignment_for_current_world(sender, was_persistent)
		if spawn_assignment != null and spawn_assignment.error_message.is_empty():
			register_authoritative_spawn_assignment(sender, spawn_assignment)
	if spawn_assignment == null or not spawn_assignment.error_message.is_empty():
		_rollback_peer_attachment(sender, player_id, was_persistent)
		_reject_remote_handshake(sender, "Cannot build authoritative spawn assignment")
		return
	var world_assignment := world_assignment_for_peer(sender)
	if not world_assignment.error_message.is_empty():
		_rollback_peer_attachment(sender, player_id, was_persistent)
		_reject_remote_handshake(sender, "Cannot build player world assignment")
		return
	_pending_world_transitions[sender] = world_assignment
	_receive_session_snapshot.rpc_id(sender, GameSession.to_network_snapshot(NETWORK_PROTOCOL_VERSION))
	_receive_private_player_state.rpc_id(sender, private_snapshot.to_payload())
	_receive_spawn_assignment.rpc_id(sender, spawn_assignment.to_payload())
	_receive_world_assignment.rpc_id(sender, world_assignment.to_payload())
	print("[NET] Connected peer %d" % sender)
	peer_joined.emit(sender)

func _reject_remote_handshake(peer_id: int, message: String) -> void:
	if peer_id <= 1 or _peer == null or _rejected_handshake_peers.has(peer_id):
		return
	_rejected_handshake_peers[peer_id] = true
	if can_send_to_peer(peer_id):
		_reject_handshake.rpc_id(peer_id, message)
	# Allow one network poll to flush the reliable rejection before transport
	# teardown. The peer is quarantined above and owns no identity/session state.
	var generation := _transport_generation
	get_tree().create_timer(0.1).timeout.connect(
		_disconnect_rejected_peer.bind(peer_id, generation), CONNECT_ONE_SHOT
	)

func _disconnect_rejected_peer(peer_id: int, generation: int) -> void:
	if generation != _transport_generation:
		return
	if not _rejected_handshake_peers.has(peer_id):
		return
	if OS.is_debug_build() and _rejected_disconnect_hook_for_test.is_valid():
		_rejected_handshake_peers.erase(peer_id)
		_rejected_disconnect_hook_for_test.call(peer_id)
		return
	if _peer == null or not multiplayer.get_peers().has(peer_id):
		return
	_rejected_handshake_peers.erase(peer_id)
	_peer.disconnect_peer(peer_id, false)

@rpc("authority", "call_remote", "reliable")
func _reject_handshake(message: String) -> void:
	print("[NET] %s" % message)
	leave_game()
	last_error = message
	connection_failed.emit()

@rpc("authority", "call_remote", "reliable")
func _receive_session_snapshot(payload: Dictionary) -> void:
	if _received_session_snapshot or _session_entered:
		return
	var snapshot := NetworkSessionSnapshot.from_payload(payload, NETWORK_PROTOCOL_VERSION, MAX_PLAYERS)
	if not snapshot.error_message.is_empty() or not snapshot.player_ids.has(local_peer_id()):
		var message := snapshot.error_message if not snapshot.error_message.is_empty() else "Server omitted the local player"
		leave_game()
		last_error = message
		connection_failed.emit()
		return
	if not _snapshot_matches_local_profile(snapshot):
		leave_game()
		last_error = "Server returned a different local player identity"
		connection_failed.emit()
		return
	peer_to_player.clear()
	player_to_peer.clear()
	for identity in snapshot.identities:
		if not _set_identity(identity.peer_id, identity.player_id):
			leave_game()
			last_error = "Invalid multiplayer identity mapping"
			connection_failed.emit()
			return
	if not GameSession.apply_network_snapshot(snapshot):
		var reason := GameSession.last_network_snapshot_error
		leave_game()
		last_error = "Session snapshot rejected: %s" % reason
		printerr("[NET] %s" % last_error)
		connection_failed.emit()
		return
	players.clear()
	for identity in snapshot.identities:
		players[identity.peer_id] = NetworkPlayerInfo.new(identity.peer_id, identity.player_id, "Host" if identity.peer_id == 1 else "Player", true)
	_received_session_snapshot = true
	_try_complete_client_sync()

@rpc("authority", "call_remote", "reliable")
func _receive_private_player_state(payload: Dictionary) -> void:
	if is_server() or _received_private_player_state or _session_entered:
		return
	if not _received_session_snapshot:
		_fail_client_sync("Owner-private player state arrived before the session snapshot")
		return
	var local_player_id := local_profile_player_id()
	if local_player_id.is_empty() or GameSession.get_local_player_id() != local_player_id:
		_fail_client_sync("Owner-private player identity is not attached")
		return
	var snapshot := PlayerPrivateStateSnapshot.from_payload(
		payload, ContentRegistry, GameSession.get_start_definition(), local_player_id
	)
	if not snapshot.error_message.is_empty() or not GameSession.apply_player_private_network_snapshot(snapshot):
		var message := snapshot.error_message if not snapshot.error_message.is_empty() \
				else "Cannot apply owner-private player state"
		_fail_client_sync(message)
		return
	_received_private_player_state = true
	_try_complete_client_sync()

@rpc("authority", "call_remote", "reliable")
func _receive_spawn_assignment(payload: Dictionary) -> void:
	if is_server():
		return
	if not _session_entered and (not _received_session_snapshot or not _received_private_player_state):
		_fail_client_sync("Spawn assignment arrived before private state synchronization")
		return
	var local_player_id := local_profile_player_id()
	var assignment := PlayerSpawnAssignment.from_payload(payload, GameSession.session_id, local_player_id)
	if not assignment.error_message.is_empty() or GameSession.get_local_player_id() != assignment.player_id:
		_fail_client_sync(
			assignment.error_message if not assignment.error_message.is_empty() \
			else "Authoritative spawn assignment owner mismatch"
		)
		return
	_spawn_assignments[local_peer_id()] = assignment
	if not _session_entered:
		_received_spawn_assignment = true
		_try_complete_client_sync()

@rpc("authority", "call_remote", "reliable")
func _receive_world_assignment(payload: Dictionary) -> void:
	if is_server() or not _received_session_snapshot:
		return
	var assignment := PlayerWorldAssignment.from_payload(
		payload, GameSession.session_id, local_profile_player_id()
	)
	if not assignment.error_message.is_empty() \
			or not GameSession.apply_player_world_assignment(assignment):
		if not _session_entered:
			_fail_client_sync(
				assignment.error_message if not assignment.error_message.is_empty() \
				else "Cannot apply player world assignment"
			)
		else:
			world_transition_failed.emit(
				assignment.error_message if not assignment.error_message.is_empty() \
				else "Cannot apply player world assignment"
			)
		return
	_received_world_assignment = true
	local_world_assignment_received.emit(assignment)
	_try_complete_client_sync()

func _try_complete_client_sync() -> void:
	if _session_entered or not _received_session_snapshot or not _received_private_player_state \
			or not _received_spawn_assignment or not _received_world_assignment:
		return
	_session_entered = true
	print("[NET] Session synchronized with %d players" % players.size())
	session_synchronized.emit()

func _fail_client_sync(message: String) -> void:
	leave_game()
	last_error = message
	print("[NET] Client synchronization failed: %s" % message)
	connection_failed.emit()

@rpc("authority", "call_remote", "reliable")
func _client_add_peer(peer_id: int, player_id: StringName, display_name: String) -> void:
	if peer_id <= 0 or players.has(peer_id):
		return
	if not _set_identity(peer_id, player_id):
		return
	if GameSession.attach_player(peer_id, player_id) == null:
		_remove_identity(peer_id)
		return
	players[peer_id] = NetworkPlayerInfo.new(peer_id, player_id, display_name, true)
	peer_joined.emit(peer_id)

@rpc("authority", "call_remote", "reliable")
func _client_remove_peer(peer_id: int) -> void:
	var player_id := player_id_for_peer(peer_id)
	var was_active := players.has(peer_id) or peer_to_player.has(peer_id) or GameSession.has_player(peer_id)
	if GameSession.has_player(peer_id):
		GameSession.detach_player(peer_id)
	# A client owns no reconnect-authoritative private state for remote players.
	# The server retains its canonical state; clients discard this placeholder.
	if peer_id != local_peer_id() and not player_id.is_empty():
		GameSession.remove_player_state(player_id)
	players.erase(peer_id)
	_remove_identity(peer_id)
	world_ready_peers.erase(peer_id)
	_spawn_assignments.erase(peer_id)
	_pending_world_transitions.erase(peer_id)
	_replication_ready_after_msec.erase(peer_id)
	_returning_peers.erase(peer_id)
	if was_active:
		peer_left.emit(peer_id)

func _rollback_peer_attachment(
	peer_id: int,
	player_id: StringName,
	was_persistent: bool,
	notify_clients: bool = true
) -> void:
	# Network/scene attachment is transactional. A returning canonical state is
	# detached and retained; a newly-created state is removed on preparation
	# failure so a rejected handshake cannot leave a ghost persistent player.
	if GameSession.has_player(peer_id):
		GameSession.detach_player(peer_id)
	if not was_persistent and GameSession.has_persistent_player(player_id):
		GameSession.remove_player_state(player_id)
	players.erase(peer_id)
	world_ready_peers.erase(peer_id)
	_replication_ready_after_msec.erase(peer_id)
	_spawn_assignments.erase(peer_id)
	_pending_world_transitions.erase(peer_id)
	_returning_peers.erase(peer_id)
	_remove_identity(peer_id)
	if notify_clients and is_server():
		_client_remove_peer.rpc(peer_id)

func _ensure_local_profile() -> Error:
	if _local_profile != null:
		if _local_profile.is_valid():
			return OK
		# Preserve recovery evidence and the configured path. Reconstructing an
		# unresolved profile here could bypass a startup gate or test override.
		last_error = _local_profile.last_error
		return ERR_INVALID_DATA
	_local_profile = LocalPlayerProfile.new(_profile_path_from_arguments())
	var result := _local_profile.load_or_create()
	if result != OK:
		last_error = _local_profile.last_error
	else:
		last_error = ""
	return result

func _profile_path_from_arguments() -> String:
	# Development/test override for running multiple local ENet processes with
	# distinct installation identities. Production uses the user:// profile.
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with(PROFILE_PATH_ARGUMENT):
			var path := argument.trim_prefix(PROFILE_PATH_ARGUMENT).strip_edges()
			if not path.is_empty():
				return path
	return LocalPlayerProfile.DEFAULT_PATH

func _snapshot_matches_local_profile(snapshot: NetworkSessionSnapshot) -> bool:
	if snapshot == null or not has_valid_local_profile():
		return false
	for identity in snapshot.identities:
		if identity.peer_id == local_peer_id():
			return identity.player_id == local_profile_player_id()
	return false

func _handshake_identity_error(sender: int, player_id: StringName) -> String:
	if sender <= 1:
		return "Invalid handshake sender"
	if not LocalPlayerProfile.is_valid_player_id(player_id):
		return "Invalid persistent player identity"
	var active_peer: int = player_to_peer.get(player_id, 0)
	if active_peer > 0 and active_peer != sender:
		return "Player identity is already connected"
	return ""
