extends Node2D

# Open stretches of sky in each forest map. Settlements and sewers have no roost.
const BAT_ROOSTS := {
	&"forest_region": Vector2(470, 343),
	&"forest_fern": Vector2(2940, 350),
	&"forest_brook": Vector2(4340, 364),
	&"forest_ridge": Vector2(5750, 312),
	&"forest_orchard": Vector2(7150, 343),
	&"forest_path_1": Vector2(906, 275),
	&"forest_path_2": Vector2(620, 324),
}
var _bat_id := 0
var _bat_night := -1

var context: AdventureContext
var server_runtime_mode: bool = false
var environment_presenter: EnvironmentPresenter
var _gather_targets: Dictionary[StringName, InteractionTarget] = {}
var _gather_items: Dictionary[StringName, FieldGatherPoint] = {}
var _gather_session: AdventureSession
var _consumed_gather: Dictionary[StringName, bool] = {}

func configure(p_context: AdventureContext) -> void:
	context = p_context
	var configured_world := PlayerWorldState.adventure_world_id(context.region_id) if context != null else &""
	var manager := get_node_or_null("PlayerSpawnManager") as PlayerSpawnManager
	if manager != null and context != null:
		manager.configure_world(configured_world)
	var enemy_manager := get_node_or_null("EnemySpawnManager") as EnemySpawnManager
	if enemy_manager != null:
		enemy_manager.configure_world(configured_world, false)
	var loot_manager := get_node_or_null("LootSpawnManager") as LootSpawnManager
	if loot_manager != null:
		loot_manager.configure_world(configured_world, false)

func configure_server_runtime(p_world_id: StringName, p_region_id: StringName) -> void:
	server_runtime_mode = true
	var definition := ContentRegistry.get_definition(p_region_id) as RegionDefinition
	var entry_id: StringName = definition.entry_point_ids[0] if definition != null and not definition.entry_point_ids.is_empty() else &""
	context = AdventureContext.new(p_region_id, &"", entry_id, GameSession.difficulty.id, GameSession.session_id)
	var manager := get_node_or_null("PlayerSpawnManager") as PlayerSpawnManager
	if manager != null:
		manager.world_id = p_world_id
		manager.authoritative_runtime = true
	var enemy_manager := get_node_or_null("EnemySpawnManager") as EnemySpawnManager
	if enemy_manager != null:
		enemy_manager.configure_world(p_world_id)
	var loot_manager := get_node_or_null("LootSpawnManager") as LootSpawnManager
	if loot_manager != null:
		loot_manager.configure_world(p_world_id)
	_remove_runtime_duplicate_services()

func _physics_process(_delta: float) -> void:
	var night := GameSession.night_index() if GameSession.is_night() else -1
	if night == _bat_night:
		return
	var manager := get_node("EnemySpawnManager") as EnemySpawnManager
	if _bat_id > 0:
		manager.retire_enemy(_bat_id)
		_bat_id = 0
	_bat_night = night
	if night < 0:
		return
	var key := StringName("bat_%s_%d" % [context.region_id, night])
	if _gather_session != null and _gather_session.defeated_spawns.has(key):
		return
	_bat_id = manager.spawn_enemy(&"bat", to_global(BAT_ROOSTS[context.region_id]))
	var bat := manager.get_enemy(_bat_id)
	if bat != null:
		bat.finished.connect(_remember_defeat.bind(key))

func _ready() -> void:
	set_physics_process(false)
	if context == null:
		push_error("AdventureRegion requires AdventureContext")
		return
	NetworkManager.gather_consumed_received.connect(_on_gather_consumed_received)
	if server_runtime_mode:
		NetworkManager.gather_requested.connect(_on_gather_requested)
		NetworkManager.peer_world_ready.connect(_on_peer_world_ready)
	# Client visual environment only; never built for ServerWorldRuntime.
	if not server_runtime_mode:
		_create_environment()
		for marker in find_children("*", "Marker2D", true, false):
			if marker is FieldDecoration:
				marker.build_visual()
	else:
		var signs := get_node_or_null("Signs") as Node2D
		if signs != null:
			signs.hide()
	_gather_session = GameSession.adventure_session_for_world(PlayerWorldState.adventure_world_id(context.region_id))
	if _gather_session != null and (server_runtime_mode or not NetworkManager.is_multiplayer_active()):
		_consumed_gather.assign(_gather_session.gathered_by_world.get(context.region_id, {}))
	_create_passages()
	_create_escape_points()
	_create_village_counters()
	_create_death_drops()
	var spawn_enemies := (NetworkManager.is_authoritative_simulation()
			and (server_runtime_mode or not NetworkManager.is_multiplayer_active()))
	set_physics_process(spawn_enemies and BAT_ROOSTS.has(context.region_id))
	if spawn_enemies and context.region_id == &"roadside_1":
		var flow := preload("res://world/adventure/crossing_flow.gd").new()
		flow.width = $Terrain/Asphalt.size.x
		flow.name = "CrossingFlow"
		add_child(flow)
	var enemy_manager := get_node("EnemySpawnManager") as EnemySpawnManager
	for marker in find_children("*", "Marker2D", true, false):
		if marker is FieldGatherPoint and marker.enabled and not _consumed_gather.has(marker.interaction_id):
			_create_gather(marker)
		elif spawn_enemies and marker is FieldEnemySpawnPoint and marker.enabled:
			if _gather_session != null and _gather_session.defeated_spawns.has(marker.spawn_id):
				continue
			var entity := enemy_manager.spawn_enemy(marker.enemy_id, marker.global_position, true, marker.depth)
			var enemy := enemy_manager.get_enemy(entity)
			if enemy != null and (context.region_id in ForestRoute.ALL_REGIONS
					or context.region_id in ExpeditionRoute.ROADS or context.region_id == ExpeditionRoute.SEWER):
				enemy.finished.connect(_remember_defeat.bind(marker.spawn_id))
	var points: Array[RegionPoint] = []
	RegionPoint.collect(self, points)
	var entry: RegionPoint
	for point in points:
		if point.kind == RegionPoint.Kind.ENTRY and point.point_id == context.entry_point_id:
			entry = point
	if entry == null:
		push_error("Missing region entry marker: %s" % context.entry_point_id)
		return
	if not NetworkManager.is_multiplayer_active() and context.entry_point_id in [&"trail_east", &"trail_fork"]:
		var offset: Vector2 = entry.global_position - $PlayerSpawnPoint0.global_position
		for child in get_children():
			if child is PlayerSpawnPoint:
				child.position += offset
	(get_node("PlayerSpawnManager") as PlayerSpawnManager).initialize_spawns()
	if not server_runtime_mode:
		add_child((load("res://presentation/diorama/diorama.tscn") as PackedScene).instantiate())

func _remember_defeat(_enemy: EnemyAgent, spawn_id: StringName) -> void:
	var session := GameSession.adventure_session_for_world(PlayerWorldState.adventure_world_id(context.region_id))
	if session != null:
		session.defeated_spawns[spawn_id] = true

func _exit_tree() -> void:
	if NetworkManager.gather_consumed_received.is_connected(_on_gather_consumed_received):
		NetworkManager.gather_consumed_received.disconnect(_on_gather_consumed_received)
	if NetworkManager.gather_requested.is_connected(_on_gather_requested):
		NetworkManager.gather_requested.disconnect(_on_gather_requested)
	if NetworkManager.peer_world_ready.is_connected(_on_peer_world_ready):
		NetworkManager.peer_world_ready.disconnect(_on_peer_world_ready)

## Background preset path resolved from the region content of this context
## (never from global session phase), so each player's world picks its own visuals.
func environment_path_for_context() -> String:
	if context == null:
		return ""
	var definition := ContentRegistry.get_definition(context.region_id) as RegionDefinition
	return definition.environment_path if definition != null else ""

func environment_loading_color_for_context() -> Color:
	if context == null:
		return Color("091a24")
	var definition := ContentRegistry.get_definition(context.region_id) as RegionDefinition
	return definition.environment_loading_color if definition != null else Color("091a24")

func _create_environment() -> void:
	environment_presenter = EnvironmentPresenter.new()
	environment_presenter.name = "EnvironmentPresenter"
	add_child(environment_presenter)
	environment_presenter.configure_from_path(
		environment_path_for_context(), false, environment_loading_color_for_context()
	)

func _remove_runtime_duplicate_services() -> void:
	for child_name in ["QuestReplicationService", "SettlementReplicationService", "PlayerItemReplicationService"]:
		var service := get_node_or_null(child_name)
		if service != null:
			remove_child(service)
			service.free()

## Both worlds use the authored stations, independent of local animation time.
func _create_village_counters() -> void:
	var residents := get_node_or_null("MouseVillage/Residents")
	if residents == null:
		return
	for role: StringName in [&"Merchant", &"QuestGiver"]:
		var marker := residents.get_node(NodePath(role)) as FieldDecoration
		var merchant := role == &"Merchant"
		var id := VillageTradeService.MERCHANT if merchant else VillageTradeService.KEEPER
		var target := WorldHelpers.add_interaction(self, id, "PROMPT_TALK_TO",
			to_local(marker.global_position), Vector2(78, 58), Color.TRANSPARENT, 3)
		target.gather_depth = marker.depth
		target.prompt_args = {"npc": id}
		if server_runtime_mode:
			continue
		var label := WorldHelpers.add_label(target, "SIGN_PODO" if merchant else "SIGN_BORI",
			Vector2(-90, -146), Color("ffedb8"))
		label.size.x = 180
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		target.add_child(QuestGuidance.Badge.new(id, -75))
		target.activated.connect(_talk_to_resident.bind(target))

func _talk_to_resident(actor: Node, target: InteractionTarget) -> void:
	var interface := get_tree().get_first_node_in_group(&"quest_interface") as QuestInterface
	if interface != null and actor is PlayerActor and actor.peer_id == GameSession.get_local_peer_id():
		interface.open_resident(target, actor)

func _create_passages() -> void:
	for passage: StringName in ExpeditionRoute.PASSAGE_MARKERS:
		var destination := ExpeditionRoute.destination(context.region_id, passage)
		if destination.is_empty():
			continue
		var marker := get_node(ExpeditionRoute.PASSAGE_MARKERS[passage]) as Marker2D
		var target := WorldHelpers.add_interaction(self, passage, ExpeditionRoute.sign_key(destination),
			to_local(marker.global_position), Vector2(80, 64), Color.TRANSPARENT, 2)
		if passage == ForestRoute.FORK:
			# The path runs from the lane at Z=0 to the back edge of the grove.
			target.gather_depth = GroundSpace.BACK * 0.5
			target.depth_half_extent = absf(target.gather_depth)
		if not server_runtime_mode:
			_add_passage_arrow(target, marker.rotation + (PI if passage in [ForestRoute.WEST, ExpeditionRoute.WEST] else 0.0))
			target.activated.connect(_travel.bind(passage, destination))

func _add_passage_arrow(target: InteractionTarget, angle: float) -> void:
	# Outline the arrow against both the sunlit ground and the trees.
	for width in [10.0, 5.0]:
		var arrow := Line2D.new()
		arrow.points = PackedVector2Array([Vector2(-6, -10), Vector2(5, 0), Vector2(-6, 10)])
		arrow.width = width
		arrow.default_color = Color("412b20") if width > 5 else Color("ffedb8")
		arrow.position = Vector2(0, -59)
		arrow.rotation = angle
		target.add_child(arrow)

func _travel(actor: Node, passage: StringName, destination: StringName) -> void:
	if actor is PlayerActor and actor.peer_id == GameSession.get_local_peer_id():
		var result := NetworkManager.request_enter_region(passage, destination)
		if not result.success:
			GameSession.last_message = result.message

func _create_escape_points() -> void:
	var points: Array[RegionPoint] = []
	RegionPoint.collect(self, points)
	for point in points:
		if point.kind != RegionPoint.Kind.ESCAPE:
			continue
		var target := EscapePoint2D.new()
		target.interaction_id = point.point_id
		target.prompt = "PROMPT_ESCAPE"
		target.interaction_priority = 4
		target.requires_landing = point.requires_landing
		target.display_policy = GameSession.current_difficulty_for_world(PlayerWorldState.adventure_world_id(context.region_id)).escape_display
		target.position = to_local(point.global_position)
		target.collision_layer = 8
		target.collision_mask = 0
		var collision := CollisionShape2D.new()
		var shape := RectangleShape2D.new()
		shape.size = Vector2(50, 48)
		collision.shape = shape
		target.add_child(collision)
		var visual := Polygon2D.new()
		visual.polygon = PackedVector2Array([-20,-20,20,-20,20,20,-20,20])
		visual.color = Color("315b63")
		target.add_child(visual)
		add_child(target)
		target.activated.connect(func(actor: Node) -> void:
			if server_runtime_mode and actor is PlayerActor:
				var escape := NetworkManager._escape_at_point(actor.peer_id, point.point_id)
				# Success text comes from the authoritative return; only failures here.
				if not escape.success:
					GameSession.notifications.notify_peer(actor.peer_id, escape.message)
			else:
				GameSession.last_message = NetworkManager.request_escape_at_point(point.point_id).message
		)

func _create_death_drops() -> void:
	var manager := DeathDropManager.new()
	manager.name = "DeathDropManager"
	manager.configure(context.region_id, server_runtime_mode or not NetworkManager.is_multiplayer_active())
	add_child(manager)

func _create_gather(point: FieldGatherPoint) -> void:
	var id := point.interaction_id
	var definition := ContentRegistry.get_item(point.item_id)
	if definition == null or id.is_empty() or point.amount <= 0 or _gather_targets.has(id):
		push_error("Invalid gather marker: %s" % point.get_path())
		return
	var target := WorldHelpers.add_interaction(self, id, "PROMPT_GATHER", to_local(point.global_position), FieldGatherPoint.TARGET_SIZE, Color("8b6f47"), 2)
	target.prompt_args = {"item": definition.id, "quantity": point.amount}
	if point.custom_depth:
		target.gather_depth = point.depth
		for child in target.get_children():
			if child is Polygon2D:
				child.position.y += point.depth * sin(GroundSpace.PITCH)
	target.add_to_group(&"world_gather")
	_gather_targets[id] = target
	_gather_items[id] = point
	target.activated.connect(func(actor: Node) -> void:
		if not actor is PlayerActor:
			return
		if server_runtime_mode or not NetworkManager.is_multiplayer_active():
			if NetworkManager.authoritative_actor(actor.peer_id) == actor:
				_try_gather(actor.peer_id, id)
		else:
			NetworkManager.request_gather(id)
	)

func _on_gather_requested(peer_id: int, world_id: StringName, interaction_id: StringName) -> void:
	if server_runtime_mode and context != null \
			and world_id == PlayerWorldState.adventure_world_id(context.region_id):
		_try_gather(peer_id, interaction_id)

func _try_gather(peer_id: int, interaction_id: StringName) -> bool:
	if not NetworkManager.is_authoritative_simulation() or is_queued_for_deletion() or not is_inside_tree() \
			or (NetworkManager.is_multiplayer_active() and not server_runtime_mode) \
			or _consumed_gather.has(interaction_id) or context.game_session_id != GameSession.session_id \
			or (_gather_session != null and GameSession.adventure_session_for_peer(peer_id) != _gather_session) \
			or GameSession.get_peer_world_id(peer_id) != PlayerWorldState.adventure_world_id(context.region_id):
		return false
	var target: InteractionTarget = _gather_targets.get(interaction_id)
	var point: FieldGatherPoint = _gather_items.get(interaction_id)
	var player_manager := get_node_or_null("PlayerSpawnManager") as PlayerSpawnManager
	var actor := player_manager.get_actor(peer_id) if player_manager != null else null
	var runtime := GameSession.get_player_runtime(peer_id)
	if target == null or not target.enabled or point == null or not point.enabled or actor == null or runtime == null \
			or actor != NetworkManager.authoritative_actor(peer_id) or not actor.has_current_life() \
			or actor.player_state() != GameSession.get_player(peer_id) \
			or runtime.life_phase != PlayerRuntimeState.LifePhase.ALIVE \
			or actor.hurt.is_active() or actor.dodge.is_active() \
			or not target.within_depth(actor) or actor.global_position.distance_to(target.global_position) > FieldGatherPoint.SERVER_DISTANCE:
		return false
	_gather_session = GameSession.adventure_session_for_peer(peer_id)
	if _gather_session == null:
		return false
	target.enabled = false # Reserve before synchronous inventory and quest observers.
	var result := GameSession.collect_adventure_loot_for_peer(
		point.item_id, point.amount, peer_id
	)
	if result.changed <= 0:
		target.enabled = true
		return false
	_consumed_gather[interaction_id] = true
	_gather_session.gathered_by_world[context.region_id] = _consumed_gather
	GameSession.notifications.notify_peer(peer_id, "Unsecured loot: %s x%d" % [point.item_id, result.changed])
	_gather_targets.erase(interaction_id)
	target.queue_free()
	NetworkManager.broadcast_gather_consumed(PlayerWorldState.adventure_world_id(context.region_id), interaction_id)
	return true

func _on_gather_consumed_received(world_id: StringName, interaction_id: StringName) -> void:
	if server_runtime_mode or context == null \
			or world_id != PlayerWorldState.adventure_world_id(context.region_id):
		return
	var target: Variant = _gather_targets.get(interaction_id)
	_gather_targets.erase(interaction_id)
	if is_instance_valid(target) and target is InteractionTarget:
		target.enabled = false
		target.queue_free()

func _on_peer_world_ready(peer_id: int) -> void:
	var world_id := PlayerWorldState.adventure_world_id(context.region_id) if context != null else &""
	if server_runtime_mode and GameSession.get_peer_world_id(peer_id) == world_id:
		var ids: Array[StringName] = []
		ids.assign(_consumed_gather.keys())
		NetworkManager.send_gather_state(peer_id, world_id, ids)

func _escape(result: AdventureSession.Result) -> void:
	var transition := NetworkManager.request_return_to_settlement(result)
	# On the authority a successful return already notified the returning
	# player with its loot summary; do not replace it with the transition text.
	if not transition.success or not NetworkManager.is_authoritative_simulation():
		GameSession.last_message = transition.message
