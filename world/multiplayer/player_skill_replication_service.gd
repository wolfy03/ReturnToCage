class_name PlayerSkillReplicationService
extends Node
## Multiplayer side of the fixed slot skills (S8), under core/boot NetworkServices.
##
## Host: every request — the host's own key and a remote RPC — goes through
## _on_command(). A valid sequence is consumed per connection before any rule
## is checked, then the session, connection, world, revision and life context
## are compared, then GameSession.try_use_skill() decides once. The reply goes to
## the requester only, a success is shown to ready peers of the same world, and
## the owner receives its whole PlayerSkillStateSnapshot: when its world becomes
## ready (join, re-entry, any transition), after a use, and when a cooldown ends,
## a skill effect starts or ends, or access changes. Never every frame.
##
## Client: a key press becomes a PlayerSkillCommand only after the first owner
## state of this session and connection arrived and while the world is ready.
## A reply is accepted only for a request still pending on this connection; a
## world change or the end of the session drops what was pending. The owner
## state replaces the mirrored cooldowns and the "skill:" effects as a whole,
## keeping the EffectRuntimeModel and StatBlock objects. The host's own player is
## authoritative and is never overwritten by a mirror.
##
## Stamina keeps its own PlayerCombatRuntimeSnapshot channel.

## The result of this process's own request (local feedback, HUD).
signal local_request_resolved(result: SkillUseResult)
## A same-world success of another player (presentation only).
signal skill_presented(peer_id: int, skill_id: StringName, sequence: int)

# Host -----------------------------------------------------------------------
var _next_connection: int = 0
var _connections: Dictionary[int, int] = {}
var _last_sequence: Dictionary[int, int] = {}
var _revisions: Dictionary[int, int] = {}
var _signatures: Dictionary[int, Array] = {}
var _watched: Dictionary[int, PlayerState] = {}
var _flush_pending: Dictionary[int, bool] = {}
var _last_presented: Dictionary[int, int] = {}

# Test seams. Each defaults to the production NetworkManager call.
var send_result_to: Callable = Callable(NetworkManager, "send_player_skill_result")
var send_state_to: Callable = Callable(NetworkManager, "send_player_skill_state")
var broadcast_presentation: Callable = Callable(NetworkManager, "broadcast_player_skill_presentation")
var find_actor: Callable = Callable(NetworkManager, "authoritative_actor")

# Client (and the host's own view) ----------------------------------------------
var client_connection: int = 0
var client_session: String = ""
var client_revision: int = 0
var _client_sequence: int = 0
var _pending: Dictionary[int, int] = {}
var _mirror: PlayerSkillStateSnapshot
var _mirror_state: PlayerState
## The last request this process sent (validation probes replay it).
var last_command: PlayerSkillCommand

func _ready() -> void:
	add_to_group(&"player_skill_replication_service")
	NetworkManager.player_skill_command_received.connect(_on_command)
	NetworkManager.player_skill_result_received.connect(_on_result_received)
	NetworkManager.player_skill_state_received.connect(_on_state_received)
	NetworkManager.player_skill_presented_received.connect(_on_presented_received)
	NetworkManager.peer_world_ready.connect(_on_peer_world_ready)
	NetworkManager.peer_left.connect(_on_peer_left)
	NetworkManager.multiplayer_session_ended.connect(_on_session_ended)
	NetworkManager.local_world_assignment_received.connect(_on_local_world_assignment)
	GameSession.player_registered.connect(_on_player_registered)
	GameSession.player_unregistered.connect(_on_player_unregistered)
	GameSession.session_reset.connect(_on_session_reset)
	GameSession.perk_state_changed.connect(_on_perk_state_changed)

func _exit_tree() -> void:
	for connection in [
		[NetworkManager.player_skill_command_received, _on_command],
		[NetworkManager.player_skill_result_received, _on_result_received],
		[NetworkManager.player_skill_state_received, _on_state_received],
		[NetworkManager.player_skill_presented_received, _on_presented_received],
		[NetworkManager.peer_world_ready, _on_peer_world_ready],
		[NetworkManager.peer_left, _on_peer_left],
		[NetworkManager.multiplayer_session_ended, _on_session_ended],
		[NetworkManager.local_world_assignment_received, _on_local_world_assignment],
		[GameSession.player_registered, _on_player_registered],
		[GameSession.player_unregistered, _on_player_unregistered],
		[GameSession.session_reset, _on_session_reset],
		[GameSession.perk_state_changed, _on_perk_state_changed],
	]:
		var source: Signal = connection[0]
		if source.is_connected(connection[1]):
			source.disconnect(connection[1])
	for peer_id in _watched.keys():
		_unwatch(peer_id)
	_unbind_mirror_state()

# Host ---------------------------------------------------------------------------

func connection_of(peer_id: int) -> int:
	return _connections.get(peer_id, 0)

func last_sequence_of(peer_id: int) -> int:
	return _last_sequence.get(peer_id, 0)

## A peer's world became ready: a new connection gets its serial here, and
## every arrival (join, re-entry, transition) receives the full owner state.
func _on_peer_world_ready(peer_id: int) -> void:
	if not NetworkManager.is_server():
		return
	if not _connections.has(peer_id):
		_next_connection += 1
		_connections[peer_id] = _next_connection
		_last_sequence[peer_id] = 0
		_revisions[peer_id] = 0
	_watch(peer_id)
	send_owner_state(peer_id)

func _on_peer_left(peer_id: int) -> void:
	_forget_peer(peer_id)

func _forget_peer(peer_id: int) -> void:
	_connections.erase(peer_id)
	_last_sequence.erase(peer_id)
	_revisions.erase(peer_id)
	_signatures.erase(peer_id)
	_flush_pending.erase(peer_id)
	_last_presented.erase(peer_id)
	_unwatch(peer_id)

func _on_command(sender: int, command: PlayerSkillCommand) -> void:
	if not NetworkManager.is_server() or command == null or not _connections.has(sender):
		return
	if command.sequence <= 0 or command.sequence <= _last_sequence.get(sender, 0):
		return
	# Consumed before any rule: a refused or malformed request cannot be
	# replayed with the same number once the player could use the skill.
	_last_sequence[sender] = command.sequence
	if not command.error_message.is_empty():
		_reply(sender, PlayerSkillResult.from_use(command.sequence, SkillUseResult.make(SkillUseResult.Code.INVALID_SLOT, 0)))
		return
	var result := _validate_and_use(sender, command)
	_reply(sender, PlayerSkillResult.from_use(command.sequence, result))
	if result.success:
		broadcast_presentation.call(sender, result.skill_id, command.sequence, command.aim)
		send_owner_state(sender)

func _validate_and_use(sender: int, command: PlayerSkillCommand) -> SkillUseResult:
	var skill := ContentRegistry.get_skill_by_slot(command.slot)
	var skill_id := skill.id if skill != null else &""
	var actor: PlayerActor = find_actor.call(sender)
	var known := NetworkManager.has_peer(sender) or sender == NetworkManager.local_peer_id()
	if actor == null or not NetworkProtocol.valid_command_sender(sender, actor.peer_id, known) \
			or not NetworkManager.is_peer_world_ready(sender):
		return SkillUseResult.make(SkillUseResult.Code.INVALID_ACTOR, command.slot, skill_id)
	if command.session_id != GameSession.session_id or command.connection != _connections.get(sender, 0):
		return SkillUseResult.make(SkillUseResult.Code.INVALID_SESSION, command.slot, skill_id)
	var world := GameSession.get_peer_world(sender)
	if world == null or world.world_id != command.world_id or world.revision != command.world_revision:
		return SkillUseResult.make(SkillUseResult.Code.INVALID_ACTOR, command.slot, skill_id)
	if command.life_id != GameSession.get_player_life_id(sender):
		return SkillUseResult.make(SkillUseResult.Code.NOT_ALIVE, command.slot, skill_id)
	return GameSession.try_use_skill(actor, command.slot, command.aim)

func _reply(peer_id: int, result: PlayerSkillResult) -> void:
	if peer_id == NetworkManager.local_peer_id():
		_on_result_received(result)
	else:
		send_result_to.call(peer_id, result)

## Sends the owner's whole state now. Returns false when there is nobody to send to.
func send_owner_state(peer_id: int) -> bool:
	if not NetworkManager.is_server() or not _connections.has(peer_id):
		return false
	var state := GameSession.get_player(peer_id)
	var player_id := GameSession.get_player_id(peer_id)
	if state == null or player_id.is_empty() or GameSession.session_id.is_empty():
		return false
	_revisions[peer_id] = int(_revisions.get(peer_id, 0)) + 1
	var snapshot := PlayerSkillStateSnapshot.capture(GameSession.session_id, player_id, _connections[peer_id],
		_revisions[peer_id], state, Callable(GameSession, "resolve_skill_access"), ContentRegistry)
	_signatures[peer_id] = _signature(snapshot)
	if peer_id == NetworkManager.local_peer_id():
		_on_state_received(snapshot)
		return true
	return bool(send_state_to.call(snapshot))

## What makes a new owner state necessary: access, cost, whether each cooldown
## and effect is running, and the perk revision the access was computed from
## (so the client can pair it with its perk state, P7). The countdown itself is
## not a reason.
static func _signature(snapshot: PlayerSkillStateSnapshot) -> Array:
	var result: Array = [snapshot.perk_revision]
	var slots: Array = snapshot.slots.keys()
	slots.sort()
	for slot in slots:
		var entry: PlayerSkillStateSnapshot.SlotState = snapshot.slots[slot]
		result.append([slot, entry.granted, entry.stamina_cost, entry.cooldown > 0.0, entry.effect > 0.0])
	return result

func _watch(peer_id: int) -> void:
	var state := GameSession.get_player(peer_id)
	if state == null or _watched.get(peer_id) == state:
		return
	_unwatch(peer_id)
	_watched[peer_id] = state
	state.skills.cooldown_finished.connect(_on_watched_change.bind(peer_id).unbind(1))
	state.effects.changed.connect(_on_watched_change.bind(peer_id))

func _unwatch(peer_id: int) -> void:
	var state: PlayerState = _watched.get(peer_id)
	_watched.erase(peer_id)
	if state == null:
		return
	for connection in state.skills.cooldown_finished.get_connections():
		if (connection.callable as Callable).get_object() == self:
			state.skills.cooldown_finished.disconnect(connection.callable)
	for connection in state.effects.changed.get_connections():
		if (connection.callable as Callable).get_object() == self:
			state.effects.changed.disconnect(connection.callable)

## Coalesces the events of one frame into at most one send, and only when the
## signature changed (an effect started or ended, a cooldown finished).
func _on_watched_change(peer_id: int) -> void:
	if not NetworkManager.is_server() or not _connections.has(peer_id) or _flush_pending.has(peer_id):
		return
	_flush_pending[peer_id] = true
	_flush.call_deferred(peer_id)

func _flush(peer_id: int) -> void:
	_flush_pending.erase(peer_id)
	var state := GameSession.get_player(peer_id)
	var player_id := GameSession.get_player_id(peer_id)
	if state == null or player_id.is_empty() or not _connections.has(peer_id):
		return
	var probe := PlayerSkillStateSnapshot.capture(GameSession.session_id, player_id, _connections[peer_id], 1, state,
		Callable(GameSession, "resolve_skill_access"), ContentRegistry)
	if _signature(probe) != _signatures.get(peer_id, []):
		send_owner_state(peer_id)

## A perk can unlock a skill or change its cost: the owner state follows (P5).
func _on_perk_state_changed(player_id: StringName, _revision: int) -> void:
	var peer_id := NetworkManager.peer_id_for_player(player_id) if NetworkManager.is_multiplayer_active() else NetworkManager.local_peer_id()
	if peer_id > 0:
		_on_watched_change(peer_id)

func _on_player_registered(peer_id: int, _state: PlayerState) -> void:
	if NetworkManager.is_server() and _connections.has(peer_id):
		_watch(peer_id)

func _on_player_unregistered(peer_id: int) -> void:
	_unwatch(peer_id)

func _on_session_reset() -> void:
	for peer_id in _watched.keys():
		_unwatch(peer_id)
	for peer_id in _connections.keys():
		_watch(peer_id)
	# The connection and its sequence line survive a new session on the host.
	_clear_client(true)

func _on_session_ended(_reason: String) -> void:
	for peer_id in _connections.keys():
		_forget_peer(peer_id)
	_connections.clear()
	_clear_client(false)

# Client -------------------------------------------------------------------------

## Whether this process may send a skill request now.
func can_request() -> bool:
	return NetworkManager.is_multiplayer_active() and NetworkManager.is_session_connected() \
		and client_connection > 0 and client_session == GameSession.session_id \
		and not GameSession.session_id.is_empty() and NetworkManager.is_local_world_ready()

## The local player's key press in multiplayer. Returns the sequence sent, or 0.
func request_use(slot: int, aim := Vector2.ZERO) -> int:
	if not can_request():
		return 0
	var peer_id := NetworkManager.local_peer_id()
	var world := GameSession.get_local_player_world()
	if world == null:
		return 0
	_client_sequence += 1
	var command := PlayerSkillCommand.make(slot, _client_sequence, GameSession.session_id, client_connection,
		world.world_id, world.revision, maxi(0, GameSession.get_player_life_id(peer_id)))
	command.aim = aim
	_pending[_client_sequence] = slot
	last_command = command
	if NetworkManager.is_server():
		NetworkManager.player_skill_command_received.emit(peer_id, PlayerSkillCommand.from_payload(command.to_payload()))
	elif not NetworkManager.submit_player_skill(command):
		_pending.erase(_client_sequence)
		return 0
	return command.sequence

func pending_count() -> int:
	return _pending.size()

func _on_result_received(result: PlayerSkillResult) -> void:
	if result == null or not _pending.has(result.sequence):
		return
	_pending.erase(result.sequence)
	local_request_resolved.emit(result.to_use_result())

func _on_state_received(snapshot: PlayerSkillStateSnapshot) -> void:
	if snapshot == null or snapshot.session_id != GameSession.session_id \
			or snapshot.player_id != GameSession.get_local_player_id():
		return
	if snapshot.connection != client_connection:
		# A new connection starts its own sequence and revision line.
		client_connection = snapshot.connection
		client_revision = 0
		_client_sequence = 0
		_pending.clear()
	if snapshot.revision <= client_revision:
		return
	if not NetworkManager.is_server() and not apply_mirror(GameSession.player, snapshot):
		return
	client_revision = snapshot.revision
	client_session = snapshot.session_id
	_mirror = snapshot
	_bind_mirror_state(GameSession.player)

## Replaces the client's mirrored cooldowns and skill effects with the snapshot,
## all or nothing. Equipment, food effects, quests and the model objects stay.
static func apply_mirror(state: PlayerState, snapshot: PlayerSkillStateSnapshot) -> bool:
	if state == null or snapshot == null:
		return false
	var cooldowns: Dictionary[StringName, float] = {}
	var effects: Array = []
	for slot in snapshot.slots:
		var entry: PlayerSkillStateSnapshot.SlotState = snapshot.slots[slot]
		var skill := ContentRegistry.get_definition(entry.skill_id) as SkillDefinition
		if skill == null:
			return false
		if entry.cooldown > 0.0:
			cooldowns[skill.id] = entry.cooldown
		if skill.is_spell():
			if entry.effect != 0.0:
				return false
			continue
		var effect := ContentRegistry.get_definition(skill.effect_id) as EffectDefinition
		if effect == null:
			return false
		effects.append([skill, effect, entry.effect])
	if not state.skills.restore(cooldowns):
		return false
	for item in effects:
		var skill: SkillDefinition = item[0]
		var effect: EffectDefinition = item[1]
		var remaining: float = item[2]
		var source := SkillCooldownSaveCodec.effect_source(skill.id)
		var key := StringName("%s/%s" % [source, effect.id])
		if remaining > 0.0:
			if not state.effects.active_effects.has(key):
				state.effects.apply_effect(effect, ItemDefinition.FoodSlot.NONE, source, false, skill.id)
			(state.effects.active_effects[key] as ActiveEffect).remaining = remaining
		elif state.effects.active_effects.has(key):
			state.effects.remove_effect(key)
	state.skill_mirror_received_msec = Time.get_ticks_msec()
	return true

## The perk revision of the mirrored skill state, or -1 without one.
func mirrored_perk_revision() -> int:
	return _mirror.perk_revision if _mirror != null and _mirror.session_id == GameSession.session_id else -1

## The mirrored slot of the local player (client view), or null.
func mirrored_slot(slot: int) -> PlayerSkillStateSnapshot.SlotState:
	return _mirror.slots.get(slot) if _mirror != null and _mirror.session_id == GameSession.session_id else null

## A private state re-application replaces the client's effect model; the last
## owner state is applied again to the new one.
func _bind_mirror_state(state: PlayerState) -> void:
	if state == _mirror_state:
		return
	_unbind_mirror_state()
	_mirror_state = state
	if state != null and not state.private_state_changed.is_connected(_on_mirror_state_replaced):
		state.private_state_changed.connect(_on_mirror_state_replaced)

func _unbind_mirror_state() -> void:
	if _mirror_state != null and _mirror_state.private_state_changed.is_connected(_on_mirror_state_replaced):
		_mirror_state.private_state_changed.disconnect(_on_mirror_state_replaced)
	_mirror_state = null

func _on_mirror_state_replaced() -> void:
	if _mirror != null and not NetworkManager.is_server():
		apply_mirror(_mirror_state, _mirror)

func _on_local_world_assignment(_assignment: PlayerWorldAssignment) -> void:
	_pending.clear()

func _clear_client(keep_connection: bool) -> void:
	_pending.clear()
	_mirror = null
	client_revision = 0
	client_session = ""
	if not keep_connection:
		client_connection = 0
		_client_sequence = 0
	_unbind_mirror_state()

func _on_presented_received(event: PlayerSkillPresentation) -> void:
	if event == null:
		return
	if event.sequence <= _last_presented.get(event.peer_id, 0):
		return
	_last_presented[event.peer_id] = event.sequence
	var skill := ContentRegistry.get_definition(event.skill_id) as SkillDefinition
	if skill != null and skill.is_spell():
		for actor in get_tree().get_nodes_in_group(&"presentation_player"):
			if actor is PlayerActor and actor.peer_id == event.peer_id and actor.presentation_enabled \
					and actor.world_id == event.world_id and not actor.is_queued_for_deletion():
				if skill.slot == SkillDefinition.HEAL_SLOT:
					HealBurst.play(actor)
				else:
					Fireball.launch(actor, skill, event.origin, event.depth, event.aim, false)
				break
	if event.peer_id != NetworkManager.local_peer_id():
		skill_presented.emit(event.peer_id, event.skill_id, event.sequence)
