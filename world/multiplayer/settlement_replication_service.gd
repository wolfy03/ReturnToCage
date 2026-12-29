class_name SettlementReplicationService
extends Node

signal craft_result(success: bool, message: String)
signal furniture_result(success: bool, kind_or_error: String)
signal facility_upgrade_result(success: bool, message: String)

enum CommandType { CRAFT, UPGRADE_FACILITY, FURNITURE = 4, CAGE_RECOVERY, CAGE_THIRST }
const FURNITURE_PREFIX := "cage/"
const RECOVERY_PREFIX := "cage/use/"
const SLEEP_HEAL := 5.0
const BITE_HUNGER := 10.0
const SIP_THIRST := 10.0
# v21 receivers prior to STEP 5.2 discard types outside the settlement enum.
# These owner-only extension messages use the existing reliable RPC signature.
const QUEST_INTENT_RESULT := 2
const QUEST_INTENT_CAPABILITY := 3

func send_quest_intent_reply(peer_id: int, result: QuestIntentResult = null) -> void:
	if not NetworkManager.is_server() or not NetworkManager.can_send_to_peer(peer_id):
		return
	if result == null:
		_receive_command_result.rpc_id(peer_id, QUEST_INTENT_CAPABILITY, true, "")
	else:
		_receive_command_result.rpc_id(peer_id, QUEST_INTENT_RESULT, result.success, result.encode())

static var _next_local_sequence: int = 0
static var _last_command_sequences: Dictionary[int, int] = {}

var _flush_scheduled: bool = false
var _last_settlement_revision: int = -1
var _last_progression_revision: int = -1
var _last_recovery_frame: Dictionary[int, int] = {}

func _ready() -> void:
	add_to_group(&"settlement_replication_service")
	GameSession.settlement_state_changed.connect(_on_shared_state_changed)
	GameSession.shared_progression_changed.connect(_on_shared_state_changed)
	NetworkManager.peer_world_ready.connect(_on_peer_world_ready)
	NetworkManager.peer_left.connect(_on_peer_left)

func _exit_tree() -> void:
	if GameSession.settlement_state_changed.is_connected(_on_shared_state_changed):
		GameSession.settlement_state_changed.disconnect(_on_shared_state_changed)
	if GameSession.shared_progression_changed.is_connected(_on_shared_state_changed):
		GameSession.shared_progression_changed.disconnect(_on_shared_state_changed)
	if NetworkManager.peer_world_ready.is_connected(_on_peer_world_ready):
		NetworkManager.peer_world_ready.disconnect(_on_peer_world_ready)
	if NetworkManager.peer_left.is_connected(_on_peer_left):
		NetworkManager.peer_left.disconnect(_on_peer_left)

func request_craft(recipe_id: StringName) -> void:
	var sequence := _next_sequence()
	if NetworkManager.is_authoritative_simulation():
		_server_execute(CommandType.CRAFT, NetworkManager.local_peer_id(), GameSession.get_local_player_id(), recipe_id, sequence, true)
	elif NetworkManager.is_session_connected():
		_request_craft.rpc_id(1, recipe_id, sequence)

func request_furniture(kind: String) -> void:
	var sequence := _next_sequence()
	if NetworkManager.is_authoritative_simulation():
		_server_execute(CommandType.FURNITURE, NetworkManager.local_peer_id(), GameSession.get_local_player_id(), kind, sequence, true)
	elif NetworkManager.is_session_connected():
		_request_craft.rpc_id(1, StringName(FURNITURE_PREFIX + kind), sequence)
	else:
		furniture_result.emit(false, "Not connected")

## Reuse the reliable furniture channel. Owners only request a single tick,
## never a quantity, a target player or a continuing regeneration effect.
func request_cage_recovery(kind: StringName) -> void:
	if kind not in [&"bed", &"dish", &"waterer"]:
		return
	if NetworkManager.is_authoritative_simulation():
		_recover(NetworkManager.local_peer_id(), kind)
	elif NetworkManager.is_session_connected():
		_request_craft.rpc_id(1, StringName(RECOVERY_PREFIX + String(kind)), _next_sequence())

func request_cage_status(kind: StringName) -> void:
	# Natural drain runs only on the host. Refresh before the first bite or sip.
	if not NetworkManager.is_authoritative_simulation() and NetworkManager.is_session_connected():
		var query := "water_status" if kind == &"waterer" else "status"
		_request_craft.rpc_id(1, StringName(RECOVERY_PREFIX + query), _next_sequence())

func _send_cage_status(peer_id: int, survival: SurvivalComponent, water: bool) -> void:
	if peer_id != NetworkManager.local_peer_id():
		var result := CommandType.CAGE_THIRST if water else CommandType.CAGE_RECOVERY
		_send_result(peer_id, result, true, str(survival.thirst if water else survival.hunger))

func _recover(peer_id: int, kind: StringName) -> void:
	if not NetworkManager.is_authoritative_simulation() or not GameSession.is_peer_in_settlement(peer_id):
		return
	if NetworkManager.is_multiplayer_active() and not NetworkManager.is_peer_world_ready(peer_id):
		return
	var actor := NetworkManager.authoritative_actor(peer_id)
	if actor == null or not actor.has_current_life() or actor.is_death_handled() or actor.health.current_health <= 0:
		return
	var door := actor.get_parent().get_node_or_null("cage_door") as InteractionTarget
	if door == null or not door.is_in_range(actor):
		return
	if kind in [&"status", &"water_status"]:
		_send_cage_status(peer_id, actor.survival, kind == &"water_status")
		return
	# Allow a little delivery jitter, but never a burst of grants or a replay.
	var frame := Engine.get_physics_frames()
	if frame - _last_recovery_frame.get(peer_id, -Engine.physics_ticks_per_second) < Engine.physics_ticks_per_second * 0.85:
		return
	_last_recovery_frame[peer_id] = frame
	if kind == &"bed":
		if actor.health.current_health < actor.health.max_health:
			actor.health.heal(SLEEP_HEAL)
	elif kind in [&"dish", &"waterer"]:
		var survival := actor.survival
		var water := kind == &"waterer"
		if water and survival.thirst < survival.config.max_thirst:
			survival.set_values(survival.hunger, survival.thirst + SIP_THIRST)
		elif not water and survival.hunger < survival.config.max_hunger:
			survival.set_values(survival.hunger + BITE_HUNGER, survival.thirst)
		_send_cage_status(peer_id, survival, water)

func request_upgrade_facility(facility_id: StringName) -> void:
	var sequence := _next_sequence()
	if NetworkManager.is_authoritative_simulation():
		_server_execute(CommandType.UPGRADE_FACILITY, NetworkManager.local_peer_id(), GameSession.get_local_player_id(), facility_id, sequence, true)
	elif NetworkManager.is_session_connected():
		_request_upgrade_facility.rpc_id(1, facility_id, sequence)

@rpc("any_peer", "call_remote", "reliable")
func _request_craft(recipe_id: StringName, sequence: int) -> void:
	if String(recipe_id).begins_with(RECOVERY_PREFIX):
		_server_receive(CommandType.CAGE_RECOVERY, String(recipe_id).trim_prefix(RECOVERY_PREFIX), sequence)
	elif String(recipe_id).begins_with(FURNITURE_PREFIX):
		_server_receive(CommandType.FURNITURE, String(recipe_id).trim_prefix(FURNITURE_PREFIX), sequence)
	else:
		_server_receive(CommandType.CRAFT, recipe_id, sequence)

@rpc("any_peer", "call_remote", "reliable")
func _request_upgrade_facility(facility_id: StringName, sequence: int) -> void:
	_server_receive(CommandType.UPGRADE_FACILITY, facility_id, sequence)

func _server_receive(command_type: CommandType, target_id: StringName, sequence: int) -> void:
	if not NetworkManager.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	var player_id := NetworkManager.player_id_for_peer(sender)
	if sender <= 1 or not NetworkManager.has_peer(sender) or not GameSession.has_player(sender) or player_id.is_empty():
		return
	if not _accept_sequence(sender, sequence):
		_send_result(sender, command_type, false, "Settlement command rejected: stale sequence")
		return
	if command_type == CommandType.CAGE_RECOVERY:
		if target_id in [&"bed", &"dish", &"waterer", &"status", &"water_status"]:
			_recover(sender, target_id)
		return
	_server_execute(command_type, sender, player_id, target_id, sequence, false)

func _server_execute(
	command_type: CommandType,
	peer_id: int,
	player_id: StringName,
	target_id: StringName,
	sequence: int,
	local_result: bool
) -> void:
	if not NetworkManager.is_authoritative_simulation():
		return
	if local_result and not _accept_sequence(peer_id, sequence):
		_emit_result(command_type, false, "Settlement command rejected: stale sequence")
		return
	var runtime := GameSession.get_player_runtime(peer_id)
	var actor := _settlement_actor(peer_id)
	var result: CommandResult
	if player_id.is_empty() or not GameSession.has_player(peer_id):
		result = CommandResult.make(false, "Unknown settlement command player")
	elif actor == null:
		result = CommandResult.make(false, "Settlement command player actor is unavailable")
	elif not GameSession.is_peer_in_settlement(peer_id) \
			or (NetworkManager.is_multiplayer_active() and not NetworkManager.is_peer_world_ready(peer_id)):
		result = CommandResult.make(false, "Settlement command player is not ready in the settlement")
	elif runtime == null or runtime.life_phase != PlayerRuntimeState.LifePhase.ALIVE:
		result = CommandResult.make(false, "Only a living player can use settlement commands")
	elif GameSession.phase != GameSession.Phase.SETTLEMENT:
		result = CommandResult.make(false, "Settlement commands require settlement state")
	elif command_type == CommandType.FURNITURE:
		result = CraftingService.craft_furniture(String(target_id), GameSession.settlement, local_result and GameSession.debug_ignore_materials)
		if result.success:
			result.message = String(target_id)
	elif not _at_workbench(actor):
		result = CommandResult.make(false, "Move closer to the workbench")
	elif command_type == CommandType.CRAFT:
		result = GameSession.execute_craft_command(target_id, player_id)
		if result.success and result.message.is_empty():
			result.message = "Crafted %s" % target_id
		elif result.message == "inventory full":
			var recipe := ContentRegistry.get_definition(target_id) as RecipeDefinition
			if recipe != null and recipe.output_to_player_inventory:
				result.message = "INVENTORY_MAIN_BAG_FULL"
	else:
		result = GameSession.execute_facility_upgrade_command(target_id, player_id)
	GameSession.publish_after_gameplay_events(func() -> void:
		if result.success:
			# Both domain commits finish before either reliable mirror is sent.
			_broadcast_current_state()
		if local_result:
			_emit_result(command_type, result.success, result.message)
		else:
			_send_result(peer_id, command_type, result.success, result.message)
	)

func _settlement_actor(peer_id: int) -> PlayerActor:
	for candidate in get_tree().get_nodes_in_group(&"player"):
		if candidate is PlayerActor and candidate.peer_id == peer_id and candidate.is_simulation_authority():
			return candidate
	return null

func _at_workbench(actor: PlayerActor) -> bool:
	var bench := actor.get_parent().get_node_or_null("workbench") as InteractionTarget
	return bench != null and bench.enabled and bench.is_in_range(actor)

func _accept_sequence(peer_id: int, sequence: int) -> bool:
	if peer_id <= 0 or sequence <= 0 or sequence > 0x7fffffff:
		return false
	var previous: int = _last_command_sequences.get(peer_id, 0)
	if sequence <= previous:
		return false
	# Consume a valid sequence before gameplay validation so a replay cannot
	# become valid later after phase/resources change.
	_last_command_sequences[peer_id] = sequence
	return true

func _next_sequence() -> int:
	_next_local_sequence += 1
	if _next_local_sequence <= 0 or _next_local_sequence > 0x7fffffff:
		_next_local_sequence = 1
	return _next_local_sequence

func _on_shared_state_changed(_revision: int) -> void:
	if not NetworkManager.is_authoritative_simulation() or _flush_scheduled:
		return
	_flush_scheduled = true
	call_deferred("_flush_shared_state")

func _flush_shared_state() -> void:
	_flush_scheduled = false
	if NetworkManager.is_authoritative_simulation():
		_broadcast_current_state()

func _broadcast_current_state() -> void:
	var settlement_snapshot := GameSession.make_settlement_snapshot()
	var progression_snapshot := GameSession.make_shared_progression_snapshot()
	if settlement_snapshot == null or progression_snapshot == null:
		return
	if settlement_snapshot.revision == _last_settlement_revision \
			and progression_snapshot.revision == _last_progression_revision:
		return
	_last_settlement_revision = settlement_snapshot.revision
	_last_progression_revision = progression_snapshot.revision
	for peer_id in NetworkManager.all_ready_remote_peer_ids():
		_send_current_to_peer(peer_id, settlement_snapshot, progression_snapshot)

func _on_peer_world_ready(peer_id: int) -> void:
	if not NetworkManager.is_server() or not NetworkManager.can_send_to_peer(peer_id):
		return
	var settlement_snapshot := GameSession.make_settlement_snapshot()
	var progression_snapshot := GameSession.make_shared_progression_snapshot()
	if settlement_snapshot != null and progression_snapshot != null:
		_send_current_to_peer(peer_id, settlement_snapshot, progression_snapshot)

func _send_current_to_peer(
	peer_id: int,
	settlement_snapshot: SettlementStateSnapshot,
	progression_snapshot: SharedProgressionSnapshot
) -> void:
	if not NetworkManager.can_send_to_peer(peer_id):
		return
	_receive_settlement_snapshot.rpc_id(peer_id, settlement_snapshot.to_payload())
	_receive_progression_snapshot.rpc_id(peer_id, progression_snapshot.to_payload())

func _on_peer_left(peer_id: int) -> void:
	_last_command_sequences.erase(peer_id)
	_last_recovery_frame.erase(peer_id)

func _send_result(peer_id: int, command_type: CommandType, success: bool, message: String) -> void:
	if NetworkManager.can_send_to_peer(peer_id):
		_receive_command_result.rpc_id(peer_id, int(command_type), success, message)

func _emit_result(command_type: CommandType, success: bool, message: String) -> void:
	if command_type == CommandType.FURNITURE:
		furniture_result.emit(success, message)
		return
	GameSession.last_message = message
	if command_type == CommandType.CRAFT:
		craft_result.emit(success, message)
	else:
		facility_upgrade_result.emit(success, message)

@rpc("authority", "call_remote", "reliable")
func _receive_settlement_snapshot(payload: Dictionary) -> void:
	if NetworkManager.is_server():
		return
	var snapshot := SettlementStateSnapshot.from_payload(payload, ContentRegistry)
	if snapshot.error_message.is_empty():
		GameSession.apply_settlement_network_snapshot(snapshot)

@rpc("authority", "call_remote", "reliable")
func _receive_progression_snapshot(payload: Dictionary) -> void:
	if NetworkManager.is_server():
		return
	var snapshot := SharedProgressionSnapshot.from_payload(payload, ContentRegistry)
	if snapshot.error_message.is_empty():
		GameSession.apply_shared_progression_network_snapshot(snapshot)

@rpc("authority", "call_remote", "reliable")
func _receive_command_result(command_type: int, success: bool, message: String) -> void:
	if command_type in [CommandType.CAGE_RECOVERY, CommandType.CAGE_THIRST]:
		if success and NetworkManager.is_session_connected() and not NetworkManager.is_server() \
				and message.is_valid_float() and is_finite(message.to_float()) and GameSession.player != null:
			var config := GameSession.get_start_definition().survival_config
			if command_type == CommandType.CAGE_THIRST:
				GameSession.player.survival.thirst = clampf(message.to_float(),0.0,config.max_thirst)
			else:
				GameSession.player.survival.hunger = clampf(message.to_float(),0.0,config.max_hunger)
		return
	if command_type in [QUEST_INTENT_RESULT, QUEST_INTENT_CAPABILITY]:
		if NetworkManager.is_server() or not NetworkManager.is_session_connected():
			return
		var quests := get_tree().get_first_node_in_group(&"quest_replication_service") as QuestReplicationService
		if quests != null:
			if command_type == QUEST_INTENT_CAPABILITY and success and message.is_empty():
				quests.mark_intent_results_supported()
			elif command_type == QUEST_INTENT_RESULT:
				quests.accept_intent_reply(success, message)
		return
	if command_type not in CommandType.values():
		return
	_emit_result(command_type as CommandType, success, message)
