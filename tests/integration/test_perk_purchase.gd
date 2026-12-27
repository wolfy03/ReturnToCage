extends RefCounted
## P6: the host confirms perk purchases in the Settlement. Offline cases use a
## real actor; the party case runs a real local host with the authoritative
## world runtime, A in the Settlement and B on an expedition.

const PLAYER_SCENE := preload("res://gameplay/actors/player/player.tscn")
const PLAYER_ONE: StringName = &"player_11111111111111111111111111111111"
const PLAYER_TWO: StringName = &"player_22222222222222222222222222222222"
const A := &"perk_first_breath"
const C := &"perk_plumage"
const E := &"perk_guard"

var _announced: Array = []

func run(t: Node) -> void:
	var was_processing := GameSession.is_processing()
	GameSession.set_process(false)
	var on_changed := func(player_id: StringName, revision: int) -> void: _announced.append([player_id, revision])
	GameSession.perk_state_changed.connect(on_changed)
	NetworkManager.leave_game()
	GameSession.start_new_game()
	var layer := Node2D.new()
	t.add_child(layer)
	var actor := await _spawn(t, layer)
	if OS.is_debug_build():
		GameSession.debug_adjust_perk_points(-2)
		t.assert_equal(GameSession.perks().points(_personal()).available, 0, "debug cannot make points negative")
		GameSession.debug_adjust_perk_points(2)
		t.assert_true(_buy(actor.peer_id, A).success and _buy(actor.peer_id, &"perk_mana_pool").success, "debug point buys a rank")
		GameSession.debug_adjust_perk_points(-1)
		t.assert_equal(GameSession.perks().points(_personal()).available, 0, "spent points protected")
		var path := "user://debug_perks_%d.json" % Time.get_ticks_usec()
		t.assert_true(SaveManager.save_game(path) and SaveManager.load_game(path), "debug spending leaves a valid save")
		t.assert_equal(_personal().perks.ranks(), {A: 1}, "only earned ranks persist")
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
		actor.queue_free()
		await t.get_tree().process_frame
		GameSession.start_new_game()
		actor = await _spawn(t, layer)
	_test_mana_perks(t, actor)
	actor.queue_free()
	await t.get_tree().process_frame
	GameSession.start_new_game()
	actor = await _spawn(t, layer)
	_test_offline(t, actor)
	actor = await _test_reentry(t, layer, actor)
	_test_refusals(t, actor)
	layer.queue_free()
	await t.get_tree().process_frame
	await _test_party(t)
	GameSession.perk_state_changed.disconnect(on_changed)
	GameSession.set_process(was_processing)
	NetworkManager.leave_game()
	GameSession.start_new_game()

func _spawn(t: Node, layer: Node) -> PlayerActor:
	var actor := PLAYER_SCENE.instantiate() as PlayerActor
	actor.setup_player(GameSession.get_local_peer_id())
	layer.add_child(actor)
	await t.get_tree().process_frame
	actor.set_physics_process(false)
	return actor

func _personal(player_id: StringName = &"") -> PersonalProgressionState:
	return GameSession.progression.ensure_personal_progression(player_id if not player_id.is_empty() else GameSession.get_local_player_id())

func _grant(player_id: StringName, ids: Array[StringName]) -> void:
	var personal := _personal(player_id)
	if personal.achievements == null:
		personal.achievements = AchievementState.new(personal.player_id)
	for id in ids:
		personal.achievements.unlock(id, 1_800_000_000, false, AchievementState.Cause.LIVE_EVENT)
	GameSession.achievement_state_changed.emit(personal.player_id, personal.achievements.revision)

func _buy(peer_id: int, perk_id: StringName) -> CommandResult:
	var personal := _personal(GameSession.get_player_id(peer_id))
	return GameSession.rank_up_perk_command(peer_id, perk_id, personal.perks.rank(perk_id), personal.perks.revision, GameSession.session_id)

func _test_mana_perks(t: Node, actor: PlayerActor) -> void:
	var peer := actor.peer_id
	var state := actor.player_state()
	var pool := &"perk_mana_pool"
	var flow := &"perk_mana_flow"
	t.assert_equal(_buy(peer, pool).code, GameSession.PERK_PREREQUISITE, "capacity needs First Breath")
	t.assert_equal(_buy(peer, flow).code, GameSession.PERK_PREREQUISITE, "recovery needs First Breath")
	t.assert_true(_buy(peer, A).success and _buy(peer, pool).code == GameSession.PERK_NO_POINTS, "no free ranks")
	_grant(GameSession.get_local_player_id(), [&"first_collection", &"first_hunt", &"first_craft", &"safe_return"])
	for rank in [1, 2]:
		t.assert_true(_buy(peer, pool).success, "buy capacity rank %d" % rank)
		t.assert_equal([state.mana, state.max_mana], [100.0, 100.0 + 20.0 * rank], "capacity does not refill mana")
		t.assert_true(_buy(peer, flow).success, "buy regen rank %d" % rank)
		GameSession._process(1.0)
		t.assert_equal(state.mana, 104.0 + rank, "the purchased rate applies immediately")
		state.stats.set_base(&"mana", 100.0)
	t.assert_equal(GameSession.perks().points(_personal()).available, 0, "five ranks cost five points")
	t.assert_true(_buy(peer, pool).code == GameSession.PERK_MAX_RANK and _buy(peer, flow).code == GameSession.PERK_MAX_RANK,
		"both mana perks cap at two ranks")
	GameSession._process(5.0)
	t.assert_equal(state.mana, 130.0, "natural recovery exceeds the original cap")
	state.inventory.add_item(&"mana_potion", 1)
	t.assert_true(actor.consume_item(&"mana_potion") and state.mana == 140, "potions respect the perk maximum")
	t.assert_true(GameSession.try_use_skill(actor, 3).success and state.mana == 120, "a spell spends from the raised pool")
	var path := "user://mana_perks_%d_%d.json" % [Time.get_ticks_usec(), randi()]
	t.assert_true(SaveManager.save_game(path) and SaveManager.load_game(path), "a mana build survives saving and loading")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	state = GameSession.player
	GameSession.apply_perks(GameSession.get_local_player_id())
	t.assert_equal([state.mana, state.max_mana, state.stats.value(&"mana_regen")], [120.0, 140.0, 6.0],
		"load retains MP above 100 and applies each bonus only once")

func _test_offline(t: Node, actor: PlayerActor) -> void:
	var peer := actor.peer_id
	var player_id := GameSession.get_local_player_id()
	_grant(player_id, [&"first_collection", &"safe_return"])
	_announced.clear()
	var quote := GameSession.quote_perk(player_id, A)
	t.assert_equal([quote.code, quote.available_points], [PerkQuote.Code.OK, 3], "the quote offers A with 3 points")
	var bought := _buy(peer, A)
	t.assert_equal([bought.success, bought.code], [true, GameSession.PERK_OK], "A is bought in the Settlement")
	t.assert_equal(_announced, [[player_id, _personal().perks.revision]], "one announcement with the new revision")
	# Double click: the second request still carries the old rank and revision.
	var personal := _personal()
	var first := GameSession.rank_up_perk_command(peer, C, 0, personal.perks.revision, GameSession.session_id)
	var second := GameSession.rank_up_perk_command(peer, C, 0, personal.perks.revision - 1, GameSession.session_id)
	t.assert_equal([first.success, second.code, personal.perks.rank(C)], [true, GameSession.PERK_STALE, 1], "a double click buys C once")
	t.assert_equal(GameSession.try_use_skill(actor, 2).code, SkillUseResult.Code.LOCKED, "guard is still locked")
	t.assert_true(_buy(peer, E).success, "E is bought")
	actor.combat.combat_runtime.apply_values(100.0, 100.0)
	t.assert_true(GameSession.try_use_skill(actor, 2).success, "the same actor uses slot 2 right after E")
	t.assert_equal(_announced.size(), 3, "three purchases, three announcements")
	var failed := _buy(peer, &"perk_wingbeat")
	t.assert_equal([failed.success, failed.code], [false, GameSession.PERK_NO_POINTS], "no point left")
	t.assert_equal(_announced.size(), 3, "a refusal announces nothing")
	_grant(player_id, [&"first_hunt"])
	t.assert_true(_buy(peer, &"perk_wingbeat").success, "after a new achievement the retry with the current revision buys B")
	t.assert_equal(_personal().perks.ranks(), {A: 1, C: 1, E: 1, &"perk_wingbeat": 1}, "every rank was bought once")
	var old_session := GameSession.rank_up_perk_command(peer, &"perk_wingbeat", 1, _personal().perks.revision, "an-old-session")
	t.assert_equal(old_session.code, GameSession.PERK_STALE, "a callback from an earlier session buys nothing")

func _test_reentry(t: Node, layer: Node, old_actor: PlayerActor) -> PlayerActor:
	old_actor.queue_free()
	await t.get_tree().process_frame
	GameSession.start_new_game()
	var actor := await _spawn(t, layer)
	var peer := actor.peer_id
	var player_id := GameSession.get_local_player_id()
	_grant(player_id, [&"first_collection", &"safe_return", &"first_hunt"])
	var inner: Array = []
	var listener := func(_stat: StringName, _value: float) -> void:
		inner.append([_buy(peer, C).code, SaveManager.can_save().success])
	GameSession.player.stats.stat_changed.connect(listener)
	var result := _buy(peer, A)
	GameSession.player.stats.stat_changed.disconnect(listener)
	t.assert_true(result.success and not inner.is_empty(), "the outer purchase succeeds while listeners run")
	for entry in inner:
		t.assert_equal(entry, [GameSession.PERK_BUSY, false], "a listener can neither buy again nor save mid-commit")
	t.assert_equal(_personal().perks.ranks(), {A: 1}, "re-entry bought nothing extra")
	t.assert_true(SaveManager.can_save().success, "saving is possible again afterwards")
	return actor

func _test_refusals(t: Node, actor: PlayerActor) -> void:
	var peer := actor.peer_id
	var before := _personal().perks.ranks()
	actor.hurt.begin_hurt()
	t.assert_equal(_buy(peer, C).code, GameSession.PERK_HURT, "a staggered player cannot buy")
	actor.hurt.reset()
	actor.return_channel = 0.5
	t.assert_equal(_buy(peer, C).code, GameSession.PERK_BUSY, "a returning player cannot buy")
	actor.return_channel = 0.0
	t.assert_true(GameSession.request_adventure_from_exit(&"sewer_gate", &"sewer_region") != null, "the player leaves on an expedition")
	t.assert_equal(_buy(peer, C).code, GameSession.PERK_EXPEDITION, "no investing on an expedition")
	t.assert_equal(GameSession.quote_perk(GameSession.get_local_player_id(), C).code, PerkQuote.Code.OK, "but the map can still be read")
	var life := GameSession.get_player_life_id(peer)
	t.assert_true(GameSession.handle_player_death(peer, actor.global_position, life).success, "the player dies")
	t.assert_equal(_buy(peer, C).code, GameSession.PERK_DEAD, "a dead player cannot buy")
	t.assert_equal(_personal().perks.ranks(), before, "no refusal changed a rank")
	NetworkManager.state = NetworkManager.ConnectionState.CONNECTED
	t.assert_equal(_buy(peer, C).code, GameSession.PERK_NO_AUTHORITY, "a client cannot confirm a purchase")
	NetworkManager.state = NetworkManager.ConnectionState.OFFLINE

func _test_party(t: Node) -> void:
	var port := 31000 + randi_range(0, 1000)
	t.assert_equal(NetworkManager.host_game(port, 2), OK, "a local host")
	t.assert_true(GameSession.start_new_game(), "a party session")
	NetworkManager.players[42] = NetworkPlayerInfo.new(42, PLAYER_TWO, "B", false)
	NetworkManager.peer_to_player[42] = PLAYER_TWO
	NetworkManager.player_to_peer[PLAYER_TWO] = 42
	GameSession.attach_player(42, PLAYER_TWO)
	var worlds := ServerWorldRoot.new()
	t.add_child(worlds)
	await t.get_tree().process_frame
	await t.get_tree().process_frame
	t.assert_true(GameSession.begin_player_adventure(42, &"sewer_gate", &"sewer_region").success, "B goes on an expedition")
	await t.get_tree().process_frame
	await t.get_tree().process_frame
	var host_id := GameSession.get_local_player_id()
	_grant(host_id, [&"first_collection"])
	_grant(PLAYER_TWO, [&"first_collection"])
	var host_world := GameSession.get_peer_world(1)
	NetworkManager.world_ready_peers[1] = PeerWorldReadyState.new(host_world.world_id, host_world.revision)
	var b_world := GameSession.get_peer_world(42)
	NetworkManager.world_ready_peers[42] = PeerWorldReadyState.new(b_world.world_id, b_world.revision)
	var host_result := _buy(1, A)
	var b_result := _buy(42, A)
	NetworkManager.world_ready_peers.erase(1)
	NetworkManager.world_ready_peers.erase(42)
	t.assert_equal([host_result.success, host_result.code], [true, GameSession.PERK_OK], "A in the Settlement invests while B is away")
	t.assert_equal([b_result.success, b_result.code], [false, GameSession.PERK_EXPEDITION], "B on the expedition only reads")
	t.assert_equal([_personal(host_id).perks.rank(A), _personal(PLAYER_TWO).perks.rank(A)], [1, 0], "the ranks stay per player")
	t.assert_equal(GameSession.quote_perk(PLAYER_TWO, A).code, PerkQuote.Code.OK, "B can still read its own quote")
	worlds.queue_free()
	await t.get_tree().process_frame
