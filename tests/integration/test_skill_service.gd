extends RefCounted
## S4: the host commits a skill activation once. A real player actor is spawned
## and its physics paused, so stamina, cooldowns and effects move only through
## the calls below (fixed deltas, no waiting).

const PLAYER_SCENE := preload("res://gameplay/actors/player/player.tscn")
const Code := SkillUseResult.Code

var _sprint: SkillDefinition
var _guard: SkillDefinition
var _used: Array = []

func run(t: Node) -> void:
	_sprint = ContentRegistry.get_skill_by_slot(1)
	_guard = ContentRegistry.get_skill_by_slot(2)
	t.assert_true(_sprint != null and _guard != null, "S4 resolves both shipped skills")
	if _sprint == null or _guard == null:
		return
	var shipped := [_sprint.granted_by_default, _sprint.stamina_cost, _guard.granted_by_default, _guard.stamina_cost]
	var was_processing := GameSession.is_processing()
	GameSession.set_process(false)
	NetworkManager.leave_game()
	GameSession.start_new_game()
	var on_used := func(peer_id: int, result: SkillUseResult) -> void: _used.append([peer_id, result])
	GameSession.player_skill_used.connect(on_used)
	var layer := Node2D.new()
	t.add_child(layer)
	var actor := await _spawn(t, layer)
	_test_access(t)
	await _test_fireball(t, actor)
	await _test_delayed_fireball(t, layer)
	_test_heal(t, actor)
	_test_sprint_cycle(t, actor)
	_test_refusals(t, actor)
	_test_busy(t, actor)
	_test_reentry(t, actor)
	_test_guard_with_test_access(t, actor)
	_test_air_use(t, actor)
	_test_saved_activation(t, actor)
	await _test_invalid_actors(t, layer, actor)
	GameSession.player_skill_used.disconnect(on_used)
	GameSession.set_skill_access_override_for_tests(Callable())
	layer.queue_free()
	await t.get_tree().process_frame
	GameSession.set_process(was_processing)
	t.assert_equal([_sprint.granted_by_default, _sprint.stamina_cost, _guard.granted_by_default, _guard.stamina_cost], shipped,
		"activation never writes the shared skill resources")
	GameSession.start_new_game()

func _spawn(t: Node, layer: Node) -> PlayerActor:
	var actor := PLAYER_SCENE.instantiate() as PlayerActor
	actor.setup_player(GameSession.get_local_peer_id())
	layer.add_child(actor)
	await t.get_tree().process_frame
	actor.set_physics_process(false)
	return actor

## Puts the player back to a clean, idle, full-stamina state between cases.
func _reset(actor: PlayerActor) -> void:
	var state := actor.player_state()
	state.skills.reset()
	for key in state.effects.active_effects.keys():
		if String(key).begins_with(SkillCooldownSaveCodec.EFFECT_SOURCE_PREFIX):
			state.effects.remove_effect(key)
	actor.combat.combat_runtime.apply_values(100.0, 100.0)
	actor.input_buffer.clear()
	_used.clear()

func _snapshot(actor: PlayerActor) -> Array:
	var state := actor.player_state()
	return [actor.combat.current_stamina(), state.skills.active_skill_ids(), state.effects.to_array(),
		actor.input_buffer.pending_intent(), actor.input_buffer.pending_sequence(), actor.combat_action.current_state()]

func _test_access(t: Node) -> void:
	var player_id := GameSession.get_local_player_id()
	var before := GameSession.export_persistent_state()
	var sprint := GameSession.resolve_skill_access(player_id, _sprint.id)
	t.assert_equal([sprint.valid, sprint.granted, sprint.stamina_cost], [true, true, 20.0], "sprint is granted for 20 stamina")
	var guard := GameSession.resolve_skill_access(player_id, _guard.id)
	t.assert_equal([guard.valid, guard.granted, guard.stamina_cost], [true, false, 25.0], "guard is locked by default and costs 25")
	t.assert_true(not GameSession.resolve_skill_access(player_id, &"berry").valid, "a non-skill ID is not a skill")
	t.assert_true(not GameSession.resolve_skill_access(&"", _sprint.id).valid, "an empty player has no access")
	t.assert_equal(GameSession.export_persistent_state(), before, "resolving access changes nothing")

func _test_fireball(t: Node, actor: PlayerActor) -> void:
	_reset(actor)
	var state := actor.player_state()
	state.stats.set_base(&"mana", 20)
	actor.combat.combat_runtime.apply_values(0.0, 100.0)
	actor.facing = -1
	var wall := StaticBody2D.new()
	var collision := CollisionShape2D.new()
	var rectangle := RectangleShape2D.new()
	rectangle.size = Vector2(2, 100)
	collision.shape = rectangle
	wall.add_child(collision)
	actor.get_parent().add_child(wall)
	wall.global_position = actor.global_position + Vector2(-80, 0)
	await t.get_tree().physics_frame
	var cast := GameSession.try_use_skill(actor, 3)
	t.assert_true(cast.success and cast.mana_cost == 20 and state.mana == 0 and actor.combat.current_stamina() == 0,
		"exact mana and zero stamina can cast Fireball")
	var shot := t.get_tree().get_first_node_in_group(&"fireballs") as Fireball
	if shot != null:
		shot.set_physics_process(false)
		actor.facing = 1
		shot._physics_process(0.5)
		var traveled := actor.global_position.x - shot.global_position.x
		t.assert_true(traveled >= 65 and traveled <= 80 and shot._burst >= 0, "left shot holds its facing and cannot tunnel through a thin wall")
		shot.queue_free()
	else:
		t.assert_true(false, "a successful spell launches a projectile")
	wall.queue_free()
	state.skills.tick(2.0)
	state.inventory.add_item(&"mana_potion", 1)
	t.assert_true(actor.consume_item(&"mana_potion") and state.mana == 40, "a potion replenishes spent mana")
	t.assert_true(GameSession.try_use_skill(actor, 3).success, "cast again when cooldown finishes")
	var next := t.get_tree().get_nodes_in_group(&"fireballs").back() as Fireball
	if next != null:
		next._physics_process(2.0)
		t.assert_true(next.is_queued_for_deletion() and is_equal_approx(next.global_position.x - actor.global_position.x, 560.0),
			"an unobstructed projectile expires at its configured range")
	await t.get_tree().process_frame
	state.stats.set_base(&"mana", 100)
	_reset(actor)

func _test_delayed_fireball(t: Node, layer: Node) -> void:
	var replica := PLAYER_SCENE.instantiate() as PlayerActor
	replica.setup_player(GameSession.get_local_peer_id(), false, true, &"settlement")
	layer.add_child(replica)
	var service := PlayerSkillReplicationService.new()
	layer.add_child(service)
	var event := PlayerSkillPresentation.make(replica.world_id, 1, replica.peer_id, &"skill_fireball", 1)
	event.origin = Vector2(180, 515)
	event.depth = 110.0
	event.facing = -1.0
	replica.movement.depth = 70.0
	service._on_presented_received(PlayerSkillPresentation.from_payload(event.to_payload(), ContentRegistry))
	var shot := t.get_tree().get_first_node_in_group(&"fireballs") as Fireball
	t.assert_true(shot != null and not shot._authoritative and shot._depth == event.depth \
		and shot.global_position == event.origin, "delayed fireball uses launch depth instead of interpolated depth")
	if shot != null:
		shot.queue_free()
	service.queue_free()
	replica.queue_free()
	await t.get_tree().process_frame

func _test_heal(t: Node, actor: PlayerActor) -> void:
	_reset(actor)
	var state := actor.player_state()
	var slot := SkillDefinition.HEAL_SLOT
	state.set_health(actor.health.max_health)
	t.assert_equal(GameSession.try_use_skill(actor, slot).code, Code.HEALTH_FULL, "full health refuses Heal")
	t.assert_true(state.mana == 100 and state.skills.active_skill_ids().is_empty(), "full health costs nothing")
	state.set_health(40)
	state.stats.set_base(&"mana", 24)
	t.assert_equal(GameSession.try_use_skill(actor, slot).code, Code.NO_MANA, "insufficient mana refuses Heal")
	t.assert_true(state.health == 40 and state.mana == 24 and _used.is_empty() and state.skills.active_skill_ids().is_empty(),
		"failed attempts leave resources and timers unchanged")
	state.stats.set_base(&"mana", 50)
	actor.combat.combat_runtime.apply_values(0.0, 100.0)
	var cast := GameSession.try_use_skill(actor, slot)
	t.assert_true(cast.success and cast.mana_cost == 25 and state.mana == 25 and state.health == 75 and actor.health.current_health == 75,
		"Heal restores 35 HP to the caster without requiring stamina")
	t.assert_equal(GameSession.try_use_skill(actor, slot).code, Code.COOLDOWN, "cannot repeat the heal immediately")
	t.assert_true(state.health == 75 and state.mana == 25 and _used.size() == 1, "no second payment or heal")
	state.skills.tick(6.0)
	t.assert_true(GameSession.try_use_skill(actor, slot).success and state.health == actor.health.max_health and state.mana == 0,
		"exact remaining mana casts after six seconds and cannot overheal")
	state.stats.set_base(&"mana", 100)
	_reset(actor)

func _test_sprint_cycle(t: Node, actor: PlayerActor) -> void:
	_reset(actor)
	var state := actor.player_state()
	state.stats.set_base(&"move_speed", 190.0)
	state.stats.set_base(&"max_stamina", 100.0)
	t.assert_equal([actor.combat.current_stamina(), state.stats.value(&"move_speed")], [100.0, 190.0], "the fixture starts at 100 stamina and 190 speed")
	var result := GameSession.try_use_skill(actor, 1)
	t.assert_equal([result.success, result.code, result.slot, result.skill_id, result.stamina_cost], [true, Code.OK, 1, _sprint.id, 20.0],
		"slot 1 uses sprint and reports the paid cost")
	t.assert_equal([actor.combat.current_stamina(), state.stats.value(&"move_speed")], [80.0, 235.0], "sprint pays 20 and adds 45 speed at once")
	t.assert_equal(actor.movement.speed, 235.0, "movement reads the boosted speed")
	t.assert_equal(state.skills.remaining(_sprint.id), 12.0, "sprint starts its 12 s cooldown")
	t.assert_true(state.effects.active_effects.has(_effect_key(_sprint)), "the effect uses the skill source")
	t.assert_equal(_used.size(), 1, "one execution event follows the success")
	t.assert_true(_used.size() == 1 and _used[0][0] == actor.peer_id and _used[0][1] == result, "the event carries the peer and the result")
	var again := GameSession.try_use_skill(actor, 1)
	t.assert_equal([again.code, actor.combat.current_stamina(), _used.size()], [Code.COOLDOWN, 80.0, 1], "a second use is refused while cooling down")
	GameSession._process(4.0)
	t.assert_equal([state.stats.value(&"move_speed"), state.skills.remaining(_sprint.id)], [190.0, 8.0], "after 4 s speed returns to 190 and 8 s remain")
	t.assert_true(not state.effects.active_effects.has(_effect_key(_sprint)), "the effect has ended")
	t.assert_equal(actor.combat.current_stamina(), 80.0, "session time does not regenerate stamina")
	actor.combat.physics_tick(1.0)
	t.assert_equal(actor.combat.current_stamina(), 80.0 + state.stats.value(&"stamina_regen"), "the physics tick regenerates stamina separately")
	actor.combat.combat_runtime.apply_values(80.0, 100.0)
	GameSession._process(7.5)
	t.assert_equal(GameSession.try_use_skill(actor, 1).code, Code.COOLDOWN, "11.5 s is not enough")
	GameSession._process(0.5)
	var reuse := GameSession.try_use_skill(actor, 1)
	t.assert_equal([reuse.code, actor.combat.current_stamina(), state.skills.remaining(_sprint.id)], [Code.OK, 60.0, 12.0], "after 12 s sprint can be used again")

func _test_refusals(t: Node, actor: PlayerActor) -> void:
	_reset(actor)
	var before := _snapshot(actor)
	var locked := GameSession.try_use_skill(actor, 2)
	t.assert_equal([locked.success, locked.code, locked.slot, locked.skill_id, locked.stamina_cost], [false, Code.LOCKED, 2, _guard.id, 25.0],
		"slot 2 is locked by default")
	t.assert_equal(_snapshot(actor), before, "a locked use changes nothing")
	for slot in [0, 5, -1]:
		t.assert_equal(GameSession.try_use_skill(actor, slot).code, Code.INVALID_SLOT, "slot %d has no skill" % slot)
	actor.combat.combat_runtime.apply_values(19.0, 100.0)
	before = _snapshot(actor)
	var poor := GameSession.try_use_skill(actor, 1)
	t.assert_equal([poor.code, poor.stamina_cost], [Code.NO_STAMINA, 20.0], "19 stamina cannot pay 20")
	t.assert_equal(_snapshot(actor), before, "a refused use keeps stamina, cooldowns and effects")
	actor.combat.combat_runtime.apply_values(20.0, 100.0)
	t.assert_true(GameSession.try_use_skill(actor, 1).success, "exactly 20 stamina is enough")
	t.assert_equal(actor.combat.current_stamina(), 0.0, "and is spent once")
	t.assert_equal(_used.size(), 1, "only the success announced itself")

func _test_busy(t: Node, actor: PlayerActor) -> void:
	var action := actor.combat_action
	var cases := {
		"hurt": [func() -> void: actor.hurt.begin_hurt(), func() -> void: actor.hurt.reset()],
		"dodge": [func() -> void: action.transition_to(CombatActionController.State.DODGE), func() -> void: action.transition_to(CombatActionController.State.IDLE)],
		"attack startup": [func() -> void: action.begin_attack(), func() -> void: action.transition_to(CombatActionController.State.IDLE)],
		"attack recovery": [func() -> void:
			action.begin_attack()
			action.enter_attack_active()
			action.enter_attack_recovery(), func() -> void: action.transition_to(CombatActionController.State.IDLE)],
		"climb": [func() -> void: actor.movement.mode = MovementComponent.Mode.CLIMB, func() -> void: actor.movement.mode = MovementComponent.Mode.GROUND],
		"return channel": [func() -> void: actor.return_channel = 0.5, func() -> void: actor.return_channel = 0.0],
	}
	for name in cases:
		_reset(actor)
		cases[name][0].call()
		var before := _snapshot(actor)
		t.assert_equal(GameSession.try_use_skill(actor, 1).code, Code.BUSY, "%s refuses a skill" % name)
		t.assert_equal(_snapshot(actor), before, "%s keeps stamina, cooldown, effects and the action" % name)
		cases[name][1].call()
	_reset(actor)
	action.begin_attack()
	var buffered := actor.input_buffer.submit_dodge(41, 1.0)
	t.assert_equal(buffered, CombatInputBufferComponent.SubmitResult.BUFFERED, "a dodge is buffered during the wind-up")
	var before_buffer := _snapshot(actor)
	t.assert_equal(GameSession.try_use_skill(actor, 1).code, Code.BUSY, "a buffered combat input refuses a skill")
	t.assert_equal(_snapshot(actor), before_buffer, "the buffered dodge is kept as it was")
	# The attack ends before the buffer's next tick: idle, but an input still waits.
	action.transition_to(CombatActionController.State.IDLE)
	t.assert_true(action.is_idle() and actor.input_buffer.has_pending(), "the action is idle while the dodge still waits")
	var idle_pending := _snapshot(actor)
	t.assert_equal(GameSession.try_use_skill(actor, 1).code, Code.BUSY, "a waiting combat input alone refuses a skill")
	t.assert_equal(_snapshot(actor), idle_pending, "the waiting dodge keeps its sequence and nothing is paid")
	actor.input_buffer.clear()
	t.assert_equal(actor.movement.control_lock_count(), 0, "busy cases leave no control lock")
	t.assert_equal(_used, [], "no busy case announced a use")

func _test_reentry(t: Node, actor: PlayerActor) -> void:
	_reset(actor)
	var state := actor.player_state()
	var inner: Array = []
	var listener := func(_stat_id: StringName, _value: float) -> void:
		inner.append([GameSession.try_use_skill(actor, 1).code, SaveManager.can_save().success, GameSession.can_replace_gameplay_state()])
	var started := func(_skill_id: StringName, _seconds: float) -> void:
		inner.append([GameSession.try_use_skill(actor, 1).code, SaveManager.can_save().success, GameSession.can_replace_gameplay_state()])
	state.stats.stat_changed.connect(listener)
	state.skills.cooldown_started.connect(started)
	var result := GameSession.try_use_skill(actor, 1)
	state.stats.stat_changed.disconnect(listener)
	state.skills.cooldown_started.disconnect(started)
	t.assert_true(result.success, "the outer use succeeds")
	t.assert_true(not inner.is_empty(), "listeners ran during the commit")
	for entry in inner:
		t.assert_equal(entry, [Code.BUSY, false, false], "a listener can neither reuse, save nor load mid-commit")
	t.assert_equal([actor.combat.current_stamina(), state.skills.remaining(_sprint.id), _used.size()], [80.0, 12.0, 1],
		"re-entry paid, started and announced nothing twice")
	t.assert_equal(state.effects.to_array().filter(func(raw: Dictionary) -> bool:
		return raw.source_id == String(SkillCooldownSaveCodec.effect_source(_sprint.id))).size(), 1, "one skill effect")
	t.assert_true(SaveManager.can_save().success, "saving is available again after the commit")

func _test_guard_with_test_access(t: Node, actor: PlayerActor) -> void:
	_reset(actor)
	GameSession.set_skill_access_override_for_tests(func(access: SkillAccess) -> void:
		if access.skill_id == _guard.id:
			access.granted = true)
	var state := actor.player_state()
	var base_defense := state.stats.value(&"defense")
	var result := GameSession.try_use_skill(actor, 2)
	t.assert_equal([result.code, actor.combat.current_stamina()], [Code.OK, 75.0], "test access lets guard pay 25")
	t.assert_equal([state.stats.value(&"defense"), actor.health.defense], [base_defense + 4.0, base_defense + 4.0], "guard adds 4 defense to the actor")
	actor.health.invulnerable_remaining = 0.0
	var health_before := actor.health.current_health
	var weak := DamageContext.new()
	weak.amount = 3.0
	weak.causes_hurt = false
	actor.health.receive_damage(weak)
	t.assert_equal(actor.health.current_health, health_before - 1.0, "a hit below the defense still deals the minimum 1")
	actor.health.invulnerable_remaining = 0.0
	var strong := DamageContext.new()
	strong.amount = 10.0
	strong.causes_hurt = false
	actor.health.receive_damage(strong)
	t.assert_equal(actor.health.current_health, health_before - 1.0 - (10.0 - base_defense - 4.0), "a stronger hit is reduced by the guard")
	GameSession._process(5.0)
	t.assert_equal(actor.health.defense, base_defense, "defense returns when the guard ends")
	GameSession.set_skill_access_override_for_tests(Callable())
	state.skills.reset()
	t.assert_equal(GameSession.try_use_skill(actor, 2).code, Code.LOCKED, "without the test access guard is locked again")
	actor.health.invulnerable_remaining = 0.0
	actor.health.heal(1000.0)

func _test_air_use(t: Node, actor: PlayerActor) -> void:
	_reset(actor)
	actor.movement.mode = MovementComponent.Mode.AIR
	t.assert_true(GameSession.try_use_skill(actor, 1).success, "a skill may be used in the air")
	actor.movement.mode = MovementComponent.Mode.GROUND

## S3 follow-up: what a real activation leaves behind passes the strict v7 reader.
func _test_saved_activation(t: Node, actor: PlayerActor) -> void:
	_reset(actor)
	t.assert_true(GameSession.try_use_skill(actor, 1).success, "a real sprint for the save check")
	GameSession._process(2.0)
	var envelope := GameSession.export_persistent_state()
	envelope["format_version"] = SaveManager.CURRENT_VERSION
	var snapshot := GameSession.prepare_persistent_restore(envelope)
	t.assert_equal(snapshot.fatal_error, "", "a real activation stages as the current Save format")
	if snapshot.fatal_error.is_empty():
		var effect: ActiveEffect = snapshot.player.effects.active_effects.get(_effect_key(_sprint))
		t.assert_true(effect != null and effect.remaining == 2.0 and snapshot.player.skills.remaining(_sprint.id) == 10.0,
			"the staged copy holds a 2 s effect and a 10 s cooldown")

func _test_invalid_actors(t: Node, layer: Node, actor: PlayerActor) -> void:
	_reset(actor)
	var peer_id := actor.peer_id
	NetworkManager.state = NetworkManager.ConnectionState.CONNECTED
	var before := _snapshot(actor)
	t.assert_equal(GameSession.try_use_skill(actor, 1).code, Code.NO_AUTHORITY, "a non-authoritative caller cannot activate")
	NetworkManager.state = NetworkManager.ConnectionState.OFFLINE
	t.assert_equal(_snapshot(actor), before, "the refused mirror use changed nothing")
	t.assert_equal(GameSession.try_use_skill(null, 1).code, Code.INVALID_ACTOR, "a missing actor is refused")
	t.assert_true(GameSession.set_phase(GameSession.Phase.MENU), "the session returns to the menu")
	t.assert_equal(GameSession.try_use_skill(actor, 1).code, Code.INVALID_SESSION, "the menu refuses skills")
	t.assert_true(GameSession.set_phase(GameSession.Phase.SETTLEMENT), "the session returns to the settlement")
	var other_world := actor.world_id
	actor.world_id = &"some_other_world"
	t.assert_equal(GameSession.try_use_skill(actor, 1).code, Code.INVALID_ACTOR, "an actor outside the player's world is refused")
	actor.world_id = other_world
	var life := GameSession.get_player_life_id(peer_id)
	t.assert_true(GameSession.handle_player_death(peer_id, actor.global_position, life).success, "the player dies")
	t.assert_equal(GameSession.try_use_skill(actor, 1).code, Code.NOT_ALIVE, "a dead player cannot use skills")
	GameSession.complete_respawn(peer_id)
	t.assert_equal(GameSession.try_use_skill(actor, 1).code, Code.NOT_ALIVE, "the respawn wait cannot use skills")
	# A new actor arms a new life; the old one is retired.
	var replacement := await _spawn(t, layer)
	t.assert_equal(GameSession.try_use_skill(actor, 1).code, Code.NOT_ALIVE, "the retired actor cannot use skills")
	actor.queue_free()
	await t.get_tree().process_frame
	t.assert_true(GameSession.try_use_skill(replacement, 1).success, "the replacement actor can")
	t.assert_equal(_used.size(), 1, "only the replacement's use was announced")

func _effect_key(skill: SkillDefinition) -> StringName:
	return StringName("%s/%s" % [SkillCooldownSaveCodec.effect_source(skill.id), skill.effect_id])
