class_name NetworkPlayerComponent
extends Node

const SNAPSHOT_INTERVAL := 1.0 / 20.0
## Stamina changes slowly compared to position, so the combat mirror runs at a
## lower rate on its own unreliable channel instead of riding the reliable
## runtime snapshot.
const COMBAT_STATE_INTERVAL := 0.1
## A lost final unreliable packet must not leave a mirror stale forever.
const COMBAT_HEARTBEAT_INTERVAL := 0.5
const INTERPOLATION_SPEED := 14.0
const TELEPORT_DISTANCE := 500.0
## A jump is one key press, but move commands travel unreliably: a press carried
## by a single packet is lost with that packet. The sender keeps the flag raised
## for this long and the receiver acts on its rising edge only, so one press is
## still exactly one jump request. The wire format is unchanged.
const JUMP_RESEND_SECONDS := 0.15

var actor: PlayerActor
var input: PlayerInputComponent
var movement: MovementComponent
var _local_sequence: int = 0
var _last_received_sequence: int = -1
var _jump_resend_remaining: float = 0.0
var _last_received_jump: bool = false
var _snapshot_sequence: int = 0
var _snapshot_accumulator: float = 0.0
var _combat_sequence: int = 0
var _combat_accumulator: float = 0.0
var _combat_since_send: float = 0.0
var _has_sent_combat: bool = false
var _last_sent_stamina: float = 0.0
var _last_sent_max_stamina: float = 0.0
var displayed_weapon_id: StringName
var _has_snapshot: bool = false
## Skips repeated stationary transforms between heartbeats (host only).
var _transform_gate := StationarySnapshotGate.new()
## Diagnostics only: how many transform snapshots this actor applied, and how many
## it ignored because their sequence was not newer than the last applied one.
var snapshots_applied: int = 0
var snapshots_stale: int = 0
## Diagnostics only: of the applied (and, on the Host, the produced) snapshots, how many carried a
## horizontal speed; and on the Host, how
## many move commands this actor accepted and how many of them had the jump flag raised. Move commands and
## transform snapshots are unreliable: these say what actually arrived.
var snapshots_moving: int = 0
var snapshots_moving_produced: int = 0
var move_commands_received: int = 0
var jump_flags_received: int = 0
var _target_position: Vector2
var _target_depth_motion := Vector2.ZERO
var _target_velocity: Vector2
var _target_facing: float = 1.0
var _target_movement_mode: int = MovementComponent.Mode.AIR

func configure(p_actor: PlayerActor, p_input: PlayerInputComponent, p_movement: MovementComponent) -> void:
	actor = p_actor
	input = p_input
	movement = p_movement
	var reads_local_input := actor.is_local_player()
	# The Host also has a separate authoritative receiver for its own local commands.
	var local_buffer := actor.input_buffer if actor.is_simulation_authority() and actor.peer_id == NetworkManager.local_peer_id() else null
	input.configure_input(reads_local_input, actor.is_simulation_authority(), local_buffer)
	var runtime := GameSession.get_player_runtime(actor.peer_id)
	if runtime != null:
		_local_sequence = runtime.move_input_sequence
		_snapshot_sequence = runtime.transform_sequence
	NetworkManager.player_transform_snapshot_received.connect(_on_transform_snapshot_received)
	NetworkManager.player_runtime_snapshot_received.connect(_on_runtime_snapshot_received)
	NetworkManager.player_combat_runtime_snapshot_received.connect(_on_combat_runtime_snapshot_received)
	if actor.is_simulation_authority() and NetworkManager.is_server():
		NetworkManager.player_move_command_received.connect(_on_move_command_received)
		GameSession.player_health_changed.connect(_on_player_health_changed)
		GameSession.player_life_changed.connect(_on_player_life_changed)
		NetworkManager.peer_world_ready.connect(_on_peer_world_ready)
		call_deferred("_broadcast_runtime_snapshot")

func _exit_tree() -> void:
	if NetworkManager.player_transform_snapshot_received.is_connected(_on_transform_snapshot_received):
		NetworkManager.player_transform_snapshot_received.disconnect(_on_transform_snapshot_received)
	if NetworkManager.player_runtime_snapshot_received.is_connected(_on_runtime_snapshot_received):
		NetworkManager.player_runtime_snapshot_received.disconnect(_on_runtime_snapshot_received)
	if NetworkManager.player_combat_runtime_snapshot_received.is_connected(_on_combat_runtime_snapshot_received):
		NetworkManager.player_combat_runtime_snapshot_received.disconnect(_on_combat_runtime_snapshot_received)
	if NetworkManager.player_move_command_received.is_connected(_on_move_command_received):
		NetworkManager.player_move_command_received.disconnect(_on_move_command_received)
	if GameSession.player_health_changed.is_connected(_on_player_health_changed):
		GameSession.player_health_changed.disconnect(_on_player_health_changed)
	if GameSession.player_life_changed.is_connected(_on_player_life_changed):
		GameSession.player_life_changed.disconnect(_on_player_life_changed)
	if NetworkManager.peer_world_ready.is_connected(_on_peer_world_ready):
		NetworkManager.peer_world_ready.disconnect(_on_peer_world_ready)

func _process(delta: float) -> void:
	if actor == null or not NetworkManager.is_multiplayer_active() or not actor.is_local_player():
		return
	if not NetworkManager.is_local_world_ready():
		input.take_jump_pressed()
		_jump_resend_remaining = 0.0
		return
	if actor.is_simulation_authority():
		input.take_jump_pressed()
		_jump_resend_remaining = 0.0
		return
	_local_sequence += 1
	var runtime := GameSession.get_player_runtime(actor.peer_id)
	if runtime != null:
		runtime.move_input_sequence = _local_sequence
	# Keep sending sequenced neutral moves while blocked so the server
	# replaces the last movement command without a new UI authority RPC.
	var command := outgoing_move_command(input.take_local_move_command(_local_sequence), delta)
	if command.is_valid_after(_local_sequence - 1):
		NetworkManager.submit_player_move_input(
			actor.peer_id, command.sequence, command.move_axis, command.vertical_axis, command.jump_pressed
		)

## Raises the jump flag on the commands that follow a press. A blocked UI
## cancels the window: its neutral packets must not carry an old press.
func outgoing_move_command(command: PlayerMoveCommand, delta: float) -> PlayerMoveCommand:
	if LocalInputContext.is_gameplay_blocked():
		_jump_resend_remaining = 0.0
	elif command.jump_pressed:
		_jump_resend_remaining = JUMP_RESEND_SECONDS
	elif _jump_resend_remaining > 0.0:
		_jump_resend_remaining = maxf(0.0, _jump_resend_remaining - delta)
		command.jump_pressed = _jump_resend_remaining > 0.0
	return command

## The host half of the same contract: a run of raised flags is one press, and
## it starts at whichever command of the run arrives first.
func incoming_move_command(command: PlayerMoveCommand) -> PlayerMoveCommand:
	var raised := command.jump_pressed
	command.jump_pressed = raised and not _last_received_jump
	_last_received_jump = raised
	return command

func server_snapshot_tick(delta: float) -> void:
	if actor == null or not NetworkManager.is_multiplayer_active() or not NetworkManager.is_server():
		return
	if not NetworkManager.is_peer_replication_ready(actor.peer_id):
		return
	_snapshot_accumulator += delta
	if _snapshot_accumulator < SNAPSHOT_INTERVAL:
		return
	_snapshot_accumulator = fmod(_snapshot_accumulator, SNAPSHOT_INTERVAL)
	var world_id := GameSession.get_peer_world_id(actor.peer_id)
	var depth_motion := Vector2(movement.depth, movement.depth_speed)
	var weapon := actor.combat.equipped_weapon()
	var weapon_id := weapon.id if weapon != null else &""
	var state := [StationarySnapshotGate.quantize(depth_motion), StationarySnapshotGate.quantize(actor.global_position), StationarySnapshotGate.quantize(actor.velocity),
		actor.facing, int(movement.mode), world_id, weapon_id]
	if not _transform_gate.due(state, NetworkManager.snapshot_audience.bind(world_id), SNAPSHOT_INTERVAL):
		return
	_snapshot_sequence += 1
	if absf(actor.velocity.x) > 5.0 or absf(movement.depth_speed) > 5.0:
		snapshots_moving_produced += 1
	var runtime := GameSession.get_player_runtime(actor.peer_id)
	if runtime != null:
		runtime.transform_sequence = _snapshot_sequence
	NetworkManager.broadcast_player_transform(
		actor.peer_id, actor.global_position, actor.velocity, actor.facing, int(movement.mode), _snapshot_sequence, depth_motion, weapon_id
	)

## Throttled combat mirror, driven from the same authoritative tick as the
## transform snapshot. A packet is only produced when the authoritative pair
## actually moved, or the bounded heartbeat is due. The same sequenced channel
## repairs loss even when the authoritative value has stopped changing.
func combat_snapshot_tick(delta: float) -> bool:
	if actor == null or not NetworkManager.is_multiplayer_active() or not NetworkManager.is_server():
		return false
	if not NetworkManager.is_peer_replication_ready(actor.peer_id):
		return false
	var runtime := GameSession.get_player_runtime(actor.peer_id)
	if runtime == null or runtime.combat == null:
		return false
	if not combat_snapshot_due(delta, runtime.combat.stamina, runtime.combat.max_stamina):
		return false
	_combat_sequence += 1
	var snapshot := PlayerCombatRuntimeSnapshot.new()
	snapshot.peer_id = actor.peer_id
	snapshot.stamina = runtime.combat.stamina
	snapshot.max_stamina = runtime.combat.max_stamina
	snapshot.sequence = _combat_sequence
	NetworkManager.broadcast_player_combat_runtime(actor.peer_id, snapshot.to_payload())
	mark_combat_sent(runtime.combat.stamina, runtime.combat.max_stamina)
	return true

func combat_snapshot_due(delta: float, stamina: float, maximum: float) -> bool:
	_combat_accumulator += delta
	_combat_since_send += delta
	if _combat_accumulator < COMBAT_STATE_INTERVAL:
		return false
	_combat_accumulator = fmod(_combat_accumulator, COMBAT_STATE_INTERVAL)
	return combat_state_changed(stamina, maximum) or _combat_since_send >= COMBAT_HEARTBEAT_INTERVAL

func combat_state_changed(stamina: float, maximum: float) -> bool:
	return not _has_sent_combat \
		or not is_equal_approx(stamina, _last_sent_stamina) \
		or not is_equal_approx(maximum, _last_sent_max_stamina)

func mark_combat_sent(stamina: float, maximum: float) -> void:
	_combat_since_send = 0.0
	_has_sent_combat = true
	_last_sent_stamina = stamina
	_last_sent_max_stamina = maximum

func presentation_tick(delta: float) -> void:
	if actor == null or actor.is_simulation_authority() or not _has_snapshot:
		return
	if actor.global_position.distance_to(_target_position) > TELEPORT_DISTANCE:
		actor.global_position = _target_position
		movement.depth = _target_depth_motion.x
	else:
		var weight := 1.0 - exp(-INTERPOLATION_SPEED * delta)
		actor.global_position = actor.global_position.lerp(_target_position, weight)
		movement.depth = lerpf(movement.depth, _target_depth_motion.x, weight)
	movement.depth_speed = _target_depth_motion.y
	actor.velocity = _target_velocity
	actor.facing = _target_facing
	movement.mode = _target_movement_mode as MovementComponent.Mode

func _on_player_health_changed(peer_id: int, _health: float, _max_health: float) -> void:
	if actor != null and peer_id == actor.peer_id:
		_broadcast_runtime_snapshot()

func _on_player_life_changed(peer_id: int, _life_id: int, _life_phase: int) -> void:
	if actor != null and peer_id == actor.peer_id:
		_broadcast_runtime_snapshot()

func _on_peer_world_ready(peer_id: int) -> void:
	# The central reliable roster RPC is queued before peer_world_ready. This
	# reliable health/life snapshot therefore cannot target a missing actor;
	# unreliable transforms remain behind the replication grace below.
	if not is_inside_tree() or actor == null or not actor.visible \
			or actor.process_mode == Node.PROCESS_MODE_DISABLED \
			or not GameSession.are_peers_in_same_world(actor.peer_id, peer_id):
		return
	_send_runtime_snapshot(peer_id)

func _runtime_snapshot() -> PlayerRuntimeSnapshot:
	if actor == null:
		return null
	var state := GameSession.get_player(actor.peer_id)
	var runtime := GameSession.get_player_runtime(actor.peer_id)
	if state == null or runtime == null:
		return null
	var snapshot := PlayerRuntimeSnapshot.new()
	snapshot.peer_id = actor.peer_id
	snapshot.health = state.health
	snapshot.max_health = maxf(1.0, state.stats.value(&"max_health"))
	snapshot.life_id = runtime.life_id
	snapshot.life_phase = runtime.life_phase
	snapshot.facing = actor.facing
	snapshot.stamina = runtime.combat.stamina
	snapshot.max_stamina = runtime.combat.max_stamina
	return snapshot

func _broadcast_runtime_snapshot() -> void:
	if not NetworkManager.is_server() or actor == null or not actor.visible \
			or actor.process_mode == Node.PROCESS_MODE_DISABLED \
			or not NetworkManager.is_peer_replication_ready(actor.peer_id):
		return
	var snapshot := _runtime_snapshot()
	if snapshot != null:
		NetworkManager.broadcast_player_runtime(actor.peer_id, snapshot.to_payload())
		# Respawn and max-stamina corrections must not be undone by a combat packet
		# that was already in flight on the other channel. Forcing the next throttled
		# tick to send republishes the corrected pair under a newer sequence.
		_has_sent_combat = false

func _send_runtime_snapshot(peer_id: int) -> void:
	if not NetworkManager.can_send_to_peer(peer_id):
		return
	var snapshot := _runtime_snapshot()
	if snapshot != null:
		NetworkManager.send_player_runtime_to_peer(actor.peer_id, peer_id, snapshot.to_payload())

func _on_move_command_received(
	peer_id: int, sequence: int, move_axis: float, vertical_axis: float, jump_pressed: bool
) -> void:
	if not actor.is_simulation_authority() or actor.peer_id != peer_id:
		return
	var command := PlayerMoveCommand.new(sequence, move_axis, vertical_axis, jump_pressed)
	if not command.is_valid_after(_last_received_sequence):
		return
	_last_received_sequence = sequence
	move_commands_received += 1
	if jump_pressed:
		jump_flags_received += 1
	input.apply_move_command(incoming_move_command(command))

func _on_transform_snapshot_received(
	peer_id: int,
	position: Vector2,
	replicated_velocity: Vector2,
	replicated_facing: float,
	movement_mode: int,
	sequence: int,
	depth_motion: Vector2,
	weapon_id: StringName
) -> void:
	if actor == null or actor.is_simulation_authority() or actor.peer_id != peer_id:
		return
	if sequence <= _snapshot_sequence:
		snapshots_stale += 1
		return
	if not NetworkProtocol.valid_snapshot(position, replicated_velocity, replicated_facing, movement_mode) \
			or not depth_motion.is_finite() or depth_motion.x < GroundSpace.BACK or depth_motion.x > GroundSpace.FRONT:
		return
	if not weapon_id.is_empty() and not ContentRegistry.get_definition(weapon_id) is WeaponDefinition:
		return
	displayed_weapon_id = weapon_id
	_snapshot_sequence = sequence
	snapshots_applied += 1
	if absf(replicated_velocity.x) > 5.0 or absf(depth_motion.y) > 5.0:
		snapshots_moving += 1
	var runtime := GameSession.get_player_runtime(actor.peer_id)
	if runtime != null:
		runtime.transform_sequence = sequence
	_target_position = position
	_target_depth_motion = depth_motion
	_target_velocity = replicated_velocity
	_target_facing = replicated_facing
	_target_movement_mode = movement_mode
	if not _has_snapshot:
		actor.global_position = position
		movement.depth = depth_motion.x
		_has_snapshot = true

func _on_runtime_snapshot_received(payload: Dictionary) -> void:
	if actor == null or actor.is_simulation_authority():
		return
	var snapshot := PlayerRuntimeSnapshot.from_payload(payload)
	if not snapshot.error_message.is_empty() or snapshot.peer_id != actor.peer_id:
		return
	if GameSession.apply_player_runtime_snapshot(snapshot):
		actor.apply_runtime_presentation(snapshot)

func _on_combat_runtime_snapshot_received(payload: Dictionary) -> void:
	if actor == null or actor.is_simulation_authority():
		return
	var snapshot := PlayerCombatRuntimeSnapshot.from_payload(payload)
	if snapshot.peer_id != actor.peer_id or not snapshot.is_valid_after(_combat_sequence):
		return
	if GameSession.apply_player_combat_runtime_snapshot(snapshot):
		_combat_sequence = snapshot.sequence
