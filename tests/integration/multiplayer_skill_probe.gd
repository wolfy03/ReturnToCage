extends Node
## Player skills over real ENet (S8/S9). One host process and 1-3 client
## processes. Keys are pressed on each player's own presentation actor; the host
## decides, replies to the requester, shows a success to the same world and
## sends the owner its private state.
##
##   python tools/test_multiplayer_skills.py --godot <godot> --players 2|3|4
##
## Players 3 and 4 split the party into two worlds (C, and D, enter the Sewer)
## to check that presentations stay in their world and costs stay private.

const SETTLEMENT: StringName = &"settlement"
const SEWER: StringName = &"adventure:sewer_region"
const SPRINT: StringName = &"skill_sprint"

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
## Host: committed uses per peer, with that peer's stamina before and after.
var _uses: Array[Dictionary] = []
## Client: results by sequence, presentations seen, owner states applied.
var _results: Dictionary[int, int] = {}
var _result_count := 0
var _presented: Array[Dictionary] = []
## Host: every frame-to-frame stamina drop per peer. Nobody attacks or dodges in
## this probe, so each drop must be exactly one committed skill use.
var _last_stamina: Dictionary[int, float] = {}
var _drops: Dictionary[int, int] = {}

func _ready() -> void:
	_parse_arguments()
	_deadline_msec = Time.get_ticks_msec() + 70000
	world_layer = Node.new()
	world_layer.name = "WorldLayer"
	add_child(world_layer)
	SceneRouter.register_world_layer(world_layer)
	# The production service the real boot scene places under NetworkServices.
	var service := PlayerSkillReplicationService.new()
	service.name = "PlayerSkillReplicationService"
	add_child(service)
	var items := PlayerItemReplicationService.new()
	items.name = "PlayerItemReplicationService"
	add_child(items)
	service.local_request_resolved.connect(func(result: SkillUseResult) -> void:
		_result_count += 1
		_results[_result_count] = result.code)
	service.skill_presented.connect(func(peer_id: int, skill_id: StringName, sequence: int) -> void:
		_presented.append({"peer": peer_id, "skill": String(skill_id), "sequence": sequence}))
	# P7: the perk service the boot scene also places under NetworkServices.
	var perks := PerkReplicationService.new()
	perks.name = "PerkReplicationService"
	add_child(perks)
	NetworkManager.local_world_assignment_received.connect(_on_world_assignment)
	NetworkManager.connection_failed.connect(func() -> void: _fail(NetworkManager.last_error))
	if role == "host":
		GameSession.player_skill_used.connect(_on_host_skill_used)
		_server_root = ServerWorldRoot.new()
		_server_root.name = "ServerWorldRoot"
		add_child(_server_root)
		if NetworkManager.host_game(port, expected_players) != OK or not GameSession.start_new_game() \
				or not SceneRouter.go_to_settlement():
			_fail("host setup failed")
			return
		print("SKILL HOST LISTENING")
		call_deferred("_run_host_scenario")
	elif NetworkManager.join_game("127.0.0.1", port) != OK:
		_fail("client setup failed")

func _process(_delta: float) -> void:
	if role == "host" and NetworkManager.is_server():
		for peer_id in NetworkManager.players:
			var stamina := GameSession.get_player_stamina(peer_id)
			if _last_stamina.has(peer_id) and stamina < _last_stamina[peer_id] - 0.01:
				_drops[peer_id] = int(_drops.get(peer_id, 0)) + 1
			_last_stamina[peer_id] = stamina
	if not _finished and Time.get_ticks_msec() > _deadline_msec:
		_fail("timeout role=%s confirmations=%s" % [role, _confirmations.keys()])

func _service() -> PlayerSkillReplicationService:
	return get_node("PlayerSkillReplicationService") as PlayerSkillReplicationService

func _perks() -> PerkReplicationService:
	return get_node("PerkReplicationService") as PerkReplicationService

func _on_host_skill_used(peer_id: int, result: SkillUseResult) -> void:
	_uses.append({"peer": peer_id, "cost": result.stamina_cost})

# Host ---------------------------------------------------------------------------

func _run_host_scenario() -> void:
	if not await _wait_until(func() -> bool: return NetworkManager.players.size() == expected_players and _all_peers_ready(), 15.0):
		_fail("players did not become ready")
		return
	for peer_id in NetworkManager.players:
		if peer_id != 1:
			_remote_peers.append(peer_id)
	_remote_peers.sort()
	var b := _remote_peers[0]
	var away: Array[int] = []
	if _remote_peers.size() >= 2:
		away.append(_remote_peers[1])
	if _remote_peers.size() >= 3:
		away.append(_remote_peers[2])
	for peer_id in away:
		_send_command(peer_id, "ENTER")
	if not await _wait_until(func() -> bool:
		for peer_id in away:
			if not _confirmed("ENTER", peer_id):
				return false
		return true, 15.0):
		_fail("the away players did not enter the Sewer")
		return
	for peer_id in _remote_peers:
		_send_command(peer_id, "SYNCED")
	if not await _wait_until(func() -> bool:
		for peer_id in _remote_peers:
			if not _confirmed("SYNCED", peer_id):
				return false
		return true, 10.0):
		_fail("a client never received its first owner skill state")
		return
	var service := _service()
	if not _check(service.connection_of(1) > 0 and service.client_connection == service.connection_of(1), "the host's own view is synchronised"):
		return
	# Host key: the host's own presentation actor asks the same server path.
	var host_view := _local_actor()
	if not _check(host_view != null and host_view.network_skill.accepts_local_requests(), "the host accepts its own skill key"):
		return
	host_view.input.skill_requested.emit(1)
	if not await _wait_until(func() -> bool: return _uses.size() == 1 and _results.size() == 1, 3.0):
		_fail("the host's own sprint was not committed once")
		return
	if not _check(_uses[0].peer == 1 and _results[1] == SkillUseResult.Code.OK, "the host's sprint is the host's"):
		return
	# Remote key: B has moved Sprint to 8. The host still uses 1.
	_send_command(b, "USE")
	if not await _wait_until(func() -> bool: return _confirmed("USE", b), 5.0):
		_fail("B's sprint result did not arrive")
		return
	if not _check(GameSession.get_player(b).inventory.count(&"water_drop") == 0 and GameSession.player.inventory.count(&"water_drop") == 1,
			"the host consumes only the requesting client's item"):
		return
	var use := _confirmation("USE", b)
	if not _check(int(use.code) == SkillUseResult.Code.OK and int(use.results) == 1 and _uses.size() == 2 and _uses[1].peer == b,
			"B's sprint (with key repeat) is committed once"):
		return
	if not _check(float(use.cooldown) > 10.0 and float(use.cooldown) <= 12.0 and bool(use.effect), "B mirrors its own cooldown and effect"):
		return
	var hud: Dictionary = use.hud
	if not _check(hud.state8 == String(SkillSlotBar.STATE_ACTIVE) and hud.state2 == String(SkillSlotBar.STATE_LOCKED) \
			and int(hud.seconds8[1]) >= 11 and int(hud.seconds8[1]) <= 12, "B's HUD shows the running sprint and the locked guard: %s" % hud):
		return
	if not await _wait_until(func() -> bool: return _presented.any(func(entry: Dictionary) -> bool: return entry.peer == b), 3.0):
		_fail("the same-world host did not see B's sprint")
		return
	# Replays: the same packet again, and the refused number reused for slot 1.
	_send_command(b, "REPLAY")
	if not await _wait_until(func() -> bool: return _confirmed("REPLAY", b), 5.0):
		_fail("B's replay check did not finish")
		return
	var replay := _confirmation("REPLAY", b)
	if not _check(int(replay.code) == SkillUseResult.Code.LOCKED and int(replay.results) == 1 and _uses.size() == 2,
			"a duplicate packet and a reused refused number change nothing"):
		return
	# The effect ends on the host; the owner is corrected without polling.
	_send_command(b, "EFFECT_END")
	if not await _wait_until(func() -> bool: return _confirmed("EFFECT_END", b), 8.0):
		_fail("B's mirror never dropped the ended effect")
		return
	for peer_id in away:
		_send_command(peer_id, "USE")
	if not await _wait_until(func() -> bool:
		for peer_id in away:
			if not _confirmed("USE", peer_id):
				return false
		return true, 6.0):
		_fail("an away player's sprint did not resolve")
		return
	await get_tree().create_timer(0.6).timeout
	if not _check(not _presented.any(func(entry: Dictionary) -> bool: return away.has(entry.peer)),
			"the settlement host sees no Sewer presentation"):
		return
	# P7: B buys First Breath over ENet; only B's ranks and points change.
	_send_command(b, "PERK")
	if not await _wait_until(func() -> bool: return _confirmed("PERK", b), 8.0):
		_fail("B's perk purchase did not finish")
		return
	var perk := _confirmation("PERK", b)
	var b_personal := GameSession.progression.get_personal_progression(GameSession.get_player_id(b))
	if not _check(perk.code == "ok" and int(perk.available) == 0 and float(perk.regen) == 20.0 and bool(perk.pending) \
			and String(perk.balance).ends_with("0 / 1") \
			and b_personal.perks.rank(&"perk_first_breath") == 1, "B's perk is confirmed by the host and mirrored: %s" % perk):
		return
	for peer_id in NetworkManager.players:
		if peer_id != b and not GameSession.progression.get_personal_progression(GameSession.get_player_id(peer_id)).perks.is_empty():
			_fail("peer %d received a rank it did not buy" % peer_id)
			return
	# First craft grants an achievement point, so test it after the initial perk purchase.
	# Only the owner sees the crafted potion and its resulting mana change.
	# Check exact payments before starting the real-time regeneration probe.
	GameSession.get_player(b).stats.set_base(&"mana_regen", 0)
	GameSession.get_player(b).stats.set_base(&"mana", 25)
	GameSession.settlement.storage.add_item(&"moss_fiber", 1)
	GameSession.settlement.storage.add_item(&"clean_pebble", 1)
	if not _check(GameSession.execute_craft_command(&"mana_potion_recipe", GameSession.get_player_id(b)).success,
			"the host crafts into B's bag"):
		return
	_send_command(b, "POTION")
	if not await _wait_until(func() -> bool: return _confirmed("POTION", b), 6.0):
		_fail("B never received the mana potion result")
		return
	if not _check(GameSession.get_player(b).mana == 65 and GameSession.player.mana == 100 \
			and GameSession.get_player(b).inventory.count(&"mana_potion") == 0, "only B recovers mana"):
		return
	var caster := NetworkManager.authoritative_actor(b)
	caster.movement.depth = 110.0
	_send_command(b, "FIREBALL")
	if not await _wait_until(func() -> bool: return _confirmed("FIREBALL", b), 5.0):
		_fail("B did not see its own fireball or mana payment")
		return
	if not _check(_confirmation("FIREBALL", b).get("depth") == 110.0, "B sees the host's launch depth"):
		return
	caster.movement.depth = 0.0
	if not _check(GameSession.get_player(b).mana == 45 and GameSession.player.mana == 100 and _presented.any(
			func(entry: Dictionary) -> bool: return entry.peer == b and entry.skill == "skill_fireball"), "the host sees B's cast and charges B"):
		return
	var host_health := GameSession.player.health
	GameSession.get_player(b).set_health(40)
	_send_command(b, "HEAL")
	if not await _wait_until(func() -> bool: return _confirmed("HEAL", b), 6.0):
		_fail("B did not receive the Heal result")
		return
	if not _check(GameSession.get_player(b).mana == 20 and GameSession.get_player(b).health == 75 \
			and GameSession.player.health == host_health and GameSession.player.mana == 100 and _presented.any(
			func(entry: Dictionary) -> bool: return entry.peer == b and entry.skill == "skill_heal"), "only B pays and heals"):
		return
	var bag_revision := GameSession.get_player(b).item_state_revision
	GameSession.get_player(b).stats.set_base(&"mana_regen", PlayerState.DEFAULT_MANA_REGEN)
	_send_command(b, "REGEN")
	if not await _wait_until(func() -> bool: return _confirmed("REGEN", b), 5.0):
		_fail("B did not receive passive mana recovery")
		return
	var regen_result := _confirmation("REGEN", b)
	if not _check(int(regen_result.revision) == bag_revision and GameSession.get_player(b).item_state_revision == bag_revision \
			and float(regen_result.mana) <= GameSession.get_player(b).mana and GameSession.player.mana == 100,
			"only B receives the recovered mana without bag revisions"):
		return
	# Craft paid one more point. Give B one additional achievement to try both mana branches.
	b_personal.achievements.unlock(&"first_hunt", 1_800_000_000, false, AchievementState.Cause.LIVE_EVENT)
	GameSession.achievement_state_changed.emit(b_personal.player_id, b_personal.achievements.revision)
	_send_command(b, "MANA_PERKS")
	if not await _wait_until(func() -> bool: return _confirmed("MANA_PERKS", b), 9.0):
		_fail("B did not mirror both mana perks")
		return
	if not _check(GameSession.get_player(b).max_mana == 120 and GameSession.get_player(b).stats.value(&"mana_regen") == 5 \
			and GameSession.player.max_mana == 100 and GameSession.player.stats.value(&"mana_regen") == 4,
			"mana perks only affect the purchaser"):
		return
	for peer_id in _remote_peers:
		_send_command(peer_id, "REPORT")
	if not await _wait_until(func() -> bool:
		for peer_id in _remote_peers:
			if not _confirmed("REPORT", peer_id):
				return false
		return true, 5.0):
		_fail("reports missing")
		return
	for peer_id in _remote_peers:
		var report := _confirmation("REPORT", peer_id)
		var same_world := GameSession.get_peer_world_id(peer_id)
		for entry in report.presented:
			if GameSession.get_peer_world_id(int(entry.peer)) != same_world:
				_fail("peer %d saw a presentation from another world" % peer_id)
				return
		if away.has(peer_id) and away.size() == 2:
			var partner := away[1] if peer_id == away[0] else away[0]
			if not report.presented.any(func(entry: Dictionary) -> bool: return int(entry.peer) == partner):
				_fail("peer %d did not see its Sewer partner's sprint" % peer_id)
				return
		if not away.has(peer_id) and report.presented.any(func(entry: Dictionary) -> bool: return away.has(int(entry.peer))):
			_fail("a settlement client saw a Sewer sprint")
			return
		var expected_ranks := ["perk_first_breath", "perk_mana_flow", "perk_mana_pool"] if peer_id == b else []
		report.perk_ranks.sort()
		if report.perk_ranks != expected_ranks:
			_fail("peer %d mirrors perk ranks %s" % [peer_id, report.perk_ranks])
			return
	for peer_id in NetworkManager.players:
		var used := _uses.filter(func(entry: Dictionary) -> bool: return entry.peer == peer_id and entry.cost > 0.0).size()
		if int(_drops.get(peer_id, 0)) != used:
			_fail("peer %d stamina dropped %d times for %d uses" % [peer_id, _drops.get(peer_id, 0), used])
			return
	# Check the separate weapon payment after counting skill-only stamina drops.
	var archer := GameSession.get_player(b)
	var bow := ItemStack.new(&"wooden_bow", 1)
	bow.instance_id = ItemStack.new_instance_id(bow.item_id)
	bow.durability = 80
	archer.equipment.equip(bow)
	archer.inventory.add_item(&"arrow", 2)
	b_personal.achievements.unlock(&"safe_return", 1_800_000_000, false, AchievementState.Cause.LIVE_EVENT)
	GameSession.achievement_state_changed.emit(b_personal.player_id, b_personal.achievements.revision)
	_send_command(b, "BOW")
	if not await _wait_until(func() -> bool: return _confirmed("BOW", b), 12.0):
		_fail("B did not see its equipped bow, confirmed arrow and remaining ammo")
		return
	if not _check(archer.inventory.count(&"arrow") == 1 and GameSession.player.inventory.count(&"arrow") == 0,
			"only the archer pays for the shot"):
		return
	print("BOW REPLICATION PASS")
	print("SKILL USES %s" % JSON.stringify(_uses))
	_finish_success()

# Client -------------------------------------------------------------------------

@rpc("authority", "call_remote", "reliable")
func _command(command: String) -> void:
	var service := _service()
	match command:
		"ENTER":
			var result := NetworkManager.request_enter_region(&"sewer_gate", &"sewer_region")
			if not result.success:
				_fail(result.message)
				return
		"CROSS":
			var road := GameSession.get_local_player_world().region_id
			var passage := ExpeditionRoute.forward_passage(road)
			var destination := ExpeditionRoute.destination(road, passage)
			if not NetworkManager.request_enter_region(passage, destination).success:
				_fail("passage request failed from " + road)
				return
			if destination == ExpeditionRoute.SEWER and await _wait_until(func() -> bool: return SceneRouter.current_world_id() == SEWER and NetworkManager.is_local_world_ready() and _local_actor() != null, 15.0):
				_confirm.rpc_id(1, "ENTER", {})
		"SYNCED":
			if await _wait_until(func() -> bool: return service.can_request() and service.mirrored_slot(1) != null and _local_actor() != null \
					and _perks().mirror != null and _perks().is_synchronised(), 10.0):
				_confirm.rpc_id(1, command, {"connection": service.client_connection})
		"POTION":
			var state := GameSession.player
			if not await _wait_until(func() -> bool: return state.mana == 25 and state.inventory.count(&"mana_potion") == 1, 2.0):
				_fail("B did not receive the crafted potion")
				return
			state.hotbar.assign(5, &"mana_potion")
			_local_actor().input.skill_requested.emit(5)
			if await _wait_until(func() -> bool: return state.mana == 65 and state.inventory.count(&"mana_potion") == 0, 2.0):
				_confirm.rpc_id(1, command, {})
		"REGEN":
			if await _wait_until(func() -> bool: return GameSession.player.mana >= 24, 3.0):
				_confirm.rpc_id(1, command, {"mana": GameSession.player.mana, "revision": GameSession.player.item_state_revision})
		"HEAL":
			if not await _wait_until(func() -> bool: return _local_actor().health.current_health == 40, 2.0):
				_fail("the client did not receive its reduced HP")
				return
			GameSession.player.hotbar.assign(7, &"skill_heal")
			_local_actor().input.skill_requested.emit(7)
			if await _wait_until(func() -> bool: return GameSession.player.mana == 20 and GameSession.player.skills.is_cooling_down(&"skill_heal") \
					and _local_actor().health.current_health == 75, 3.0):
				_confirm.rpc_id(1, command, {})
		"BOW":
			var archer := _local_actor()
			if not await _wait_until(func() -> bool: return archer.network.displayed_weapon_id == &"wooden_bow" \
					and GameSession.player.inventory.count(&"arrow") == 2, 3.0):
				_fail("B did not receive its bow and arrows")
				return
			var perks := _perks()
			if not await _wait_until(func() -> bool: return perks.can_request() and perks.mirror.available_points > 0, 3.0) \
					or perks.request_rank_up(&"perk_bow_aim") <= 0:
				_fail("could not request precision aim")
				return
			if not await _wait_until(func() -> bool: return archer.player_state().perk_effects.bow_aim, 3.0):
				_fail("missing local aim effect")
				return
			var cursor := archer.global_position + Vector2(-140, -90) + Vector2.DOWN * archer.movement.depth * sin(GroundSpace.PITCH)
			NetworkManager.submit_player_attack(archer.peer_id, 1, archer.bow_cursor_target(cursor))
			if await _wait_until(func() -> bool:
				for child in archer.get_parent().get_children():
					if child is PlayerArrow and child.context == null and child.flight.x < 0 and child.flight.y < 0 and child.trajectory.z < 0 \
							and GameSession.player.inventory.count(&"arrow") == 1:
						return true
				return false, 3.0):
				_confirm.rpc_id(1, command, {})
		"FIREBALL":
			GameSession.player.hotbar.assign(4, &"skill_fireball")
			_local_actor().input.skill_requested.emit(4)
			if await _wait_until(func() -> bool: return GameSession.player.mana == 45 and GameSession.player.skills.is_cooling_down(&"skill_fireball") \
					and get_tree().get_nodes_in_group(&"fireballs").size() == 1, 3.0):
				var shot := get_tree().get_first_node_in_group(&"fireballs") as Fireball
				_confirm.rpc_id(1, command, {"depth": shot._depth})
		"USE":
			var actor := _local_actor()
			var before := _result_count
			var layout := actor.player_state().hotbar
			layout.assign(8, SPRINT)
			layout.assign(6, &"water_drop")
			layout.client_preferences(GameSession.get_local_player_id(), GameSession.session_id, true)
			layout.reset()
			layout.client_preferences(GameSession.get_local_player_id(), GameSession.session_id, false)
			if not _check(layout.key_for(SPRINT) == 8 and layout.key_for(&"water_drop") == 6, "client shortcuts survive reloading local preferences"):
				return
			var drink := InputEventKey.new()
			drink.physical_keycode = KEY_6
			drink.pressed = true
			if not _check(GameSession.player.inventory.count(&"water_drop") == 1, "client starts with a drink"):
				return
			actor.input._unhandled_input(drink)
			if not await _wait_until(func() -> bool: return GameSession.player.inventory.count(&"water_drop") == 0, 3.0):
				_fail("client did not receive its new inventory count")
				return
			# A held key repeats; the input layer must not turn that into requests.
			var echo := InputEventKey.new()
			echo.physical_keycode = KEY_8
			echo.pressed = true
			actor.input._unhandled_input(echo)
			echo.echo = true
			for repeat in 5:
				actor.input._unhandled_input(echo)
			if not await _wait_until(func() -> bool: return _result_count > before and GameSession.player.skills.remaining(SPRINT) > 0.0, 5.0):
				_fail("no sprint result arrived")
				return
			await get_tree().create_timer(0.3).timeout
			# The HUD view of a client is built from the host's owner state.
			var bar := SkillSlotBar.new()
			add_child(bar)
			bar.bind(actor)
			bar.refresh()
			if not _check(bar.slot_state(6) == SkillSlotBar.STATE_DEPLETED, "empty shortcut remains visible on the client"):
				return
			var hud := {"state8": String(bar.slot_state(8)), "state2": String(bar.slot_state(2)), "seconds8": bar.slot_seconds(8)}
			bar.queue_free()
			_confirm.rpc_id(1, command, {
				"code": _results[_result_count], "results": _result_count - before,
				"cooldown": GameSession.player.skills.remaining(SPRINT),
				"effect": GameSession.player.effects.active_effects.has(_effect_key()),
				"hud": hud,
			})
		"REPLAY":
			var before := _result_count
			var sequence := service.request_use(2)
			var command_sent := service.last_command
			if sequence <= 0 or command_sent == null:
				_fail("the locked request was not sent")
				return
			await _wait_until(func() -> bool: return _result_count > before, 5.0)
			NetworkManager.submit_player_skill(command_sent)
			var reused := PlayerSkillCommand.from_payload(command_sent.to_payload())
			reused.slot = 1
			NetworkManager.submit_player_skill(reused)
			await get_tree().create_timer(0.6).timeout
			_confirm.rpc_id(1, command, {"code": _results[before + 1], "results": _result_count - before})
		"EFFECT_END":
			if await _wait_until(func() -> bool: return not GameSession.player.effects.active_effects.has(_effect_key()) \
					and GameSession.player.skills.remaining(SPRINT) > 0.0, 7.0):
				_confirm.rpc_id(1, command, {})
		"PERK":
			# P9: the remote player invests through the constellation window.
			var perks := _perks()
			var window := ConstellationWindow.new()
			add_child(window)
			await get_tree().process_frame
			var outcome := [""]
			window.purchase_finished.connect(func(code: StringName) -> void: outcome[0] = String(code))
			if not window.open():
				_fail("the constellation window did not open on the client")
				return
			window.open_confirmation()
			if not window.is_confirming():
				_fail("the client could not ask to invest: %s" % window.reason())
				return
			window.confirm_purchase()
			var waiting := window.is_pending()
			if not await _wait_until(func() -> bool: return not outcome[0].is_empty() and perks.mirror.ranks.has(&"perk_first_breath") \
					and perks.is_synchronised(), 6.0):
				_fail("the perk purchase did not resolve: %s" % outcome[0])
				return
			var balance := window.view.points_label.text
			window.close()
			window.queue_free()
			_confirm.rpc_id(1, command, {"code": outcome[0], "available": perks.mirror.available_points, "pending": waiting,
				"balance": balance, "regen": GameSession.player.stats.value(&"stamina_regen")})
		"MANA_PERKS":
			var perks := _perks()
			for perk_id in [&"perk_mana_pool", &"perk_mana_flow"]:
				if not await _wait_until(func() -> bool: return perks.can_request() and perks.mirror.available_points > 0, 3.0) \
						or perks.request_rank_up(perk_id) <= 0:
					_fail("could not request %s" % perk_id)
					return
				if not await _wait_until(func() -> bool: return perks.mirror.ranks.has(perk_id) and perks.is_synchronised(), 3.0):
					_fail("missing mana perk mirror: %s" % perk_id)
					return
			if _check(GameSession.player.max_mana == 120 and GameSession.player.stats.value(&"mana_regen") == 5, "client reads both mana bonuses"):
				_confirm.rpc_id(1, command, {})
		"REPORT":
			_confirm.rpc_id(1, command, {"presented": _presented.duplicate(true),
				"perk_ranks": _perks().mirror.ranks.keys().map(func(id: StringName) -> String: return String(id)) if _perks().mirror != null else []})

func _effect_key() -> StringName:
	return StringName("%s/%s" % [SkillCooldownSaveCodec.effect_source(SPRINT), &"effect_skill_sprint"])

@rpc("any_peer", "call_remote", "reliable")
func _confirm(command: String, data: Dictionary) -> void:
	if role != "host":
		return
	var sender := multiplayer.get_remote_sender_id()
	if NetworkManager.has_peer(sender):
		_confirmations["%s:%d" % [command, sender]] = data

func _confirmed(command: String, peer_id: int) -> bool:
	return _confirmations.has("%s:%d" % [command, peer_id])

func _confirmation(command: String, peer_id: int) -> Dictionary:
	return _confirmations.get("%s:%d" % [command, peer_id], {})

func _send_command(peer_id: int, command: String) -> void:
	if command == "ENTER":
		var actor := NetworkManager.authoritative_actor(peer_id)
		if actor != null:
			actor.position = Vector2(865, 510)
			actor.velocity = Vector2.ZERO
	_command.rpc_id(peer_id, command)
	if command == "ENTER":
		for road in ExpeditionRoute.ROADS:
			if not await _wait_until(func() -> bool:
				return GameSession.get_peer_world(peer_id).region_id == road and NetworkManager.is_peer_world_ready(peer_id), 10.0):
				_fail("client failed to reach " + road)
				return
			var traveler := NetworkManager.authoritative_actor(peer_id)
			var passage := ExpeditionRoute.forward_passage(road)
			traveler.global_position = (traveler.get_parent().get_node(NodePath(passage)) as InteractionTarget).global_position
			_command.rpc_id(peer_id, "CROSS")

# Shared -------------------------------------------------------------------------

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

func _local_actor() -> PlayerActor:
	var root := world_layer.get_child(0) if world_layer.get_child_count() > 0 else null
	var manager := root.get_node_or_null("PlayerSpawnManager") as PlayerSpawnManager if root != null else null
	return manager.get_actor(NetworkManager.local_peer_id()) if manager != null else null

func _on_world_assignment(assignment: PlayerWorldAssignment) -> void:
	if not SceneRouter.apply_world_assignment(assignment):
		_fail("cannot apply world assignment: %s" % assignment.world_id)

func _check(value: bool, label: String) -> bool:
	if not value:
		_fail(label)
	return value

func _finish_success() -> void:
	if _finished:
		return
	_finished = true
	for peer_id in NetworkManager.players:
		if peer_id != 1 and NetworkManager.can_send_to_peer(peer_id):
			_finish_remote.rpc_id(peer_id)
	print("SKILL PROBE PASS players=%d" % expected_players)
	SceneRouter.quit_after_world_cleanup()

@rpc("authority", "call_remote", "reliable")
func _finish_remote() -> void:
	if _finished:
		return
	_finished = true
	print("SKILL PROBE PASS client=%d" % index)
	SceneRouter.quit_after_world_cleanup(350)

func _fail(message: String) -> void:
	if _finished:
		return
	_finished = true
	push_error("SKILL PROBE FAIL: %s" % message)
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
