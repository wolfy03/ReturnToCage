extends RefCounted
## P5: perk ranks become stats, skill access and skill cost. A real player actor
## (physics paused) uses the skills; session time moves by fixed deltas.

const PLAYER_SCENE := preload("res://gameplay/actors/player/player.tscn")
const REMOTE_B := &"player_bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
const Code := SkillUseResult.Code

var _paths: Array[String] = []

func run(t: Node) -> void:
	var was_processing := GameSession.is_processing()
	GameSession.set_process(false)
	NetworkManager.leave_game()
	GameSession.start_new_game()
	var layer := Node2D.new()
	t.add_child(layer)
	var actor := await _spawn(t, layer)
	_test_stats_and_guard(t, actor)
	_test_sprint_cost(t, actor)
	_test_deep_breath(t, actor)
	_test_equipment_and_reapply(t)
	_test_save_and_reconnect(t)
	_test_mirror_replacement(t)
	_test_mana_mirror_order(t)
	layer.queue_free()
	await t.get_tree().process_frame
	for path in _paths:
		for suffix in ["", SaveManager.BACKUP_SUFFIX, SaveManager.TEMP_SUFFIX, SaveManager.BACKUP_ROLLBACK_SUFFIX, SaveManager.CORRUPT_SUFFIX]:
			if FileAccess.file_exists(path + suffix):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(path + suffix))
	GameSession.set_process(was_processing)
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

## Sets ranks directly (the purchase rules are P3's) and re-applies them the way
## a purchase announcement does.
func _set_ranks(ranks: Dictionary, player_id: StringName = &"") -> void:
	var personal := _personal(player_id)
	var values: Dictionary[StringName, int] = {}
	values.assign(ranks)
	personal.perks.restore(values)
	GameSession.perk_state_changed.emit(personal.player_id, personal.perks.bump())

func _test_stats_and_guard(t: Node, actor: PlayerActor) -> void:
	var state := actor.player_state()
	var base_attack := state.stats.value(&"attack_power")
	var base_defense := state.stats.value(&"defense")
	t.assert_equal(GameSession.try_use_skill(actor, 2).code, Code.LOCKED, "guard starts locked")
	_set_ranks({&"perk_first_breath": 1, &"perk_wingbeat": 2})
	t.assert_equal(state.stats.value(&"attack_power"), base_attack + 2.0, "Wingbeat 2 adds 2 attack power")
	t.assert_equal(state.stats.value(&"stamina_regen"), 18.0 + 2.0, "First Breath adds 2 stamina regeneration")
	var weapon := actor.combat.equipped_weapon()
	t.assert_true(weapon == null or weapon.base_damage + state.stats.value(&"attack_power") == weapon.base_damage + base_attack + 2.0,
		"the weapon hit uses the raised attack power")
	_set_ranks({&"perk_first_breath": 1, &"perk_plumage": 1, &"perk_guard": 1})
	t.assert_equal(state.stats.value(&"attack_power"), base_attack, "Wingbeat's source is removed when its rank is gone")
	t.assert_equal(state.stats.value(&"defense"), base_defense + 1.0, "Plumage 1 adds 1 defense")
	var access := GameSession.resolve_skill_access(GameSession.get_local_player_id(), &"skill_guard")
	t.assert_equal([access.granted, access.stamina_cost], [true, 25.0], "the guard perk unlocks guard at its cost")
	t.assert_true(GameSession.try_use_skill(actor, 2).success, "guard is used from slot 2")
	t.assert_equal([state.stats.value(&"defense"), actor.health.defense], [base_defense + 5.0, base_defense + 5.0], "Plumage and guard give +5 together")
	GameSession._process(5.0)
	t.assert_equal([state.stats.value(&"defense"), actor.health.defense], [base_defense + 1.0, base_defense + 1.0], "after guard ends +1 is left")
	t.assert_true(state.effects.active_effects.keys().all(func(key: StringName) -> bool: return not String(key).begins_with("perk")),
		"perks are never put in the timed effect list")

func _test_sprint_cost(t: Node, actor: PlayerActor) -> void:
	var state := actor.player_state()
	state.skills.reset()
	actor.combat.combat_runtime.apply_values(100.0, 100.0)
	_set_ranks({&"perk_first_breath": 1, &"perk_wingbeat": 2, &"perk_light_step": 1})
	var sprint := GameSession.resolve_skill_access(GameSession.get_local_player_id(), &"skill_sprint")
	t.assert_equal([sprint.granted, sprint.stamina_cost], [true, 15.0], "Light Step makes sprint cost 15")
	var used := GameSession.try_use_skill(actor, 1)
	t.assert_equal([used.code, used.stamina_cost, actor.combat.current_stamina()], [Code.OK, 15.0, 85.0], "sprint pays 15 once")
	t.assert_equal(GameSession.try_use_skill(actor, 2).code, Code.LOCKED, "without the guard perk slot 2 is locked again")
	t.assert_equal((ContentRegistry.get_definition(&"skill_sprint") as SkillDefinition).stamina_cost, 20.0, "the shared definition keeps 20")
	_set_ranks({&"perk_first_breath": 1})
	t.assert_equal(state.skills.remaining(&"skill_sprint"), 12.0, "a changed cost does not reset a running cooldown")
	t.assert_equal(GameSession.resolve_skill_access(GameSession.get_local_player_id(), &"skill_sprint").stamina_cost, 20.0, "without Light Step the cost is 20")

func _test_deep_breath(t: Node, actor: PlayerActor) -> void:
	_set_ranks({&"perk_first_breath": 1, &"perk_wingbeat": 1, &"perk_plumage": 1})
	actor.combat.combat_runtime.apply_values(40.0, 100.0)
	_set_ranks({&"perk_first_breath": 1, &"perk_wingbeat": 1, &"perk_plumage": 1, &"perk_deep_breath": 1})
	var runtime := GameSession.get_player_runtime(actor.peer_id)
	t.assert_equal([runtime.combat.stamina, runtime.combat.max_stamina], [40.0, 115.0], "Deep Breath right after 40/100 gives 40/115")
	actor.combat.physics_tick(0.0)
	t.assert_equal(actor.combat.max_stamina(), 115.0, "the combat tick keeps the new maximum")
	var life := GameSession.get_player_life_id(actor.peer_id)
	t.assert_true(GameSession.handle_player_death(actor.peer_id, actor.global_position, life).success, "the player dies")
	GameSession.complete_respawn(actor.peer_id)
	GameSession.arm_player_life(actor.peer_id)
	t.assert_equal([runtime.combat.stamina, runtime.combat.max_stamina], [115.0, 115.0], "a respawn refills to the perk maximum")

func _test_equipment_and_reapply(t: Node) -> void:
	GameSession.start_new_game()
	var state := GameSession.player
	_set_ranks({&"perk_first_breath": 1, &"perk_plumage": 2})
	var vest := ItemStack.new(&"leaf_vest", 1)
	vest.durability = 45
	state.equipment.equip(vest)
	t.assert_equal(state.stats.value(&"defense"), 4.0, "vest 2 + Plumage 2")
	state.sync_equipment()
	t.assert_equal(state.stats.value(&"defense"), 4.0, "an equipment rebuild keeps the perk once")
	var hat := ItemStack.new(&"leaf_hat", 1)
	hat.durability = 30
	var preview := state.preview_equipment_stats(hat)
	t.assert_equal(preview.value(&"defense"), 5.0, "the preview counts the perk with the hat")
	var values := []
	for repeat in 3:
		GameSession.apply_perks(GameSession.get_local_player_id())
		values.append([state.stats.value(&"defense"), state.stats.value(&"stamina_regen"), state.stats.source_ids().size()])
	t.assert_equal(values, [values[0], values[0], values[0]], "three re-applications give the same values and sources")

func _test_save_and_reconnect(t: Node) -> void:
	GameSession.start_new_game()
	var personal := _personal()
	personal.achievements = AchievementState.new(personal.player_id)
	for id in [&"first_collection", &"first_hunt", &"first_craft"]:
		personal.achievements.unlock(id, 1_800_000_000, false, AchievementState.Cause.LIVE_EVENT)
	_set_ranks({&"perk_first_breath": 1, &"perk_wingbeat": 1, &"perk_plumage": 1, &"perk_deep_breath": 1})
	var path := "user://perk_effects_%d_%d.json" % [Time.get_ticks_usec(), randi()]
	_paths.append(path)
	t.assert_true(SaveManager.save_game(path), "the session saves")
	GameSession.start_new_game()
	t.assert_equal(GameSession.player.stats.value(&"max_stamina"), 100.0, "a new game has no perk bonus")
	t.assert_true(SaveManager.load_game(path), "the save loads")
	t.assert_equal(GameSession.player.stats.value(&"max_stamina"), 115.0, "the loaded ranks are on the stats")
	t.assert_equal(GameSession.get_player_max_stamina(GameSession.get_local_peer_id()), 115.0, "the first stamina fill already uses the perk maximum")

	GameSession.attach_player(42, REMOTE_B)
	_set_ranks({&"perk_first_breath": 1}, REMOTE_B)
	var b_state := GameSession.get_player_state_by_player_id(REMOTE_B)
	t.assert_equal(b_state.stats.value(&"stamina_regen"), 20.0, "B's perk is on B only")
	t.assert_equal(GameSession.player.stats.value(&"stamina_regen"), 20.0, "A keeps its own First Breath")
	GameSession.detach_player(42)
	GameSession.attach_player(84, REMOTE_B)
	t.assert_equal([b_state.stats.value(&"stamina_regen"), b_state.stats.source_ids().count(&"perk:perk_first_breath")], [20.0, 1],
		"a reconnect keeps B's perk once")
	GameSession.detach_player(84)

func _test_mirror_replacement(t: Node) -> void:
	GameSession.start_new_game()
	_set_ranks({&"perk_first_breath": 1})
	var state := GameSession.player
	var old_stats := state.stats
	var snapshot := PlayerPrivateStateSnapshot.from_state(GameSession.get_local_player_id(), state)
	t.assert_true(state.apply_private_network_mirror(snapshot, GameSession.get_start_definition(), ContentRegistry), "a private mirror is applied")
	t.assert_true(state.stats != old_stats, "the mirror replaced the StatBlock")
	t.assert_equal([state.stats.value(&"stamina_regen"), state.stats.source_ids().count(&"perk:perk_first_breath")], [20.0, 1],
		"a replaced StatBlock gets the perk again, once")

func _test_mana_mirror_order(t: Node) -> void:
	GameSession.start_new_game()
	var state := GameSession.player
	var owner := GameSession.get_local_player_id()
	var bag := PlayerItemStateSnapshot.from_state(owner, state)
	bag.mana = 132.0
	state.prepare_network_item_mirror()
	t.assert_true(state.apply_item_network_mirror(bag) and state.mana == 100, "the display waits for the increased capacity")
	_set_ranks({&"perk_first_breath": 1, &"perk_mana_pool": 2, &"perk_mana_flow": 1})
	t.assert_equal([state.mana, state.max_mana, state.stats.value(&"mana_regen")], [132.0, 140.0, 5.0],
		"mana received before the perk mirror survives the initial cap")
	t.assert_true(not state.stats.base_values.has(&"max_mana") and not state.stats.base_values.has(&"mana_regen"),
		"perk bonuses leave optional base stats absent")
	state.stats.set_base(&"max_mana", 150)
	state.stats.set_base(&"mana_regen", 7)
	t.assert_equal([state.max_mana, state.stats.value(&"mana_regen")], [190.0, 8.0], "explicit base stats still receive both bonuses")
