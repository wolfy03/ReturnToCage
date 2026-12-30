extends Node
## STEP 6.2: plays the shipped content from a new game with key presses and
## mouse clicks only. Nothing is teleported, healed, granted or reported by the
## probe: it walks, climbs, jumps, fights with the starting gear, picks things
## up and uses the dialogue and journal buttons. It prints what each expedition
## took, so the same run is the balance measurement.
##
##   godot --headless --fixed-fps 60 --path . res://tests/integration/production_playthrough_probe.tscn
##   ... -- --shots <directory>   (rendered, real time) saves the screens
##
## --fixed-fps advances the simulation 1/60 s per frame as fast as the machine
## can. Game time is unchanged; only the wall clock is shorter.

const InputProbe := preload("res://tests/integration/test_inventory_windows.gd")
const T := QuestObjectiveDefinition.ObjectiveType
const KEYS := {left = KEY_A, right = KEY_D, up = KEY_W, down = KEY_S, jump = KEY_SPACE, attack = KEY_J, use = KEY_E, quick = KEY_Q}
## Platform tops of the authored scenes, west to east, as [top, left, right].
const FOREST_ROUTE := [[487.0, 1420.0, 1560.0], [440.0, 1620.0, 1800.0], [393.0, 1860.0, 2040.0], [346.0, 2100.0, 2360.0]]
const FEET := 17.0

var _boot: AppRoot
var _ui: QuestInterface
var _service: QuestReplicationService
## How close counts as there. A client sees its own position a moment late.
var _reach := 6.0
var _held: Dictionary[int, bool] = {}
var _shots := ""
var _failed := false
var _finished := false
var _facts: Dictionary[String, int] = {}
var _unlock_log: Array[String] = []
var _expeditions: Array[Dictionary] = []
var _ticks := 0
var _deaths := 0
var _meals := 0
## Deaths seen when the current expedition began. Dying there ends the trip, not
## the run: health does not recover between expeditions, only with a new life.
var _trip_deaths := 0
var _in_trip := false

func _ready() -> void:
	_run.call_deferred()

func _physics_process(_delta: float) -> void:
	_ticks += 1

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var at := args.find("--shots")
	if at >= 0 and DisplayServer.get_name() != "headless":
		_shots = args[at + 1]
		DirAccess.make_dir_recursive_absolute(_shots)
	_boot = preload("res://core/boot.tscn").instantiate() as AppRoot
	add_child(_boot)
	QuestAchievementFixtures.established_start()
	# The real cursor over a rendered window can take a click.
	for attempt in 5:
		await _frames(15)
		if GameSession.phase == GameSession.Phase.MENU:
			await InputProbe.click(self, _boot.new_game_button)
	await _arrive(&"settlement")
	_ui = _boot.get_node("UILayer/QuestInterface") as QuestInterface
	_service = _ui._service
	GameSession.subscribe_gameplay_events(_count)
	GameSession.player_died.connect(func(_peer: int, _result: RespawnResult) -> void: _deaths += 1)
	var system := GameSession.get_achievement_system()
	system.achievement_unlocked.connect(func(_player: StringName, id: StringName, _cause: int) -> void:
		_unlock_log.append("%s at %.0f s" % [id, _ticks / 60.0]))
	await _play()
	_check(_finished, "the whole story was played")
	for code: int in _held.keys():
		_key(code, false)
	print("PLAYTHROUGH EXPEDITIONS ", JSON.stringify(_expeditions))
	print("PLAYTHROUGH UNLOCKS ", JSON.stringify(_unlock_log))
	print("PLAYTHROUGH TOTAL seconds=%.0f deaths=%d meals=%d" % [_ticks / 60.0, _deaths, _meals])
	print("PLAYTHROUGH FACTS ", JSON.stringify(_facts))
	_boot.queue_free()
	await _frames(2)
	SceneRouter.register_world_layer(null)
	await _settle_audio()
	print("PRODUCTION PLAYTHROUGH %s" % ("FAIL" if _failed else "PASS"))
	get_tree().quit(1 if _failed else 0)

func _count(event: GameplayEvent) -> void:
	var key := "%s:%s" % [T.keys()[event.type], event.target_id]
	_facts[key] = _facts.get(key, 0) + event.amount

# The story -------------------------------------------------------------------

func _play() -> void:
	if not await _open_milo():
		return
	await _shot("01-milo-offers")
	for id: StringName in [&"sewer_route_survey", &"sewer_supplies", &"berry_supplies", &"frog_hunter", &"moss_supply_request"]:
		if not await _choose(id, "DIALOGUE_ACCEPT"):
			return
	_check(_service.quest_view(&"forest_pathfinder").status == &"LOCKED", "the forest quest waits for the sewer reward")
	await _shot("02-milo-after-accepting")
	await _leave_dialogue()
	await _shot("03-first-toast")
	_ui._track(&"sewer_route_survey")
	# One beetle lives in the drain, so two visits finish its quest.
	var visits := 0
	while not _service.quest_view(&"sewer_route_survey").completed and visits < 4:
		var visit := visits
		visits += 1
		if not await _trip(_sewer.bind("04-sewer" if visit == 0 else "")):
			return
	_check(_service.quest_view(&"sewer_route_survey").status == &"REPORT_REQUIRED", "both survey goals are met over %d visits" % visits)
	if not await _report_and_claim(&"sewer_route_survey", {&"water_drop": 2, &"berry": 2}):
		return
	_check(_service.quest_view(&"forest_pathfinder").can_accept, "the sewer reward opens the forest quest")
	if not await _choose(&"forest_pathfinder", "DIALOGUE_ACCEPT"):
		return
	await _leave_dialogue()
	_ui._track(&"forest_pathfinder")
	if not await _upgrade_and_craft():
		return
	var forest := 0
	while not _service.quest_view(&"forest_pathfinder").completed and forest < 5:
		forest += 1
		if not await _trip(_forest.bind("10-forest-%d" % forest)):
			return
	_check(_service.quest_view(&"forest_pathfinder").status == &"REPORT_REQUIRED", "the staged quest finishes over %d forest expeditions" % forest)
	if not await _report_and_claim(&"forest_pathfinder", {&"mushroom_stew": 2, &"water_drop": 2}):
		return
	await _finish_side_quests()
	var trips := 0
	while (_service.quest_view(&"moss_supply_request").claimed_count < 3 or not _unlocked(&"resource_collector")) and trips < 8:
		trips += 1
		if not await _trip(_forest.bind("")):
			return
		await _finish_side_quests()
	_check(_service.quest_view(&"moss_supply_request").claimed_count >= 3, "the repeatable quest pays a third run")
	_check(_service.quest_view(&"frog_hunter").reward_claimed and _service.quest_view(&"berry_supplies").reward_claimed, "both one-time side quests are paid")
	await _keep_fed()
	if not await _seed_return():
		return
	if not await _wait_out_survival():
		return
	_trip_deaths = _deaths
	for id in _service.definition_ids(true):
		_check(_unlocked(id), "play alone unlocks %s" % id)
	await _claim_achievements()
	_finished = true

func _finish_side_quests() -> void:
	if _ui._page != QuestInterface.Page.DIALOGUE and not await _open_milo():
		return
	for id: StringName in [&"berry_supplies", &"frog_hunter", &"sewer_supplies"]:
		var view := _service.quest_view(id)
		if view.completed and not view.reported:
			await _choose(id, "DIALOGUE_REPORT")
		if _service.quest_view(id).claim_available:
			await _choose(id, "DIALOGUE_CLAIM")
	var moss := _service.quest_view(&"moss_supply_request")
	if moss.claim_available:
		await _choose(&"moss_supply_request", "DIALOGUE_CLAIM")
		var again := _service.quest_view(&"moss_supply_request")
		_check(again.run == moss.run and again.claimed_count == moss.claimed_count + 1 and again.completion_count == moss.completion_count,
			"run %d is claimed once" % moss.run)
		await _choose(&"moss_supply_request", "DIALOGUE_ACCEPT_AGAIN")
		again = _service.quest_view(&"moss_supply_request")
		_check(again.run == moss.run + 1 and again.objectives[0].progress == 0 and again.completion_count == moss.completion_count, "run %d starts empty" % again.run)
		if again.run == 3:
			await _leave_dialogue()
			await _journal(KEY_K, &"moss_supply_request", "16-repeat-run-3")
	await _leave_dialogue()

func _report_and_claim(id: StringName, reward: Dictionary) -> bool:
	if not await _open_milo() or not await _choose(id, "DIALOGUE_REPORT"):
		return false
	await _shot("08-reported-%s" % id)
	var storage := GameSession.settlement.storage
	var before := {}
	for item: StringName in reward:
		before[item] = storage.count(item)
	var collected := _facts.duplicate()
	if not await _choose(id, "DIALOGUE_CLAIM"):
		return false
	for item: StringName in reward:
		_check(storage.count(item) == before[item] + reward[item], "%s reaches shared storage" % item)
	_check(_facts == collected, "a reward is not a gathering event")
	await _shot("09-claimed-%s" % id)
	return not _failed

func _upgrade_and_craft() -> bool:
	if not await _interact(&"workbench"):
		return false
	var hud := _boot.get_node("UILayer/GameHUD")
	await InputProbe.click(self, hud.upgrade_buttons[&"workbench"])
	_check(GameSession.settlement.facility_levels[&"workbench"] == 1, "the salvage pays for the workbench")
	for recipe_id: StringName in hud.craft_buttons:
		var button: Button = hud.craft_buttons[recipe_id]
		if recipe_id == &"stew_recipe" or (recipe_id == &"field_gear_recipe" and not _unlocked(&"first_craft")):
			await InputProbe.click(self, button)
			await _frames(4)
	await InputProbe.key(self, KEY_TAB)
	if not _unlocked(&"first_craft"):
		print("PLAYTHROUGH NOTE crafting waits for more moss")
	return not _failed

func _seed_return() -> bool:
	if not await _enter_sewer():
		return false
	var seeds := GameSession.get_local_player().inventory.count(&"return_seed")
	_tap(KEYS.quick)
	await _frames(40)
	_hold(KEYS.right, true)
	await _frames(10)
	_hold(KEYS.right, false)
	await _frames(20)
	_check(_actor().return_channel == 0.0 and GameSession.get_local_player().inventory.count(&"return_seed") == seeds \
		and _service.achievement_view(&"emergency_escape").concealed, "moving cancels the seed and reveals nothing")
	_tap(KEYS.quick)
	await _wait(func() -> bool: return SceneRouter.current_world_id() == &"settlement", 400, "holding still brings the player home")
	_check(GameSession.get_local_player().inventory.count(&"return_seed") == seeds - 1 and _unlocked(&"emergency_escape"), "the spent seed unlocks the hidden achievement")
	await _frames(40)
	await _shot("17-seed-toast")
	return not _failed

## Time alive on expeditions counts wherever it is spent: the rest is waited out
## at the drain's entrance.
func _wait_out_survival() -> bool:
	for attempt in 10:
		if _unlocked(&"expedition_survivor"):
			break
		if not await _trip(_idle):
			return false
	return not _failed

func _idle() -> bool:
	if not await _enter_sewer():
		return false
	var record := _begin(&"sewer_region (waiting)")
	for second in 90:
		await _frames(60)
		if _unlocked(&"expedition_survivor") or _died():
			break
	for id: StringName in [&"roadside_3", &"roadside_2", &"roadside_1"]:
		if not await _interact(ExpeditionRoute.WEST) or not await _arrive(PlayerWorldState.adventure_world_id(id)):
			return false
	if not await _interact(&"roadside_return") or not await _arrive(&"settlement"):
		return false
	_end(record)
	return true

## Eats and drinks from the bag with the HUD buttons, as a player would.
func _keep_fed() -> void:
	var state := GameSession.get_local_player()
	for entry: Array in [[&"berry", "hunger", 0], [&"water_drop", "thirst", 1]]:
		while state.survival.get(entry[1]) < 60.0 and state.inventory.count(entry[0]) > 0:
			var before: int = state.inventory.count(entry[0])
			await InputProbe.click(self, _boot.get_node("UILayer/GameHUD").direct_player_buttons[entry[2]])
			await _frames(2)
			if not _check(state.inventory.count(entry[0]) == before - 1, "the HUD button uses one %s" % entry[0]):
				return
			_meals += 1

func _claim_achievements() -> void:
	await _journal(KEY_L, &"field_veteran", "18-achievements-pending")
	var bag := GameSession.get_local_player().inventory
	for entry: Array in [[&"first_hunt", &"berry", 2], [&"field_veteran", &"mushroom_stew", 1]]:
		await _press(KEY_L)
		var before := bag.count(entry[1])
		for index in _ui._achievements._visible_rows.size():
			if _ui._achievements._visible_rows[index].id == entry[0]:
				_ui._achievements._select(index)
				break
		await _frames(2)
		for button: Button in _ui._achievements.find_children("*", "Button", true, false):
			if button.text == "ACHIEVEMENT_CLAIM_REWARD":
				await InputProbe.click(self, button)
				break
		await _frames(3)
		_check(bag.count(entry[1]) == before + entry[2] and _service.achievement_view(entry[0]).reward_status == AchievementState.RewardStatus.CLAIMED,
			"%s is paid into the bag" % entry[0])
		await _shot("19-achievement-claimed-%s" % entry[0])
		await _press(KEY_ESCAPE)

# Expeditions -----------------------------------------------------------------

func _trip(expedition: Callable) -> bool:
	await _keep_fed()
	_trip_deaths = _deaths
	_in_trip = true
	var finished: bool = await expedition.call()
	_in_trip = false
	if finished:
		return _check(not _died(), "a finished expedition ends alive")
	if _failed:
		return false
	for code: int in _held.keys():
		_hold(code, false)
	var record: Dictionary = _expeditions.pop_back() if not _expeditions.is_empty() and _expeditions.back().has("at") else {}
	_trip_deaths = _deaths
	if not await _arrive(&"settlement"):
		return false
	_check(GameSession.get_local_player().health == 100.0, "a new life starts healthy")
	if not record.is_empty():
		_end(record, true)
	return true

func _died() -> bool:
	return _deaths > _trip_deaths

func _begin(region: StringName) -> Dictionary:
	var state := GameSession.get_local_player()
	# Kept on the list until the trip ends, so a death can still be recorded.
	_expeditions.append({"region": region, "at": _ticks, "facts": _facts.duplicate(), "hunger": state.survival.hunger, "thirst": state.survival.thirst, "health": state.health})
	return _expeditions.back()

func _end(record: Dictionary, died := false) -> void:
	_expeditions.erase(record)
	var state := GameSession.get_local_player()
	var gained := {}
	for key in _facts:
		if _facts[key] != record.facts.get(key, 0) and not key.begins_with("SURVIVE"):
			gained[key] = _facts[key] - record.facts.get(key, 0)
	_expeditions.append({"region": record.region, "seconds": snappedf((_ticks - record.at) / 60.0, 0.1), "hunger_spent": snappedf(record.hunger - state.survival.hunger, 0.1),
		"thirst_spent": snappedf(record.thirst - state.survival.thirst, 0.1), "health_lost": snappedf(record.health - state.health, 0.1), "facts": gained, "died": died})

func _enter_sewer() -> bool:
	if not await _interact(&"sewer_gate"):
		return false
	for road in ExpeditionRoute.ROADS:
		if not await _arrive(PlayerWorldState.adventure_world_id(road)) or not await _interact(ExpeditionRoute.forward_passage(road)):
			return false
	return await _arrive(&"adventure:sewer_region")

func _sewer(shot: String) -> bool:
	if not await _enter_sewer():
		return false
	var record := _begin(&"sewer_region")
	# Rope, west cache, rope again, middle cache, then down on the east side.
	if not await _climb(600.0, 395.0) or not await _leap(KEYS.left, 429.0, 300.0, 540.0) or not await _interact(&"scrap_cache_a"):
		return false
	if not await _walk(520.0):
		return false
	# Stepping off the ledge falls past the rope; a jump would pass over it.
	_hold(KEYS.right, true)
	_hold(KEYS.up, true)
	await _wait(func() -> bool: return _actor().movement.mode == MovementComponent.Mode.CLIMB, 120, "the rope is caught again")
	_hold(KEYS.right, false)
	_hold(KEYS.up, false)
	if _failed or _died() or not await _climb(600.0, 385.0) or not await _leap(KEYS.right, 339.0, 655.0, 865.0) or not await _interact(&"scrap_cache_b"):
		return false
	if not await _walk(850.0) or not await _leap(KEYS.right, 439.0, 965.0, 1195.0) or not await _interact(&"berry_drop"):
		return false
	if not await _walk(1225.0):
		return false
	await _fight_all(600.0)
	if shot:
		await _shot(shot + "-tracker")
	await _pick_up_loot()
	if not await _climb(1370.0, 204.0):
		return false
	_hold(KEYS.up, true)
	await _wait(func() -> bool: return _grounded() and _actor().global_position.y < 230.0, 240, "the ladder leads onto its landing")
	_hold(KEYS.up, false)
	if not await _interact(&"sewer_ladder") or not await _arrive(&"settlement"):
		return false
	_end(record)
	return true

func _forest(shot: String) -> bool:
	if not await _interact(&"forest_gate") or not await _arrive(&"adventure:forest_region"):
		return false
	var record := _begin(&"forest_region")
	if not await _hop(455.0, KEYS.right, 487.0, 520.0, 760.0):
		return false
	await _fight_all(500.0)
	if not await _interact(&"forest_berry_ledge"):
		return false
	await _pick_up_loot()
	if shot:
		await _shot(shot + "-berries")
	for goal in [1390.0]:
		if not await _walk(goal):
			return false
	if not await _climb_route(1) or not await _interact(&"forest_moss_root"):
		return false
	if not await _climb_route(3) or not await _walk(2180.0) or not await _interact(&"forest_berry_overlook"):
		return false
	if shot:
		await _shot(shot + "-stage")
	# Frogs count only from the second stage, so the fight comes after gathering.
	if not await _walk(2085.0):
		return false
	await _fight_all()
	await _pick_up_loot()
	if not await _climb_route(3) or not await _walk(2290.0):
		return false
	await _frames(5)
	if shot:
		await _shot(shot + "-overlook")
	if not await _interact(&"forest_overlook") or not await _arrive(&"settlement"):
		return false
	_end(record)
	return true

func _climb_route(last: int) -> bool:
	for attempt in 12:
		var at := -1
		for index in FOREST_ROUTE.size():
			if _on(FOREST_ROUTE[index]):
				at = index
		if at >= last:
			return true
		var next: Array = FOREST_ROUTE[at + 1]
		if _died() or _actor() == null:
			return _check(false, "climbing the forest route")
		if at < 0 and _actor().global_position.x > 1400.0 and not await _walk(1370.0):
			return false
		await _hop((FOREST_ROUTE[at][2] - 14.0) if at >= 0 else 1395.0, KEYS.right, next[0], next[1], next[2], false)
	return _check(false, "the forest route to step %d can be climbed" % last)

func _on(platform: Array) -> bool:
	var actor := _actor()
	return actor != null and actor.is_on_floor() and absf(actor.global_position.y - (platform[0] - FEET)) < 6.0 \
		and actor.global_position.x > platform[1] - 16.0 and actor.global_position.x < platform[2] + 16.0

# Movement ----------------------------------------------------------------------

func _actor() -> PlayerActor:
	return NetworkManager.authoritative_actor(GameSession.get_local_peer_id())

func _grounded() -> bool:
	return _actor().is_on_floor()

func _alive(enemy: EnemyAgent) -> bool:
	return is_instance_valid(enemy) and not enemy._death_resolved and enemy.current_state_id != &"dead"

func _walk(x: float, limit := 900) -> bool:
	var stuck := 0
	var last := INF
	for tick in limit:
		var actor := _actor()
		if _died() or actor == null:
			break
		var distance := x - actor.global_position.x
		if absf(distance) < _reach:
			_hold(KEYS.left, false)
			_hold(KEYS.right, false)
			await _frames(6)
			return true
		_hold(KEYS.right, distance > 0.0)
		_hold(KEYS.left, distance < 0.0)
		# An enemy in the way has to be fought, a step has to be jumped.
		if tick % 20 == 0:
			stuck = stuck + 1 if absf(actor.global_position.x - last) < 3.0 else 0
			last = actor.global_position.x
			var enemy := _nearest_enemy(70.0)
			if enemy != null:
				_hold(KEYS.left, false)
				_hold(KEYS.right, false)
				await _fight(enemy)
			elif stuck > 0:
				_tap(KEYS.jump)
		await get_tree().physics_frame
	_hold(KEYS.left, false)
	_hold(KEYS.right, false)
	return _check(false, "walking to %.0f from %s" % [x, _actor().global_position if _actor() else Vector2.INF])

## Walks to a take-off point and jumps towards a platform.
func _hop(from: float, side: int, top: float, left: float, right: float, required := true) -> bool:
	for attempt in (6 if required else 1):
		if not await _walk(from - 40.0 if side == KEYS.right else from + 40.0):
			return false
		_hold(side, true)
		for tick in 60:
			await get_tree().physics_frame
			if _died() or _actor() == null:
				return _check(false, "jumping onto the platform at %.0f" % top)
			if (_actor().global_position.x >= from) if side == KEYS.right else (_actor().global_position.x <= from):
				break
		if await _leap(side, top, left, right, false):
			return true
	return _check(false, "jumping onto the platform at %.0f" % top) if required else false

## Jumps now, steering until the feet stand on the platform.
func _leap(side: int, top: float, left: float, right: float, required := true) -> bool:
	_hold(side, true)
	_tap(KEYS.jump)
	await _frames(8)
	for tick in 150:
		var actor := _actor()
		if _died() or actor == null:
			return _check(false, "landing on %.0f" % top)
		if actor.global_position.x > left + 20.0 and side == KEYS.right or actor.global_position.x < right - 20.0 and side == KEYS.left:
			_hold(side, false)
		if actor.is_on_floor():
			break
		await get_tree().physics_frame
	_hold(side, false)
	await _frames(6)
	var landed := _on([top, left, right])
	return _check(landed, "landing on %.0f, at %s" % [top, _actor().global_position if _actor() else Vector2.INF]) if required else landed

func _climb(x: float, y: float) -> bool:
	if _actor().movement.mode != MovementComponent.Mode.CLIMB:
		if not await _walk(x):
			return false
	_hold(KEYS.up, true)
	await _wait(func() -> bool: return _actor().global_position.y <= y + 3.0 or (_grounded() and _actor().global_position.y < 400.0), 900, "climbing to %.0f" % y)
	_hold(KEYS.up, false)
	await _frames(2)
	return not _failed and not _died()

# Fighting and gathering --------------------------------------------------------

func _nearest_enemy(reach: float, west := -INF) -> EnemyAgent:
	var found: EnemyAgent
	if _died() or _actor() == null:
		return null
	for node in get_tree().get_nodes_in_group(&"enemy"):
		var enemy := node as EnemyAgent
		if enemy == null or not _alive(enemy) or enemy.global_position.x < west:
			continue
		var offset := enemy.global_position - _actor().global_position
		if absf(offset.x) < reach and absf(offset.y) < 60.0 and (found == null \
				or absf(offset.x) < absf(found.global_position.x - _actor().global_position.x)):
			found = enemy
	return found

func _fight_all(reach := 420.0) -> void:
	await _frames(20)
	for round_index in 6:
		var enemy := _nearest_enemy(reach)
		if enemy == null:
			return
		await _fight(enemy)

func _fight(enemy: EnemyAgent) -> void:
	for tick in 900:
		if not _alive(enemy) or _actor() == null:
			break
		var offset := enemy.global_position - _actor().global_position
		if absf(offset.x) > 520.0:
			break
		var side: int = KEYS.right if offset.x > 0.0 else KEYS.left
		if absf(offset.x) > 44.0:
			_hold(side, true)
			_hold(KEYS.left if side == KEYS.right else KEYS.right, false)
		else:
			# Turn with one step, then swing.
			_hold(KEYS.left, false)
			_hold(KEYS.right, false)
			if signf(_actor().facing) != signf(offset.x):
				_hold(side, true)
				await _frames(2)
				_hold(side, false)
			if tick % 6 == 0:
				_tap(KEYS.attack)
		await get_tree().physics_frame
	_hold(KEYS.left, false)
	_hold(KEYS.right, false)
	await _frames(45)

func _pick_up_loot() -> void:
	for round_index in 6:
		if _died() or _actor() == null:
			return
		var loot: LootActor
		for node in _boot.world_layer.get_child(0).get_children():
			if node is LootActor and node.claim_state == LootActor.ClaimState.AVAILABLE and absf(node.global_position.y - _actor().global_position.y) < 60.0 \
					and absf(node.global_position.x - _actor().global_position.x) < 420.0:
				loot = node
		if loot == null:
			return
		if not await _walk(loot.global_position.x):
			return
		if is_instance_valid(loot):
			await _use(loot)

func _interact(id: StringName) -> bool:
	var target: InteractionTarget
	if _died() or _actor() == null:
		return _check(false, "%s is reached alive" % id)
	for node in _boot.world_layer.get_child(0).get_children():
		if node is InteractionTarget and node.interaction_id == id:
			target = node
	if not _check(target != null, "%s is in this world" % id):
		return false
	if not target.is_in_range(_actor()) and not await _walk(target.global_position.x):
		return false
	return await _use(target) if is_instance_valid(target) else _check(false, "%s stays in this world" % id)

func _use(target: InteractionTarget) -> bool:
	# Dropped loot is offered before anything it lies on.
	for attempt in 4:
		await _frames(3)
		if _died() or _actor() == null or not is_instance_valid(target):
			return _check(false, "a target stays usable")
		var first := _actor().interaction.current_target as LootActor
		if first == null or first == target:
			break
		_tap(KEYS.use)
	if not await _wait(func() -> bool: return _actor().interaction.current_target == target and _grounded(), 120, "%s is selected" % target.interaction_id):
		return false
	_tap(KEYS.use)
	await _frames(6)
	return true

func _arrive(world: StringName) -> bool:
	var arrived := await _wait(func() -> bool: return SceneRouter.current_world_id() == world and _actor() != null and _grounded(), 600, "arriving at %s" % world)
	await _frames(10)
	return arrived

# Screens -------------------------------------------------------------------------

func _open_milo() -> bool:
	if not await _interact(&"milo"):
		return false
	return await _wait(func() -> bool: return _ui._approved and not _ui._commands.busy, 120, "Milo answers")

## Clicks one dialogue button and waits for what it does. A click may miss while
## the list is still scrolling; only the quest changing counts.
func _choose(id: StringName, caption: String) -> bool:
	var title := QuestDisplay.name_for(id)
	var before := _progress_of(id)
	for attempt in 6:
		for frame in 3:
			await get_tree().process_frame
		var button := _dialogue_button(title, caption)
		if button == null:
			break
		for step in 10:
			if _ui._dialogue.get_global_rect().encloses(button.get_global_rect()):
				break
			_ui._dialogue.ensure_control_visible(button)
			await get_tree().process_frame
			await get_tree().process_frame
		if not is_instance_valid(button):
			continue
		await InputProbe.click(self, button)
		await _wait(func() -> bool: return not _ui._commands.busy, 120, "%s: %s is answered" % [title, caption])
		if _progress_of(id) != before:
			return true
		print("PLAYTHROUGH RETRY '%s' for %s: %s" % [caption, title, _ui._status.text])
	return _check(false, "Milo's '%s' works for %s" % [caption, title])

func _progress_of(id: StringName) -> Array:
	var view := _service.quest_view(id)
	return [view.run, view.reported, view.claimed_count]

func _dialogue_button(title: String, caption: String) -> Button:
	for button: Button in _ui._dialogue.find_children("*", "Button", true, false):
		if button.text == caption and not button.disabled and button.is_visible_in_tree() \
				and button.get_parent().find_children("*", "Label", false, false).any(func(label: Label) -> bool: return label.text == title):
			return button
	return null

func _leave_dialogue() -> void:
	if _ui._page != QuestInterface.Page.CLOSED:
		await _press(KEY_ESCAPE)
		await _frames(3)

func _journal(code: Key, id: StringName, shot: String) -> void:
	await _press(code)
	var panel := _ui._quests if code == KEY_K else _ui._achievements
	for index in panel._visible_rows.size():
		if panel._visible_rows[index].id == id:
			panel._select(index)
	await _frames(3)
	await _shot(shot)
	await _press(KEY_ESCAPE)

func _unlocked(id: StringName) -> bool:
	return _service.unlock_causes().has(id)

# Input and timing ------------------------------------------------------------------

func _key(code: int, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code as Key
	event.keycode = code as Key
	event.pressed = pressed
	Input.parse_input_event(event)

func _hold(code: int, pressed: bool) -> void:
	if _held.get(code, false) != pressed:
		_held[code] = pressed
		_key(code, pressed)

func _tap(code: int) -> void:
	_key(code, true)
	_key(code, false)

func _press(code: Key) -> void:
	await InputProbe.key(self, code)

## The freed world's playbacks leave the AudioServer on the audio thread's next
## mix, and quit() does not wait for it (docs/testing.md). --fixed-fps outruns
## real time, so this waits on the wall clock instead of a SceneTree timer.
func _settle_audio() -> void:
	var deadline := Time.get_ticks_msec() + 150
	while Time.get_ticks_msec() < deadline:
		await get_tree().process_frame

func _frames(count: int) -> void:
	for frame in count:
		await get_tree().physics_frame

func _wait(condition: Callable, limit: int, label: String) -> bool:
	for tick in limit:
		if _died():
			break
		if condition.call():
			return true
		await get_tree().physics_frame
	return _check(not _died() and condition.call(), label)

func _shot(label: String) -> void:
	if _shots.is_empty():
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_shots.path_join(label + ".png"))

func _check(value: bool, label: String) -> bool:
	if not value:
		# Only a trip may be cut short by a death; _trip() settles it.
		if _died() and _in_trip:
			return false
		if not _failed:
			push_error("PLAYTHROUGH: %s (t=%.0f s, at %s, world %s)" % [label, _ticks / 60.0, _actor().global_position if _actor() else Vector2.INF, SceneRouter.current_world_id()])
		_failed = true
	return value
