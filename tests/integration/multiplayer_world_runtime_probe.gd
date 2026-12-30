extends Node

const SETTLEMENT: StringName = &"settlement"
const SEWER: StringName = &"adventure:sewer_region"

var role := ""
var index := 0
var port := NetworkManager.DEFAULT_PORT
var expected_players := 2
var world_layer: Node
var _server_root: ServerWorldRoot
var _confirmations: Dictionary[String, Dictionary] = {}
# STEP 3 notification isolation: each client's local HUD message history.
var _message_log: Array[String] = []
const HOST_SENTINEL := "host-private-status-sentinel"
var _remote_peers: Array[int] = []
var _finished := false
var _deadline_msec := 0
var _sewer_enemy_events := 0
var _sewer_loot_events := 0
## Lowest stamina this client ever mirrored from the server. Sampling on demand
## would race with regeneration, so the replicated signal records the minimum.
var _min_mirrored_stamina := INF
var _mirrored_max_stamina := 0.0
var _knockback_watch_origin_x := 0.0
## Attack presentation sequences this client has been told about. A buffered
## intent must produce none until the host actually starts the swing.
var _presented_attack_sequences: Array[int] = []
var _presented_attack_events: Array[Dictionary] = []
var _presented_hurt_events: Array[Dictionary] = []
var _presented_dodge_events: Array[Dictionary] = []

func _ready() -> void:
	add_child(preload("res://tests/integration/roadside_crossing.gd").new())
	_parse_arguments()
	_deadline_msec = Time.get_ticks_msec() + 45000
	world_layer = Node.new()
	world_layer.name = "WorldLayer"
	add_child(world_layer)
	SceneRouter.register_world_layer(world_layer)
	NetworkManager.local_world_assignment_received.connect(_on_world_assignment)
	NetworkManager.connection_failed.connect(func() -> void: _fail(NetworkManager.last_error))
	NetworkManager.enemy_spawn_received.connect(func(world_id: StringName, _payload: Dictionary) -> void:
		if role == "host" and world_id == SEWER:
			_sewer_enemy_events += 1
	)
	NetworkManager.loot_spawn_received.connect(func(world_id: StringName, _payload: Dictionary) -> void:
		if role == "host" and world_id == SEWER:
			_sewer_loot_events += 1
	)
	if role != "host":
		GameSession.player_combat_runtime_changed.connect(_on_combat_runtime_changed)
		GameSession.notifications.remote_message_received.connect(func(message: String) -> void:
			if not message.is_empty():
				_message_log.append(message)
		)
	if role == "host":
		_server_root = ServerWorldRoot.new()
		_server_root.name = "ServerWorldRoot"
		add_child(_server_root)
		QuestAchievementFixtures.established_start()
		if NetworkManager.host_game(port, expected_players) != OK or not GameSession.start_new_game() \
				or not SceneRouter.go_to_settlement():
			_fail("host setup failed")
			return
		print("WORLD RUNTIME HOST LISTENING")
		call_deferred("_run_host_scenario")
	else:
		if NetworkManager.join_game("127.0.0.1", port) != OK:
			_fail("client setup failed")

func _process(_delta: float) -> void:
	if not _finished and Time.get_ticks_msec() > _deadline_msec:
		_fail("timeout role=%s world=%s confirmations=%s" % [role, SceneRouter.current_world_id(), _confirmations.keys()])

func _run_host_scenario() -> void:
	if not await _wait_until(func() -> bool:
		return NetworkManager.players.size() == expected_players and _all_peers_ready()
	):
		_fail("players did not become ready")
		return
	for peer_id in NetworkManager.players:
		if peer_id != 1:
			_remote_peers.append(peer_id)
	_remote_peers.sort()
	if not await _wait_until(_host_presentation_matches_world):
		_fail("initial Host presentation differs from its authoritative same-world roster")
		return
	var b_peer := _remote_peers[0]
	var c_peer := _remote_peers[1] if _remote_peers.size() > 1 else 0
	for peer_id in _remote_peers:
		_send_command(peer_id, "ENTER", 0)
	if not await _wait_until(func() -> bool:
		for peer_id in _remote_peers:
			if not _confirmed("ENTER", peer_id):
				return false
		return true
	):
		_fail("clients did not enter Sewer")
		return
	if SceneRouter.current_world_id() != SETTLEMENT or GameSession.get_peer_world_id(1) != SETTLEMENT:
		_fail("host presentation left Settlement")
		return
	var runtime := _server_root.runtime(SEWER)
	if runtime == null or runtime.player_manager() == null or runtime.enemy_manager() == null:
		_fail("Sewer authoritative runtime was not created")
		return
	var runtime_identity := runtime.get_instance_id()
	var settlement_runtime := _server_root.runtime(SETTLEMENT)
	if settlement_runtime == null or settlement_runtime._viewport.world_2d == runtime._viewport.world_2d:
		_fail("server physics worlds are not isolated")
		return
	if runtime.participant_peer_ids() != _remote_peers or _presentation_roster().size() != 1:
		_fail("host presentation/runtime participant isolation failed")
		return
	if c_peer > 0 and not _check_contested_discovery(runtime, b_peer, c_peer):
		return
	_send_command(b_peer, "SETTLEMENT_REJECT", 0)
	if not await _wait_until(func() -> bool: return _confirmed("SETTLEMENT_REJECT", b_peer)):
		_fail("Sewer player did not receive a Settlement-command rejection")
		return
	# From here the host's own status line must not change because of a
	# remote player's personal gather / return / death results.
	GameSession.last_message = HOST_SENTINEL
	var settlement_rejection := _confirmation("SETTLEMENT_REJECT", b_peer)
	if bool(settlement_rejection.get("success", true)) \
			or GameSession.settlement.facility_levels.get(&"workbench", 0) != 0:
		_fail("Sewer player mutated Settlement through a world-scoped command")
		return
	var session := GameSession.adventure_session_for_world(SEWER)
	var elapsed_before := session.elapsed_seconds if session != null else -1.0
	await get_tree().create_timer(0.35).timeout
	if session == null or session.elapsed_seconds <= elapsed_before:
		_fail("background Sewer clock did not advance")
		return
	# Launch from the far end of the sewer, out of range of the test party.
	var archer: EnemyAgent
	for id in runtime.enemy_manager()._enemies:
		var candidate := runtime.enemy_manager().get_enemy(id)
		if candidate.definition.id == &"sewer_rat_bow":
			archer = candidate
	if archer == null:
		_fail("missing sewer archer")
		return
	_send_command(b_peer, "WATCH_ARROW", 0)
	archer.change_state(&"attack")
	if not await _wait_until(func() -> bool: return _confirmed("WATCH_ARROW", b_peer)):
		_fail("same-world client did not see the archer's shot")
		return
	if not world_layer.get_tree().get_nodes_in_group(&"rat_arrows").all(func(shot: RatArrow) -> bool: return not shot.visible):
		_fail("the remote sewer shot leaked into the host settlement")
		return
	print("SEWER ARROW REPLICATION PASS")
	var enemy := _first_enemy(runtime)
	if enemy == null:
		_fail("Sewer enemy runtime is empty")
		return
	var initial_target := runtime.player_manager().get_actor(b_peer)
	if initial_target == null:
		_fail("Sewer authoritative player actor is missing")
		return
	enemy.global_position = initial_target.global_position + Vector2(150, 0)
	var enemy_origin := enemy.global_position
	await get_tree().create_timer(0.35).timeout
	if enemy.global_position.is_equal_approx(enemy_origin) or enemy.player == null or enemy.player.peer_id == 1:
		_fail("Sewer enemy AI did not target a Sewer participant")
		return

	if c_peer > 0:
		_send_command(c_peer, "WATCH_B_MOVE", b_peer)
	var b_runtime_origin := runtime.player_manager().get_actor(b_peer).position
	var move_direction := 1
	if c_peer > 0:
		var c_actor := runtime.player_manager().get_actor(c_peer)
		if c_actor != null and c_actor.position.x > b_runtime_origin.x:
			move_direction = -1
		print("WORLD RUNTIME MOVE b=%d bx=%.2f c=%d cx=%.2f direction=%d" % [
			b_peer, b_runtime_origin.x, c_peer, c_actor.position.x if c_actor != null else -1.0, move_direction,
		])
	_send_command(b_peer, "MOVE", move_direction)
	if not await _wait_until(func() -> bool:
		return _confirmed("MOVE", b_peer) and (c_peer == 0 or _confirmed("WATCH_B_MOVE", c_peer))
	):
		_fail("same-world movement was not replicated")
		return
	var b_actor := runtime.player_manager().get_actor(b_peer)
	var reported_x := float(_confirmation("MOVE", b_peer).get("x", INF))
	if b_actor == null or absf(b_actor.position.x - b_runtime_origin.x) <= 12.0 \
			or absf(reported_x - b_actor.position.x) > 30.0:
		_fail("authoritative B movement did not execute")
		return

	# Exercise the production enemy attack on the authoritative runtime, then
	# observe its resulting movement through the existing transform snapshots on
	# B's presentation actor. No HURT/knockback test RPC or payload is introduced.
	await get_tree().create_timer(0.25).timeout
	_send_command(b_peer, "PREPARE_KNOCKBACK_WATCH", 0)
	if not await _wait_until(func() -> bool: return _confirmed("PREPARE_KNOCKBACK_WATCH", b_peer)):
		_fail("client did not prepare the knockback presentation watch")
		return
	enemy.set_physics_process(false)
	enemy.global_position = b_actor.global_position - Vector2(20.0, 0.0)
	enemy.player = b_actor
	b_actor.health.invulnerable_remaining = 0.0
	var knockback_health_before := b_actor.health.current_health
	var knockback_server_origin_x := b_actor.position.x
	enemy.perform_attack()
	if b_actor.health.current_health >= knockback_health_before or not b_actor.hurt.is_active() \
			or b_actor.velocity.x <= 0.0:
		_fail("production enemy attack did not apply authoritative HURT/knockback")
		return
	if not await _wait_until(func() -> bool: return b_actor.position.x > knockback_server_origin_x + 3.0, 2.0):
		_fail("authoritative knockback did not displace the server player")
		return
	_send_command(b_peer, "REPORT_KNOCKBACK_WATCH", 0)
	if not await _wait_until(func() -> bool: return _confirmed("REPORT_KNOCKBACK_WATCH", b_peer), 3.0):
		_fail("client did not observe replicated knockback movement")
		return
	var knockback_report := _confirmation("REPORT_KNOCKBACK_WATCH", b_peer)
	if float(knockback_report.get("x", -INF)) <= float(knockback_report.get("origin_x", INF)) + 3.0 \
			or int(knockback_report.get("hurt_count", 0)) != 1 \
			or not is_equal_approx(float(knockback_report.get("hurt_duration", 0.0)), b_actor.hurt.duration_seconds) \
			or bool(knockback_report.get("gameplay_hurt", true)):
		_fail("client presentation did not move in the authoritative knockback direction")
		return
	if _sewer_enemy_events != 0 or _sewer_loot_events != 0:
		_fail("Sewer entity events leaked into host Settlement presentation")
		return

	# A Settlement attack and forged Sewer loot claim are routed only to A's
	# world; neither may mutate the isolated Sewer physics/entity runtime.
	enemy.set_physics_process(false)
	enemy.global_position = b_actor.global_position + Vector2(34, 0)
	b_actor.facing = 1.0
	var health_before_cross_world := enemy.health.current_health
	NetworkManager.submit_player_attack(1, 9000)
	await get_tree().create_timer(0.25).timeout
	if enemy.health.current_health != health_before_cross_world:
		_fail("cross-world host attack damaged Sewer enemy")
		return

	var attack_sequence := 100
	var previous_health := enemy.health.current_health
	while enemy != null and is_instance_valid(enemy) and enemy.health.current_health > 0.0 and attack_sequence < 105:
		enemy.global_position = b_actor.global_position + Vector2(34, 0)
		_send_command(b_peer, "ATTACK", attack_sequence)
		if not await _wait_until(func() -> bool:
			return not is_instance_valid(enemy) or enemy.health.current_health < previous_health
		, 2.0):
			_fail("production combat request did not damage the Sewer enemy")
			return
		if is_instance_valid(enemy):
			previous_health = enemy.health.current_health
		attack_sequence += 1
		await get_tree().create_timer(0.55).timeout
	# Authoritative stamina replication: B spent stamina attacking above, so B's
	# mirrored runtime state must show the drop and then converge back up as the
	# server regenerates. The client never simulates stamina itself.
	var b_combat: CombatRuntimeState = GameSession.get_player_runtime(b_peer).combat
	if b_combat == null or b_combat.max_stamina <= 0.0:
		_fail("authoritative B combat runtime is unavailable")
		return
	_send_command(b_peer, "REPORT_STAMINA_SPENT", 0)
	if not await _wait_until(func() -> bool: return _confirmed("REPORT_STAMINA_SPENT", b_peer), 4.0):
		_fail("client did not mirror the authoritative stamina spend")
		return
	var spent: Dictionary = _confirmation("REPORT_STAMINA_SPENT", b_peer)
	var mirrored_low := float(spent.get("stamina", -1.0))
	print("STAMINA TRACE host peer=%d world=%s server=%.6f max=%.6f mirrored_low=%.6f" % [b_peer, GameSession.get_peer_world_id(b_peer), b_combat.stamina, b_combat.max_stamina, mirrored_low])
	if mirrored_low < 0.0 or mirrored_low >= b_combat.max_stamina \
			or not is_equal_approx(float(spent.get("max_stamina", -1.0)), b_combat.max_stamina):
		_fail("client stamina mirror diverged from the server: %s vs max %.2f" % [spent, b_combat.max_stamina])
		return
	if not await _wait_until(func() -> bool: return is_equal_approx(b_combat.stamina, b_combat.max_stamina), 8.0):
		_fail("authoritative B stamina did not regenerate back to max")
		return
	_send_command(b_peer, "REPORT_STAMINA_REGEN", 0)
	if not await _wait_until(func() -> bool: return _confirmed("REPORT_STAMINA_REGEN", b_peer), 6.0):
		_fail("client did not mirror authoritative stamina regeneration")
		return

	if not await _wait_until(func() -> bool: return not runtime.loot_manager().entity_ids().is_empty(), 3.0):
		_fail("enemy death did not create world-local loot")
		return
	var loot_id: int = runtime.loot_manager().entity_ids()[0]
	NetworkManager.request_loot_pickup(loot_id)
	await get_tree().create_timer(0.15).timeout
	if runtime.loot_manager().get_loot(loot_id) == null:
		_fail("cross-world host pickup claimed Sewer loot")
		return
	var loot := runtime.loot_manager().get_loot(loot_id)
	if loot.dropped_from_inventory:
		_fail("enemy loot fixture was marked as a carried inventory drop")
		return
	# Regular field loot in a real Adventure world is unsecured until escape:
	# it must land in B's unsecured loot only, exactly once.
	var pickup_item := loot.stack.item_id
	var pickup_quantity := loot.stack.quantity
	var b_adventure := GameSession.adventure_session_for_peer(b_peer).get_player_adventure(b_peer)
	var b_unsecured_before := b_adventure.unsecured_loot.count(pickup_item)
	var b_inventory_before := GameSession.get_player(b_peer).inventory.to_array()
	var c_items_before: Array = []
	if c_peer > 0:
		c_items_before = [
			GameSession.get_player(c_peer).inventory.to_array(),
			GameSession.adventure_session_for_peer(c_peer).get_player_adventure(c_peer).unsecured_loot.to_array(),
		]
		# C is a real same-world client but out of range: its claim is rejected
		# by the server and leaves the entity available for B.
		var c_actor := runtime.player_manager().get_actor(c_peer)
		c_actor.global_position = loot.global_position + Vector2(LootSpawnManager.PICKUP_RANGE * 4.0, 0.0)
		_send_command(c_peer, "PICKUP_EXPECT_REJECT", loot_id)
		if not await _wait_until(func() -> bool: return _confirmed("PICKUP_EXPECT_REJECT", c_peer), 3.0) \
				or runtime.loot_manager().get_loot(loot_id) == null:
			_fail("server accepted an out-of-range same-world pickup")
			return
	var loot_removals := [0]
	loot.tree_exiting.connect(func() -> void: loot_removals[0] += 1, CONNECT_ONE_SHOT)
	b_actor.global_position = loot.global_position
	_send_command(b_peer, "PICKUP", loot_id)
	# The retired actor is queue_free()d, so its tree exit lands a frame after
	# the manager forgets it.
	if not await _wait_until(func() -> bool:
		return runtime.loot_manager().get_loot(loot_id) == null and loot_removals[0] > 0
	, 3.0):
		_fail("same-world loot pickup did not commit")
		return
	var adventure_pickup_ok := func(stage: String) -> bool:
		var failure := ""
		if b_adventure.unsecured_loot.count(pickup_item) != b_unsecured_before + pickup_quantity:
			failure = "Adventure pickup added %d unsecured %s, expected %d" % [
				b_adventure.unsecured_loot.count(pickup_item) - b_unsecured_before, pickup_item, pickup_quantity]
		elif GameSession.get_player(b_peer).inventory.to_array() != b_inventory_before:
			failure = "Adventure field loot changed the main inventory"
		elif c_peer > 0 and [
				GameSession.get_player(c_peer).inventory.to_array(),
				GameSession.adventure_session_for_peer(c_peer).get_player_adventure(c_peer).unsecured_loot.to_array(),
			] != c_items_before:
			failure = "B pickup changed C's inventory or unsecured loot"
		elif loot_removals[0] != 1:
			failure = "loot actor retired %d times" % loot_removals[0]
		if not failure.is_empty():
			_fail("%s (%s)" % [failure, stage])
			return false
		return true
	if not adventure_pickup_ok.call("first claim"):
		return
	if runtime.loot_manager().server_try_pickup(b_peer, loot_id).success:
		_fail("server accepted a duplicate Adventure pickup")
		return
	_send_command(b_peer, "PICKUP_REPLAY", loot_id)
	if not await _wait_until(func() -> bool: return _confirmed("PICKUP_REPLAY", b_peer), 3.0) \
			or int(_confirmation("PICKUP_REPLAY", b_peer).get("successes", -1)) != 0:
		_fail("duplicate/forged Adventure pickup was not rejected")
		return
	if not adventure_pickup_ok.call("duplicate/forged replay"):
		return
	print("ADVENTURE UNSECURED LOOT PICKUP OK")
	if c_peer > 0:
		_send_command(c_peer, "REPORT_EMPTY_LOOT", 0)
		if not await _wait_until(func() -> bool: return _confirmed("REPORT_EMPTY_LOOT", c_peer)):
			_fail("C retained loot after B claim")
			return
	var gather_peer := c_peer if c_peer > 0 else b_peer
	var runtime_region := runtime.runtime_scene
	var gather_target: InteractionTarget = runtime_region._gather_targets.get(&"scrap_cache_a")
	var gather_actor := runtime.player_manager().get_actor(gather_peer)
	if gather_target == null or gather_actor == null:
		_fail("authoritative gather fixture is unavailable")
		return
	var personal := GameSession.adventure_session_for_peer(gather_peer).get_player_adventure(gather_peer)
	var scrap_before := personal.unsecured_loot.count(&"rusty_scrap")
	gather_actor.global_position = gather_target.global_position
	if not await _clear_client_messages():
		return
	_send_command(gather_peer, "GATHER", 0)
	if not await _wait_until(func() -> bool: return runtime_region._consumed_gather.has(&"scrap_cache_a")):
		_fail("same-world gather did not commit")
		return
	if personal.unsecured_loot.count(&"rusty_scrap") != scrap_before + 2 or runtime_region._try_gather(gather_peer, &"scrap_cache_a"):
		_fail("authored gather amount or duplicate guard is wrong")
		return
	var gather_notice := "Unsecured loot: rusty_scrap x2"
	if not await _expect_private_notice(gather_peer, gather_notice, "gather"):
		return
	var observe_gather_peer := b_peer if gather_peer == c_peer else c_peer
	if observe_gather_peer > 0:
		_send_command(observe_gather_peer, "REPORT_GATHER_ABSENT", 0)
		if not await _wait_until(func() -> bool: return _confirmed("REPORT_GATHER_ABSENT", observe_gather_peer)):
			_fail("consumed gather remained visible to a same-world peer")
			return

	# Both real clients race a second node within range of both server actors.
	if c_peer > 0:
		var second: InteractionTarget = runtime_region._gather_targets[&"scrap_cache_b"]
		var received: Array[GameplayEvent] = []
		var capture := func(event: GameplayEvent) -> void:
			if event.type == QuestObjectiveDefinition.ObjectiveType.COLLECT_ITEM:
				received.append(event)
		var before := {}
		for peer in [b_peer, c_peer]:
			before[peer] = session.get_player_adventure(peer).unsecured_loot.count(&"rusty_scrap")
			# Leave the guarded cache between the two players, within reach of both.
			var side := -1.0 if peer == b_peer else 1.0
			runtime.player_manager().get_actor(peer).global_position = second.global_position + Vector2(side * 48.0, 0.0)
		GameSession.subscribe_gameplay_events(capture)
		for peer in [b_peer, c_peer]:
			_send_command(peer, "GATHER_B", 0)
		if not await _wait_until(func() -> bool: return _confirmed("GATHER_B", b_peer) and _confirmed("GATHER_B", c_peer)):
			_fail("both gather intents did not arrive")
			return
		GameSession.unsubscribe_gameplay_events(capture)
		for peer in [b_peer, c_peer]:
			var delta := session.get_player_adventure(peer).unsecured_loot.count(&"rusty_scrap") - int(before[peer])
			if received.size() != 1 or received[0].amount != 2 or delta != (2 if received[0].actor_player_id == GameSession.get_player_id(peer) else 0):
				_fail("contested gather did not produce one owner and one original result")
				return
		print("WORLD RUNTIME CONTESTED GATHER OK")
		# Run the input buffer and dodge checks on clear ground away from the spider.
		# C waits through the whole dodge check and B's three-road re-entry.
		# Keep the idle participant clear of the guarded cache as well.
		var waiting := runtime.player_manager().get_actor(c_peer)
		waiting.global_position = Vector2(70, 517)
		waiting.velocity = Vector2.ZERO
		b_actor.global_position = Vector2(200, 517)
		b_actor.velocity = Vector2.ZERO
	# A remote attack intent that cannot run yet is scheduled by the host, not
	# dropped and not executed early. Hit-stun is used as the lock because the
	# host can end it on demand, which keeps the check deterministic instead of
	# racing a round trip against an authored chain window.
	_send_command(b_peer, "WATCH_ATTACK_PRESENTED", 0)
	if not await _wait_until(func() -> bool: return _confirmed("WATCH_ATTACK_PRESENTED", b_peer)):
		_fail("client did not prepare the attack presentation watch")
		return
	b_actor.input_buffer.clear()
	b_combat.stamina = b_combat.max_stamina
	# Authored content is never mutated in place. The shipped 0.15s buffer is
	# tuned for a player's fingers, not for a probe that has to round-trip a
	# question to the client while the intent waits, so this run gets its own.
	var shipped_buffer := b_actor.input_buffer.definition
	var probe_buffer := shipped_buffer.duplicate() as CombatInputBufferDefinition
	probe_buffer.buffer_seconds = 1.0
	b_actor.input_buffer.definition = probe_buffer
	var buffer_hurt_duration := b_actor.hurt.duration_seconds
	b_actor.hurt.duration_seconds = 5.0
	if not b_actor.hurt.begin_hurt():
		_fail("could not lock the authoritative actor for the input buffer check")
		return
	var buffered_sequence := 700
	_send_command(b_peer, "ATTACK", buffered_sequence)
	if not await _wait_until(func() -> bool: return b_actor.input_buffer.has_pending(), 4.0):
		_fail("remote attack intent was not buffered by the host")
		return
	if b_actor.input_buffer.pending_sequence() != buffered_sequence \
			or not b_actor.combat_action.is_hurt() or b_actor.combat.combo_index() != 0:
		_fail("buffered remote intent started an attack instead of waiting")
		return
	_send_command(b_peer, "REPORT_NO_ATTACK_PRESENTED", buffered_sequence)
	if not await _wait_until(func() -> bool: return _confirmed("REPORT_NO_ATTACK_PRESENTED", b_peer)):
		_fail("client presentation check for the buffered intent did not complete")
		return
	if not b_actor.input_buffer.has_pending():
		_fail("the scheduled intent expired before the probe could release the lock")
		return
	# Release the lock; the scheduled intent must now run and be announced once.
	b_actor.hurt.physics_tick(b_actor.hurt.remaining + 0.01)
	if not await _wait_until(func() -> bool: return b_actor.combat_action.is_attacking(), 3.0):
		_fail("the buffered remote intent never executed once the actor was free")
		return
	if b_actor.input_buffer.has_pending():
		_fail("an executed intent stayed in the buffer")
		return
	var chained_sequence := buffered_sequence + 1
	_send_command(b_peer, "ATTACK", chained_sequence)
	if not await _wait_until(func() -> bool:
		return b_actor.combat.combo_index() == 1 and b_actor.combat_action.is_attacking()
	, 3.0):
		_fail("remote buffered follow-up did not chain into combo step 1")
		return
	_send_command(b_peer, "REPORT_ATTACK_PRESENTED", buffered_sequence)
	if not await _wait_until(func() -> bool: return _confirmed("REPORT_ATTACK_PRESENTED", b_peer), 4.0):
		_fail("buffered attack presentation never reached the client")
		return
	var presentation_report := _confirmation("REPORT_ATTACK_PRESENTED", b_peer)
	if int(presentation_report.get("count", 0)) != 1:
		_fail("buffered attack was presented %s times instead of once" % presentation_report.get("count", 0))
		return
	if int(presentation_report.get("combo_step", -1)) != 0 \
			or StringName(presentation_report.get("presentation_key", &"")) != &"attack_1":
		_fail("remote step 0 presentation metadata was incorrect")
		return
	_send_command(b_peer, "REPORT_ATTACK_PRESENTED", chained_sequence)
	if not await _wait_until(func() -> bool: return _confirmed("REPORT_ATTACK_PRESENTED_%d" % chained_sequence, b_peer), 4.0):
		_fail("chained attack presentation never reached the client")
		return
	var chained_report := _confirmation("REPORT_ATTACK_PRESENTED_%d" % chained_sequence, b_peer)
	if int(chained_report.get("count", 0)) != 1 \
			or int(chained_report.get("combo_step", -1)) != 1 \
			or StringName(chained_report.get("presentation_key", &"")) != &"attack_2":
		_fail("remote combo presentation did not advance attack_1 -> attack_2 exactly once")
		return
	b_actor.combat.abort_attack()
	b_actor.hurt.duration_seconds = buffer_hurt_duration
	b_actor.input_buffer.definition = shipped_buffer
	b_actor.input_buffer.clear()

	# Dodge is an edge-triggered client intent on its own reliable channel. The
	# host runs the whole move: the remote client never enters DODGE, never opens
	# i-frames, never spends stamina and never moves itself.
	if not await _wait_until(func() -> bool: return b_actor.movement.mode == MovementComponent.Mode.GROUND, 5.0):
		_fail("dodge fixture actor never reached the ground")
		return
	var shipped_dodge := b_actor.dodge.definition
	# Authored content is never mutated in place; the probe needs a longer window
	# than the shipped 0.3s to fit a client round trip inside one dodge.
	var probe_dodge := shipped_dodge.duplicate() as DodgeDefinition
	probe_dodge.duration_seconds = 3.0
	probe_dodge.iframe_end_seconds = 2.0
	b_actor.dodge.definition = probe_dodge
	var dodge_world_before := GameSession.get_peer_world(b_peer)
	var dodge_spawn_before := NetworkManager.spawn_assignment_for_peer(b_peer)
	var dodge_participation := session.get_player_adventure(b_peer) if session != null else null
	# The actor has been teleported around by the earlier loot/gather steps, so it
	# may still be settling. A dodge only starts from a grounded IDLE actor;
	# retrying a fresh sequence keeps the probe deterministic without weakening
	# what it asserts.
	var dodge_stamina_before := b_combat.stamina
	var dodge_started := false
	for attempt in 8:
		if not await _wait_until(func() -> bool:
			return b_actor.movement.mode == MovementComponent.Mode.GROUND \
				and b_actor.is_on_floor() and b_actor.combat_action.is_idle()
		, 4.0):
			continue
		dodge_stamina_before = b_combat.stamina
		_send_command(b_peer, "DODGE", 700 + attempt)
		if await _wait_until(func() -> bool: return b_actor.dodge.is_active(), 1.5):
			dodge_started = true
			break
	if not dodge_started:
		_fail("client dodge intent did not start the authoritative dodge (mode=%d floor=%s action=%d stamina=%.2f)" \
			% [b_actor.movement.mode, b_actor.is_on_floor(), b_actor.combat_action.current_state(), b_combat.stamina])
		return
	if not b_actor.health.evasion_invulnerable or b_combat.stamina >= dodge_stamina_before \
			or not b_actor.movement.has_control_lock(MovementComponent.CONTROL_LOCK_DODGE):
		_fail("authoritative dodge did not open i-frames, commit stamina and lock controls")
		return
	_send_command(b_peer, "REPORT_DODGE_PRESENTED", 0)
	if not await _wait_until(func() -> bool: return _confirmed("REPORT_DODGE_PRESENTED", b_peer), 4.0):
		_fail("remote dodge presentation metadata did not arrive")
		return
	var presented_dodge := _confirmation("REPORT_DODGE_PRESENTED", b_peer)
	if int(presented_dodge.get("count", 0)) != 1 \
			or not is_equal_approx(float(presented_dodge.get("duration", 0.0)), probe_dodge.duration_seconds) \
			or bool(presented_dodge.get("gameplay_dodge", true)):
		_fail("remote dodge presentation mutated gameplay or lost authored duration")
		return
	var dodge_health_before := b_actor.health.current_health
	b_actor.health.invulnerable_remaining = 0.0
	var evaded := b_actor.health.receive_damage(DamageContext.new(5.0, &"probe", b_actor, &"hostile"))
	if evaded or b_actor.health.current_health != dodge_health_before:
		_fail("an evadable hit landed during authoritative i-frames")
		return
	_send_command(b_peer, "RETURN_DURING_SERVER_DODGE", 0)
	if not await _wait_until(func() -> bool: return _confirmed("RETURN_DURING_SERVER_DODGE", b_peer)):
		_fail("remote dodge escape rejection did not complete")
		return
	var dodge_world_after := GameSession.get_peer_world(b_peer)
	var dodge_report := _confirmation("RETURN_DURING_SERVER_DODGE", b_peer)
	if not b_actor.dodge.is_active() \
			or dodge_world_after.world_id != dodge_world_before.world_id \
			or dodge_world_after.revision != dodge_world_before.revision \
			or NetworkManager._pending_world_transitions.has(b_peer) \
			or NetworkManager.spawn_assignment_for_peer(b_peer) != dodge_spawn_before \
			or session == null or session.get_player_adventure(b_peer) != dodge_participation \
			or session.result != AdventureSession.Result.ACTIVE \
			or bool(dodge_report.get("presentation_dodging", true)) \
			or bool(dodge_report.get("presentation_evasion", true)) \
			or StringName(dodge_report.get("world_id", &"")) != SEWER:
		_fail("remote client bypassed the authoritative DODGE world-transition guard")
		return
	if not await _wait_until(func() -> bool: return not b_actor.dodge.is_active(), 6.0):
		_fail("authoritative dodge never finished")
		return
	if b_actor.movement.has_control_lock(MovementComponent.CONTROL_LOCK_DODGE) or b_actor.health.evasion_invulnerable:
		_fail("a finished dodge left its control lock or i-frames behind")
		return
	# A direction that is not exactly one of the two facings is refused outright
	# rather than normalised into a usable roll.
	_send_command(b_peer, "DODGE_MALFORMED", 800)
	if not await _wait_until(func() -> bool: return _confirmed("DODGE_MALFORMED", b_peer)):
		_fail("malformed dodge command was not delivered")
		return
	await get_tree().create_timer(0.4).timeout
	if b_actor.dodge.is_active() or b_actor.health.evasion_invulnerable:
		_fail("a malformed dodge direction started an authoritative dodge")
		return
	b_actor.dodge.definition = shipped_dodge

	# The remote presentation actor intentionally does not know HURT. Its escape
	# request must still be rejected at the authoritative world-mutation boundary.
	var hurt_world_before := GameSession.get_peer_world(b_peer)
	var hurt_spawn_before := NetworkManager.spawn_assignment_for_peer(b_peer)
	var hurt_participation := session.get_player_adventure(b_peer) if session != null else null
	b_actor.hurt.duration_seconds = 2.0
	if not b_actor.hurt.begin_hurt():
		_fail("could not start authoritative HURT for remote escape rejection")
		return
	_send_command(b_peer, "RETURN_DURING_SERVER_HURT", 0)
	if not await _wait_until(func() -> bool: return _confirmed("RETURN_DURING_SERVER_HURT", b_peer)):
		_fail("remote HURT escape rejection did not complete")
		return
	var hurt_world_after := GameSession.get_peer_world(b_peer)
	var hurt_report := _confirmation("RETURN_DURING_SERVER_HURT", b_peer)
	if not b_actor.hurt.is_active() or hurt_world_after.world_id != hurt_world_before.world_id \
			or hurt_world_after.revision != hurt_world_before.revision \
			or NetworkManager._pending_world_transitions.has(b_peer) \
			or NetworkManager.spawn_assignment_for_peer(b_peer) != hurt_spawn_before \
			or session == null or session.get_player_adventure(b_peer) != hurt_participation \
			or session.result != AdventureSession.Result.ACTIVE \
			or bool(hurt_report.get("presentation_hurt", true)) \
			or StringName(hurt_report.get("world_id", &"")) != SEWER:
		_fail("remote client bypassed authoritative HURT world-transition guard")
		return
	b_actor.hurt.physics_tick(b_actor.hurt.remaining + 0.01)
	b_actor.hurt.duration_seconds = 0.25

	if not await _clear_client_messages():
		return
	_send_command(b_peer, "RETURN", 0)
	if not await _wait_until(func() -> bool: return _confirmed("RETURN", b_peer)):
		_fail("B did not return independently")
		return
	if not await _expect_private_notice(b_peer, "Expedition secured:", "return", true):
		return
	if not await _wait_until(_host_presentation_matches_world):
		_fail("returned B is missing/hidden in Host presentation despite a valid server runtime")
		return
	if c_peer > 0:
		if GameSession.get_peer_world_id(c_peer) != SEWER or _server_root.runtime(SEWER) == null \
				or _server_root.runtime(SEWER).get_instance_id() != runtime_identity:
			_fail("B exit destroyed C's Sewer runtime")
			return
		# B loads a fresh presentation while C keeps the consumed world alive.
		_send_command(b_peer, "REENTER_OCCUPIED", 0)
		if not await _wait_until(func() -> bool: return _confirmed("REENTER_OCCUPIED", b_peer)):
			_fail("B did not re-enter the occupied Sewer")
			return
		_send_command(b_peer, "REPORT_LATE_GATHER_ABSENT", 0)
		if not await _wait_until(func() -> bool: return _confirmed("REPORT_LATE_GATHER_ABSENT", b_peer)):
			_fail("late entrant did not receive consumed gather state")
			return
		_send_command(b_peer, "RETURN_FROM_OCCUPIED", 0)
		if not await _wait_until(func() -> bool: return _confirmed("RETURN_FROM_OCCUPIED", b_peer)):
			_fail("B did not return after checking the occupied Sewer")
			return
		_send_command(c_peer, "RETURN", 0)
		if not await _wait_until(func() -> bool: return _confirmed("RETURN", c_peer)):
			_fail("C did not return")
			return
	await get_tree().process_frame
	await get_tree().process_frame
	if not _host_presentation_matches_world():
		_fail("Host presentation did not restore every returned same-world player")
		return
	if _server_root.runtime(SEWER) != null:
		_fail("empty Sewer runtime was not cleaned up")
		return
	var user := NetworkManager.authoritative_actor(b_peer)
	user.global_position = (user.get_parent().get_node("storage_chest") as InteractionTarget).global_position
	user.movement.depth = 0.0
	for action in ["STORE_SLOT", "RETRIEVE_SLOT"]:
		_send_command(b_peer, action, 0)
		if not await _wait_until(func() -> bool: return _confirmed(action, b_peer)):
			_fail("storage slot command failed: " + action)
			return
		if (GameSession.settlement.storage.get_slot(37) != null) != (action == "STORE_SLOT"):
			_fail("storage transfer changed the wrong slot")
			return
	var storage := GameSession.settlement.storage
	storage.add_item(&"berry", 3)
	var total := storage.count(&"berry")
	for action in ["SPLIT_CHEST", "SORT_CHEST"]:
		_send_command(b_peer, action, total)
		if not await _wait_until(func() -> bool: return _confirmed(action, b_peer)):
			_fail("storage layout command failed: " + action)
			return
		if storage.count(&"berry") != total or (storage.get_slot(47) != null) != (action == "SPLIT_CHEST"):
			_fail("host and client storage layouts disagree")
			return
	var carried := GameSession.get_player(b_peer).inventory.count(&"berry")
	_send_command(b_peer, "AUTO_DEPOSIT", total + carried)
	if not await _wait_until(func() -> bool: return _confirmed("AUTO_DEPOSIT", b_peer)):
		_fail("client auto-deposit timed out")
		return
	if carried == 0 or storage.count(&"berry") != total + carried or GameSession.get_player(b_peer).inventory.count(&"berry") != 0:
		_fail("host auto-deposit did not conserve berries")
		return
	var seeds := storage.count(&"return_seed") + GameSession.get_player(b_peer).inventory.count(&"return_seed")
	_send_command(b_peer, "DEPOSIT_ALL", seeds)
	if not await _wait_until(func() -> bool: return _confirmed("DEPOSIT_ALL", b_peer)):
		_fail("client deposit-all timed out")
		return
	if not GameSession.get_player(b_peer).inventory.stacks().is_empty() or storage.count(&"return_seed") != seeds:
		_fail("host deposit-all did not conserve items")
		return
	if not await _check_shared_upgrade_notice(b_peer, c_peer):
		return
	_send_command(b_peer, "REENTER", 0)
	if not await _wait_until(func() -> bool: return _confirmed("REENTER", b_peer)):
		_fail("B did not re-enter a fresh Sewer runtime")
		return
	var fresh_runtime := _server_root.runtime(SEWER)
	if fresh_runtime == null or fresh_runtime.get_instance_id() == runtime_identity \
			or fresh_runtime.enemy_manager() == null or fresh_runtime.enemy_manager().get_enemy(1) == null:
		_fail("Sewer re-entry did not create one fresh runtime")
		return
	if expected_players == 2:
		# Reverse the presentation split as well: the host enters Sewer while the
		# remote player remains in Settlement. The host presentation is still a
		# mirror; authoritative movement continues in the isolated Sewer runtime.
		_send_command(b_peer, "RETURN_FOR_HOST", 0)
		if not await _wait_until(func() -> bool: return _confirmed("RETURN_FOR_HOST", b_peer)):
			_fail("B did not return before the host-only Sewer scenario")
			return
		NetworkManager.authoritative_actor(1).position = Vector2(865, 510)
		var host_enter := NetworkManager.request_enter_region(&"sewer_gate", &"sewer_region")
		if not host_enter.success or not await _wait_until(func() -> bool:
			return NetworkManager.is_local_world_ready() and SceneRouter.current_world_id() == SEWER
		):
			_fail("host did not enter its independently presented Sewer world")
			return
		_send_command(b_peer, "REPORT_SETTLEMENT", 0)
		if not await _wait_until(func() -> bool: return _confirmed("REPORT_SETTLEMENT", b_peer)):
			_fail("Settlement client was affected by the host transition")
			return
		var host_runtime := _server_root.runtime(SEWER)
		var host_actor := host_runtime.player_manager().get_actor(1) if host_runtime != null else null
		if host_runtime == null or host_actor == null or host_runtime.participant_peer_ids() != [1] \
				or _presentation_roster() != [1]:
			_fail("host-only Sewer runtime/presentation roster is inconsistent")
			return
		var host_origin := host_actor.position
		var host_sequence := 20000
		var host_move_until := Time.get_ticks_msec() + 600
		while Time.get_ticks_msec() < host_move_until:
			NetworkManager.submit_player_move_input(1, host_sequence, 1.0, 0.0, false)
			host_sequence += 1
			await get_tree().process_frame
		NetworkManager.submit_player_move_input(1, host_sequence, 0.0, 0.0, false)
		await get_tree().create_timer(0.15).timeout
		if absf(host_actor.position.x - host_origin.x) <= 12.0:
			_fail("host authoritative Sewer actor did not move")
			return
	if not await _check_remote_death_notice(b_peer):
		return
	_finish_success()

func _check_contested_discovery(runtime: ServerWorldRuntime, b_peer: int, c_peer: int) -> bool:
	var point := runtime.interaction_target(&"sewer_ladder") as EscapePoint2D
	var b := runtime.player_manager().get_actor(b_peer)
	var c := runtime.player_manager().get_actor(c_peer)
	if point == null or b == null or c == null:
		_fail("contested discovery fixture is missing")
		return false
	var b_position := b.global_position
	var c_position := c.global_position
	var discovered: Array[StringName] = []
	var capture := func(event: GameplayEvent) -> void:
		if event.type == QuestObjectiveDefinition.ObjectiveType.DISCOVER_POINT and event.target_id == &"sewer_ladder":
			discovered.append(event.actor_player_id)
			GameSession.discover_escape_for_peer(c_peer, point.interaction_id)
	GameSession.subscribe_gameplay_events(capture)
	b.global_position = point.global_position
	c.global_position = point.global_position
	point._process(0.0)
	point._process(0.0)
	b.global_position = b_position
	c.global_position = c_position
	GameSession.unsubscribe_gameplay_events(capture)
	if discovered.size() != 1 or discovered[0] not in [GameSession.get_player_id(b_peer), GameSession.get_player_id(c_peer)]:
		_fail("two actual actors at the same escape point must produce one discovery")
		return false
	print("CONTESTED ESCAPE DISCOVERY PASS")
	return true

@rpc("authority", "call_remote", "reliable")
func _command(command: String, value: int) -> void:
	match command:
		"ENTER", "REENTER", "REENTER_OCCUPIED":
			var result := NetworkManager.request_enter_region(&"sewer_gate", &"sewer_region")
			if not result.success:
				_fail(result.message)
				return
			await _confirm_when_world_ready(command, SEWER)
		"CLEAR_MESSAGES":
			_message_log.clear()
			_confirm.rpc_id(1, command, {})
		"REPORT_MESSAGES":
			_confirm.rpc_id(1, command, {"current": GameSession.last_message, "log": _message_log.duplicate()})
		"STORE_SLOT", "RETRIEVE_SLOT":
			var items := get_tree().get_first_node_in_group(&"player_item_replication_service") as PlayerItemReplicationService
			var put := command == "STORE_SLOT"
			var action := PlayerItemCommandService.SlotAction.DEPOSIT if put else PlayerItemCommandService.SlotAction.WITHDRAW
			var ack := []
			items.slot_result.connect(func(_seq: int, success: bool, message: String) -> void:
				if not success:
					_fail("slot transfer rejected: " + message)
				ack.append(success)
			, CONNECT_ONE_SHOT)
			items.request_slot_command(action, PlayerItemCommandService.SlotInventory.MAIN, 0 if put else 37, 37 if put else 0, 1)
			if not await _wait_until(func() -> bool: return ack == [true] and (GameSession.settlement.storage.get_slot(37) != null) == put):
				_fail("client did not see shared slot transfer")
				return
			_confirm.rpc_id(1, command, {})
		"SPLIT_CHEST", "SORT_CHEST":
			var items := get_tree().get_first_node_in_group(&"player_item_replication_service") as PlayerItemReplicationService
			var storage := GameSession.settlement.storage
			if not await _wait_until(func() -> bool: return storage.count(&"berry") == value):
				_fail("storage inputs did not synchronize")
				return
			var split := command == "SPLIT_CHEST"
			var ack := []
			items.slot_result.connect(func(_seq: int, success: bool, message: String) -> void:
				if not success:
					_fail("storage layout rejected: " + message)
				ack.append(success)
			, CONNECT_ONE_SHOT)
			if split:
				var source_index := storage.slots().find_custom(func(stack: ItemStack) -> bool: return stack != null and stack.item_id == &"berry" and stack.quantity > 1)
				items.request_slot_command(PlayerItemCommandService.SlotAction.SPLIT_STORAGE, PlayerItemCommandService.SlotInventory.MAIN, source_index, 47, 1)
			else:
				items.request_slot_command(PlayerItemCommandService.SlotAction.SORT_STORAGE, PlayerItemCommandService.SlotInventory.MAIN)
			if not await _wait_until(func() -> bool: return ack == [true] and (storage.get_slot(47) != null) == split and storage.count(&"berry") == value):
				_fail("client did not see shared storage layout")
				return
			_confirm.rpc_id(1, command, {})
		"AUTO_DEPOSIT":
			var items := get_tree().get_first_node_in_group(&"player_item_replication_service") as PlayerItemReplicationService
			var bag := GameSession.get_local_player().inventory
			var nonmatching := bag.count(&"return_seed")
			items.request_slot_command(PlayerItemCommandService.SlotAction.AUTO_DEPOSIT, PlayerItemCommandService.SlotInventory.MAIN)
			if not await _wait_until(func() -> bool: return GameSession.settlement.storage.count(&"berry") == value and bag.count(&"berry") == 0):
				_fail("auto-deposit did not update both mirrors")
				return
			if bag.count(&"return_seed") != nonmatching:
				_fail("auto-deposit also moved an unrelated item")
				return
			_confirm.rpc_id(1, command, {})
		"DEPOSIT_ALL":
			var items := get_tree().get_first_node_in_group(&"player_item_replication_service") as PlayerItemReplicationService
			var bag := GameSession.get_local_player().inventory
			items.request_slot_command(PlayerItemCommandService.SlotAction.DEPOSIT_ALL, PlayerItemCommandService.SlotInventory.MAIN)
			if not await _wait_until(func() -> bool: return GameSession.settlement.storage.count(&"return_seed") == value and bag.stacks().is_empty()):
				_fail("deposit-all did not update both mirrors")
				return
			_confirm.rpc_id(1, command, {})
		"UPGRADE_WORKBENCH":
			var settlement_service := get_tree().get_first_node_in_group(&"settlement_replication_service") as SettlementReplicationService
			if settlement_service == null:
				_fail("settlement replication service is unavailable")
				return
			# The actor's own result arrives on the command-result path, not as
			# a notification; log it so a duplicate shared broadcast is visible.
			settlement_service.facility_upgrade_result.connect(func(_success: bool, message: String) -> void:
				_message_log.append(message)
			, CONNECT_ONE_SHOT)
			settlement_service.request_upgrade_facility(&"workbench")
			_confirm.rpc_id(1, command, {})
		"RETURN", "RETURN_FOR_HOST", "RETURN_FROM_OCCUPIED":
			var result := NetworkManager.request_escape_at_point(&"sewer_ladder")
			if not result.success:
				_fail(result.message)
				return
			await _confirm_when_world_ready(command, SETTLEMENT)
		"WATCH_ATTACK_PRESENTED":
			var watch_actor := _local_actor()
			if watch_actor == null:
				_fail("local attack presentation actor is unavailable")
				return
			_presented_attack_sequences.clear()
			_presented_attack_events.clear()
			watch_actor.attack_presented.connect(func(
				sequence: int,
				facing: float,
				combo_step: int,
				presentation_key: StringName,
				startup: float,
				active: float,
				recovery: float
			) -> void:
				_presented_attack_sequences.append(sequence)
				_presented_attack_events.append({
					"sequence": sequence,
					"facing": facing,
					"combo_step": combo_step,
					"presentation_key": presentation_key,
					"startup": startup,
					"active": active,
					"recovery": recovery,
				})
			)
			_confirm.rpc_id(1, command, {})
		"REPORT_NO_ATTACK_PRESENTED":
			# A buffered intent has not happened yet, so nothing may arrive for it.
			await get_tree().create_timer(0.15).timeout
			if _presented_attack_sequences.has(value):
				_fail("client was told about an attack that was only buffered")
				return
			_confirm.rpc_id(1, command, {"count": _presented_attack_sequences.count(value)})
		"REPORT_ATTACK_PRESENTED":
			if not await _wait_until(func() -> bool:
				return _presented_attack_sequences.has(value)
			, 3.0):
				_fail("client never received the buffered attack presentation")
				return
			await get_tree().create_timer(0.2).timeout
			var event: Dictionary = {}
			for candidate in _presented_attack_events:
				if int(candidate.get("sequence", -1)) == value:
					event = candidate
					break
			event["count"] = _presented_attack_sequences.count(value)
			_confirm.rpc_id(1, command if value == 700 else "%s_%d" % [command, value], event)
		"DODGE":
			NetworkManager.submit_player_dodge(NetworkManager.local_peer_id(), value, 1.0)
			_confirm.rpc_id(1, command, {"sequence": value})
		"DODGE_MALFORMED":
			NetworkManager.submit_player_dodge(NetworkManager.local_peer_id(), value, 0.5)
			_confirm.rpc_id(1, command, {"sequence": value})
		"RETURN_DURING_SERVER_DODGE":
			var dodge_actor := _local_actor()
			if dodge_actor == null or dodge_actor.dodge.is_active() or dodge_actor.health.evasion_invulnerable:
				_fail("remote presentation unexpectedly runs the authoritative dodge")
				return
			var dodge_result := NetworkManager.request_escape_at_point(&"sewer_ladder")
			if not dodge_result.success:
				_fail("client could not submit the escape intent during a server dodge")
				return
			await get_tree().create_timer(0.35).timeout
			if SceneRouter.current_world_id() != SEWER \
					or GameSession.get_peer_world_id(NetworkManager.local_peer_id()) != SEWER \
					or not NetworkManager.is_local_world_ready():
				_fail("client left Sewer while its authoritative actor was dodging")
				return
			_confirm.rpc_id(1, command, {
				"presentation_dodging": dodge_actor.dodge.is_active(),
				"presentation_evasion": dodge_actor.health.evasion_invulnerable,
				"world_id": SceneRouter.current_world_id(),
			})
		"RETURN_DURING_SERVER_HURT":
			var actor := _local_actor()
			if actor == null or actor.hurt.is_active():
				_fail("remote presentation unexpectedly knows authoritative HURT")
				return
			var result := NetworkManager.request_escape_at_point(&"sewer_ladder")
			if not result.success:
				_fail("client could not submit the escape intent")
				return
			await get_tree().create_timer(0.35).timeout
			if SceneRouter.current_world_id() != SEWER \
					or GameSession.get_peer_world_id(NetworkManager.local_peer_id()) != SEWER \
					or not NetworkManager.is_local_world_ready():
				_fail("client left Sewer while its authoritative actor was HURT")
				return
			_confirm.rpc_id(1, command, {
				"presentation_hurt": actor.hurt.is_active(),
				"world_id": SceneRouter.current_world_id(),
			})
		"REPORT_SETTLEMENT":
			if SceneRouter.current_world_id() != SETTLEMENT \
					or GameSession.get_peer_world_id(NetworkManager.local_peer_id()) != SETTLEMENT \
					or _presentation_roster() != [NetworkManager.local_peer_id()] \
					or _enemy_manager() != null:
				_fail("client Settlement presentation contains another-world state")
				return
			_confirm.rpc_id(1, command, {"roster": _presentation_roster()})
		"WATCH_ARROW":
			if not await _wait_until(func() -> bool:
				for shot: RatArrow in get_tree().get_nodes_in_group(&"rat_arrows"):
					if shot.visible and shot.get_parent() == _current_world_root():
						return true
				return false
			):
				_fail("missing visible sewer arrow")
				return
			_confirm.rpc_id(1, command, {"visible": true})
		"SETTLEMENT_REJECT":
			var service := get_tree().get_first_node_in_group(&"settlement_replication_service") as SettlementReplicationService
			if service == null:
				_fail("Settlement replication service is unavailable")
				return
			var reply: Dictionary = {}
			service.facility_upgrade_result.connect(func(success: bool, message: String) -> void:
				reply["success"] = success
				reply["message"] = message
			, CONNECT_ONE_SHOT)
			service.request_upgrade_facility(&"workbench")
			if not await _wait_until(func() -> bool: return reply.has("success")):
				_fail("Settlement command rejection response timed out")
				return
			_confirm.rpc_id(1, command, reply)
		"MOVE":
			var actor := _local_actor()
			var start_x := actor.position.x if actor != null else INF
			var sequence := 10000
			var move_until := Time.get_ticks_msec() + 750
			while Time.get_ticks_msec() < move_until:
				NetworkManager.submit_player_move_input(
					NetworkManager.local_peer_id(), sequence, float(value), 0.0, false
				)
				sequence += 1
				await get_tree().process_frame
			NetworkManager.submit_player_move_input(
				NetworkManager.local_peer_id(), sequence, 0.0, 0.0, false
			)
			await get_tree().create_timer(0.15).timeout
			actor = _local_actor()
			if actor == null or absf(actor.position.x - start_x) <= 12.0:
				_fail("local presentation did not receive movement start=%.2f current=%.2f" % [start_x, actor.position.x if actor != null else -1.0])
				return
			_confirm.rpc_id(1, command, {"x": actor.position.x})
		"WATCH_B_MOVE":
			var watched := _actor(value)
			var start_x := watched.position.x if watched != null else INF
			if not await _wait_until(func() -> bool:
				var current := _actor(value)
				return current != null and absf(current.position.x - start_x) > 8.0
			):
				_fail("same-world remote movement mirror did not advance")
				return
			_confirm.rpc_id(1, command, {"x": _actor(value).position.x})
		"PREPARE_KNOCKBACK_WATCH":
			var actor := _local_actor()
			if actor == null:
				_fail("local knockback presentation actor is unavailable")
				return
			_knockback_watch_origin_x = actor.position.x
			_presented_hurt_events.clear()
			_presented_dodge_events.clear()
			actor.hurt_presented.connect(func(sequence: int, duration: float) -> void:
				_presented_hurt_events.append({"sequence": sequence, "duration": duration})
			)
			actor.dodge_presented.connect(func(sequence: int, direction: float, duration: float) -> void:
				_presented_dodge_events.append({
					"sequence": sequence, "direction": direction, "duration": duration,
				})
			)
			_confirm.rpc_id(1, command, {"origin_x": _knockback_watch_origin_x})
		"REPORT_KNOCKBACK_WATCH":
			if not await _wait_until(func() -> bool:
				var actor := _local_actor()
				return actor != null and actor.position.x > _knockback_watch_origin_x + 3.0
			, 3.0):
				_fail("local presentation did not receive positive-x knockback movement")
				return
			_confirm.rpc_id(1, command, {
				"origin_x": _knockback_watch_origin_x,
				"x": _local_actor().position.x,
				"hurt_count": _presented_hurt_events.size(),
				"hurt_duration": float(_presented_hurt_events[0].get("duration", 0.0)) if not _presented_hurt_events.is_empty() else 0.0,
				"gameplay_hurt": _local_actor().combat_action.is_hurt(),
			})
		"REPORT_DODGE_PRESENTED":
			if not await _wait_until(func() -> bool: return not _presented_dodge_events.is_empty(), 3.0):
				_fail("client never received dodge presentation")
				return
			_confirm.rpc_id(1, command, {
				"count": _presented_dodge_events.size(),
				"duration": float(_presented_dodge_events[-1].get("duration", 0.0)),
				"gameplay_dodge": _local_actor().combat_action.is_dodging(),
			})
		"ATTACK":
			NetworkManager.submit_player_attack(NetworkManager.local_peer_id(), value)
			_confirm.rpc_id(1, command, {"sequence": value})
		"PICKUP":
			NetworkManager.request_loot_pickup(value)
			_confirm.rpc_id(1, command, {"entity_id": value})
		"PICKUP_EXPECT_REJECT", "PICKUP_REPLAY":
			# PICKUP_REPLAY resends the retired entity and a forged ID; both must fail.
			var requests: Array[int] = [value]
			if command == "PICKUP_REPLAY":
				requests.append(value + 100000)
			var results := {"successes": 0, "failures": 0}
			var on_result := func(success: bool, _item: StringName, _quantity: int, _message: String) -> void:
				results["successes" if success else "failures"] += 1
			NetworkManager.loot_pickup_result_received.connect(on_result)
			for entity_id in requests:
				NetworkManager.request_loot_pickup(entity_id)
			var received := await _wait_until(func() -> bool:
				return int(results["successes"]) + int(results["failures"]) >= requests.size()
			, 3.0)
			# Allow a late, wrongly accepted result to surface before reporting.
			await get_tree().create_timer(0.15).timeout
			NetworkManager.loot_pickup_result_received.disconnect(on_result)
			if not received or int(results["failures"]) != requests.size():
				_fail("%s received %s" % [command, results])
				return
			_confirm.rpc_id(1, command, results)
		"REPORT_STAMINA_SPENT":
			var peer_id := NetworkManager.local_peer_id()
			if not await _wait_until(func() -> bool:
				return _min_mirrored_stamina < GameSession.get_player_max_stamina(peer_id)
			, 4.0):
				_fail("client stamina mirror never fell below maximum")
				return
			_confirm.rpc_id(1, command, {
				"stamina": _min_mirrored_stamina,
				"max_stamina": _mirrored_max_stamina,
			})
		"REPORT_STAMINA_REGEN":
			var peer_id := NetworkManager.local_peer_id()
			if not await _wait_until(func() -> bool:
				return is_equal_approx(GameSession.get_player_stamina(peer_id), GameSession.get_player_max_stamina(peer_id))
			, 6.0):
				var runtime := GameSession.get_player_runtime(peer_id)
				_fail("client stamina mirror did not converge back to the server maximum: peer=%d world=%s stamina=%.6f max=%.6f runtime=%s" % [peer_id, GameSession.get_peer_world_id(peer_id), GameSession.get_player_stamina(peer_id), GameSession.get_player_max_stamina(peer_id), runtime])
				return
			_confirm.rpc_id(1, command, {"stamina": GameSession.get_player_stamina(peer_id)})
			print("STAMINA TRACE client peer=%d world=%s mirror=%.6f max=%.6f time_ms=%d" % [peer_id, GameSession.get_peer_world_id(peer_id), GameSession.get_player_stamina(peer_id), GameSession.get_player_max_stamina(peer_id), Time.get_ticks_msec()])
		"REPORT_EMPTY_LOOT":
			if not await _wait_until(func() -> bool:
				var manager := _loot_manager()
				return manager != null and manager.entity_ids().is_empty()
			):
				_fail("same-world loot despawn was not replicated")
				return
			_confirm.rpc_id(1, command, {"empty": true})
		"GATHER", "GATHER_B":
			NetworkManager.request_gather(&"scrap_cache_b" if command == "GATHER_B" else &"scrap_cache_a")
			_confirm.rpc_id(1, command, {"requested": true})
		"REPORT_GATHER_ABSENT", "REPORT_LATE_GATHER_ABSENT":
			if not await _wait_until(func() -> bool:
				var root := _current_world_root()
				if root == null:
					return false
				var target: Variant = root._gather_targets.get(&"scrap_cache_a")
				return not is_instance_valid(target)
			):
				_fail("same-world gather consumption was not replicated")
				return
			if command == "REPORT_LATE_GATHER_ABSENT":
				if not await _wait_until(func() -> bool:
					var manager := _enemy_manager()
					if manager == null:
						return false
					var survivors: Array[String] = []
					for id in manager._enemies:
						survivors.append(manager.get_enemy(id).definition.id)
					survivors.sort()
					return survivors == ["cave_spider", "sewer_rat", "sewer_rat", "sewer_rat_bow", "sewer_rat_shield", "sewer_rat_spear"]
				):
					_fail("late entrant should see the cave spider and all five surviving sewer rats")
					return
			_confirm.rpc_id(1, command, {"absent": true})

func _confirm_when_world_ready(command: String, world_id: StringName) -> void:
	if not await _wait_until(func() -> bool:
		return NetworkManager.is_local_world_ready() and SceneRouter.current_world_id() == world_id
	):
		_fail("client world transition did not become ready: %s" % command)
		return
	if world_id == SEWER and command != "REENTER_OCCUPIED":
		if not await _wait_until(func() -> bool: return _enemy_manager() != null and _first_presentation_enemy() != null):
			_fail("Sewer enemy roster was not replicated")
			return
	_confirm.rpc_id(1, command, {"roster": _presentation_roster()})

func _on_combat_runtime_changed(peer_id: int, stamina: float, max_stamina: float) -> void:
	if peer_id != NetworkManager.local_peer_id():
		return
	_min_mirrored_stamina = minf(_min_mirrored_stamina, stamina)
	_mirrored_max_stamina = max_stamina

func _clear_client_messages() -> bool:
	for peer_id in _remote_peers:
		_confirmations.erase("CLEAR_MESSAGES:%d" % peer_id)
		_send_command(peer_id, "CLEAR_MESSAGES", 0)
	if not await _wait_until(func() -> bool:
		for peer_id in _remote_peers:
			if not _confirmed("CLEAR_MESSAGES", peer_id):
				return false
		return true
	, 3.0):
		_fail("clients did not clear their notification logs")
		return false
	return true

func _client_message_log(peer_id: int) -> Array:
	_confirmations.erase("REPORT_MESSAGES:%d" % peer_id)
	_send_command(peer_id, "REPORT_MESSAGES", 0)
	if not await _wait_until(func() -> bool: return _confirmed("REPORT_MESSAGES", peer_id), 3.0):
		return ["<no report>"]
	return _confirmation("REPORT_MESSAGES", peer_id).get("log", [])

func _count_notice(log: Array, notice: String, prefix: bool) -> int:
	var count := 0
	for entry in log:
		if (String(entry).begins_with(notice) if prefix else String(entry) == notice):
			count += 1
	return count

# The owner sees its private notice exactly once; the host HUD and every other
# client never see it.
func _expect_private_notice(owner_peer: int, notice: String, label: String, prefix: bool = false) -> bool:
	var until := Time.get_ticks_msec() + 4000
	var owner_log: Array = []
	while Time.get_ticks_msec() < until:
		owner_log = await _client_message_log(owner_peer)
		if _count_notice(owner_log, notice, prefix) > 0:
			break
		await get_tree().create_timer(0.1).timeout
	if _count_notice(owner_log, notice, prefix) != 1:
		_fail("%s notice reached its owner %d times: %s" % [label, _count_notice(owner_log, notice, prefix), owner_log])
		return false
	if GameSession.last_message != HOST_SENTINEL:
		_fail("%s notice of peer %d changed the host HUD: %s" % [label, owner_peer, GameSession.last_message])
		return false
	for peer_id in _remote_peers:
		if peer_id == owner_peer:
			continue
		var other_log := await _client_message_log(peer_id)
		if _count_notice(other_log, notice, prefix) != 0:
			_fail("%s notice of peer %d reached peer %d: %s" % [label, owner_peer, peer_id, other_log])
			return false
	print("NOTIFICATION %s ISOLATION OK owner=%d" % [label.to_upper(), owner_peer])
	return true

# A Settlement facility upgrade is shared: the actor gets its command result
# once (not also the broadcast), the host and other clients get the shared notice.
func _check_shared_upgrade_notice(actor_peer: int, other_peer: int) -> bool:
	if not await _clear_client_messages():
		return false
	GameSession.last_message = HOST_SENTINEL
	GameSession.settlement.storage.add_item(&"rusty_scrap", 3)
	var notice := "%s upgraded to level 1" % (ContentRegistry.get_definition(&"workbench") as FacilityDefinition).display_name
	var actor := NetworkManager.authoritative_actor(actor_peer)
	actor.global_position = (actor.get_parent().get_node("workbench") as InteractionTarget).global_position
	actor.movement.depth = 0.0
	_send_command(actor_peer, "UPGRADE_WORKBENCH", 0)
	if not await _wait_until(func() -> bool: return GameSession.last_message == notice, 4.0):
		_fail("host did not show the shared upgrade notice: %s" % GameSession.last_message)
		return false
	var actor_log: Array = []
	var until := Time.get_ticks_msec() + 4000
	while Time.get_ticks_msec() < until:
		actor_log = await _client_message_log(actor_peer)
		if _count_notice(actor_log, notice, false) > 0:
			break
		await get_tree().create_timer(0.1).timeout
	await get_tree().create_timer(0.2).timeout
	actor_log = await _client_message_log(actor_peer)
	if _count_notice(actor_log, notice, false) != 1:
		_fail("upgrade actor saw its result %d times: %s" % [_count_notice(actor_log, notice, false), actor_log])
		return false
	if other_peer > 0:
		var other_log: Array = []
		until = Time.get_ticks_msec() + 4000
		while Time.get_ticks_msec() < until:
			other_log = await _client_message_log(other_peer)
			if _count_notice(other_log, notice, false) > 0:
				break
			await get_tree().create_timer(0.1).timeout
		if _count_notice(other_log, notice, false) != 1:
			_fail("other Settlement client saw the shared upgrade %d times: %s" % [_count_notice(other_log, notice, false), other_log])
			return false
	GameSession.last_message = HOST_SENTINEL
	print("NOTIFICATION SHARED UPGRADE OK")
	return true

func _check_remote_death_notice(victim_peer: int) -> bool:
	if not await _clear_client_messages():
		return false
	GameSession.last_message = HOST_SENTINEL
	var victim := NetworkManager.authoritative_actor(victim_peer)
	if victim == null:
		_fail("death fixture actor is unavailable")
		return false
	victim.health.receive_periodic_damage(victim.health.current_health + 1000.0)
	if not await _wait_until(func() -> bool: return GameSession.get_player_death_result(victim_peer) != null, 3.0):
		_fail("remote death did not resolve on the host")
		return false
	return await _expect_private_notice(victim_peer, GameSession.get_player_death_result(victim_peer).summary(), "death")

@rpc("any_peer", "call_remote", "reliable")
func _confirm(command: String, data: Dictionary) -> void:
	if role != "host":
		return
	var sender := multiplayer.get_remote_sender_id()
	if not NetworkManager.has_peer(sender):
		_fail("confirmation from unknown peer")
		return
	_confirmations["%s:%d" % [command, sender]] = data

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

func _first_enemy(runtime: ServerWorldRuntime) -> EnemyAgent:
	if runtime == null or runtime.enemy_manager() == null:
		return null
	for entity_id in runtime.enemy_manager()._enemies:
		return runtime.enemy_manager().get_enemy(entity_id)
	return null

func _first_presentation_enemy() -> EnemyAgent:
	var manager := _enemy_manager()
	if manager != null:
		for entity_id in manager._enemies:
			return manager.get_enemy(entity_id)
	return null

func _current_world_root() -> Node:
	return world_layer.get_child(0) if world_layer.get_child_count() > 0 else null

func _spawn_manager() -> PlayerSpawnManager:
	var root := _current_world_root()
	return root.get_node_or_null("PlayerSpawnManager") as PlayerSpawnManager if root != null else null

func _enemy_manager() -> EnemySpawnManager:
	var root := _current_world_root()
	return root.get_node_or_null("EnemySpawnManager") as EnemySpawnManager if root != null else null

func _loot_manager() -> LootSpawnManager:
	var root := _current_world_root()
	return root.get_node_or_null("LootSpawnManager") as LootSpawnManager if root != null else null

func _actor(peer_id: int) -> PlayerActor:
	var manager := _spawn_manager()
	return manager.get_actor(peer_id) if manager != null else null

func _local_actor() -> PlayerActor:
	return _actor(NetworkManager.local_peer_id())

func _presentation_roster() -> Array[int]:
	var result: Array[int] = []
	var manager := _spawn_manager()
	if manager != null:
		result.assign(manager._actors.keys())
		result.sort()
	return result

func _host_presentation_matches_world() -> bool:
	var world_id := GameSession.get_peer_world_id(1)
	var expected := GameSession.peer_ids_in_world(world_id)
	expected.sort()
	if _presentation_roster() != expected:
		return false
	var runtime := _server_root.runtime(world_id)
	if runtime == null or runtime.player_manager()._actors.size() != expected.size():
		return false
	for peer in expected:
		var actor := _actor(peer)
		if actor == null or not actor.visible or actor.process_mode == Node.PROCESS_MODE_DISABLED \
				or actor.simulation_enabled or not actor.presentation_enabled \
				or runtime.player_manager().get_actor(peer) == actor:
			return false
	return true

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
	print("WORLD RUNTIME PROBE PASS players=%d" % expected_players)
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
	print("WORLD RUNTIME PROBE PASS client=%d" % index)
	SceneRouter.quit_after_world_cleanup(350)

func _fail(message: String) -> void:
	if _finished:
		return
	_finished = true
	Input.action_release(&"move_left")
	push_error("WORLD RUNTIME PROBE FAIL: %s" % message)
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

# Arrange only authoritative fixture geometry; production RPCs still decide access.
func _send_command(peer_id: int, command: String, value: int) -> void:
	if command in ["ENTER", "REENTER", "REENTER_OCCUPIED", "RETURN", "RETURN_FOR_HOST", "RETURN_FROM_OCCUPIED"]:
		var actor := NetworkManager.authoritative_actor(peer_id)
		if actor != null:
			actor.position = Vector2(865, 510) if command in ["ENTER", "REENTER", "REENTER_OCCUPIED"] else Vector2(1370, 204)
			actor.velocity = Vector2.ZERO
	_command.rpc_id(peer_id, command, value)
