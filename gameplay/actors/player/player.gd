class_name PlayerActor
extends CharacterBody2D

signal interaction_prompt_changed(text: String)
signal return_channel_changed(active: bool, progress: float)
signal attack_presented(
	sequence: int,
	facing: float,
	combo_step: int,
	presentation_key: StringName,
	startup_seconds: float,
	active_seconds: float,
	recovery_seconds: float
)
signal dodge_presented(sequence: int, direction: float, duration_seconds: float)
signal hurt_presented(sequence: int, duration_seconds: float)

const ITEM_THROW_OFFSET := Vector2(12, -20)
const PLAYER_VISUAL_SCENE_PATH := "res://presentation/player/player_visual.tscn"

@onready var input: PlayerInputComponent = %Input
@onready var movement: MovementComponent = %Movement
@onready var health: HealthComponent = %Health
@onready var survival: SurvivalComponent = %Survival
@onready var combat_action: CombatActionController = %CombatAction
@onready var combat: CombatComponent = %Combat
@onready var hurt: PlayerHurtComponent = %Hurt
@onready var dodge: PlayerDodgeComponent = %Dodge
@onready var input_buffer: CombatInputBufferComponent = %CombatInputBuffer
@onready var interaction: InteractionComponent = %Interaction
@onready var effects: EffectController = %Effects
@onready var network: NetworkPlayerComponent = %Network
@onready var network_combat: NetworkCombatComponent = %NetworkCombat
@onready var network_dodge: NetworkDodgeComponent = %NetworkDodge
@onready var network_skill: NetworkSkillComponent = %NetworkSkill
@onready var presentation_anchor: Node2D = %PresentationAnchor
@onready var item_drop_point: Marker2D = %ItemDropPoint
@export var peer_id: int = GameSession.LOCAL_SINGLEPLAYER_PEER_ID
var simulation_enabled: bool = true
var presentation_enabled: bool = true
var world_id: StringName = &""
var _death_handled: bool = false
var _life_id: int = -1
var _bound_state: PlayerState
var facing: float = 1.0
var return_channel: float = 0.0
var return_channel_required: float = 3.0
var return_channel_origin: Vector2
var _return_world_id: StringName
var _return_world_revision: int = -1
var _return_progress_step: int = -1
var _player_visual: Node2D

func setup_player(
	p_peer_id: int,
	p_simulation_enabled: bool = true,
	p_presentation_enabled: bool = true,
	p_world_id: StringName = &""
) -> void:
	peer_id = p_peer_id
	simulation_enabled = p_simulation_enabled
	presentation_enabled = p_presentation_enabled
	world_id = p_world_id

func is_local_player() -> bool:
	return presentation_enabled and peer_id == NetworkManager.local_peer_id()

func is_simulation_authority() -> bool:
	return simulation_enabled and NetworkManager.is_authoritative_simulation()

func can_aim_bow() -> bool:
	if not is_local_player() or _bound_state == null or not _bound_state.perk_effects.bow_aim \
			or _death_handled or health.current_health <= 0 or LocalInputContext.is_gameplay_blocked():
		return false
	var weapon := combat.equipped_weapon()
	return weapon != null and weapon.ammo_item_id == &"arrow"

## Mouse coordinates are in the projected world. Remove this player's
## depth offset before using the cursor in the X/elevation plane.
func bow_cursor_target(mouse_world: Vector2 = get_global_mouse_position()) -> Vector2:
	if not can_aim_bow():
		return Vector2.ZERO
	return mouse_world - global_position - Vector2.DOWN * movement.depth * sin(GroundSpace.PITCH)

func item_throw_origin() -> Vector2:
	return to_global(Vector2(ITEM_THROW_OFFSET.x * facing, ITEM_THROW_OFFSET.y))

func has_current_life() -> bool:
	return GameSession.is_current_life(peer_id, _life_id) and not _death_handled

func player_state() -> PlayerState:
	return _bound_state

func _ready() -> void:
	NetworkManager.return_channel_received.connect(_on_return_channel_received)
	add_to_group(&"player")
	add_to_group(&"authoritative_player" if is_simulation_authority() else &"presentation_player")
	if is_local_player():
		add_to_group(&"local_player")
	_bound_state = GameSession.get_player(peer_id)
	if _bound_state == null:
		push_error("PlayerActor has no PlayerState for peer %d" % peer_id)
		set_physics_process(false)
		return
	_life_id = GameSession.arm_player_life(peer_id) if is_simulation_authority() else -1
	movement.configure(self, input, _bound_state.stats)
	movement.landed.connect(_on_landed)
	var runtime := GameSession.get_player_runtime(peer_id)
	combat.configure(self, _bound_state.stats, runtime.combat if runtime != null else null, combat_action)
	dodge.configure(self, combat_action, combat, movement, health)
	input_buffer.configure(self, combat_action, combat, dodge)
	hurt.configure(self, combat_action, combat, movement, dodge, input_buffer)
	effects.configure(_bound_state.stats, _bound_state.effects)
	network.configure(self, input, movement)
	network_combat.configure(self, input)
	network_combat.attack_presented.connect(func(
		_peer_id: int,
		sequence: int,
		replicated_facing: float,
		combo_step: int,
		presentation_key: StringName,
		startup_seconds: float,
		active_seconds: float,
		recovery_seconds: float
	) -> void:
		attack_presented.emit(
			sequence,
			replicated_facing,
			combo_step,
			presentation_key,
			startup_seconds,
			active_seconds,
			recovery_seconds
		)
	)
	network_dodge.configure(self, input)
	# Skill keys (S5): offline local authority only until the S8 network path.
	network_skill.configure(self, input)
	network_dodge.dodge_presented.connect(func(
		_peer_id: int, sequence: int, replicated_direction: float, duration_seconds: float
	) -> void:
		dodge_presented.emit(sequence, replicated_direction, duration_seconds)
	)
	network_combat.hurt_presented.connect(func(
		_peer_id: int, sequence: int, duration_seconds: float
	) -> void:
		hurt_presented.emit(sequence, duration_seconds)
	)
	input.interact_requested.connect(_on_interact)
	input.quick_item_requested.connect(_on_quick_item)
	interaction.target_changed.connect(_on_target_changed)
	health.died.connect(_on_died)
	health.damaged.connect(_on_damaged)
	health.max_health = _bound_state.stats.value(&"max_health")
	health.current_health = clampf(_bound_state.health, 0.0, health.max_health)
	health.health_changed.connect(_on_health_changed)
	_bound_state.vitals_changed.connect(_sync_persistent_health)
	_bound_state.stats.stat_changed.connect(_on_stat_changed)
	_on_stat_changed(&"defense", _bound_state.stats.value(&"defense"))
	var config := GameSession.get_start_definition().survival_config
	var difficulty := GameSession.current_difficulty_for_world(world_id) if not world_id.is_empty() else GameSession.current_difficulty()
	survival.configure(config, difficulty.survival_drain_multiplier if difficulty != null else 1.0, _bound_state.survival)
	survival.survival_changed.connect(_on_survival_changed)
	movement.climb_hint_changed.connect(refresh_interaction_prompt)
	movement.mode_changed.connect(refresh_interaction_prompt)
	(get_node("Camera2D") as Camera2D).enabled = is_local_player()
	if not is_simulation_authority():
		health.set_process(false)
		survival.set_process(false)
		# Combat needs no equivalent: its timeline advances only from the
		# authoritative branch of _physics_process above, which a presentation
		# actor never reaches.
		effects.set_process(false)
		interaction.set_process(is_local_player())
		var client_hurtbox := get_node_or_null("Hurtbox") as HurtboxComponent
		if client_hurtbox != null:
			client_hurtbox.monitoring = false
			client_hurtbox.monitorable = false
	_setup_presentation()

## Loads presentation assets only for actors that can actually be rendered.
## A missing/broken visual is reported but never disables gameplay simulation.
func _setup_presentation() -> void:
	if not presentation_enabled or presentation_anchor == null or _player_visual != null:
		return
	var resource := load(PLAYER_VISUAL_SCENE_PATH) as PackedScene
	if resource == null:
		push_error("Player presentation scene could not be loaded")
		return
	var visual := resource.instantiate() as Node2D
	if visual == null:
		push_error("Player presentation scene could not be instantiated")
		return
	presentation_anchor.add_child(visual)
	_player_visual = visual
	if visual.has_method("configure"):
		visual.call("configure", self)

func player_visual() -> Node2D:
	return _player_visual

func _exit_tree() -> void:
	_cancel_return_channel()
	if NetworkManager.return_channel_received.is_connected(_on_return_channel_received):
		NetworkManager.return_channel_received.disconnect(_on_return_channel_received)
	if _bound_state == null:
		return
	if _bound_state.vitals_changed.is_connected(_sync_persistent_health):
		_bound_state.vitals_changed.disconnect(_sync_persistent_health)
	if _bound_state.stats.stat_changed.is_connected(_on_stat_changed):
		_bound_state.stats.stat_changed.disconnect(_on_stat_changed)

func _physics_process(delta: float) -> void:
	if _death_handled:
		return
	if not is_simulation_authority():
		network.presentation_tick(delta)
		return
	# One clock for every authoritative combat action, in the order their results
	# depend on each other: hit-stun and the dodge can free the actor, the attack
	# timeline then moves the step clock that decides whether a follow-up window
	# is open, and only then does the buffer ask whether its intent may run — so
	# an intent whose window opens this frame runs this frame rather than next.
	hurt.physics_tick(delta)
	# Before locomotion, so the dodge's roll velocity is what the body moves with
	# this frame rather than something applied a frame late.
	dodge.physics_tick(delta)
	combat.physics_tick(delta)
	input_buffer.physics_tick(delta)
	if not movement.controls_locked and absf(input.move_axis) > 0.01:
		facing = signf(input.move_axis)
	movement.physics_tick(delta)
	network.server_snapshot_tick(delta)
	network.combat_snapshot_tick(delta)
	if return_channel > 0.0:
		if not _return_context_valid() or input.move_vector.length() > 0.01 or global_position.distance_to(return_channel_origin) > 3.0:
			_cancel_return_channel()
		else:
			return_channel += delta
			_emit_return_channel(true, minf(1.0, return_channel / return_channel_required))
			if return_channel >= return_channel_required:
				_complete_return_channel()

func _on_interact() -> void:
	if _death_handled or hurt.is_active() or dodge.is_active():
		return
	if not is_simulation_authority():
		var loot := interaction.current_target as LootActor
		if loot != null:
			loot.request_local_pickup()
		elif interaction.current_target != null and interaction.current_target.can_interact(self):
			interaction.try_interact(self)
		return
	if interaction.current_target != null and interaction.current_target.can_interact(self):
		interaction.try_interact(self)
	else:
		movement.grant_climb_interaction()

func _on_target_changed(target: InteractionTarget) -> void:
	refresh_interaction_prompt()

func _on_quick_item() -> void:
	if not GameSession.is_peer_in_adventure(peer_id):
		use_quick_consumable(&"berry")
	elif _can_use_quick_item():
		GameSession.last_message = NetworkManager.request_use_return_item().message

func _can_use_quick_item() -> bool:
	return movement.mode != MovementComponent.Mode.CLIMB and not _death_handled and not hurt.is_active() and not dodge.is_active()

func use_quick_consumable(item_id: StringName) -> void:
	if not _can_use_quick_item() or not is_local_player() or _bound_state == null:
		return
	if _bound_state.inventory.count(item_id) == 0:
		GameSession.last_message = "HUD_HOTBAR_DEPLETED"
		return
	var service := get_tree().get_first_node_in_group(&"player_item_replication_service") as PlayerItemReplicationService
	if service != null:
		service.request_use_item(item_id)
	elif is_simulation_authority():
		GameSession.last_message = GameSession.execute_use_item_command(peer_id, item_id, survival, effects).message

func begin_return_channel() -> bool:
	if not is_simulation_authority() or return_channel > 0.0 or _death_handled:
		return false
	var world := GameSession.get_peer_world(peer_id)
	if world == null:
		return false
	_return_world_id = world.world_id
	_return_world_revision = world.revision
	return_channel = 0.001
	return_channel_origin = global_position
	movement.enabled = false
	_return_progress_step = -1
	_emit_return_channel(true, 0.0)
	return true

func _return_context_valid() -> bool:
	var world := GameSession.get_peer_world(peer_id)
	return is_simulation_authority() and world != null and world.world_id == _return_world_id \
		and world.revision == _return_world_revision and not _death_handled \
		and not hurt.is_active() and not dodge.is_active() \
		and (not NetworkManager.is_multiplayer_active() or NetworkManager.is_peer_world_ready(peer_id))

func is_return_channel_complete() -> bool:
	return return_channel >= return_channel_required and _return_context_valid() \
		and input.move_vector.length() <= 0.01 and global_position.distance_to(return_channel_origin) <= 3.0

func _complete_return_channel() -> void:
	if not is_simulation_authority() or return_channel <= 0.0:
		return
	# Runs on the authority for every actor. Success is reported by the
	# authoritative return itself; a failure belongs to this actor's player only.
	var completed := NetworkManager.complete_return_item(self)
	if not completed.success:
		GameSession.notifications.notify_peer(peer_id, completed.message)
	_cancel_return_channel()

func _cancel_return_channel() -> void:
	if return_channel > 0.0:
		return_channel = 0.0
		movement.enabled = true
		_return_world_id = &""
		_return_world_revision = -1
		_emit_return_channel(false, 0.0)

func _emit_return_channel(active: bool, progress: float) -> void:
	return_channel_changed.emit(active, progress)
	var step := int(progress * 20.0)
	if not active or step != _return_progress_step:
		_return_progress_step = step
		if is_inside_tree():
			NetworkManager.publish_return_channel(self, active, progress)

func _on_return_channel_received(active: bool, progress: float) -> void:
	if is_local_player() and not is_simulation_authority():
		return_channel_changed.emit(active, progress)

func cancel_return_channel_for_combat() -> void:
	_cancel_return_channel()

func is_death_handled() -> bool:
	return _death_handled

func consume_item(item_id: StringName) -> bool:
	if _death_handled or hurt.is_active() or dodge.is_active() or not is_simulation_authority():
		return false
	return GameSession.execute_use_item_command(peer_id, item_id, survival, effects).success

func _on_survival_changed(hunger: float, thirst: float, hunger_stage: int, thirst_stage: int) -> void:
	if not is_simulation_authority():
		return
	combat.stamina_regen_multiplier = survival.config.critical_stamina_multiplier if hunger_stage >= 2 or thirst_stage >= 2 else 1.0
	if (hunger_stage == 3 or thirst_stage == 3) and health.current_health > 0.0:
		var context := DamageContext.new(survival.config.starvation_damage_per_second * get_process_delta_time(), &"starvation", self, &"environment")
		context.causes_hurt = false
		context.can_be_evaded = false
		health.receive_damage(context)

func _on_died(_context: DamageContext) -> void:
	if _death_handled or not is_simulation_authority() or not GameSession.is_current_life(peer_id, _life_id):
		return
	_death_handled = true
	hurt.reset()
	# Clears the i-frame gate and the dodge control lock; a dead actor must not
	# keep either.
	dodge.reset()
	# A pending intent must not survive into the next life and fire on respawn.
	input_buffer.clear()
	# A dead actor must not linger mid-attack; this also drops the pending weapon
	# and damage context. The action axis is scene-local, so this is the only
	# cleanup point it needs.
	combat.abort_attack()
	movement.exit_climb()
	movement.enabled = false
	survival.drain_paused = true
	_cancel_return_channel()
	movement.enabled = false
	var result: RespawnResult = GameSession.handle_player_death(peer_id, global_position, _life_id)
	if not result.success:
		GameSession.notifications.notify_peer(peer_id, result.error_message, false)
		_death_handled = false
		movement.enabled = true
		survival.drain_paused = false
		return
	if NetworkManager.is_multiplayer_active():
		var spawn_manager := get_parent().get_node_or_null("PlayerSpawnManager") as PlayerSpawnManager
		if spawn_manager == null:
			push_error("Cannot respawn peer %d: PlayerSpawnManager is unavailable" % peer_id)
			return
		spawn_manager.call_deferred("respawn_player", peer_id)
	else:
		await get_tree().create_timer(1.0).timeout
		if is_inside_tree():
			SceneRouter.go_to_settlement()

func _on_health_changed(current: float, _maximum: float) -> void:
	if is_simulation_authority() and not _death_handled and GameSession.is_current_life(peer_id, _life_id):
		_bound_state.set_health(current)

func _sync_persistent_health() -> void:
	if _death_handled or not is_simulation_authority() or not GameSession.is_current_life(peer_id, _life_id):
		return
	health.current_health = _bound_state.health
	health.health_changed.emit(health.current_health, health.max_health)
	if health.current_health <= 0.0:
		_on_died(DamageContext.new(0.0, &"periodic", self, &"effect"))

## A normal jump and a two-branch drop are safe. Above that, damage
## scales with excess kinetic energy at contact, independent of airtime.
static func fall_damage(impact_speed: float) -> float:
	const SAFE_SPEED := 580.0
	const SPEED_SQUARED_PER_HP := 24000.0
	if impact_speed <= SAFE_SPEED:
		return 0.0
	return ceilf((impact_speed * impact_speed - SAFE_SPEED * SAFE_SPEED) / SPEED_SQUARED_PER_HP)

func _on_landed(impact_speed: float) -> void:
	if is_simulation_authority() and has_current_life():
		health.receive_fall_damage(fall_damage(impact_speed))

func _on_damaged(context: DamageContext) -> void:
	if not is_simulation_authority():
		return
	_cancel_return_channel()
	var valid_knockback := is_finite(context.knockback.x) and is_finite(context.knockback.y)
	movement.on_damage(valid_knockback and context.knockback != Vector2.ZERO)
	movement.apply_external_impulse(context.knockback)
	if health.current_health <= 0.0 or not context.causes_hurt:
		return
	hurt.begin_hurt(context.stun)

func refresh_interaction_prompt() -> void:
	var target: InteractionTarget = interaction.current_target
	if target != null and target.can_interact(self):
		interaction_prompt_changed.emit(LocalizationManager.text("PROMPT_INTERACT", {
			"key": KeyBindings.caption(&"interact"), "prompt": target.display_prompt()}))
	elif movement.climb_candidate() != null or movement.mode == MovementComponent.Mode.CLIMB:
		var candidate: ClimbableArea2D = movement.climb_candidate()
		interaction_prompt_changed.emit(LocalizationManager.text("PROMPT_CLIMB_GRIP" if candidate != null \
				and candidate.definition.requires_interaction else "PROMPT_CLIMB", {
					"key": KeyBindings.caption(&"interact"), "up": KeyBindings.caption(&"move_up"),
					"down": KeyBindings.caption(&"move_down"), "jump": KeyBindings.caption(&"jump")}))
	else:
		interaction_prompt_changed.emit("")

func _notification(what: int) -> void:
	# The prompt is presentation text; a language change re-emits it.
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready() and interaction != null:
		refresh_interaction_prompt()

func _on_stat_changed(stat_id: StringName, value: float) -> void:
	if stat_id == &"defense":
		health.defense = value
	elif stat_id == &"max_health":
		health.max_health = maxf(1.0, value)
		health.current_health = minf(health.current_health, health.max_health)
		health.health_changed.emit(health.current_health, health.max_health)

func apply_runtime_presentation(snapshot: PlayerRuntimeSnapshot) -> void:
	if is_simulation_authority() or snapshot == null or snapshot.peer_id != peer_id or not snapshot.error_message.is_empty():
		return
	health.max_health = snapshot.max_health
	match snapshot.life_phase:
		PlayerRuntimeState.LifePhase.ALIVE:
			health.current_health = snapshot.health
		PlayerRuntimeState.LifePhase.DEAD, PlayerRuntimeState.LifePhase.RESPAWNING:
			health.current_health = 0.0
	health.health_changed.emit(health.current_health, health.max_health)
	facing = snapshot.facing
