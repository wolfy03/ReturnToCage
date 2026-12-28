class_name EnemyAgent
extends CharacterBody2D

signal state_changed(state_id: StringName)
signal finished(agent: EnemyAgent)

const GRAVITY := 1100.0
## Matches the distance at which the chase states give up.
const TARGET_KEEP_RANGE_SCALE := 1.35

@export var definition: EnemyDefinition
## EnemyAnimationProfile path. A string on purpose: the actor scene is preloaded
## through EnemyDefinition by ContentRegistry, so a direct reference would pull
## textures into the headless server runtime.
@export_file("*.tres") var animation_profile_path: String = ""
@onready var health: HealthComponent = %Health
@onready var hurtbox: HurtboxComponent = %Hurtbox
@onready var network: NetworkEnemyComponent = %NetworkEnemy
var network_entity_id: int = 0
var world_id: StringName = &""
var simulation_enabled: bool = true
## False for actors simulated inside a ServerWorldRuntime: nothing draws them.
var presentation_enabled: bool = true
var animation_presenter: EnemyAnimationPresenter
var effects: EffectController
var effect_stats: StatBlock
var player: PlayerActor
var states: Dictionary[StringName, EnemyState] = {}
var current_state: EnemyState
var current_state_id: StringName
var depth := 0.0
var depth_speed := 0.0
var _ground := GroundSpace.new()
var patrol_origin: Vector2
var patrol_depth := 0.0
var patrol_direction := 1.0
var last_damage_player_id: StringName = &""
var last_damage_attachment_id := 0
var facing := 1.0
var reaction := DamageContext.Reaction.NONE
## Local X interval shared by patrol, chase and attack during a hazard.
const REFUGE_INSET := 26.0
const PUSH_SECONDS := 0.55
const PUSH_DECELERATION := 600.0
const PUSH_SCALE := 6.5
var refuge_bounds := Vector2.ZERO
## Set only while a hazard allows a player to knock this enemy out of cover.
var refuge_push_direction := 0.0
var push_remaining := 0.0
# A car can arrive after the shove ends, while the bird is running back.
var _pusher_id: StringName = &""
var _pusher_attachment := 0
var killed_by_traffic := false
var stun_remaining := 0.0
var _death_resolved: bool = false

func setup_enemy(
	p_definition: EnemyDefinition,
	entity_id: int,
	p_simulation_enabled: bool,
	p_world_id: StringName = &"",
	p_presentation_enabled: bool = true
) -> void:
	definition = p_definition
	network_entity_id = entity_id
	simulation_enabled = p_simulation_enabled
	world_id = p_world_id
	presentation_enabled = p_presentation_enabled

func is_simulation_authority() -> bool:
	return simulation_enabled and NetworkManager.is_authoritative_simulation()

func _ready() -> void:
	add_to_group(&"enemy")
	if definition == null:
		push_error("EnemyAgent requires EnemyDefinition")
		set_physics_process(false)
		return
	patrol_origin = global_position
	patrol_depth = depth
	if is_simulation_authority():
		_ground.configure(get_parent())
	var difficulty := GameSession.current_difficulty_for_world(world_id) if not world_id.is_empty() else GameSession.current_difficulty()
	health.max_health = definition.max_health * difficulty.enemy_health_multiplier
	health.current_health = health.max_health
	effect_stats = StatBlock.new()
	effect_stats.set_base(&"move_speed", definition.move_speed)
	effect_stats.set_base(&"attack_power", definition.attack_damage * difficulty.enemy_damage_multiplier)
	effect_stats.set_base(&"max_health", health.max_health)
	effect_stats.stat_changed.connect(_on_effect_stat_changed)
	effects = EffectController.new()
	effects.name = "Effects"
	add_child(effects)
	effects.configure(effect_stats)
	effects.model.periodic.connect(_on_periodic)
	hurtbox.faction = definition.faction
	health.damaged.connect(_on_damaged)
	health.died.connect(_on_died)
	for child in %States.get_children():
		if child is EnemyState:
			child.setup(self)
			states[StringName(child.name.to_snake_case())] = child
	change_state(&"idle")
	network.configure(self)
	_create_presentation()
	if not is_simulation_authority():
		set_physics_process(false)
		health.set_process(false)
		hurtbox.monitoring = false
		hurtbox.monitorable = false
		for state in states.values():
			(state as EnemyState).set_process(false)

## Sprite presentation is optional. Any failure leaves the placeholder polygon
## in place and never affects simulation.
func _create_presentation() -> void:
	if not presentation_enabled or animation_profile_path.is_empty() or not ResourceLoader.exists(animation_profile_path):
		return
	var profile := ResourceLoader.load(animation_profile_path) as EnemyAnimationProfile
	if profile == null or not profile.validation_errors().is_empty():
		push_warning("Enemy animation profile is unusable: %s" % animation_profile_path)
		return
	animation_presenter = EnemyAnimationPresenter.new()
	animation_presenter.name = "AnimationPresenter"
	add_child(animation_presenter)
	animation_presenter.setup(self, profile)
	var placeholder := get_node_or_null("Visual") as CanvasItem
	if placeholder != null:
		placeholder.hide()

func _physics_process(delta: float) -> void:
	if not is_simulation_authority() or _death_resolved:
		return
	if _tick_refuge(delta):
		if not is_on_floor():
			velocity.y += GRAVITY * delta
		depth = _ground.move_body(self, depth, depth_speed, delta)
		return
	_select_target()
	if refuge_bounds != Vector2.ZERO and current_state_id != &"hurt":
		if player == null and current_state_id != &"patrol":
			change_state(&"patrol")
		elif player != null and current_state_id in [&"idle", &"patrol"]:
			change_state(&"chase")
	if not is_on_floor():
		velocity.y += GRAVITY * delta
	if current_state != null:
		var next := current_state.physics_tick(delta)
		if not next.is_empty():
			change_state(next)
	if refuge_bounds != Vector2.ZERO and current_state_id != &"hurt":
		velocity.x = (bounded_x(global_position.x + velocity.x * delta) - global_position.x) / delta
	var old_depth := depth
	depth = _ground.move_body(self, depth, depth_speed, delta)
	if is_equal_approx(depth, old_depth):
		depth_speed = 0.0
	if absf(velocity.x) > 0.01:
		facing = signf(velocity.x)

## Shared by ground and flying agents. A hit interrupts flight to safety,
## then the actor continues to the pavement if the signal is still red.
func _tick_refuge(delta: float, speed: float = 490.0) -> bool:
	if not _pusher_id.is_empty() and (refuge_bounds == Vector2.ZERO or (push_remaining <= 0.0 and _inside_refuge())):
		_pusher_id = &""
		_pusher_attachment = 0
	if stun_remaining > 0.0:
		stun_remaining = maxf(0.0, stun_remaining - delta)
		velocity.x = move_toward(velocity.x, 0.0, 2000.0 * delta)
		if stun_remaining <= 0.00001:
			stun_remaining = 0.0
			reaction = DamageContext.Reaction.NONE
			change_state(&"idle")
		return true
	# Resolve forced motion before the patrol clamp or the run back to safety.
	if push_remaining > 0.0:
		velocity.x = move_toward(velocity.x, 0.0, PUSH_DECELERATION * delta)
		push_remaining = maxf(0.0, push_remaining - delta)
		if push_remaining <= 0.00001:
			push_remaining = 0.0
			change_state(&"idle")
		return true
	var offset := bounded_x(global_position.x) - global_position.x
	if absf(offset) < 0.01 or current_state_id == &"hurt":
		if reaction == DamageContext.Reaction.SWEAT:
			reaction = DamageContext.Reaction.NONE
			set_ground_velocity(Vector2.ZERO)
		return false
	reaction = DamageContext.Reaction.SWEAT
	if current_state_id != &"idle":
		change_state(&"idle")
	facing = signf(offset)
	set_ground_velocity(Vector2(clampf(offset / delta, -speed, speed), 0.0))
	return true

func was_pushed_into_road() -> bool:
	return not _pusher_id.is_empty() and not _inside_refuge()

func _inside_refuge() -> bool:
	return position.x >= refuge_bounds.x and position.x <= refuge_bounds.y

func bounded_x(world_x: float) -> float:
	if refuge_bounds == Vector2.ZERO:
		return world_x
	var origin := global_position.x - position.x
	return clampf(world_x, origin + refuge_bounds.x + REFUGE_INSET, origin + refuge_bounds.y - REFUGE_INSET)

## The authority keeps its current target while that player is alive and still
## within chase distance. Once the target is lost or out of reach, the nearest
## valid player is chosen, so a far-away first target cannot shield players
## standing next to the enemy.
func _select_target() -> void:
	if _valid_target(player) and distance_to_player() <= definition.chase_range * TARGET_KEEP_RANGE_SCALE:
		return
	player = null
	var nearest_distance := INF
	for node in get_tree().get_nodes_in_group(&"player"):
		var candidate := node as PlayerActor
		if not _valid_target(candidate):
			continue
		var distance := _distance_squared(candidate)
		if distance < nearest_distance:
			nearest_distance = distance
			player = candidate

func _valid_target(candidate: Variant) -> bool:
	# A world transition can free the previously targeted actor before the next
	# physics tick. Validate the Object lifetime before applying a typed cast.
	if not is_instance_valid(candidate):
		return false
	if not candidate is PlayerActor:
		return false
	var player_candidate := candidate as PlayerActor
	if not player_candidate.is_simulation_authority() or player_candidate.world_id != world_id \
			or player_candidate.get_parent() != get_parent():
		return false
	if refuge_bounds != Vector2.ZERO and (player_candidate.position.x < refuge_bounds.x or player_candidate.position.x > refuge_bounds.y):
		return false
	var runtime := GameSession.get_player_runtime(player_candidate.peer_id)
	return runtime != null and runtime.life_phase == PlayerRuntimeState.LifePhase.ALIVE \
			and not player_candidate.is_death_handled()

func change_state(id: StringName) -> void:
	if not states.has(id):
		push_error("Missing enemy state: %s" % id)
		return
	if id == &"hurt" or id == &"dead":
		depth_speed = 0.0
	current_state_id = id
	current_state = states[id]
	current_state.enter()
	state_changed.emit(id)

func ground_position() -> Vector2:
	return Vector2(global_position.x, depth)

func ground_velocity() -> Vector2:
	return Vector2(velocity.x, depth_speed)

func set_ground_velocity(speed: Vector2) -> void:
	velocity.x = speed.x
	depth_speed = speed.y

func home_position() -> Vector2:
	if refuge_bounds != Vector2.ZERO:
		return Vector2(global_position.x - position.x + (refuge_bounds.x + refuge_bounds.y) * 0.5, patrol_depth)
	return Vector2(patrol_origin.x, patrol_depth)

func target_position() -> Vector2:
	return Vector2(player.global_position.x, player.movement.depth)

func approach_offset(destination: Vector2) -> Vector2:
	return _ground.waypoint(self, ground_position(), destination) - ground_position()

func _distance_squared(candidate: PlayerActor) -> float:
	var z := candidate.movement.depth - depth
	return global_position.distance_squared_to(candidate.global_position) + z * z

func distance_to_player() -> float:
	return INF if player == null else sqrt(_distance_squared(player))

func perform_attack(knockback := Vector2(100, -30)) -> void:
	if not is_simulation_authority() or not _valid_target(player) or distance_to_player() > definition.attack_range + 12.0 \
			or absf(player.movement.depth - depth) > GroundSpace.MELEE_REACH:
		return
	var target_health := player.get_node_or_null("Health") as HealthComponent
	if target_health != null:
		var damage: float = effect_stats.value(&"attack_power")
		var direction := signf(player.global_position.x - global_position.x)
		if is_zero_approx(direction):
			direction = facing
		target_health.receive_damage(DamageContext.new(damage, &"physical", self, definition.faction, Vector2(direction * knockback.x, knockback.y)))

func _on_damaged(context: DamageContext) -> void:
	if not is_simulation_authority() or _death_resolved:
		return
	push_remaining = 0.0
	if context.stun != DamageContext.Reaction.NONE:
		stun_remaining = DamageContext.STUN_SECONDS
		reaction = context.stun
	elif stun_remaining <= 0.0:
		reaction = DamageContext.Reaction.NONE
	apply_external_impulse(context.knockback)
	var attacking_player := context.source as PlayerActor
	if attacking_player != null:
		var resolved_player_id := GameSession.get_player_id(attacking_player.peer_id)
		var attachment := GameSession.event_attachment_id(resolved_player_id)
		if stun_remaining <= 0.0 and context.knockback.is_finite() and context.knockback.x * refuge_push_direction > 0.0 \
				and _inside_refuge():
			# Keep the weapon's direction and strength independent of patrol velocity.
			velocity.x = refuge_push_direction * clampf(absf(context.knockback.x) * PUSH_SCALE, 600.0, 980.0)
			push_remaining = PUSH_SECONDS
			_pusher_id = resolved_player_id
			_pusher_attachment = attachment
		if not resolved_player_id.is_empty():
			last_damage_player_id = resolved_player_id
			last_damage_attachment_id = attachment
	change_state(&"hurt")

## Enemy equivalent of MovementComponent's authoritative additive impulse.
func apply_external_impulse(impulse: Vector2) -> bool:
	if not is_finite(impulse.x) or not is_finite(impulse.y):
		return false
	velocity += impulse
	return true

func _on_died(context: DamageContext) -> void:
	if not is_simulation_authority() or _death_resolved:
		return
	# Use the normal single death event and its reconnect guard. An unrelated
	# road death has no personal contributor, even after an earlier attack.
	killed_by_traffic = context.is_vehicle_impact
	if killed_by_traffic:
		last_damage_player_id = _pusher_id
		last_damage_attachment_id = _pusher_attachment
	_death_resolved = true
	reaction = DamageContext.Reaction.NONE
	change_state(&"dead")

func drop_loot_and_remove() -> void:
	if _death_resolved and is_simulation_authority():
		finished.emit(self)

func _on_periodic(amount: float, damage: bool) -> void:
	if not is_simulation_authority() or _death_resolved:
		return
	if damage:
		health.receive_periodic_damage(amount)
	else:
		health.heal(amount)

func _on_effect_stat_changed(id: StringName, value: float) -> void:
	if id == &"defense":
		health.defense = value
	elif id == &"max_health":
		health.max_health = maxf(1.0, value)
		health.current_health = minf(health.current_health, health.max_health)

func apply_runtime_presentation(snapshot: EnemyRuntimeSnapshot) -> void:
	if is_simulation_authority() or snapshot == null:
		return
	health.max_health = snapshot.max_health
	health.current_health = 0.0 if snapshot.state == EnemyRuntimeSnapshot.State.DEAD else snapshot.health
	current_state_id = _state_id(snapshot.state)
	reaction = snapshot.reaction
	health.health_changed.emit(health.current_health, health.max_health)

static func _state_id(value: EnemyRuntimeSnapshot.State) -> StringName:
	match value:
		EnemyRuntimeSnapshot.State.MOVING: return &"chase"
		EnemyRuntimeSnapshot.State.ATTACKING: return &"attack"
		EnemyRuntimeSnapshot.State.HURT: return &"hurt"
		EnemyRuntimeSnapshot.State.DEAD: return &"dead"
		_: return &"idle"
