extends RefCounted

## S2: per-player skill cooldowns follow the session ownership of PlayerState and
## advance only under GameSession's effect gate. Every step uses a fixed delta;
## GameSession's own frame processing is held off so awaited frames add no time.

const PLAYER_ONE: StringName = &"player_11111111111111111111111111111111"
const PLAYER_TWO: StringName = &"player_22222222222222222222222222222222"

var _finished: Array = []
var _sprint: SkillDefinition
var _guard: SkillDefinition

func run(t: Node) -> void:
	_sprint = ContentRegistry.get_skill_by_slot(1)
	_guard = ContentRegistry.get_skill_by_slot(2)
	t.assert_true(_sprint != null and _guard != null, "cooldown test resolves both shipped skills")
	if _sprint == null or _guard == null:
		return
	var shipped := [_sprint.cooldown_seconds, _guard.cooldown_seconds, _guard.granted_by_default]
	var was_processing := GameSession.is_processing()
	GameSession.set_process(false)
	_test_mana_regen(t)
	_test_multiplayer_players(t)
	await _test_offline_lifecycle(t)
	_test_new_session(t)
	GameSession.set_process(was_processing)
	t.assert_equal([_sprint.cooldown_seconds, _guard.cooldown_seconds, _guard.granted_by_default], shipped,
		"cooldown runtime never writes the shared skill resources")

func _test_mana_regen(t: Node) -> void:
	NetworkManager.leave_game()
	GameSession.start_new_game()
	var state := GameSession.player
	GameSession._process(1.0)
	t.assert_true(not state.stats.base_values.has(&"mana"), "a full legacy character needs no mana record")
	state.stats.set_base(&"mana", 0)
	var revision := state.item_state_revision
	for frame in 60:
		GameSession._process(1.0 / 60.0)
	t.assert_true(state.mana == 4 and state.mana < state.stats.value(&"stamina_regen"), "60 frames restore 4 MP, slower than stamina")
	GameSession._process(1.0)
	t.assert_equal(state.mana, 8.0, "one long frame restores the same amount")
	t.assert_equal(state.item_state_revision, revision, "passive regeneration leaves inventory gestures valid")
	state.stats.set_base(&"max_mana", 12.5)
	GameSession._process(10.0)
	t.assert_equal(state.mana, 12.5, "a large step caps at a custom maximum")
	state.stats.set_base(&"mana", 3)
	GameSession._process(0.125)
	t.assert_equal(state.mana, 3.0, "time at maximum cannot fund the next spell")
	GameSession._process(0.125)
	t.assert_equal(state.mana, 4.0, "partial frames carry into the next point")
	for delta in [-1.0, 0.0, NAN, INF]:
		t.assert_true(not state.regenerate_mana(delta) and state.mana == 4, "invalid time cannot change mana")

func _watch(state: PlayerState, label: String) -> Callable:
	var listener := func(skill_id: StringName) -> void: _finished.append([label, skill_id])
	state.skills.cooldown_finished.connect(listener)
	return listener

func _test_multiplayer_players(t: Node) -> void:
	NetworkManager.leave_game()
	GameSession.start_new_game()
	NetworkManager.state = NetworkManager.ConnectionState.HOSTING
	NetworkManager._session_entered = true
	NetworkManager._accepting_handshakes = true
	NetworkManager._set_identity(1, PLAYER_ONE)
	NetworkManager.players[1] = NetworkPlayerInfo.new(1, PLAYER_ONE, "Host", true)
	t.assert_true(GameSession.start_new_game(), "host creates the authoritative session")
	var host_id := GameSession.get_local_peer_id()
	var a := GameSession.get_player(host_id)
	NetworkManager._set_identity(42, PLAYER_TWO)
	var b := GameSession.attach_player(42, PLAYER_TWO)
	GameSession.arm_player_life(42)
	_finished.clear()
	var watch_a := _watch(a, "A")
	var watch_b := _watch(b, "B")

	t.assert_true(a.skills.start(_sprint.id, _sprint.cooldown_seconds), "A starts sprint")
	GameSession._process(4.0)
	t.assert_equal([a.skills.remaining(_sprint.id), b.skills.remaining(_sprint.id)], [8.0, 0.0], "A's 12 s become 8 s while B stays at 0")
	t.assert_true(a.skills.start(_guard.id, _guard.cooldown_seconds), "A's other skill starts on its own")
	GameSession._process(1.0)
	t.assert_equal([a.skills.remaining(_sprint.id), a.skills.remaining(_guard.id)], [7.0, 17.0], "A's two cooldowns advance independently")
	t.assert_true(not _guard.granted_by_default, "the test leaves guard's access rule untouched")

	t.assert_true(b.skills.start(_sprint.id, _sprint.cooldown_seconds), "B starts sprint")
	GameSession._process(4.0)
	t.assert_equal([b.skills.remaining(_sprint.id), a.skills.remaining(_sprint.id)], [8.0, 3.0], "B advances by the same delta as A")
	var context := GameSession.request_adventure_from_exit(&"sewer_gate", &"sewer_region")
	t.assert_true(context != null and GameSession.begin_player_adventure(42, &"sewer_gate", &"sewer_region").success,
		"both players change world")
	t.assert_equal(b.skills.remaining(_sprint.id), 8.0, "a world change keeps the remaining time")

	b.stats.set_base(&"mana", 10)
	GameSession.detach_player(42)
	t.assert_true(GameSession.get_player_state_by_player_id(PLAYER_TWO) == b, "detached B keeps its PlayerState")
	GameSession._process(5.0)
	t.assert_equal(b.skills.remaining(_sprint.id), 8.0, "time does not pass while B is disconnected")
	t.assert_equal(b.mana, 10.0, "detached players do not regenerate mana")
	t.assert_equal(_finished, [["A", _sprint.id]], "connected A still expires during B's absence")
	NetworkManager._set_identity(84, PLAYER_TWO)
	var reattached := GameSession.attach_player(84, PLAYER_TWO)
	t.assert_true(reattached == b and reattached.skills.remaining(_sprint.id) == 8.0, "B reconnects on a new peer with 8 s left")
	GameSession._process(1.0)
	t.assert_equal(b.skills.remaining(_sprint.id), 7.0, "B resumes from the same value")

	t.assert_equal(b.mana, 14.0, "reconnected player resumes recovery in the expedition")
	var life := GameSession.get_player_life_id(84)
	t.assert_true(GameSession.handle_player_death(84, Vector2(320, 420), life).success, "B dies on its own")
	var guard_before := a.skills.remaining(_guard.id)
	GameSession._process(2.0)
	t.assert_equal(b.skills.remaining(_sprint.id), 7.0, "a dead player's cooldown is frozen")
	t.assert_equal(a.skills.remaining(_guard.id), guard_before - 2.0, "the living player keeps running")
	GameSession.complete_respawn(84)
	GameSession._process(1.0)
	t.assert_equal(b.skills.remaining(_sprint.id), 7.0, "respawn wait does not run the cooldown")
	t.assert_equal(b.mana, 14.0, "death and respawn wait freeze recovery")
	GameSession.arm_player_life(84)
	GameSession._process(1.0)
	t.assert_equal(b.skills.remaining(_sprint.id), 6.0, "the new life resumes the cooldown")

	b.effects.paused = true
	GameSession._process(3.0)
	t.assert_equal(b.skills.remaining(_sprint.id), 6.0, "paused effects also hold the cooldown")
	t.assert_equal(b.mana, 18.0, "only the live unpaused second restored mana")
	b.effects.paused = false

	NetworkManager.state = NetworkManager.ConnectionState.CONNECTED
	t.assert_true(not NetworkManager.is_authoritative_simulation(), "the test now models a non-authoritative mirror")
	var finished_before := _finished.size()
	GameSession._process(100.0)
	b.skills.tick(100.0)
	t.assert_true(not b.regenerate_mana(100.0) and b.mana == 18, "a client cannot generate its own mana")
	t.assert_equal(b.skills.remaining(_sprint.id), 6.0, "a mirror never runs its own cooldown")
	t.assert_true(not b.skills.start(_guard.id, _guard.cooldown_seconds), "a mirror cannot start a cooldown")
	t.assert_equal(_finished.size(), finished_before, "a mirror never announces expiry")
	NetworkManager.state = NetworkManager.ConnectionState.HOSTING

	GameSession._process(100.0)
	GameSession._process(1.0)
	t.assert_equal(_finished, [["A", _sprint.id], ["A", _guard.id], ["B", _sprint.id]], "a large delta expires each cooldown once")
	a.skills.cooldown_finished.disconnect(watch_a)
	b.skills.cooldown_finished.disconnect(watch_b)
	NetworkManager.leave_game()
	GameSession.start_new_game()

func _test_offline_lifecycle(t: Node) -> void:
	GameSession.start_new_game()
	var peer_id := GameSession.get_local_peer_id()
	var a := GameSession.player
	a.skills.start(_sprint.id, _sprint.cooldown_seconds)
	GameSession._process(4.0)
	t.assert_equal(a.skills.remaining(_sprint.id), 8.0, "offline sprint runs in the settlement")

	t.assert_true(GameSession.set_phase(GameSession.Phase.MENU), "settlement returns to menu")
	GameSession._process(3.0)
	t.assert_equal(a.skills.remaining(_sprint.id), 8.0, "menu phase holds the cooldown")
	t.assert_true(GameSession.set_phase(GameSession.Phase.SETTLEMENT), "menu returns to the settlement")

	var layer := Node.new()
	t.add_child(layer)
	SceneRouter.register_world_layer(layer)
	SceneRouter.go_to_settlement()
	await t.get_tree().process_frame
	var first_actor := layer.get_child(0).get_node("Player") as PlayerActor
	SceneRouter.go_to_settlement()
	await t.get_tree().process_frame
	var second_actor := layer.get_child(layer.get_child_count() - 1).get_node("Player") as PlayerActor
	t.assert_true(first_actor != second_actor, "the settlement actor was replaced")
	t.assert_true(GameSession.player == a and a.skills.remaining(_sprint.id) == 8.0, "actor replacement keeps the cooldown")
	SceneRouter.register_world_layer(null)
	layer.queue_free()
	await t.get_tree().process_frame

	var life := GameSession.arm_player_life(peer_id)
	t.assert_true(GameSession.request_adventure_from_exit(&"sewer_gate", &"sewer_region") != null, "offline player enters an expedition")
	t.assert_equal(a.skills.remaining(_sprint.id), 8.0, "entering an expedition keeps the cooldown")
	t.assert_true(GameSession.handle_player_death(peer_id, Vector2.ZERO, life).success, "offline death resolves")
	GameSession._process(2.0)
	t.assert_equal(a.skills.remaining(_sprint.id), 8.0, "death holds the cooldown")
	GameSession.complete_respawn(peer_id)
	t.assert_true(GameSession.phase == GameSession.Phase.SETTLEMENT and not a.effects.paused
		and GameSession.get_player_life_phase(peer_id) == PlayerRuntimeState.LifePhase.RESPAWNING,
		"offline respawn unpauses effects before the new life is armed")
	GameSession._process(2.0)
	t.assert_equal(a.skills.remaining(_sprint.id), 8.0, "the respawn wait still holds the cooldown")
	GameSession.arm_player_life(peer_id)
	GameSession._process(1.0)
	t.assert_equal(a.skills.remaining(_sprint.id), 7.0, "the armed life resumes from 8 s")

func _test_new_session(t: Node) -> void:
	var previous := GameSession.player
	_finished.clear()
	var watch := _watch(previous, "old")
	previous.skills.reset()
	previous.skills.start(_sprint.id, _sprint.cooldown_seconds)
	t.assert_true(GameSession.start_new_game(), "a new session starts")
	var current := GameSession.player
	t.assert_true(current != previous, "a new session owns a new PlayerState")
	t.assert_equal(current.skills.active_skill_ids(), [] as Array[StringName], "a new session starts without cooldowns")
	GameSession._process(100.0)
	t.assert_equal(previous.skills.remaining(_sprint.id), _sprint.cooldown_seconds, "the retired session's state no longer runs")
	t.assert_equal(_finished, [], "the retired session announces nothing")
	previous.skills.cooldown_finished.disconnect(watch)

	current.skills.start(_sprint.id, _sprint.cooldown_seconds)
	current.reset(GameSession.get_start_definition(), ContentRegistry)
	t.assert_equal(current.skills.remaining(_sprint.id), 0.0, "PlayerState.reset leaves no cooldown")
	GameSession.start_new_game()
