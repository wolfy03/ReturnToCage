class_name PlayerItemReplicationService
extends Node

signal equip_result(success: bool, message: String)
signal unequip_result(success: bool, message: String)
signal use_item_result(success: bool, message: String)
signal transfer_result(success: bool, message: String)
signal slot_result(sequence: int, success: bool, message: String)

enum CommandType { EQUIP, UNEQUIP, USE_ITEM, TRANSFER }

static var _next_local_sequence: int = 0
static var _last_command_sequences: Dictionary[int, int] = {}

var _pending_item_types: Dictionary[int, bool] = {}
var _last_sent_revisions: Dictionary[int, int] = {}

## Validation-only seam (docs/runtime_stabilization.md section 7). An owner message from the Host is
## normally applied the moment it arrives. A validation run can hold those messages instead - in
## arrival order, while the transport keeps polling and every other message is handled as usual - to
## see what a late reply does. No message can open a hold: only in-process code calls
## hold_inbound_for_validation(), and it is refused outside a debug build or an --export-validation run.
## A hold never outlives its session: ending the session closes it and discards what it held.
var _inbound_hold_open := false
var _held_inbound: Array[Dictionary] = []
var _inbound_discarded := 0

func _ready() -> void:
	add_to_group(&"player_item_replication_service")
	GameSession.player_item_state_changed.connect(_on_player_item_state_changed)
	GameSession.player_mana_regenerated.connect(_on_player_mana_regenerated)
	NetworkManager.peer_world_ready.connect(_on_peer_world_ready)
	NetworkManager.peer_left.connect(_on_peer_left)
	NetworkManager.multiplayer_session_ended.connect(_on_session_ended)

func _exit_tree() -> void:
	if GameSession.player_mana_regenerated.is_connected(_on_player_mana_regenerated):
		GameSession.player_mana_regenerated.disconnect(_on_player_mana_regenerated)
	if GameSession.player_item_state_changed.is_connected(_on_player_item_state_changed):
		GameSession.player_item_state_changed.disconnect(_on_player_item_state_changed)
	if NetworkManager.peer_world_ready.is_connected(_on_peer_world_ready):
		NetworkManager.peer_world_ready.disconnect(_on_peer_world_ready)
	if NetworkManager.peer_left.is_connected(_on_peer_left):
		NetworkManager.peer_left.disconnect(_on_peer_left)

	if NetworkManager.multiplayer_session_ended.is_connected(_on_session_ended):
		NetworkManager.multiplayer_session_ended.disconnect(_on_session_ended)

func _on_session_ended(_reason: String) -> void:
	_pending_item_types.clear()
	discard_inbound_for_validation()

static func inbound_hold_allowed_for(debug_build: bool, user_arguments: PackedStringArray) -> bool:
	if debug_build:
		return true
	for argument in user_arguments:
		if argument.begins_with("--export-validation="):
			return true
	return false

func hold_inbound_for_validation() -> bool:
	if NetworkManager.is_server() or not inbound_hold_allowed_for(OS.is_debug_build(), OS.get_cmdline_user_args()):
		return false
	_inbound_hold_open = true
	return true

func inbound_hold_open() -> bool:
	return _inbound_hold_open

## Held messages in arrival order: item_snapshot, mana_regeneration, command_result, slot_result.
func held_inbound_kinds() -> PackedStringArray:
	var kinds := PackedStringArray()
	for entry in _held_inbound:
		kinds.append(entry.kind)
	return kinds

func inbound_discarded_count() -> int:
	return _inbound_discarded

## Closes the hold and applies what it held, oldest first. A message that arrived in another session
## or over another connection is discarded instead; the report says how many of each.
func release_inbound_for_validation() -> Dictionary:
	_inbound_hold_open = false
	var held := _held_inbound
	_held_inbound = []
	var report := {"applied": PackedStringArray(), "discarded": 0}
	for entry in held:
		if entry.session_id != GameSession.session_id or entry.peer_id != NetworkManager.local_peer_id():
			report.discarded += 1
			_inbound_discarded += 1
			continue
		report.applied.append(entry.kind)
		(entry.apply as Callable).call()
	return report

## Closes the hold and drops what it held without applying any of it.
func discard_inbound_for_validation() -> int:
	var dropped := _held_inbound.size()
	_inbound_hold_open = false
	_held_inbound = []
	_inbound_discarded += dropped
	return dropped

func _hold_inbound(kind: String, apply: Callable) -> bool:
	if not _inbound_hold_open:
		return false
	_held_inbound.append({"kind": kind, "apply": apply, "session_id": GameSession.session_id,
		"peer_id": NetworkManager.local_peer_id()})
	return true

func request_equip(instance_id: String) -> bool:
	return _submit(CommandType.EQUIP, instance_id, -1, &"", "", 1)

func request_unequip(slot: int) -> bool:
	return _submit(CommandType.UNEQUIP, "", slot, &"", "", 1)

func request_use_item(item_id: StringName) -> bool:
	return _submit(CommandType.USE_ITEM, "", -1, item_id, "", 1)

func request_transfer(direction: int, item_id: StringName, amount: int, instance_id: String = "") -> void:
	_submit(CommandType.TRANSFER, "", direction, item_id, instance_id, amount)

## A missing amount drops the full stack observed by this owner.
func request_drop_slot(inventory_kind: int, from: int, amount: int = -1) -> int:
	if amount == -1:
		var inventory := PlayerItemCommandService.slot_inventory(GameSession.get_local_player(), inventory_kind)
		var stack := inventory.get_slot(from) if inventory != null else null
		if stack == null:
			return -1
		amount = stack.quantity
	return request_slot_command(PlayerItemCommandService.SlotAction.DROP, inventory_kind, from, -1, amount)

## Submits a local owner's intent and returns its sequence, or -1 if unavailable.
func request_slot_command(action: int, inventory_kind: int, from: int = -1, to: int = -1, amount: int = 0) -> int:
	var command := make_slot_intent(action, inventory_kind, from, to, amount)
	if command.is_empty():
		return -1
	if NetworkManager.is_authoritative_simulation():
		_execute_slot(NetworkManager.local_peer_id(), command, true)
	elif NetworkManager.is_session_connected():
		if rpc_id(1, &"_request_slot_command", command) != OK:
			return -1
	else:
		return -1
	return command.sequence

func make_slot_intent(action: int, inventory_kind: int, from: int, to: int, amount: int = 0) -> Dictionary:
	var player := GameSession.get_local_player()
	var world := GameSession.get_peer_world(NetworkManager.local_peer_id())
	var inventory := PlayerItemCommandService.slot_inventory(player, inventory_kind)
	if world == null or inventory == null or GameSession.session_id.is_empty():
		return {}
	var destination := inventory
	if PlayerItemCommandService.storage_action(action):
		if action != PlayerItemCommandService.SlotAction.DEPOSIT:
			inventory = GameSession.settlement.storage
		if action != PlayerItemCommandService.SlotAction.WITHDRAW:
			destination = GameSession.settlement.storage
	var command := {
		"owner_player_id": String(GameSession.get_local_player_id()), "session_id": GameSession.session_id,
		"world_id": String(world.world_id), "world_revision": world.revision,
		"revision": player.item_state_revision, "sequence": _next_sequence(),
		"action": action, "inventory": inventory_kind, "from": from, "to": to, "amount": amount,
		"source": PlayerItemCommandService.slot_fingerprint(inventory.get_slot(from)),
		"target": PlayerItemCommandService.slot_fingerprint(destination.get_slot(to)),
	}
	if action == PlayerItemCommandService.SlotAction.AUTO_DEPOSIT:
		command["settlement_revision"] = GameSession.settlement.revision
	return command

@rpc("any_peer", "call_remote", "reliable")
func _request_slot_command(command: Dictionary) -> void:
	if not NetworkManager.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender <= 1 or not NetworkManager.has_peer(sender) or not GameSession.has_player(sender) or NetworkManager.player_id_for_peer(sender) != GameSession.get_player_id(sender):
		return
	_execute_slot(sender, command, false)

func _execute_slot(peer_id: int, command: Dictionary, local: bool) -> void:
	var sequence: Variant = command.get("sequence")
	if not sequence is int:
		return
	var result := GameSession.execute_slot_command(peer_id, command) if _accept_sequence(peer_id, sequence) else CommandResult.make(false, "Stale slot command sequence")
	if result.success:
		_send_owner_snapshot(peer_id)
	if local:
		slot_result.emit(sequence, result.success, result.message)
	elif NetworkManager.can_send_to_peer(peer_id):
		_receive_slot_result.rpc_id(peer_id, sequence, result.success, result.message)

@rpc("authority", "call_remote", "reliable")
func _receive_slot_result(sequence: int, success: bool, message: String) -> void:
	if NetworkManager.is_server() or _hold_inbound("slot_result", _apply_slot_result.bind(sequence, success, message)):
		return
	_apply_slot_result(sequence, success, message)

func _apply_slot_result(sequence: int, success: bool, message: String) -> void:
	slot_result.emit(sequence, success, message)

func _submit(
	command_type: CommandType,
	identity: String,
	option: int,
	item_id: StringName,
	instance_id: String,
	amount: int
) -> bool:
	if NetworkManager.is_authoritative_simulation():
		_server_execute(NetworkManager.local_peer_id(), command_type, identity, option, item_id, instance_id, amount, _next_sequence(), true)
		return true
	if not NetworkManager.is_session_connected() or _pending_item_types.has(command_type):
		return false
	var sent := rpc_id(1, &"_request_item_command", int(command_type), identity, option, item_id, instance_id, amount, _next_sequence())
	if sent != OK:
		return false
	# Existing result packets identify the action type. Single flight per type
	# also keeps a quick-item shortcut from completing a different UI request.
	if command_type != CommandType.TRANSFER:
		_pending_item_types[command_type] = true
	return true

@rpc("any_peer", "call_remote", "reliable")
func _request_item_command(
	command_type: int,
	identity: String,
	option: int,
	item_id: StringName,
	instance_id: String,
	amount: int,
	sequence: int
) -> void:
	if not NetworkManager.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender <= 1 or not NetworkManager.has_peer(sender) or not GameSession.has_player(sender) \
			or NetworkManager.player_id_for_peer(sender) != GameSession.get_player_id(sender):
		return
	if command_type < CommandType.EQUIP or command_type > CommandType.TRANSFER:
		return
	if not _accept_sequence(sender, sequence):
		_send_result(sender, command_type as CommandType, false, "Item command rejected: stale sequence")
		return
	_server_execute(sender, command_type as CommandType, identity, option, item_id, instance_id, amount, sequence, false)

func _server_execute(
	peer_id: int,
	command_type: CommandType,
	identity: String,
	option: int,
	item_id: StringName,
	instance_id: String,
	amount: int,
	sequence: int,
	local_result: bool
) -> void:
	if not NetworkManager.is_authoritative_simulation():
		return
	if local_result and not _accept_sequence(peer_id, sequence):
		_emit_result(command_type, false, "Item command rejected: stale sequence")
		return
	var runtime := GameSession.get_player_runtime(peer_id)
	var actor := _player_actor(peer_id)
	var world_check := CommandResult.make(true)
	if command_type != CommandType.TRANSFER and NetworkManager.is_multiplayer_active():
		world_check = NetworkManager._validate_authoritative_world_interaction(peer_id)
	var result: CommandResult
	if not GameSession.has_player(peer_id) or GameSession.get_player_id(peer_id).is_empty():
		result = CommandResult.make(false, "Unknown item command player")
	elif actor == null:
		result = CommandResult.make(false, "Item command player actor is unavailable")
	elif runtime == null or runtime.life_phase != PlayerRuntimeState.LifePhase.ALIVE or actor.is_death_handled():
		result = CommandResult.make(false, "Only a living player can use item commands")
	elif command_type == CommandType.USE_ITEM and actor.hurt.is_active():
		result = CommandResult.make(false, "Quick items are unavailable while hurt")
	elif command_type == CommandType.USE_ITEM and actor.dodge.is_active():
		result = CommandResult.make(false, "Quick items are unavailable while dodging")
	elif not world_check.success:
		result = world_check
	elif command_type == CommandType.TRANSFER and not GameSession.is_peer_in_settlement(peer_id):
		result = CommandResult.make(false, "Storage transfer requires settlement state")
	elif command_type == CommandType.TRANSFER and not _can_access_storage(actor):
		result = CommandResult.make(false, "HUD_STORAGE_RANGE")
	elif GameSession.phase not in [GameSession.Phase.SETTLEMENT, GameSession.Phase.ADVENTURE]:
		result = CommandResult.make(false, "Item commands are unavailable in this phase")
	else:
		match command_type:
			CommandType.EQUIP:
				result = GameSession.execute_equip_command(peer_id, identity)
			CommandType.UNEQUIP:
				result = GameSession.execute_unequip_command(peer_id, option)
			CommandType.USE_ITEM:
				result = GameSession.execute_use_item_command(peer_id, item_id, actor.survival, actor.effects)
			CommandType.TRANSFER:
				result = GameSession.execute_item_transfer_command(peer_id, option, item_id, instance_id, amount)
	if result.success:
		_send_owner_snapshot(peer_id)
	if local_result:
		_emit_result(command_type, result.success, result.message)
	else:
		_send_result(peer_id, command_type, result.success, result.message)

func _can_access_storage(actor: PlayerActor) -> bool:
	if NetworkManager.is_multiplayer_active() and not NetworkManager.is_peer_world_ready(actor.peer_id):
		return false
	var chest := actor.get_parent().get_node_or_null("storage_chest") as InteractionTarget
	return chest != null and chest.enabled and chest.is_in_range(actor)

func _player_actor(peer_id: int) -> PlayerActor:
	for candidate in get_tree().get_nodes_in_group(&"player"):
		if candidate is PlayerActor and candidate.peer_id == peer_id and candidate.is_simulation_authority():
			return candidate
	return null

func _on_player_item_state_changed(player_id: StringName, _revision: int) -> void:
	if not NetworkManager.is_server():
		return
	var peer_id := NetworkManager.peer_id_for_player(player_id)
	if peer_id > 1 and NetworkManager.is_peer_world_ready(peer_id):
		_send_owner_snapshot(peer_id)

## Reliable and ordered with casts and potions on the owner item channel.
func _on_player_mana_regenerated(peer_id: int, revision: int, mana: float) -> void:
	if peer_id > 1 and NetworkManager.is_peer_world_ready(peer_id) and NetworkManager.can_send_to_peer(peer_id):
		_receive_mana_regeneration.rpc_id(peer_id, revision, mana)

@rpc("authority", "call_remote", "reliable")
func _receive_mana_regeneration(revision: int, mana: float) -> void:
	if NetworkManager.is_server() or _hold_inbound("mana_regeneration", _apply_mana_regeneration.bind(revision, mana)):
		return
	_apply_mana_regeneration(revision, mana)

func _apply_mana_regeneration(revision: int, mana: float) -> void:
	var player := GameSession.get_local_player()
	if player != null and NetworkManager.is_session_connected():
		player.apply_mana_regeneration(revision, mana)

func _on_peer_world_ready(peer_id: int) -> void:
	if NetworkManager.is_server():
		_send_owner_snapshot(peer_id, true)

func _send_owner_snapshot(peer_id: int, force: bool = false) -> void:
	if peer_id <= 1 or not NetworkManager.can_send_to_peer(peer_id):
		return
	var snapshot := GameSession.make_player_item_snapshot(peer_id)
	if snapshot == null or not snapshot.error_message.is_empty():
		return
	if not force and _last_sent_revisions.get(peer_id, -1) == snapshot.revision:
		return
	_last_sent_revisions[peer_id] = snapshot.revision
	_receive_item_snapshot.rpc_id(peer_id, snapshot.to_payload())

func _on_peer_left(peer_id: int) -> void:
	_last_command_sequences.erase(peer_id)
	_last_sent_revisions.erase(peer_id)

func _accept_sequence(peer_id: int, sequence: int) -> bool:
	if peer_id <= 0 or sequence <= 0 or sequence > 0x7fffffff:
		return false
	var previous: int = _last_command_sequences.get(peer_id, 0)
	if sequence <= previous:
		return false
	_last_command_sequences[peer_id] = sequence
	return true

func _next_sequence() -> int:
	_next_local_sequence += 1
	if _next_local_sequence <= 0 or _next_local_sequence > 0x7fffffff:
		_next_local_sequence = 1
	return _next_local_sequence

func _send_result(peer_id: int, command_type: CommandType, success: bool, message: String) -> void:
	if NetworkManager.can_send_to_peer(peer_id):
		_receive_command_result.rpc_id(peer_id, int(command_type), success, message)

func _emit_result(command_type: CommandType, success: bool, message: String) -> void:
	GameSession.last_message = message
	match command_type:
		CommandType.EQUIP:
			equip_result.emit(success, message)
		CommandType.UNEQUIP:
			unequip_result.emit(success, message)
		CommandType.USE_ITEM:
			use_item_result.emit(success, message)
		CommandType.TRANSFER:
			transfer_result.emit(success, message)

@rpc("authority", "call_remote", "reliable")
func _receive_item_snapshot(payload: Dictionary) -> void:
	if NetworkManager.is_server() or _hold_inbound("item_snapshot", _apply_item_snapshot.bind(payload)):
		return
	_apply_item_snapshot(payload)

func _apply_item_snapshot(payload: Dictionary) -> void:
	var snapshot := PlayerItemStateSnapshot.from_payload(payload, ContentRegistry, GameSession.get_local_player_id())
	if snapshot.error_message.is_empty():
		# World-ready resends the bag even if only mana changed during travel.
		if not GameSession.apply_player_item_network_snapshot(snapshot):
			_apply_mana_regeneration(snapshot.revision, snapshot.mana)

@rpc("authority", "call_remote", "reliable")
func _receive_command_result(command_type: int, success: bool, message: String) -> void:
	if command_type < CommandType.EQUIP or command_type > CommandType.TRANSFER:
		return
	if _hold_inbound("command_result", _apply_command_result.bind(command_type, success, message)):
		return
	_apply_command_result(command_type, success, message)

func _apply_command_result(command_type: int, success: bool, message: String) -> void:
	if command_type != CommandType.TRANSFER and not _pending_item_types.erase(command_type):
		return
	_emit_result(command_type as CommandType, success, message)
