extends Node
## Process-separated ENet probe for the Forest Trail: server-owned enemy spawns,
## frog targeting and leap damage, replicated animation state, a late entrant,
## leash/return, and replicated death and removal for the frog and the beetle.

const SETTLEMENT: StringName = &"settlement"
const FOREST: StringName = &"adventure:forest_region"
const FOREST_ENEMIES := 4
const GATE := Vector2(1010, 510)

var role := ""
var index := 0
var port := NetworkManager.DEFAULT_PORT
var expected_players := 2
var world_layer: Node
var _server_root: ServerWorldRoot
var _confirmations: Dictionary[String, Dictionary] = {}
var _remote_peers: Array[int] = []
var _finished := false
var _deadline_msec := 0
## entity id -> animations its replica has shown on this process.
var _furthest_depth: Dictionary[int, float] = {}
var _seen_animations: Dictionary[int, Dictionary] = {}

func _ready() -> void:
	_parse_arguments()
	_deadline_msec = Time.get_ticks_msec() + 70000
	world_layer = Node.new()
	world_layer.name = "WorldLayer"
	add_child(world_layer)
	SceneRouter.register_world_layer(world_layer)
	NetworkManager.local_world_assignment_received.connect(_on_world_assignment)
	NetworkManager.connection_failed.connect(func() -> void: _fail(NetworkManager.last_error))
	if role == "host":
		_server_root = ServerWorldRoot.new()
		_server_root.name = "ServerWorldRoot"
		add_child(_server_root)
		if NetworkManager.host_game(port, expected_players) != OK or not GameSession.start_new_game() \
				or not SceneRouter.go_to_settlement():
			_fail("host setup failed")
			return
		print("FOREST HOST LISTENING")
		call_deferred("_run_host_scenario")
	elif NetworkManager.join_game("127.0.0.1", port) != OK:
		_fail("client setup failed")

func _process(_delta: float) -> void:
	if _finished:
		return
	if Time.get_ticks_msec() > _deadline_msec:
		_fail("timeout role=%s world=%s confirmations=%s" % [role, SceneRouter.current_world_id(), _confirmations.keys()])
		return
	var manager := _enemy_manager()
	if manager == null:
		return
	for entity_id in manager._enemies:
		var enemy := manager.get_enemy(entity_id)
		if enemy != null and enemy.animation_presenter != null:
			_furthest_depth[entity_id] = maxf(_furthest_depth.get(entity_id, 0.0), enemy.depth)
			if not _seen_animations.has(entity_id):
				_seen_animations[entity_id] = {}
			_seen_animations[entity_id][String(enemy.animation_presenter.current_animation)] = true

func _run_host_scenario() -> void:
	if not await _wait_until(func() -> bool:
		return NetworkManager.players.size() == expected_players and _all_peers_ready()
	, 15.0):
		_fail("players did not become ready")
		return
	for peer_id in NetworkManager.players:
		if peer_id != 1:
			_remote_peers.append(peer_id)
	_remote_peers.sort()
	var b_peer := _remote_peers[0]
	var c_peer := _remote_peers[1] if _remote_peers.size() > 1 else 0

	# B enters alone. The server runtime owns every spawn.
	if not await _enter_client(b_peer):
		return
	var runtime := _server_root.runtime(FOREST)
	if runtime == null or runtime.enemy_manager() == null or runtime.participant_peer_ids() != [b_peer]:
		_fail("Forest authoritative runtime was not created for B alone")
		return
	var enemies := _runtime_enemies(runtime)
	var frog: FrogAgent
	var beetle: EnemyAgent
	var kinds: Dictionary[StringName, int] = {}
	for enemy in enemies:
		kinds[enemy.definition.id] = int(kinds.get(enemy.definition.id, 0)) + 1
		if enemy.animation_presenter != null or not enemy.is_simulation_authority():
			_fail("server runtime enemy is not a visual-free authority: %d" % enemy.network_entity_id)
			return
		if enemy is FrogAgent and frog == null:
			frog = enemy
		elif not enemy is FrogAgent and beetle == null:
			beetle = enemy
	if enemies.size() != FOREST_ENEMIES or kinds.get(&"frog", 0) != 2 or kinds.get(&"sewer_beetle", 0) != 2:
		_fail("Forest did not spawn two frogs and two beetles on the server: %s" % kinds)
		return
	var b_roster := _confirmation("ENTER", b_peer).get("enemies", {}) as Dictionary
	if not _roster_matches(b_roster, enemies):
		_fail("B's enemy roster differs from the server: %s" % b_roster)
		return
	if SceneRouter.current_world_id() != SETTLEMENT or _enemy_manager() != null:
		_fail("host presentation left Settlement or shows Forest enemies")
		return

	# Frog targeting, chase, leap attack: decided and damaged on the server only.
	var b_actor := runtime.player_manager().get_actor(b_peer)
	if b_actor == null:
		_fail("B has no authoritative Forest actor")
		return
	var hits: Array[int] = [0]
	var attacks: Array[int] = [0]
	var hops: Array[int] = [0]
	b_actor.health.invulnerability_seconds = 0.0
	var frog_damage: Array[float] = [0.0]
	b_actor.health.damaged.connect(func(context: DamageContext) -> void:
		# Other forest enemies may join the fight; only this frog's leaps are counted.
		if context.source == frog:
			hits[0] += 1
			frog_damage[0] += context.amount
	)
	frog.state_changed.connect(func(id: StringName) -> void:
		if id == &"attack":
			attacks[0] += 1
		elif id == &"hop":
			hops[0] += 1
	)
	# Open ground with nothing reachable overhead.
	b_actor.global_position = Vector2(1960.0, 518.0)
	b_actor.movement.depth = 108.0
	b_actor.velocity = Vector2.ZERO
	frog.global_position = Vector2(2140.0, 524.0)
	frog.patrol_origin = frog.global_position
	frog.velocity = Vector2.ZERO
	frog.change_state(&"idle")
	var health_before := b_actor.health.current_health
	if not await _wait_until(func() -> bool: return attacks[0] >= 2 and frog.current_state_id != &"attack", 12.0):
		_fail("server frog did not chase and attack B: state=%s attacks=%d hops=%d target=%s" % [frog.current_state_id, attacks[0], hops[0], frog.player])
		return
	if frog.player != b_actor or hops[0] < 1 or hits[0] < 1 or hits[0] > attacks[0] or b_actor.health.current_health >= health_before:
		_fail("frog attack accounting is wrong: hits=%d attacks=%d hops=%d health %.1f -> %.1f" % [hits[0], attacks[0], hops[0], health_before, b_actor.health.current_health])
		return
	if frog_damage[0] <= 0.0 or frog_damage[0] > float(attacks[0]) * frog.effect_stats.value(&"attack_power") + 0.01:
		_fail("a leap damaged B more than once: %.2f over %d attacks" % [frog_damage[0], attacks[0]])
		return
	_send_command(b_peer, "REPORT_ENEMY", {"entity_id": frog.network_entity_id})
	if not await _wait_until(func() -> bool: return _confirmed("REPORT_ENEMY", b_peer)):
		_fail("B did not report the frog replica")
		return
	var frog_report := _confirmation("REPORT_ENEMY", b_peer)
	if float(frog_report.get("furthest_depth", 0.0)) < 60.0:
		_fail("B did not see the frog approach in depth: %s" % frog_report)
		return
	var frog_seen := frog_report.get("seen", []) as Array
	for animation in ["jump_start", "attack"]:
		if not frog_seen.has(animation):
			_fail("B's frog replica never showed %s: %s" % [animation, frog_seen])
			return
	if not frog_seen.has("jump") and not frog_seen.has("fall"):
		_fail("B's frog replica never showed an airborne clip: %s" % [frog_seen])
		return
	if bool(frog_report.get("simulating", true)) or bool(frog_report.get("hurtbox", true)):
		_fail("B's frog replica simulates or can be hit locally")
		return
	if float(frog_report.get("local_health", 0.0)) >= float(frog_report.get("local_max_health", 0.0)):
		_fail("B did not receive the frog's damage from the server: %s" % frog_report)
		return

	# Leash: the target walks away, the frog goes home instead of chasing forever.
	b_actor.health.god_mode = true
	b_actor.global_position = Vector2(300.0, 518.0)
	b_actor.movement.depth = 0.0
	b_actor.velocity = Vector2.ZERO
	if not await _wait_until(func() -> bool:
		return (frog.current_state_id == &"idle" or frog.current_state_id == &"patrol") \
			and frog.distance_from_origin() <= frog.patrol_radius + 12.0
	, 12.0):
		_fail("frog did not return home after losing B: state=%s x=%.0f origin=%.0f" % [frog.current_state_id, frog.global_position.x, frog.patrol_origin.x])
		return
	if frog.global_position.x < 1300.0 or frog.global_position.x > 2400.0 or frog.global_position.y > 560.0:
		_fail("frog left its terrain: %s" % frog.global_position)
		return

	# Late entrants restore the live enemy state: C (three players), then the host.
	if c_peer != 0:
		if not await _enter_client(c_peer):
			return
		if not _roster_matches(_confirmation("ENTER", c_peer).get("enemies", {}) as Dictionary, _runtime_enemies(runtime)):
			_fail("late client C did not restore the live enemy roster")
			return
	NetworkManager.authoritative_actor(1).position = GATE
	var host_enter := NetworkManager.request_enter_region(&"forest_gate", &"forest_region")
	if not host_enter.success or not await _wait_until(func() -> bool:
		return NetworkManager.is_local_world_ready() and SceneRouter.current_world_id() == FOREST \
			and _enemy_manager() != null and _enemy_manager()._enemies.size() == FOREST_ENEMIES
	, 8.0):
		_fail("late host entrant did not receive the Forest enemy roster")
		return
	await get_tree().create_timer(0.4).timeout
	if not _roster_matches(_local_roster(), _runtime_enemies(runtime)):
		_fail("host presentation roster differs from the authoritative runtime: %s" % _local_roster())
		return
	var expected_participants: Array[int] = [1, b_peer]
	if c_peer != 0:
		expected_participants.append(c_peer)
	expected_participants.sort()
	if runtime.participant_peer_ids() != expected_participants or _runtime_enemies(runtime).size() != FOREST_ENEMIES:
		_fail("late entrants changed the authoritative enemy set")
		return
	# With several players present the server still picks one valid target.
	frog.change_state(&"idle")
	var host_actor := runtime.player_manager().get_actor(1)
	host_actor.health.god_mode = true
	host_actor.global_position = frog.global_position + Vector2(-120.0, -6.0)
	if not await _wait_until(func() -> bool: return frog.player == host_actor and frog.current_state_id != &"idle" and frog.current_state_id != &"patrol", 6.0):
		_fail("server frog did not retarget the nearest valid player")
		return
	host_actor.global_position = Vector2(200.0, 518.0)

	# Death and removal replicate for both kinds; loot stays server-owned.
	var doomed: Array[int] = [frog.network_entity_id, beetle.network_entity_id]
	var loot_before := runtime.loot_manager().entity_ids().size()
	for enemy in [frog, beetle]:
		enemy.health.invulnerability_seconds = 0.0
		enemy.health.receive_damage(DamageContext.new(9999.0, &"physical", b_actor, &"player", Vector2.ZERO))
		if enemy.current_state_id != &"dead":
			_fail("lethal damage did not kill enemy %d" % enemy.network_entity_id)
			return
	if not await _wait_until(func() -> bool: return _runtime_enemies(runtime).size() == FOREST_ENEMIES - doomed.size(), 4.0):
		_fail("dead enemies were not removed from the server runtime")
		return
	if runtime.loot_manager().entity_ids().size() < loot_before:
		_fail("enemy death removed server loot")
		return
	for peer_id in expected_participants:
		if peer_id == 1:
			continue
		_send_command(peer_id, "REPORT_GONE", {"ids": doomed, "require_death": peer_id == b_peer or true})
	if not await _wait_until(func() -> bool:
		for peer_id in expected_participants:
			if peer_id != 1 and not _confirmed("REPORT_GONE", peer_id):
				return false
		return true
	, 6.0):
		_fail("clients did not confirm enemy death and removal")
		return
	if not await _wait_until(func() -> bool: return _enemy_manager() != null and _enemy_manager()._enemies.size() == FOREST_ENEMIES - doomed.size(), 4.0):
		_fail("host presentation kept a dead enemy")
		return
	for entity_id in doomed:
		if not (_seen_animations.get(entity_id, {}) as Dictionary).has("death"):
			_fail("host presentation never showed the death of enemy %d" % entity_id)
			return
	if not await _check_village(runtime, b_peer):
		return
	if not await _follow_trail(b_peer, ForestRoute.WEST):
		return
	if not await _follow_trail(1, ForestRoute.EAST):
		return
	if not await _check_cross_world_kills(runtime, b_peer):
		return
	if not await _check_debug_travel(b_peer):
		_fail("host debug travel failed or changed the remote player's expedition")
		return
	_finish_success()

func _debug_panel_allowed() -> bool:
	var debug := preload("res://devtools/debug_panel.gd").new()
	add_child(debug)
	var key := InputEventAction.new()
	key.action = &"debug_panel"
	key.pressed = true
	debug._unhandled_input(key)
	var allowed := debug.panel.visible and not debug.map_warp.disabled
	debug.free()
	return allowed

func _check_debug_travel(remote: int) -> bool:
	if not _debug_panel_allowed() or GameSession.debug_travel(SETTLEMENT):
		return false
	var remote_world := GameSession.get_peer_world(remote)
	var participant := GameSession.adventure_session_for_peer(remote).get_player_adventure(remote)
	var host := GameSession.adventure_session_for_peer(1).get_player_adventure(1)
	GameSession.debug_map_warp = true
	for id: StringName in [&"forest_treetop", &"forest_fern", SETTLEMENT, &"roadside_1", SETTLEMENT]:
		var expected := id if id == SETTLEMENT else PlayerWorldState.adventure_world_id(id)
		if not GameSession.debug_travel(id) or not await _wait_until(func() -> bool:
			return NetworkManager.is_local_world_ready() and SceneRouter.current_world_id() == expected):
			print("Host travel failed at ", id)
			return false
		if GameSession.get_peer_world(remote).revision != remote_world.revision \
				or GameSession.adventure_session_for_peer(remote).get_player_adventure(remote) != participant:
			return false
		if id in ForestRoute.ALL_REGIONS and GameSession.adventure_session_for_peer(1).get_player_adventure(1) != host:
			return false
	GameSession.debug_map_warp = false
	print("HOST DEBUG TRAVEL PASS")
	return true

func _follow_trail(peer: int, passage: StringName) -> bool:
	var steps: Array[StringName] = []
	steps.resize(ForestRoute.REGIONS.size() - 1)
	steps.fill(passage)
	if peer != 1 and passage == ForestRoute.EAST:
		# Detour before the village while the host remains in the first forest.
		steps.pop_back()
		steps.append_array([ForestRoute.FORK, ForestRoute.EAST, ForestRoute.EAST, ForestRoute.EAST,
			ForestRoute.WEST, ForestRoute.WEST, ForestRoute.WEST, ForestRoute.WEST, ForestRoute.EAST])
	for direction in steps:
		var region := GameSession.get_peer_world(peer).region_id
		var destination := ForestRoute.destination(region, direction)
		var actor := NetworkManager.authoritative_actor(peer)
		var target := _server_root.runtime(GameSession.get_peer_world_id(peer)).interaction_target(direction)
		if target == null or destination.is_empty():
			_fail("missing forest passage in " + region)
			return false
		actor.global_position = target.global_position
		actor.movement.depth = GroundSpace.BACK if direction == ForestRoute.FORK else 0.0
		actor.velocity = Vector2.ZERO
		if peer == 1:
			var result := NetworkManager.request_enter_region(direction, destination)
			if not result.success:
				_fail("host passage: " + result.message)
				return false
		else:
			_send_command(peer, "TRAVEL", {"passage": direction, "destination": destination})
		if not await _wait_until(func() -> bool:
			return GameSession.get_peer_world(peer).region_id == destination and NetworkManager.is_peer_world_ready(peer)
		, 8.0):
			_fail("passage to " + destination)
			return false
	return true

func _check_village(forest: ServerWorldRuntime, peer: int) -> bool:
	var visitor := NetworkManager.authoritative_actor(peer)
	# Pick up a real drop from one of the two enemies defeated above.
	var drops := forest.loot_manager()
	if drops.entity_ids().is_empty():
		_fail("no enemy loot to sell")
		return false
	var drop := drops.get_loot(drops.entity_ids()[0])
	var item_id := drop.stack.item_id
	var quantity := drop.stack.quantity
	visitor.global_position = drop.global_position
	visitor.movement.depth = drop.depth
	if not drops.server_try_pickup(peer, drop.network_entity_id).success:
		_fail("B could not pick up enemy loot")
		return false
	if not await _follow_trail(peer, ForestRoute.EAST):
		return false
	var village := _server_root.runtime(GameSession.get_peer_world_id(peer))
	visitor = NetworkManager.authoritative_actor(peer)
	for step: String in ["ACCEPT", "TRADE", "CLAIM"]:
		var counter := village.interaction_target(&"podo" if step == "TRADE" else &"bori")
		if counter == null:
			_fail("missing server counter for " + step)
			return false
		visitor.global_position = counter.global_position
		visitor.movement.depth = counter.gather_depth
		visitor.velocity = Vector2.ZERO
		_send_command(peer, step, {})
		if not await _wait_until(func() -> bool: return _confirmed(step, peer), 8.0):
			_fail("remote village step failed: " + step)
			return false
	var bag := GameSession.get_player(peer).inventory
	if GameSession.village_loot_for_peer(peer).count(item_id) != quantity - 1 \
			or bag.count(&"clean_pebble") != 6 or bag.count(&"berry") != 1 or bag.count(&"water_drop") != 1 \
			or GameSession.get_local_player().inventory.count(&"clean_pebble") != 0:
		_fail("village sale, purchase and quest reward must affect only B")
		return false
	if not GameSession.camp_available(&"camp_archive") or GameSession.camp_available(&"camp_storage"):
		_fail("remote report must unlock only the archive on the host")
		return false
	print("FOREST VILLAGE TRADE AND QUEST OK")
	return true

func _village_step(step: String) -> bool:
	var quests := $QuestReplicationService as QuestReplicationService
	var bag := GameSession.get_local_player().inventory
	var id := &"village_message"
	var replies: Array[QuestIntentResult] = []
	var capture := func(reply: QuestIntentResult) -> void: replies.append(reply)
	quests.command_completed.connect(capture, CONNECT_ONE_SHOT)
	var talk := quests.request_talk(&"podo" if step == "TRADE" else &"bori")
	if talk <= 0 or not await _wait_until(func() -> bool: return not quests.is_intent_pending(talk)):
		return false
	match step:
		"ACCEPT":
			var intro := &"lost_hamster"
			if not await _wait_until(func() -> bool: return quests.quest_view(intro).completed):
				return false
			quests.request_quest_action(QuestIntentCommand.Action.REPORT, intro, 1)
			if not await _wait_until(func() -> bool: return quests.quest_view(intro).reported):
				return false
			quests.request_quest_action(QuestIntentCommand.Action.CLAIM, intro, 1)
			if not await _wait_until(func() -> bool: return GameSession.camp_available(&"camp_archive") and quests.quest_view(intro).reward_claimed):
				return false
			quests.request_quest_action(QuestIntentCommand.Action.ACCEPT, id, 0)
			return await _wait_until(func() -> bool: return quests.quest_view(id).run == 1)
		"TRADE":
			if replies.size() != 1 or replies[0].loot_items().size() != 1:
				return false
			var drop := replies[0].loot_items()[0]
			quests.command_completed.connect(capture, CONNECT_ONE_SHOT)
			var sale := quests.request_trade(QuestIntentCommand.Action.SELL_LOOT, drop.item_id)
			if sale <= 0 or not await _wait_until(func() -> bool:
				return replies.size() == 2 and replies[1].success and replies[1].loot_count(drop.item_id) == drop.quantity - 1 \
					and bag.count(&"clean_pebble") == 1):
				return false
			var batch := VillageTradeBatch.new(false)
			batch.add(&"berry", 2, false)
			batch.add(&"water_drop", 1, false)
			quests.command_completed.connect(capture, CONNECT_ONE_SHOT)
			if quests.request_batch(batch) <= 0 or not await _wait_until(func() -> bool:
				return replies.size() == 3 and replies[2].success and bag.count(&"clean_pebble") == 4 \
					and bag.count(&"berry") == 0 and bag.count(&"water_drop") == 0):
				return false
			var purchase := VillageTradeBatch.new(true)
			purchase.add(&"berry", 1)
			purchase.add(&"water_drop", 1)
			quests.command_completed.connect(capture, CONNECT_ONE_SHOT)
			return quests.request_batch(purchase) > 0 and await _wait_until(func() -> bool:
				return replies.size() == 4 and replies[3].success and quests.quest_view(id).completed \
					and bag.count(&"berry") == 1 and bag.count(&"water_drop") == 1 and bag.count(&"clean_pebble") == 0)
		"CLAIM":
			quests.request_quest_action(QuestIntentCommand.Action.REPORT, id, 1)
			if not await _wait_until(func() -> bool: return quests.quest_view(id).reported):
				return false
			quests.request_quest_action(QuestIntentCommand.Action.CLAIM, id, 1)
			return await _wait_until(func() -> bool:
				return quests.quest_view(id).reward_claimed and bag.count(&"clean_pebble") == 6)
	return false

func _check_cross_world_kills(forest: ServerWorldRuntime, b_peer: int) -> bool:
	var host := NetworkManager.authoritative_actor(1)
	var cart := _server_root.runtime(GameSession.get_peer_world_id(1)).interaction_target(&"mouse_village")
	if cart == null or NetworkManager.request_escape_at_point(&"mouse_village").success:
		_fail("village escape missing or accessible from the trailhead")
		return false
	host.global_position = cart.global_position
	host.movement.depth = 0.0
	if not NetworkManager.request_escape_at_point(&"mouse_village").success or not await _wait_until(func() -> bool:
		return NetworkManager.is_local_world_ready() and SceneRouter.current_world_id() == SETTLEMENT):
		_fail("host could not return from Forest for cross-world quest check")
		return false
	NetworkManager.authoritative_actor(1).position = Vector2(865, 510)
	var sewer_id := PlayerWorldState.adventure_world_id(&"sewer_region")
	if not NetworkManager.request_enter_region(&"sewer_gate", &"sewer_region").success or not await _wait_until(func() -> bool:
		return NetworkManager.is_local_world_ready() and GameSession.get_local_player_world().region_id in ExpeditionRoute.ROADS):
		_fail("host could not enter Roadside alongside B's Forest")
		return false
	for id in ExpeditionRoute.ROADS:
		var traveler := NetworkManager.authoritative_actor(1)
		var passage := ExpeditionRoute.forward_passage(id)
		var destination := ExpeditionRoute.destination(id, passage)
		traveler.global_position = (traveler.get_parent().get_node(NodePath(passage)) as InteractionTarget).global_position
		if not NetworkManager.request_enter_region(passage, destination).success or not await _wait_until(func() -> bool:
			return NetworkManager.is_local_world_ready() and GameSession.get_local_player_world().region_id == destination):
			_fail("host could not cross " + id)
			return false
	var forest_enemy: EnemyAgent
	for enemy in _runtime_enemies(forest):
		if enemy.definition.id == &"sewer_beetle":
			forest_enemy = enemy
	if forest_enemy == null:
		_fail("expected a remaining Forest beetle")
		return false
	var manager := _server_root.runtime(sewer_id).enemy_manager()
	# Authored rosters differ: a sewer rat can already own the Forest beetle's ID.
	# Allocate matching beetles through each world's real registry at distinct depths.
	var forest_manager := forest.enemy_manager()
	var shared_id := forest_manager.spawn_enemy(&"sewer_beetle", Vector2(400, 395), true, -75.0)
	var sewer_entity := manager.spawn_enemy(&"sewer_beetle", Vector2(400, 395), true, 86.0)
	for attempt in 32:
		if shared_id == sewer_entity or mini(shared_id, sewer_entity) <= 0:
			break
		if shared_id < sewer_entity:
			shared_id = forest_manager.spawn_enemy(&"sewer_beetle", Vector2(400, 395), true, -75.0)
		else:
			sewer_entity = manager.spawn_enemy(&"sewer_beetle", Vector2(400, 395), true, 86.0)
	forest_enemy = forest_manager.get_enemy(shared_id)
	var sewer_enemy := manager.get_enemy(shared_id)
	if shared_id != sewer_entity or forest_enemy == null or sewer_enemy == null or sewer_enemy.definition.id != forest_enemy.definition.id:
		_fail("two world instances did not allocate the same beetle entity id")
		return false
	if forest_enemy.patrol_depth != -75.0 or sewer_enemy.patrol_depth != 86.0 or not await _wait_until(func() -> bool:
		var replica := _enemy_manager().get_enemy(shared_id)
		return replica != null and replica.patrol_depth == 86.0):
		_fail("enemy spawn depth was lost across world registries or the replicated initial spawn")
		return false
	var objective := QuestObjectiveDefinition.new()
	objective.objective_id = &"kill_sewer_beetle"
	objective.type = QuestObjectiveDefinition.ObjectiveType.KILL_ENEMY
	objective.target_id = &"sewer_beetle"
	objective.required_amount = 2
	var party := QuestDefinition.new()
	party.id = &"_probe_cross_party"
	party.objectives = [objective]
	var personal := party.duplicate() as QuestDefinition
	personal.id = &"_probe_cross_personal"
	personal.scope = QuestDefinition.Scope.PERSONAL
	ContentRegistry._definitions[party.id] = party
	ContentRegistry._definitions[personal.id] = personal
	GameSession.start_quest(party.id)
	for peer in [1, b_peer]:
		GameSession.start_quest(personal.id, GameSession.get_player_id(peer))
	var kills: Array[GameplayEvent] = []
	var capture := func(event: GameplayEvent) -> void:
		if event.type == QuestObjectiveDefinition.ObjectiveType.KILL_ENEMY:
			kills.append(event)
	GameSession.subscribe_gameplay_events(capture)
	for pair in [[forest_enemy, b_peer], [sewer_enemy, 1]]:
		var enemy: EnemyAgent = pair[0]
		enemy.health.invulnerable_remaining = 0.0
		enemy.health.receive_damage(DamageContext.new(9999.0, &"physical", NetworkManager.authoritative_actor(pair[1]), &"player", Vector2.ZERO))
	var observed := await _wait_until(func() -> bool: return kills.size() >= 2)
	GameSession.unsubscribe_gameplay_events(capture)
	var valid := observed and kills.size() == 2 and kills[0].source_id != kills[1].source_id and GameSession.get_shared_quest_states()[party.id].progress[0] == 2
	for peer in [1, b_peer]:
		var owner := GameSession.get_player_id(peer)
		valid = valid and GameSession.progression.get_quest_state(personal.id, owner, ContentRegistry).progress[0] == 1
	ContentRegistry._definitions.erase(party.id)
	ContentRegistry._definitions.erase(personal.id)
	if not valid:
		_fail("identical runtime IDs in two worlds must credit both owners and the party exactly once")
		return false
	print("FOREST/SEWER CROSS-WORLD QUEST SOURCES OK entity=%d" % shared_id)
	return true

func _enter_client(peer_id: int) -> bool:
	var actor := NetworkManager.authoritative_actor(peer_id)
	if actor != null:
		actor.position = GATE
		actor.velocity = Vector2.ZERO
	_send_command(peer_id, "ENTER", {})
	if not await _wait_until(func() -> bool: return _confirmed("ENTER", peer_id), 10.0):
		_fail("client %d did not enter the Forest" % peer_id)
		return false
	return true

func _runtime_enemies(runtime: ServerWorldRuntime) -> Array[EnemyAgent]:
	var result: Array[EnemyAgent] = []
	for entity_id in runtime.enemy_manager()._enemies:
		var enemy := runtime.enemy_manager().get_enemy(entity_id)
		if enemy != null:
			result.append(enemy)
	return result

## Same ids, same kinds, and positions close to the authoritative ones.
func _roster_matches(roster: Dictionary, enemies: Array[EnemyAgent]) -> bool:
	if roster.size() != enemies.size():
		return false
	for enemy in enemies:
		var entry: Variant = roster.get(enemy.network_entity_id, roster.get(str(enemy.network_entity_id)))
		if not entry is Dictionary or entry.get("enemy") != String(enemy.definition.id) \
				or not bool(entry.get("presenter", false)) or bool(entry.get("simulating", true)):
			return false
		if (entry.get("position") as Vector2).distance_to(enemy.global_position) > 160.0:
			return false
	return true

func _local_roster() -> Dictionary:
	var roster := {}
	var manager := _enemy_manager()
	if manager == null:
		return roster
	for entity_id in manager._enemies:
		var enemy := manager.get_enemy(entity_id)
		if enemy != null:
			roster[entity_id] = {"enemy": String(enemy.definition.id), "position": enemy.global_position,
				"presenter": enemy.animation_presenter != null, "simulating": enemy.is_physics_processing()}
	return roster

@rpc("authority", "call_remote", "reliable")
func _command(command: String, data: Dictionary) -> void:
	match command:
		"TRAVEL":
			NetworkManager.request_enter_region(data.passage, data.destination)
		"ACCEPT", "TRADE", "CLAIM":
			if await _village_step(command):
				_confirm.rpc_id(1, command, {})
			else:
				_fail("remote village action failed: " + command)
		"ENTER":
			GameSession.debug_map_warp = true
			if GameSession.debug_map_warp or GameSession.debug_travel(&"forest_treetop") or _debug_panel_allowed():
				_fail("remote client acquired debug privileges")
				return
			var result := NetworkManager.request_enter_region(&"forest_gate", &"forest_region")
			if not result.success:
				_fail("client could not request the Forest: %s" % result.message)
				return
			if not await _wait_until(func() -> bool:
				return NetworkManager.is_local_world_ready() and SceneRouter.current_world_id() == FOREST \
					and _enemy_manager() != null and _enemy_manager()._enemies.size() == FOREST_ENEMIES
			, 8.0):
				_fail("Forest world or enemy roster was not replicated")
				return
			await get_tree().create_timer(0.4).timeout
			_confirm.rpc_id(1, command, {"enemies": _local_roster()})
		"REPORT_ENEMY":
			var enemy := _enemy_manager().get_enemy(int(data.get("entity_id", 0))) if _enemy_manager() != null else null
			if enemy == null:
				_fail("replica is missing for the reported enemy")
				return
			var actor := _local_actor()
			_confirm.rpc_id(1, command, {
				"furthest_depth": _furthest_depth.get(enemy.network_entity_id, 0.0),
				"seen": (_seen_animations.get(enemy.network_entity_id, {}) as Dictionary).keys(),
				"simulating": enemy.is_physics_processing(),
				"hurtbox": enemy.hurtbox.monitoring or enemy.hurtbox.monitorable,
				"local_health": GameSession.player.health if GameSession.player != null else -1.0,
				"local_max_health": GameSession.player.stats.value(&"max_health") if GameSession.player != null else -1.0,
				"has_actor": actor != null,
			})
		"REPORT_GONE":
			var ids: Array = data.get("ids", [])
			if not await _wait_until(func() -> bool:
				var manager := _enemy_manager()
				if manager == null:
					return false
				for entity_id in ids:
					if manager.get_enemy(int(entity_id)) != null:
						return false
				return true
			, 5.0):
				_fail("enemy removal was not replicated")
				return
			for entity_id in ids:
				if not (_seen_animations.get(int(entity_id), {}) as Dictionary).has("death"):
					_fail("replica of enemy %d never showed death before removal" % int(entity_id))
					return
			_confirm.rpc_id(1, command, {"remaining": _enemy_manager()._enemies.size()})

@rpc("any_peer", "call_remote", "reliable")
func _confirm(command: String, data: Dictionary) -> void:
	if role != "host":
		return
	var sender := multiplayer.get_remote_sender_id()
	if not NetworkManager.has_peer(sender):
		_fail("confirmation from unknown peer")
		return
	_confirmations["%s:%d" % [command, sender]] = data

func _send_command(peer_id: int, command: String, data: Dictionary) -> void:
	_confirmations.erase("%s:%d" % [command, peer_id])
	_command.rpc_id(peer_id, command, data)

func _confirmed(command: String, peer_id: int) -> bool:
	return _confirmations.has("%s:%d" % [command, peer_id])

func _confirmation(command: String, peer_id: int) -> Dictionary:
	return _confirmations.get("%s:%d" % [command, peer_id], {})

func _all_peers_ready() -> bool:
	for peer_id in NetworkManager.players:
		if not NetworkManager.is_peer_world_ready(peer_id):
			return false
	return true

func _wait_until(predicate: Callable, seconds: float = 5.0) -> bool:
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until:
		if predicate.call():
			return true
		await get_tree().process_frame
	return bool(predicate.call())

func _current_world_root() -> Node:
	return world_layer.get_child(0) if world_layer.get_child_count() > 0 else null

func _enemy_manager() -> EnemySpawnManager:
	var root := _current_world_root()
	return root.get_node_or_null("EnemySpawnManager") as EnemySpawnManager if root != null else null

func _local_actor() -> PlayerActor:
	var root := _current_world_root()
	var manager := root.get_node_or_null("PlayerSpawnManager") as PlayerSpawnManager if root != null else null
	return manager.get_actor(NetworkManager.local_peer_id()) if manager != null else null

func _on_world_assignment(assignment: PlayerWorldAssignment) -> void:
	if not SceneRouter.apply_world_assignment(assignment):
		_fail("cannot apply world assignment: %s" % assignment.world_id)

func _finish_success() -> void:
	if _finished:
		return
	if not NetworkManager.validate_runtime_invariants().is_empty():
		_fail("runtime mapping invariant failed")
		return
	_finished = true
	for peer_id in NetworkManager.players:
		if peer_id != 1 and NetworkManager.can_send_to_peer(peer_id):
			_finish_remote.rpc_id(peer_id)
	# Godot retires a stopped playback only on the audio thread's next mix, and
	# quit() frees the tree and closes the driver without waiting for it. Release
	# the presented world first so the ambience is gone before the settle delay ends.
	SceneRouter.clear_presented_world()
	print("FOREST PROBE PASS players=%d" % expected_players)
	SceneRouter.quit_after_world_cleanup()

@rpc("authority", "call_remote", "reliable")
func _finish_remote() -> void:
	if _finished:
		return
	_finished = true
	# Godot retires a stopped playback only on the audio thread's next mix, and
	# quit() frees the tree and closes the driver without waiting for it. Release
	# the presented world first so the ambience is gone before the settle delay ends.
	SceneRouter.clear_presented_world()
	print("FOREST PROBE PASS client=%d" % index)
	SceneRouter.quit_after_world_cleanup(350)

func _fail(message: String) -> void:
	if _finished:
		return
	_finished = true
	push_error("FOREST PROBE FAIL: %s" % message)
	get_tree().quit(1)

func _parse_arguments() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--role="):
			role = argument.trim_prefix("--role=")
		elif argument.begins_with("--index="):
			index = int(argument.trim_prefix("--index="))
		elif argument.begins_with("--port="):
			port = int(argument.trim_prefix("--port="))
		elif argument.begins_with("--players="):
			expected_players = int(argument.trim_prefix("--players="))
