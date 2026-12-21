class_name PerkReplicationService
extends Node
## Multiplayer side of constellation perks (P7), under core/boot NetworkServices.
##
## Host: a purchase request — the host's own and a remote one — reaches
## _on_intent(). The connection must have a serial (given when its world first
## becomes ready), the sequence must grow and is consumed before any rule, the
## session, connection, world and revision must be current, and then
## GameSession.rank_up_perk_command() decides (P6). The reply goes to the
## requester only. The owner receives its whole PerkStateSnapshot on every world
## ready (join, reconnect, load, transitions) and on every perk_state_changed;
## an update while the owner's world is not ready waits for the next ready.
## Nobody else ever receives a player's ranks, points or skill costs.
##
## Client: requests only after the first perk state of this session and
## connection, while the world is ready, one at a time, and only when the skill
## owner state was built from the same perk revision. A reply is accepted only
## for the pending request; a world change or a new connection drops it. The
## mirror replaces the local ranks and adopts the host's revision and points; a
## late achievement mirror never adds points.

signal local_purchase_resolved(result: PerkPurchaseResult)
## The client mirror changed (ranks, points or revision).
signal mirror_changed(revision: int)

# Host --------------------------------------------------------------------------
var _next_connection: int = 0
var _connections: Dictionary[int, int] = {}
var _last_sequence: Dictionary[int, int] = {}
var _revisions: Dictionary[int, int] = {}
var _deferred: Dictionary[int, bool] = {}

# Test seams, defaulting to the production NetworkManager calls.
var send_result_to: Callable = Callable(NetworkManager, "send_perk_result")
var send_state_to: Callable = Callable(NetworkManager, "send_perk_state")

# Client (and the host's own view) ----------------------------------------------
var client_connection: int = 0
var client_session: String = ""
var client_revision: int = 0
var mirror: PerkStateSnapshot
var _client_sequence: int = 0
var _pending_sequence: int = 0
var last_intent: PerkPurchaseIntent

func _ready() -> void:
	add_to_group(&"perk_replication_service")
	NetworkManager.perk_intent_received.connect(_on_intent)
	NetworkManager.perk_result_received.connect(_on_result_received)
	NetworkManager.perk_state_received.connect(_on_state_received)
	NetworkManager.peer_world_ready.connect(_on_peer_world_ready)
	NetworkManager.peer_left.connect(_on_peer_left)
	NetworkManager.multiplayer_session_ended.connect(_on_session_ended)
	NetworkManager.local_world_assignment_received.connect(_on_local_world_assignment)
	GameSession.perk_state_changed.connect(_on_perk_state_changed)
	GameSession.session_reset.connect(_on_session_reset)

func _exit_tree() -> void:
	for connection in [
		[NetworkManager.perk_intent_received, _on_intent],
		[NetworkManager.perk_result_received, _on_result_received],
		[NetworkManager.perk_state_received, _on_state_received],
		[NetworkManager.peer_world_ready, _on_peer_world_ready],
		[NetworkManager.peer_left, _on_peer_left],
		[NetworkManager.multiplayer_session_ended, _on_session_ended],
		[NetworkManager.local_world_assignment_received, _on_local_world_assignment],
		[GameSession.perk_state_changed, _on_perk_state_changed],
		[GameSession.session_reset, _on_session_reset],
	]:
		var source: Signal = connection[0]
		if source.is_connected(connection[1]):
			source.disconnect(connection[1])

# Host ---------------------------------------------------------------------------

func connection_of(peer_id: int) -> int:
	return _connections.get(peer_id, 0)

func last_sequence_of(peer_id: int) -> int:
	return _last_sequence.get(peer_id, 0)

func _on_peer_world_ready(peer_id: int) -> void:
	if not NetworkManager.is_server():
		return
	if not _connections.has(peer_id):
		_next_connection += 1
		_connections[peer_id] = _next_connection
		_last_sequence[peer_id] = 0
		_revisions[peer_id] = 0
	_deferred.erase(peer_id)
	send_owner_state(peer_id)

func _on_peer_left(peer_id: int) -> void:
	_connections.erase(peer_id)
	_last_sequence.erase(peer_id)
	_revisions.erase(peer_id)
	_deferred.erase(peer_id)

func _on_intent(sender: int, intent: PerkPurchaseIntent) -> void:
	if not NetworkManager.is_server() or intent == null or not _connections.has(sender):
		return
	if intent.sequence <= 0 or intent.sequence <= _last_sequence.get(sender, 0):
		return
	# Consumed before any rule, so a refused request cannot be replayed.
	_last_sequence[sender] = intent.sequence
	var personal := GameSession.progression.get_personal_progression(GameSession.get_player_id(sender))
	var revision := personal.perks.revision if personal != null else 0
	if not intent.error_message.is_empty():
		_reply(sender, PerkPurchaseResult.make(intent.sequence, &"", &"invalid", revision))
		return
	var world := GameSession.get_peer_world(sender)
	var known := NetworkManager.has_peer(sender) or sender == NetworkManager.local_peer_id()
	if not known or intent.session_id != GameSession.session_id or intent.connection != _connections[sender] \
			or world == null or world.world_id != intent.world_id or world.revision != intent.world_revision:
		_reply(sender, PerkPurchaseResult.make(intent.sequence, intent.perk_id, &"invalid", revision))
		return
	var result := GameSession.rank_up_perk_command(sender, intent.perk_id, intent.expected_rank, intent.expected_revision,
		intent.session_id)
	personal = GameSession.progression.get_personal_progression(GameSession.get_player_id(sender))
	_reply(sender, PerkPurchaseResult.make(intent.sequence, intent.perk_id, result.code,
		personal.perks.revision if personal != null else revision))

func _reply(peer_id: int, result: PerkPurchaseResult) -> void:
	if peer_id == NetworkManager.local_peer_id():
		_on_result_received(result)
	else:
		send_result_to.call(peer_id, result)

## Sends the owner's whole perk state now, or holds it until the owner's world is ready.
func send_owner_state(peer_id: int) -> bool:
	if not NetworkManager.is_server() or not _connections.has(peer_id) or GameSession.session_id.is_empty():
		return false
	if not NetworkManager.is_peer_world_ready(peer_id):
		_deferred[peer_id] = true
		return false
	var player_id := GameSession.get_player_id(peer_id)
	if player_id.is_empty():
		return false
	_revisions[peer_id] = int(_revisions.get(peer_id, 0)) + 1
	var snapshot := PerkStateSnapshot.capture(GameSession.session_id, player_id, _connections[peer_id], _revisions[peer_id],
		GameSession.progression.get_personal_progression(player_id), GameSession.perks())
	if peer_id == NetworkManager.local_peer_id():
		_on_state_received(snapshot)
		return true
	return bool(send_state_to.call(snapshot))

func _on_perk_state_changed(player_id: StringName, _revision: int) -> void:
	if not NetworkManager.is_server():
		return
	var peer_id := NetworkManager.peer_id_for_player(player_id)
	if peer_id <= 0 and player_id == GameSession.get_local_player_id():
		peer_id = NetworkManager.local_peer_id()
	if peer_id > 0:
		send_owner_state(peer_id)

func _on_session_reset() -> void:
	_pending_sequence = 0
	mirror = null
	client_revision = 0
	client_session = ""

func _on_session_ended(_reason: String) -> void:
	_connections.clear()
	_last_sequence.clear()
	_revisions.clear()
	_deferred.clear()
	_pending_sequence = 0
	mirror = null
	client_connection = 0
	client_revision = 0
	client_session = ""
	_client_sequence = 0

# Client -------------------------------------------------------------------------

## Whether the mirror is synchronised and agrees with the skill owner state.
func is_synchronised() -> bool:
	if not NetworkManager.is_multiplayer_active():
		return true
	if mirror == null or client_connection <= 0 or client_session != GameSession.session_id or GameSession.session_id.is_empty():
		return false
	var skills := get_tree().get_first_node_in_group(&"player_skill_replication_service") as PlayerSkillReplicationService \
		if is_inside_tree() else null
	return skills == null or skills.mirrored_perk_revision() < 0 or skills.mirrored_perk_revision() == mirror.perk_revision

func can_request() -> bool:
	return NetworkManager.is_multiplayer_active() and NetworkManager.is_session_connected() and is_synchronised() \
		and _pending_sequence == 0 and NetworkManager.is_local_world_ready()

func is_pending() -> bool:
	return _pending_sequence > 0

## The local player's purchase request in multiplayer. Returns the sequence or 0.
func request_rank_up(perk_id: StringName) -> int:
	if not can_request():
		return 0
	var world := GameSession.get_local_player_world()
	if world == null:
		return 0
	_client_sequence += 1
	var intent := PerkPurchaseIntent.make(perk_id, int(mirror.ranks.get(perk_id, 0)), mirror.perk_revision, _client_sequence,
		GameSession.session_id, client_connection, world.world_id, world.revision)
	last_intent = intent
	_pending_sequence = intent.sequence
	if NetworkManager.is_server():
		NetworkManager.perk_intent_received.emit(NetworkManager.local_peer_id(), PerkPurchaseIntent.from_payload(intent.to_payload()))
	elif not NetworkManager.submit_perk_intent(intent):
		_pending_sequence = 0
		return 0
	return intent.sequence

## Gives up on the pending request (time-out); a late reply is then ignored.
func abandon_pending() -> void:
	_pending_sequence = 0

func _on_result_received(result: PerkPurchaseResult) -> void:
	if result == null or result.sequence != _pending_sequence:
		return
	_pending_sequence = 0
	local_purchase_resolved.emit(result)

func _on_state_received(snapshot: PerkStateSnapshot) -> void:
	if snapshot == null or snapshot.session_id != GameSession.session_id or snapshot.player_id != GameSession.get_local_player_id():
		return
	if snapshot.connection != client_connection:
		client_connection = snapshot.connection
		client_revision = 0
		_client_sequence = 0
		_pending_sequence = 0
	if snapshot.revision <= client_revision:
		return
	client_revision = snapshot.revision
	client_session = snapshot.session_id
	mirror = snapshot
	if not NetworkManager.is_server():
		var personal := GameSession.progression.ensure_personal_progression(snapshot.player_id)
		personal.perks.restore(snapshot.ranks)
		personal.perks.revision = snapshot.perk_revision
		GameSession.apply_perks(snapshot.player_id)
	mirror_changed.emit(snapshot.perk_revision)

func _on_local_world_assignment(_assignment: PlayerWorldAssignment) -> void:
	_pending_sequence = 0

## Points for the local player's screen: the host's mirror in multiplayer.
func mirrored_points() -> Dictionary:
	if mirror == null:
		return {}
	return {"total": mirror.total_points, "spent": mirror.total_points - mirror.available_points, "available": mirror.available_points}
