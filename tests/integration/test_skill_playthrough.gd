extends RefCounted
## S9: one offline play path through the real scenes. Sprint in the settlement,
## enter the Sewer, let the effect end, use it again after the cooldown, die
## and respawn, save in the settlement and load. Attacks and a dodge are mixed
## in, same-stat equipment and food stay applied, and the equipment preview
## counts the skill effect. Session time moves by fixed deltas; the actors keep
## their real physics clock.

const InputProbe := preload("res://tests/integration/test_inventory_windows.gd")
const SPRINT: StringName = &"skill_sprint"
const GUARD: StringName = &"skill_guard"

var _paths: Array[String] = []

func run(t: Node) -> void:
	var was_processing := GameSession.is_processing()
	GameSession.set_process(false)
	NetworkManager.leave_game()
	t.assert_true(GameSession.start_new_game(), "a new game starts")
	t.assert_true(not (ContentRegistry.get_definition(GUARD) as SkillDefinition).granted_by_default, "production keeps guard locked")
	var layer := Node.new()
	t.add_child(layer)
	SceneRouter.register_world_layer(layer)
	t.assert_true(SceneRouter.go_to_settlement(), "the settlement loads")
	var actor := await _arrive(t, &"settlement")
	if actor == null:
		await _finish(t, layer, was_processing)
		return
	var state := actor.player_state()
	var base_speed := state.stats.value(&"move_speed")
	var base_defense := state.stats.value(&"defense")

	# Same-stat food and equipment stay applied next to the skills.
	state.effects.apply_effect(ContentRegistry.get_definition(&"quick_paws") as EffectDefinition, ItemDefinition.FoodSlot.SNACK)
	var vest := ItemStack.new(&"leaf_vest", 1)
	vest.durability = 45
	state.equipment.equip(vest)
	var food_speed := state.stats.value(&"move_speed")
	t.assert_equal(state.stats.value(&"defense"), base_defense + 2.0, "the vest adds defense")

	# Settlement: an attack, then sprint once the combo is over.
	t.assert_true(actor.combat.attack(actor.facing), "an attack starts")
	t.assert_equal(_use(actor, 1).code, SkillUseResult.Code.BUSY, "sprint waits for the attack")
	t.assert_true(await _wait(t, func() -> bool: return actor.combat_action.is_idle(), 120), "the attack finishes")
	t.assert_true(_use(actor, 1).success, "sprint in the settlement")
	var sprint_speed := state.stats.value(&"move_speed")
	t.assert_true(sprint_speed > food_speed and state.effects.active_effects.has(&"quick_paws"), "sprint adds to the food speed, which stays")
	var hat := ItemStack.new(&"leaf_hat", 1)
	hat.durability = 30
	var preview := state.preview_equipment_stats(hat)
	t.assert_true(preview != null and preview.value(&"move_speed") == sprint_speed and preview.value(&"defense") == base_defense + 3.0,
		"the equipment preview counts the running sprint")

	# Expedition: the effect and cooldown carry over the world change.
	GameSession._process(1.0)
	var context := GameSession.request_adventure_from_exit(&"sewer_gate", &"sewer_region")
	t.assert_true(context != null and SceneRouter.go_to_adventure(context), "the Sewer loads")
	actor = await _arrive(t, &"adventure:sewer_region")
	if actor == null:
		await _finish(t, layer, was_processing)
		return
	t.assert_true(actor.player_state() == state and state.skills.remaining(SPRINT) == 11.0, "the cooldown crossed into the Sewer")
	t.assert_equal(actor.movement.speed, sprint_speed, "the new actor moves at sprint speed")
	GameSession._process(3.0)
	t.assert_true(not state.effects.active_effects.has(&"skill:skill_sprint/effect_skill_sprint"), "the sprint effect ends in the Sewer")
	t.assert_equal([state.stats.value(&"move_speed"), actor.movement.speed], [food_speed, food_speed], "speed returns to the food speed")
	t.assert_equal(_use(actor, 1).code, SkillUseResult.Code.COOLDOWN, "sprint is still cooling down")
	# A dodge in between (only on the ground).
	await _wait(t, func() -> bool: return actor.is_on_floor(), 120)
	if actor.dodge.try_begin(1.0):
		t.assert_equal(_use(actor, 1).code, SkillUseResult.Code.BUSY, "sprint waits for the dodge")
		await _wait(t, func() -> bool: return actor.combat_action.is_idle(), 120)
	GameSession._process(8.0)
	var stamina := actor.combat.current_stamina()
	t.assert_true(_use(actor, 1).success, "sprint again after 12 s")
	t.assert_equal(actor.combat.current_stamina(), stamina - 20.0, "the reuse pays once")

	# Death in the Sewer: time stops until the new life.
	var cooldown := state.skills.remaining(SPRINT)
	var life := GameSession.get_player_life_id(actor.peer_id)
	t.assert_true(GameSession.handle_player_death(actor.peer_id, actor.global_position, life).success, "the player dies")
	GameSession._process(5.0)
	t.assert_equal(state.skills.remaining(SPRINT), cooldown, "death holds the cooldown")
	# The death screen's way back: the router completes the respawn and arms a new life.
	t.assert_true(SceneRouter.go_to_settlement(), "the respawn returns to the settlement")
	actor = await _arrive(t, &"settlement")
	if actor == null:
		await _finish(t, layer, was_processing)
		return
	t.assert_equal(state.skills.remaining(SPRINT), cooldown, "the respawn keeps the cooldown")
	GameSession._process(1.0)
	t.assert_equal(state.skills.remaining(SPRINT), cooldown - 1.0, "the new life resumes the cooldown")
	t.assert_true(_use(actor, 1).code == SkillUseResult.Code.COOLDOWN and _use(actor, 2).code == SkillUseResult.Code.LOCKED,
		"after respawn: sprint cooling, guard locked")

	# Settlement save and load.
	var effect_left: float = (state.effects.active_effects.get(&"skill:skill_sprint/effect_skill_sprint") as ActiveEffect).remaining \
		if state.effects.active_effects.has(&"skill:skill_sprint/effect_skill_sprint") else 0.0
	var saved_cooldown := state.skills.remaining(SPRINT)
	var path := "user://skill_playthrough_%d_%d.json" % [Time.get_ticks_usec(), randi()]
	_paths.append(path)
	t.assert_true(SaveManager.save_game(path), "the settlement saves")
	t.assert_true(GameSession.start_new_game(), "a new game")
	t.assert_true(GameSession.player.skills.active_skill_ids().is_empty(), "the new game has no cooldown")
	t.assert_true(SaveManager.load_game(path) and SceneRouter.go_to_settlement(), "the save loads into the settlement")
	actor = await _arrive(t, &"settlement")
	if actor == null:
		await _finish(t, layer, was_processing)
		return
	var loaded := actor.player_state()
	t.assert_equal(loaded.skills.remaining(SPRINT), saved_cooldown, "the loaded cooldown")
	t.assert_equal(loaded.effects.active_effects.has(&"skill:skill_sprint/effect_skill_sprint"), effect_left > 0.0, "the loaded effect")
	t.assert_true(loaded.effects.active_effects.has(&"quick_paws") and loaded.stats.value(&"defense") == base_defense + 2.0,
		"the food and the vest load with them")
	t.assert_equal(base_speed, 190.0, "the base speed is the start value")
	await _finish(t, layer, was_processing)

func _use(actor: PlayerActor, slot: int) -> SkillUseResult:
	return GameSession.try_use_skill(actor, slot)

func _arrive(t: Node, world: StringName) -> PlayerActor:
	var ok := await _wait(t, func() -> bool:
		var actor := NetworkManager.authoritative_actor(GameSession.get_local_peer_id())
		return SceneRouter.current_world_id() == world and actor != null and actor.has_current_life(), 300)
	t.assert_true(ok, "arrived at %s" % world)
	return NetworkManager.authoritative_actor(GameSession.get_local_peer_id()) if ok else null

func _wait(t: Node, condition: Callable, frames: int) -> bool:
	for frame in frames:
		if condition.call():
			return true
		await t.get_tree().physics_frame
	return condition.call()

func _finish(t: Node, layer: Node, was_processing: bool) -> void:
	SceneRouter.register_world_layer(null)
	layer.queue_free()
	await t.get_tree().process_frame
	await t.get_tree().process_frame
	for path in _paths:
		for suffix in ["", SaveManager.BACKUP_SUFFIX, SaveManager.TEMP_SUFFIX, SaveManager.BACKUP_ROLLBACK_SUFFIX, SaveManager.CORRUPT_SUFFIX]:
			if FileAccess.file_exists(path + suffix):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(path + suffix))
	GameSession.set_process(was_processing)
	GameSession.start_new_game()
