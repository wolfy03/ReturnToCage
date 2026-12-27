extends "res://tests/integration/multiplayer_skill_probe.gd"
## Real ENet, input, attack timeline, physics queries and snapshots. Only the
## gear, achievement budget and stationary target layout are test fixtures.
const InputProbe := preload("res://tests/integration/test_inventory_windows.gd")
const RANKS := [&"perk_spear_power", &"perk_spear_breath", &"perk_spear_impact"]
var _targets: Array[EnemyAgent] = []

func _run_host_scenario() -> void:
	if not await _wait_until(func() -> bool:
		return NetworkManager.players.size() == expected_players and _all_peers_ready(), 25.0):
		_fail("spear party not ready")
		return
	for peer_id in NetworkManager.players:
		if peer_id != 1:
			_remote_peers.append(peer_id)
	_remote_peers.sort()
	var buyer := _remote_peers[0]
	var personal := GameSession.progression.get_personal_progression(GameSession.get_player_id(buyer))
	if personal.achievements == null:
		personal.achievements = AchievementState.new(personal.player_id)
	for achievement in [&"first_hunt", &"safe_return"]:
		personal.achievements.unlock(achievement, 1_800_000_000, false, AchievementState.Cause.LIVE_EVENT)
	GameSession.achievement_state_changed.emit(personal.player_id, personal.achievements.revision)
	_buy_training.rpc_id(buyer)
	if not await _wait_until(func() -> bool: return _confirmed("TRAINED", buyer), 12.0):
		_fail("spear ranks not confirmed")
		return
	for peer_id in _remote_peers:
		_send_command(peer_id, "ENTER")
	if not await _wait_until(func() -> bool:
		for peer_id in _remote_peers:
			if not _confirmed("ENTER", peer_id) or GameSession.get_peer_world_id(peer_id) != SEWER:
				return false
		return true, 16.0):
		_fail("clients did not reach sewer")
		return
	NetworkManager.authoritative_actor(1).position = Vector2(865, 510)
	var approach := GameSession.adventure_session_for_peer(buyer).context.region_id
	if not NetworkManager.request_enter_region(&"sewer_gate", &"sewer_region").success or not await _wait_until(
			func() -> bool: return approach in ExpeditionRoute.ROADS and GameSession.get_local_player_world().region_id == approach and _all_peers_ready(), 12.0):
		_fail("host did not follow the same roadside as the clients")
		return
	for id in ExpeditionRoute.ROADS:
		var traveler := NetworkManager.authoritative_actor(1)
		var passage := ExpeditionRoute.forward_passage(id)
		var destination := ExpeditionRoute.destination(id, passage)
		traveler.global_position = (traveler.get_parent().get_node(NodePath(passage)) as InteractionTarget).global_position
		if not NetworkManager.request_enter_region(passage, destination).success or not await _wait_until(func() -> bool:
			return NetworkManager.is_local_world_ready() and GameSession.get_local_player_world().region_id == destination):
			_fail("host could not cross " + id)
			return
	var manager := _server_root.runtime(SEWER).enemy_manager()
	for enemy in manager._enemies.values():
		enemy.set_physics_process(false)
	for peer_id in NetworkManager.players:
		var state := GameSession.get_player(peer_id)
		state.stats.set_base(&"stamina_regen", 0.0)
		var ranks := GameSession.progression.get_personal_progression(GameSession.get_player_id(peer_id)).perks
		for perk in RANKS:
			if not _check(ranks.rank(perk) == (1 if peer_id == buyer else 0), "rank leaked or missing"):
				return
	# Keep observers clear of the two attackers and let the actors settle.
	NetworkManager.authoritative_actor(1).position.x = 176
	NetworkManager.authoritative_actor(buyer).position.x = 470
	await get_tree().create_timer(0.6).timeout
	for i in 4:
		var entity := manager.spawn_enemy(&"sewer_beetle", Vector2(310, 510))
		var target := manager.get_enemy(entity)
		target.set_physics_process(false)
		target.collision_layer = 0 # Keep the hurtbox live without blocking a player.
		target.health.invulnerability_seconds = 0.0
		_targets.append(target)
	for weapon: StringName in [&"twig_spear", &"fork_spear"]:
		for attacker: int in [1, buyer]:
			if not await _strike(attacker, weapon, attacker == buyer):
				return
	_finish_success()

@rpc("authority", "call_remote", "reliable")
func _buy_training() -> void:
	var perks := _perks()
	for perk: StringName in RANKS:
		if not await _wait_until(func() -> bool: return perks.can_request() and perks.mirror.available_points > 0) \
				or perks.request_rank_up(perk) <= 0 or not await _wait_until(func() -> bool:
					return perks.is_synchronised() and perks.mirror.ranks.has(perk)):
			_fail("cannot buy %s" % perk)
			return
	var effects := GameSession.player.perk_effects
	if _check(effects.spear_damage == 3 and effects.spear_cost_reduction == 2 and effects.spear_impact == 60, "client bonuses"):
		print("SPEAR PERKS PASS ", perks.mirror.ranks)
		_confirm.rpc_id(1, "TRAINED", {})

func _strike(peer: int, weapon: StringName, trained: bool) -> bool:
	var actor := NetworkManager.authoritative_actor(peer)
	var facing := -1.0 if trained else 1.0
	actor.facing = facing
	var stack := ItemStack.new(weapon, 1)
	stack.instance_id = ItemStack.new_instance_id(weapon)
	stack.durability = 60
	actor.player_state().equipment.equip(stack)
	var fork := weapon == &"fork_spear"
	var damage := (19 if fork else 14) + (3 if trained else 0)
	var cost := (12 if fork else 8) - (2 if trained else 0)
	var impulse := facing * ((165 if fork else 105) + (60 if trained else 0))
	var stamina := actor.combat.current_stamina()
	var target := _targets[0]
	for i in _targets.size():
		var beetle := _targets[i]
		beetle.velocity = Vector2.ZERO
		beetle.global_position = actor.global_position + Vector2([78, -65, 125, 78][i] * facing, 0)
		beetle.depth = actor.movement.depth + (60.0 if i == 3 else 0.0)
		beetle.health.heal(beetle.health.max_health)
		beetle.change_state(&"idle")
	var hp := target.health.current_health
	var hits: Array[DamageContext] = []
	var record := func(context: DamageContext) -> void: hits.append(context)
	target.health.damaged.connect(record)
	_confirmations.clear()
	_watch.rpc(peer, weapon, facing, target.network_entity_id, hp, damage, stamina - cost)
	if not await _wait_until(_all_reported.bind("READY"), 8.0):
		return _check(false, "not all views ready %s" % _confirmations.keys())
	_press_attack.rpc_id(peer)
	if not await _wait_until(_all_reported.bind("DONE"), 8.0):
		return _check(false, "missing view after %s: %s hits=%d hp=%s" % [weapon, _confirmations.keys(), hits.size(), target.health.current_health])
	target.health.damaged.disconnect(record)
	if not _check(hits.size() == 1 and hits[0].source == actor and hits[0].amount == damage and target.health.current_health == hp - damage \
			and target.velocity.x == impulse and actor.combat.current_stamina() == stamina - cost and not actor.combat.hitbox.active,
			"server mismatch %s hits=%d hp=%s impulse=%s stamina=%s" % [weapon, hits.size(), target.health.current_health, target.velocity.x, actor.combat.current_stamina()]):
		return false
	for other in _targets.slice(1):
		if not _check(other.health.current_health == other.health.max_health, "hit behind, past range or across depth"):
			return false
	print("SPEAR SERVER PASS peer=%d weapon=%s trained=%s hits=1 damage=%d cost=%d impulse=%d misses=3" % [peer, weapon, trained, damage, cost, impulse])
	return true

func _all_reported(stage: String) -> bool:
	for peer_id in NetworkManager.players:
		if not _confirmed(stage, peer_id):
			return false
	return NetworkManager.players.size() == expected_players

func _report(stage: String) -> void:
	if role == "host":
		_confirmations[stage + ":1"] = {}
	else:
		_confirm.rpc_id(1, stage, {})

@rpc("authority", "call_local", "reliable")
func _press_attack() -> void:
	await InputProbe.key(self, KEY_J)

@rpc("authority", "call_local", "reliable")
func _watch(peer: int, weapon: StringName, facing: float, entity: int, hp: float, damage: int, remaining: float) -> void:
	var root := world_layer.get_child(0)
	var players := root.get_node("PlayerSpawnManager") as PlayerSpawnManager
	var enemies := root.get_node("EnemySpawnManager") as EnemySpawnManager
	if not await _wait_until(func() -> bool:
		var player := players.get_actor(peer)
		var enemy := enemies.get_enemy(entity)
		return player != null and player.network.displayed_weapon_id == weapon and enemy != null and enemy.health.current_health == hp):
		_fail("missing replicated weapon or enemy %s" % weapon)
		return
	var actor := players.get_actor(peer)
	var visual := (actor.player_visual() as PlayerVisual).presenter
	var target := enemies.get_enemy(entity)
	var events: Array[StringName] = []
	var record := func(_seq: int, _dir: float, _step: int, key: StringName, _a: float, _b: float, _c: float) -> void: events.append(key)
	actor.attack_presented.connect(record)
	_report("READY")
	if not await _wait_until(func() -> bool: return visual.sprite.animation == &"attack_3" and visual.sprite.frame == 4):
		_fail("missing contact frame %s events=%s" % [weapon, events])
		return
	if not _check(visual.spear.visible and visual.spear.texture == SpearSprite.SPEARS[weapon] and not visual.bow.visible \
			and signf(visual.scale.x) == facing and not actor.combat.hitbox.active, "invalid presentation or duplicate local hitbox"):
		return
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var path := "user://%s_%s.png" % [weapon, "host" if peer == 1 else "client"]
		if not _check(get_viewport().get_texture().get_image().save_png(path) == OK, "save contact frame"):
			return
	if not await _wait_until(func() -> bool: return visual.sprite.animation == &"idle" and visual.spear.visible \
			and target.health.current_health == hp - damage and GameSession.get_player_stamina(peer) == remaining):
		_fail("mirror %s animation=%s hp=%s stamina=%s" % [weapon, visual.sprite.animation, target.health.current_health, GameSession.get_player_stamina(peer)])
		return
	actor.attack_presented.disconnect(record)
	if _check(events == [weapon], "expected one replicated attack, got %s" % [events]):
		print("SPEAR VIEW PASS peer=%d weapon=%s facing=%d hp=%s stamina=%s" % [peer, weapon, facing, target.health.current_health, remaining])
		_report("DONE")
