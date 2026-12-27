class_name NetworkCombatComponent
extends Node
## Network boundary for player attacks.
##
## It authenticates, sequences and life-checks a command, then hands the intent
## to the authoritative [CombatInputBufferComponent] and stops. It does not
## decide when the attack runs, and it deliberately announces nothing at that
## point: an intent that is merely waiting has not happened, so the presentation
## broadcast is driven by the buffer's execution signal instead.

signal attack_presented(
	peer_id: int,
	sequence: int,
	facing: float,
	combo_step: int,
	presentation_key: StringName,
	startup_seconds: float,
	active_seconds: float,
	recovery_seconds: float
)
signal hurt_presented(peer_id: int, sequence: int, duration_seconds: float)

var actor: PlayerActor
var input: PlayerInputComponent
var _local_sequence: int = -1
var replicated_bow_angle := 0.0
var _last_server_sequence: int = -1
var _last_attack_presentation_sequence: int = -1
var _hurt_presentation_sequence: int = -1
var _last_hurt_presentation_sequence: int = -1

func configure(p_actor: PlayerActor, p_input: PlayerInputComponent) -> void:
	actor = p_actor
	input = p_input
	input.network_intents_enabled = actor.is_local_player() and NetworkManager.is_multiplayer_active()
	input.attack_requested.connect(_on_attack_requested)
	if actor.input_buffer != null:
		actor.input_buffer.attack_executed.connect(_on_attack_started)
	if actor.hurt != null:
		actor.hurt.hurt_triggered.connect(_on_hurt_triggered)
	if actor.is_simulation_authority() and NetworkManager.is_server():
		actor.combat.attacked.connect(_on_commit)
	elif actor.presentation_enabled and not actor.is_simulation_authority():
		NetworkManager.player_arrow_received.connect(_on_player_arrow)
	NetworkManager.player_attack_presented_received.connect(_on_attack_presented_received)
	NetworkManager.player_hurt_presented_received.connect(_on_hurt_presented_received)
	if actor.is_simulation_authority() and NetworkManager.is_server():
		NetworkManager.player_attack_command_received.connect(_on_attack_command_received)

func _on_commit() -> void:
	var weapon := actor.combat.equipped_weapon()
	if weapon != null and weapon.ammo_item_id == &"arrow":
		var origin := Vector3(actor.global_position.x, actor.global_position.y, actor.movement.depth)
		NetworkManager.broadcast_player_arrow(actor.peer_id, weapon.id, origin, actor.combat.current_attack_facing(), actor.combat.current_bow_direction())

func _on_player_arrow(peer_id: int, weapon_id: StringName, origin: Vector3, facing: float, heading: Vector3) -> void:
	if peer_id != actor.peer_id or actor.is_simulation_authority():
		return
	var weapon := ContentRegistry.get_definition(weapon_id) as WeaponDefinition
	if weapon == null or weapon.ammo_item_id != &"arrow":
		return
	var arrow := weapon.attack_scene.instantiate() as PlayerArrow
	actor.get_parent().add_child(arrow)
	arrow.present(actor, weapon.attack_combo.step(0), origin, facing, heading)

func _exit_tree() -> void:
	if NetworkManager.player_arrow_received.is_connected(_on_player_arrow):
		NetworkManager.player_arrow_received.disconnect(_on_player_arrow)
	if NetworkManager.player_attack_presented_received.is_connected(_on_attack_presented_received):
		NetworkManager.player_attack_presented_received.disconnect(_on_attack_presented_received)
	if NetworkManager.player_hurt_presented_received.is_connected(_on_hurt_presented_received):
		NetworkManager.player_hurt_presented_received.disconnect(_on_hurt_presented_received)
	if NetworkManager.player_attack_command_received.is_connected(_on_attack_command_received):
		NetworkManager.player_attack_command_received.disconnect(_on_attack_command_received)

func _on_attack_requested() -> void:
	if actor == null or not actor.is_local_player():
		return
	_local_sequence += 1
	var target := actor.bow_cursor_target()
	if actor.is_simulation_authority() and not NetworkManager.is_multiplayer_active():
		_server_execute_attack(actor.peer_id, _local_sequence, target)
	elif NetworkManager.is_session_connected() and NetworkManager.is_local_world_ready():
		NetworkManager.submit_player_attack(actor.peer_id, _local_sequence, target)

func _on_attack_command_received(peer_id: int, sequence: int, target: Vector2) -> void:
	if actor != null and actor.is_simulation_authority() and actor.peer_id == peer_id:
		_server_execute_attack(peer_id, sequence, target)

func _server_execute_attack(peer_id: int, sequence: int, target: Vector2 = Vector2.ZERO) -> CombatResult:
	if actor == null or not actor.is_simulation_authority() or actor.peer_id != peer_id:
		return CombatResult.make(false, peer_id, "Invalid attack authority")
	var command := PlayerAttackCommand.new(sequence, target)
	if not command.is_valid_after(_last_server_sequence):
		return CombatResult.make(false, peer_id, "Duplicate or stale attack")
	# Consume a valid sequence before gameplay validation so rejected spam cannot be
	# replayed later after cooldown or respawn.
	_last_server_sequence = sequence
	if not command.valid_target():
		return CombatResult.make(false, peer_id, "Invalid attack target")
	var runtime := GameSession.get_player_runtime(peer_id)
	if runtime == null or runtime.life_phase != PlayerRuntimeState.LifePhase.ALIVE \
		or actor.is_death_handled() or GameSession.phase not in [GameSession.Phase.SETTLEMENT, GameSession.Phase.ADVENTURE]:
		print("[NET-COMBAT] Attack rejected peer %d: invalid life or session state" % peer_id)
		return CombatResult.make(false, peer_id, "Player cannot attack in the current state")
	var result := ServerCombatService.submit_player_attack(actor, sequence, command.target)
	match result:
		CombatInputBufferComponent.SubmitResult.EXECUTED:
			print("[NET-COMBAT] Attack executed peer %d sequence %d" % [peer_id, sequence])
			return CombatResult.make(true, peer_id)
		CombatInputBufferComponent.SubmitResult.BUFFERED:
			print("[NET-COMBAT] Attack buffered peer %d sequence %d" % [peer_id, sequence])
			return CombatResult.make(true, peer_id, "Attack buffered")
	print("[NET-COMBAT] Attack rejected peer %d sequence %d" % [peer_id, sequence])
	return CombatResult.make(false, peer_id, "Attack rejected by combat rules")

## The attack actually started — immediately or out of the buffer. This is the
## only place presentation is announced, so remote peers see a swing exactly when
## one exists.
func _on_attack_started(sequence: int, facing: float) -> void:
	if actor == null or not actor.is_simulation_authority():
		return
	var definition := actor.combat.current_attack_definition()
	if definition == null:
		return
	actor.cancel_return_channel_for_combat()
	attack_presented.emit(
		actor.peer_id,
		sequence,
		facing,
		actor.combat.combo_index(),
		definition.presentation_key,
		definition.startup_seconds,
		definition.active_seconds,
		definition.recovery_seconds
	)
	if NetworkManager.is_multiplayer_active() and NetworkManager.is_server():
		NetworkManager.broadcast_player_attack(
			actor.peer_id,
			sequence,
			facing,
			actor.combat.combo_index(),
			definition.presentation_key,
			definition.startup_seconds,
			definition.active_seconds,
			definition.recovery_seconds,
			actor.combat.current_bow_angle()
		)

func _on_attack_presented_received(
	peer_id: int,
	sequence: int,
	replicated_facing: float,
	combo_step: int,
	presentation_key: StringName,
	startup_seconds: float,
	active_seconds: float,
	recovery_seconds: float,
	bow_angle: float = 0.0
) -> void:
	if actor == null or actor.is_simulation_authority() or peer_id != actor.peer_id \
			or sequence <= _last_attack_presentation_sequence \
			or not NetworkManager.valid_attack_presentation(
				sequence,
				replicated_facing,
				combo_step,
				presentation_key,
				startup_seconds,
				active_seconds,
				recovery_seconds,
				bow_angle
			):
		return
	_last_attack_presentation_sequence = sequence
	replicated_bow_angle = bow_angle
	actor.facing = replicated_facing
	attack_presented.emit(
		peer_id,
		sequence,
		replicated_facing,
		combo_step,
		presentation_key,
		startup_seconds,
		active_seconds,
		recovery_seconds
	)

func _on_hurt_triggered(duration_seconds: float) -> void:
	if actor == null or not actor.is_simulation_authority() \
			or not NetworkManager.valid_hurt_presentation(_hurt_presentation_sequence + 1, duration_seconds):
		return
	_hurt_presentation_sequence += 1
	hurt_presented.emit(actor.peer_id, _hurt_presentation_sequence, duration_seconds)
	if NetworkManager.is_multiplayer_active() and NetworkManager.is_server():
		NetworkManager.broadcast_player_hurt(actor.peer_id, _hurt_presentation_sequence, duration_seconds, actor.hurt.stun)

func _on_hurt_presented_received(peer_id: int, sequence: int, duration_seconds: float, stun: int = 0) -> void:
	if actor == null or actor.is_simulation_authority() or peer_id != actor.peer_id \
			or sequence <= _last_hurt_presentation_sequence \
			or not NetworkManager.valid_hurt_presentation(sequence, duration_seconds):
		return
	_last_hurt_presentation_sequence = sequence
	actor.hurt.stun = stun as DamageContext.Reaction
	hurt_presented.emit(peer_id, sequence, duration_seconds)
