extends RefCounted
## P10: the perk journeys through the real Settlement and Sewer scenes.
##
## 1. First expedition (real achievements): A through the window -> gather in
##    the Sewer (first_collection) -> escape home (safe_return) -> C 1 -> E ->
##    slot 2. Defense +1 -> +5 with guard -> +1 after it.
## 2. Another path (achievement records written directly; the real gain is (1)):
##    A -> B 2 -> D, sprint costs 15 once, guard stays locked, attack +2.
## 3. The join: A -> B 1 -> F refused (C missing) -> C 1 -> F, 4 points spent,
##    max stamina +15.
## 4. Restore: equipment, food and a running skill effect, settlement save and
##    load: ranks, cost and cooldown kept; when the effect ends only the perk
##    and the gear remain.
## Session time moves by fixed deltas; actors keep their own physics clock.

const WINDOW := preload("res://ui/perks/constellation_window.gd")
const A := &"perk_first_breath"
const B := &"perk_wingbeat"
const C := &"perk_plumage"
const D := &"perk_light_step"
const E := &"perk_guard"
const F := &"perk_deep_breath"

var _paths: Array[String] = []
var _window: ConstellationWindow

func run(t: Node) -> void:
	var was_processing := GameSession.is_processing()
	GameSession.set_process(false)
	NetworkManager.leave_game()
	t.assert_true(GameSession.start_new_game(), "a new game")
	var layer := Node.new()
	t.add_child(layer)
	SceneRouter.register_world_layer(layer)
	_window = WINDOW.new() as ConstellationWindow
	t.add_child(_window)
	t.assert_true(SceneRouter.go_to_settlement(), "the settlement loads")
	var actor := await _arrive(t, &"settlement")
	if actor != null:
		actor = await _first_expedition(t, actor)
	if actor != null:
		actor = await _other_path(t)
	if actor != null:
		actor = await _join(t)
	if actor != null:
		await _restore(t, actor)
	_window.queue_free()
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

func _personal() -> PersonalProgressionState:
	return GameSession.progression.ensure_personal_progression(GameSession.get_local_player_id())

func _available() -> int:
	return GameSession.perks().points(_personal()).available

## Buys through the window like a player: select, Invest, Invest.
func _invest(perk_id: StringName) -> bool:
	if not _window.is_open() and not _window.open():
		return false
	_window.view.select(perk_id)
	_window.open_confirmation()
	if not _window.is_confirming():
		_window.close()
		return false
	var before := _personal().perks.rank(perk_id)
	_window.confirm_purchase()
	_window.close()
	return _personal().perks.rank(perk_id) == before + 1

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

func _first_expedition(t: Node, actor: PlayerActor) -> PlayerActor:
	var state := actor.player_state()
	var base_defense := state.stats.value(&"defense")
	t.assert_equal(_available(), 1, "a new player starts with 1 point")
	t.assert_true(_invest(A), "A is bought through the window before the first expedition")
	t.assert_equal(_available(), 0, "no point left")
	var context := GameSession.request_adventure_from_exit(&"sewer_gate", &"sewer_region")
	t.assert_true(context != null and SceneRouter.go_to_adventure(context), "the Sewer loads")
	actor = await _arrive(t, &"adventure:sewer_region")
	if actor == null:
		return null
	var targets := actor.get_tree().get_nodes_in_group(&"world_gather")
	t.assert_true(not targets.is_empty(), "the Sewer has something to gather")
	if targets.is_empty():
		return null
	var target := targets[0] as InteractionTarget
	actor.global_position = target.global_position
	actor.velocity = Vector2.ZERO
	await t.get_tree().physics_frame
	target.activated.emit(actor)
	await t.get_tree().process_frame
	t.assert_true(_personal().achievements != null and _personal().achievements.is_unlocked(&"first_collection"), "gathering unlocks first_collection")
	t.assert_equal(_available(), 1, "the first gather gives a point")
	t.assert_true(not _invest(C), "no investing on the expedition")
	t.assert_true(NetworkManager.request_escape_at_point(&"sewer_entrance").success, "the player escapes home")
	actor = await _arrive(t, &"settlement")
	if actor == null:
		return null
	t.assert_true(_personal().achievements.is_unlocked(&"safe_return"), "the safe return unlocks safe_return")
	t.assert_equal(_available(), 2, "two achievements, two points")
	t.assert_true(_invest(C) and _invest(E), "C 1 and then E are bought in the Settlement")
	t.assert_equal(_available(), 0, "all points are spent")
	state = actor.player_state()
	t.assert_equal(state.stats.value(&"defense"), base_defense + 1.0, "Plumage gives +1")
	actor.combat.combat_runtime.apply_values(100.0, 100.0)
	t.assert_true(GameSession.try_use_skill(actor, 2).success, "slot 2 works right after E")
	t.assert_equal(state.stats.value(&"defense"), base_defense + 5.0, "+5 with guard")
	GameSession._process(5.0)
	t.assert_equal(state.stats.value(&"defense"), base_defense + 1.0, "+1 after guard ends")
	return actor

func _grant(ids: Array[StringName]) -> void:
	var personal := _personal()
	if personal.achievements == null:
		personal.achievements = AchievementState.new(personal.player_id)
	for id in ids:
		personal.achievements.unlock(id, 1_800_000_000, false, AchievementState.Cause.LIVE_EVENT)
	GameSession.achievement_state_changed.emit(personal.player_id, personal.achievements.revision)

func _fresh_game(t: Node) -> PlayerActor:
	GameSession.start_new_game()
	SceneRouter.go_to_settlement()
	return await _arrive(t, &"settlement")

func _other_path(t: Node) -> PlayerActor:
	var actor := await _fresh_game(t)
	if actor == null:
		return null
	_grant([&"first_collection", &"safe_return", &"first_hunt"])
	var base_attack := actor.player_state().stats.value(&"attack_power")
	for perk_id in [A, B, B, D]:
		t.assert_true(_invest(perk_id), "%s is bought on the left wing" % perk_id)
	t.assert_equal(actor.player_state().stats.value(&"attack_power"), base_attack + 2.0, "attack power +2")
	actor.combat.combat_runtime.apply_values(100.0, 100.0)
	var used := GameSession.try_use_skill(actor, 1)
	t.assert_equal([used.code, used.stamina_cost, actor.combat.current_stamina()], [SkillUseResult.Code.OK, 15.0, 85.0], "sprint costs 15, paid once")
	t.assert_equal(GameSession.try_use_skill(actor, 2).code, SkillUseResult.Code.LOCKED, "guard stays locked on this path")
	return actor

func _join(t: Node) -> PlayerActor:
	var actor := await _fresh_game(t)
	if actor == null:
		return null
	_grant([&"first_collection", &"safe_return", &"first_hunt"])
	t.assert_true(_invest(A) and _invest(B), "A and B 1")
	t.assert_true(not _invest(F), "F is refused while C is missing")
	t.assert_equal(GameSession.quote_perk(GameSession.get_local_player_id(), F).unmet, [{"perk_id": C, "current_rank": 0, "required_rank": 1}],
		"the refusal names C")
	t.assert_true(_invest(C) and _invest(F), "C 1 and then F")
	t.assert_equal(GameSession.perks().points(_personal()), {"total": 4, "spent": 4, "available": 0}, "4 points spent")
	t.assert_equal(actor.player_state().stats.value(&"max_stamina"), 115.0, "max stamina +15")
	return actor

func _restore(t: Node, actor: PlayerActor) -> void:
	var state := actor.player_state()
	var vest := ItemStack.new(&"leaf_vest", 1)
	vest.durability = 45
	state.equipment.equip(vest)
	state.effects.apply_effect(ContentRegistry.get_definition(&"quick_paws") as EffectDefinition, ItemDefinition.FoodSlot.SNACK)
	actor.combat.combat_runtime.apply_values(115.0, 115.0)
	t.assert_true(GameSession.try_use_skill(actor, 1).success, "sprint before saving")
	GameSession._process(1.0)
	var defense := state.stats.value(&"defense")
	var path := "user://perk_journey_%d_%d.json" % [Time.get_ticks_usec(), randi()]
	_paths.append(path)
	t.assert_true(SaveManager.save_game(path), "the settlement saves")
	GameSession.start_new_game()
	t.assert_true(SaveManager.load_game(path) and SceneRouter.go_to_settlement(), "the save loads")
	actor = await _arrive(t, &"settlement")
	if actor == null:
		return
	var loaded := actor.player_state()
	t.assert_equal(_personal().perks.ranks(), {A: 1, B: 1, C: 1, F: 1}, "the ranks are kept")
	t.assert_equal(loaded.skills.remaining(&"skill_sprint"), 11.0, "the cooldown is kept")
	t.assert_equal([loaded.stats.value(&"defense"), loaded.stats.value(&"max_stamina")], [defense, 115.0], "perk and vest stats are kept")
	t.assert_equal(GameSession.resolve_skill_access(GameSession.get_local_player_id(), &"skill_sprint").stamina_cost, 20.0, "this path's sprint cost is kept")
	t.assert_true(loaded.effects.active_effects.has(&"quick_paws") and loaded.effects.active_effects.has(&"skill:skill_sprint/effect_skill_sprint"),
		"the food and the skill effect are kept")
	GameSession._process(3.0)
	t.assert_true(not loaded.effects.active_effects.has(&"skill:skill_sprint/effect_skill_sprint"), "the sprint effect ends")
	t.assert_equal([loaded.stats.value(&"defense"), loaded.stats.value(&"max_stamina")], [defense, 115.0], "the perk and the vest remain")
