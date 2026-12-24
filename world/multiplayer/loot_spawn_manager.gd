class_name LootSpawnManager
extends Node

signal pickup_result(success: bool, item_id: StringName, quantity: int, message: String)

const LOOT_SCENE := preload("res://gameplay/actors/loot/loot_actor.tscn")
const PICKUP_RANGE := 82.0
const PICKUP_DURATION := 0.25
const PICKUP_FLOAT_FADE := 0.10

var _registry: NetworkEntityRegistry
var _loot: Dictionary[int, LootActor] = {}
var world_id: StringName = &""
var authoritative_runtime: bool = false

func configure_world(p_world_id: StringName, p_authoritative_runtime: bool = true) -> void:
	world_id = p_world_id
	authoritative_runtime = p_authoritative_runtime

func get_loot(entity_id: int) -> LootActor:
	var actor: LootActor = _loot.get(entity_id)
	return actor if is_instance_valid(actor) else null

func entity_ids() -> Array[int]:
	var result: Array[int] = []
	result.assign(_loot.keys())
	return result

func _ready() -> void:
	_registry = get_parent().get_node_or_null("NetworkEntityRegistry") as NetworkEntityRegistry
	if _registry == null:
		push_error("LootSpawnManager requires NetworkEntityRegistry")
	if world_id.is_empty():
		world_id = GameSession.get_peer_world_id(GameSession.get_local_peer_id())
	if authoritative_runtime:
		if NetworkManager.is_server():
			NetworkManager.peer_world_ready.connect(_on_peer_world_ready)
			NetworkManager.loot_pickup_requested.connect(_on_loot_pickup_requested)
	else:
		NetworkManager.loot_spawn_received.connect(_on_loot_spawn_received)
		NetworkManager.loot_despawn_received.connect(_on_loot_despawn_received)
		NetworkManager.loot_pickup_result_received.connect(_on_loot_pickup_result_received)

func _exit_tree() -> void:
	if NetworkManager.loot_spawn_received.is_connected(_on_loot_spawn_received):
		NetworkManager.loot_spawn_received.disconnect(_on_loot_spawn_received)
	if NetworkManager.loot_despawn_received.is_connected(_on_loot_despawn_received):
		NetworkManager.loot_despawn_received.disconnect(_on_loot_despawn_received)
	if NetworkManager.loot_pickup_result_received.is_connected(_on_loot_pickup_result_received):
		NetworkManager.loot_pickup_result_received.disconnect(_on_loot_pickup_result_received)
	if NetworkManager.loot_pickup_requested.is_connected(_on_loot_pickup_requested):
		NetworkManager.loot_pickup_requested.disconnect(_on_loot_pickup_requested)
	if NetworkManager.peer_world_ready.is_connected(_on_peer_world_ready):
		NetworkManager.peer_world_ready.disconnect(_on_peer_world_ready)

## Commit a carried stack only after its loot actor is registered, before publishing it.
## Re-picking carried drops does not grant quest collection credit.
func spawn_loot(
	stack: ItemStack, position: Vector2, commit_source: Callable = Callable(),
	throw_origin: Vector2 = Vector2.INF, depth: float = 0.0
) -> int:
	if not _can_mutate_loot() or not position.is_finite() or not is_finite(depth) or depth < GroundSpace.BACK or depth > GroundSpace.FRONT:
		return 0
	var world := get_parent()
	if not is_instance_valid(_registry) or _registry.is_queued_for_deletion():
		return 0
	var definition := ContentRegistry.get_item(stack.item_id) if stack != null else null
	if not StackValidation.runtime_error(stack, definition).is_empty():
		return 0
	var actor := LOOT_SCENE.instantiate() as LootActor
	if actor == null:
		return 0
	var entity_id := _registry.register_loot_entity(actor)
	if entity_id <= 0:
		actor.free()
		return 0
	actor.name = "Loot_%d" % entity_id
	actor.configure(entity_id, stack, self, throw_origin, depth)
	actor.dropped_from_inventory = commit_source.is_valid()
	actor.position = (world as Node2D).to_local(position) if world is Node2D else position
	world.add_child(actor, true)
	if not actor.is_inside_tree() or actor.is_queued_for_deletion() or world.is_queued_for_deletion() \
			or (commit_source.is_valid() and not commit_source.call()):
		_registry.unregister_entity(entity_id)
		actor.claim_state = LootActor.ClaimState.DESPAWNED
		actor.hide()
		actor.queue_free()
		return 0
	_loot[entity_id] = actor
	print("[LOOT] Spawn %d (%s x%d)" % [entity_id, stack.item_id, stack.quantity])
	if NetworkManager.is_server():
		var snapshot := _snapshot(actor)
		snapshot.throw_origin = throw_origin
		NetworkManager.broadcast_loot_spawn(world_id, snapshot.to_payload())
	return entity_id

func request_pickup(entity_id: int) -> void:
	if NetworkManager.is_session_connected():
		NetworkManager.request_loot_pickup(entity_id)

func server_try_pickup(peer_id: int, entity_id: int) -> CommandResult:
	if not _can_mutate_loot() or entity_id <= 0:
		return CommandResult.make(false, "Invalid pickup authority or entity")
	var world := GameSession.get_peer_world(peer_id)
	if world == null or world.world_id != world_id:
		return CommandResult.make(false, "Loot belongs to another world")
	var loot: LootActor = _loot.get(entity_id)
	var player_manager := get_parent().get_node_or_null("PlayerSpawnManager") as PlayerSpawnManager
	var player := player_manager.get_actor(peer_id) if player_manager != null else null
	var runtime := GameSession.get_player_runtime(peer_id)
	if loot == null or not is_instance_valid(loot) or _registry.get_entity(entity_id) != loot:
		return CommandResult.make(false, "Loot is unavailable")
	var state := GameSession.get_player(peer_id)
	if state == null or player == null or player.player_state() != state or not player.is_simulation_authority() \
			or player.world_id != world_id or player.is_queued_for_deletion() or player.is_death_handled() \
			or runtime == null or runtime.life_phase != PlayerRuntimeState.LifePhase.ALIVE:
		return CommandResult.make(false, "Player cannot pick up loot")
	if player.hurt.is_active():
		return CommandResult.make(false, "Player cannot pick up loot while hurt")
	if player.dodge.is_active():
		return CommandResult.make(false, "Player cannot pick up loot while dodging")
	if not loot.within_depth(player) or player.global_position.distance_to(loot.global_position) > PICKUP_RANGE:
		return CommandResult.make(false, "Loot is out of range")
	if loot.claim_state != LootActor.ClaimState.AVAILABLE:
		return CommandResult.make(false, "Loot is already claimed")
	var destination := state.inventory
	if world.world_kind == PlayerWorldState.WorldKind.ADVENTURE:
		var session := GameSession.adventure_session_for_world(world_id)
		var personal := session.get_player_adventure(peer_id) if session != null else null
		if personal == null:
			return CommandResult.make(false, "Adventure player is unavailable")
		if not loot.dropped_from_inventory:
			destination = personal.unsecured_loot
	loot.claim_state = LootActor.ClaimState.CLAIMING
	destination.begin_update()
	var result := destination.exchange([], [loot.stack])
	if not result.success:
		loot.claim_state = LootActor.ClaimState.AVAILABLE
		destination.end_update()
		return result
	var item_id := loot.stack.item_id
	var quantity := loot.stack.quantity
	_despawn_authoritative(entity_id, player)
	if not loot.dropped_from_inventory:
		GameSession.report_gameplay_event(GameplayEvent.collect_item(world.player_id, item_id, quantity))
	GameSession.publish_after_gameplay_events(func() -> void:
		destination.end_update()
		print("[LOOT] Claimed entity %d by peer %d" % [entity_id, peer_id])
		NetworkManager.send_loot_pickup_result(peer_id, true, item_id, quantity, "Picked up")
	)
	return CommandResult.make(true, "Picked up")

func _can_mutate_loot() -> bool:
	return NetworkManager.is_authoritative_simulation() and is_inside_tree() and not is_queued_for_deletion() \
		and not get_parent().is_queued_for_deletion() and (not NetworkManager.is_multiplayer_active() or authoritative_runtime)

func _on_loot_pickup_requested(peer_id: int, p_world_id: StringName, entity_id: int) -> void:
	if not authoritative_runtime or p_world_id != world_id:
		return
	var result := server_try_pickup(peer_id, entity_id)
	if not result.success:
		NetworkManager.send_loot_pickup_result(peer_id, false, &"", 0, result.message)

func _on_loot_pickup_result_received(success: bool, item_id: StringName, quantity: int, message: String) -> void:
	pickup_result.emit(success, item_id, quantity, message)

func _despawn_authoritative(entity_id: int, collector: PlayerActor) -> void:
	var actor: LootActor = _loot.get(entity_id)
	_loot.erase(entity_id)
	_registry.unregister_entity(entity_id)
	var collector_position := collector.global_position
	_retire_loot(actor, collector.peer_id, collector_position)
	if NetworkManager.is_server():
		NetworkManager.broadcast_loot_despawn(world_id, entity_id, collector.peer_id, collector_position)

func _retire_loot(actor: LootActor, collector_peer_id: int, collector_position: Vector2) -> void:
	if not is_instance_valid(actor):
		return
	actor.claim_state = LootActor.ClaimState.DESPAWNED
	if not authoritative_runtime and collector_peer_id > 0:
		_play_pickup_effect(actor, collector_peer_id, collector_position)
	actor.queue_free()

func _play_pickup_effect(actor: LootActor, collector_peer_id: int, collector_position: Vector2) -> void:
	var visual := actor.detach_pickup_visual()
	if visual == null:
		return
	var player_manager := get_parent().get_node_or_null("PlayerSpawnManager") as PlayerSpawnManager
	var collector := player_manager.get_actor(collector_peer_id) if player_manager != null else null
	var collector_ref: WeakRef = weakref(collector) if collector != null else null
	var start := visual.global_position
	var start_scale := visual.scale
	var tween := visual.create_tween()
	tween.tween_method(func(progress: float) -> void:
		var destination := collector_position
		var target := collector_ref.get_ref() as PlayerActor if collector_ref != null else null
		if target != null and target.is_inside_tree() and not target.is_queued_for_deletion():
			destination = target.global_position + Vector2.DOWN * target.movement.depth * sin(GroundSpace.PITCH)
		visual.global_position = start.lerp(destination, progress)
		visual.scale = start_scale * lerpf(1.0, 0.2, progress)
	, 0.0, 1.0, PICKUP_DURATION).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	# Keep the displayed bob at handoff, then fade it out during the flight.
	var weight: Variant = visual.get_instance_shader_parameter(&"float_weight")
	var initial_weight := float(weight) if weight != null else 1.0
	if initial_weight > 0.0:
		tween.parallel().tween_method(func(value: float) -> void:
			visual.set_instance_shader_parameter(&"float_weight", value)
		, initial_weight, 0.0, PICKUP_FLOAT_FADE)
	tween.tween_callback(visual.queue_free)

func _snapshot(actor: LootActor) -> LootEntitySnapshot:
	var snapshot := LootEntitySnapshot.new()
	snapshot.entity_id = actor.network_entity_id
	snapshot.position = actor.global_position
	snapshot.depth = actor.depth
	snapshot.stack = actor.stack # to_payload() immediately copies the wire fields.
	return snapshot

func _on_peer_world_ready(peer_id: int) -> void:
	if GameSession.get_peer_world_id(peer_id) != world_id \
			or (peer_id != NetworkManager.local_peer_id() and not NetworkManager.can_send_to_peer(peer_id)):
		return
	var payloads: Array[Dictionary] = []
	for actor in _loot.values():
		if is_instance_valid(actor):
			payloads.append(_snapshot(actor).to_payload())
	NetworkManager.send_loot_roster(peer_id, world_id, payloads)

func _on_loot_spawn_received(p_world_id: StringName, payload: Dictionary) -> void:
	if authoritative_runtime or p_world_id != world_id or _registry == null:
		return
	var snapshot := LootEntitySnapshot.from_payload(payload)
	if not snapshot.error_message.is_empty() or _loot.has(snapshot.entity_id):
		return
	var actor := LOOT_SCENE.instantiate() as LootActor
	if not _registry.register_remote_entity(snapshot.entity_id, actor):
		actor.free()
		return
	actor.name = "Loot_%d" % snapshot.entity_id
	actor.configure(snapshot.entity_id, snapshot.stack, self, snapshot.throw_origin, snapshot.depth)
	var world := get_parent()
	actor.position = (world as Node2D).to_local(snapshot.position) if world is Node2D else snapshot.position
	world.add_child(actor, true)
	_loot[snapshot.entity_id] = actor

func _on_loot_despawn_received(
	p_world_id: StringName, entity_id: int, collector_peer_id: int, collector_position: Vector2
) -> void:
	if authoritative_runtime or p_world_id != world_id or entity_id <= 0:
		return
	var actor: LootActor = _loot.get(entity_id)
	_loot.erase(entity_id)
	if _registry != null:
		_registry.unregister_entity(entity_id)
	_retire_loot(actor, collector_peer_id, collector_position)
