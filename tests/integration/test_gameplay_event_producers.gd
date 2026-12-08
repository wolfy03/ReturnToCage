extends RefCounted
## STEP 5-1: every shipped result reports exactly one GameplayEvent per committed
## execution through GameSession.report_gameplay_event(), and a rejected,
## repeated or partial execution reports nothing more than what committed.
## Offline authority; the multiplayer return-item and per-player finish paths
## are covered by the ENet authority probe.

const T := QuestObjectiveDefinition.ObjectiveType

var _events: Array[Array] = []

func run(t: Node) -> void:
	NetworkManager.leave_game()
	_test_existing_producers(t)
	_test_craft(t)
	_test_use_item(t)
	_test_adventure_completion_and_survival(t)
	_test_death(t)
	GameSession.start_new_game()

## A new game installs a new dispatcher, so the observer subscribes again.
func _new_game() -> void:
	GameSession.start_new_game()
	GameSession.subscribe_gameplay_events(func(event: GameplayEvent) -> void:
		_events.append([event.type, event.actor_player_id, event.target_id, event.amount]))
	_events.clear()

func _take() -> Array[Array]:
	var taken := _events.duplicate()
	_events.clear()
	return taken

func _of_type(events: Array[Array], type: int) -> Array[Array]:
	var result: Array[Array] = []
	for event in events:
		if event[0] == type:
			result.append(event)
	return result

func _local() -> StringName:
	return GameSession.get_local_player_id()

func _test_existing_producers(t: Node) -> void:
	_new_game()
	var local := _local()
	GameSession.settlement.storage.add_item(&"rusty_scrap", 3)
	_take()
	t.assert_true(GameSession.upgrade_facility(&"workbench"), "the workbench upgrade commits")
	t.assert_equal(_take(), [[T.UPGRADE_FACILITY, local, &"workbench", 1]], "UPGRADE_FACILITY: one fact per committed upgrade")
	t.assert_true(not GameSession.upgrade_facility(&"workbench"), "a second upgrade past the maximum is refused")
	t.assert_equal(_take(), [], "UPGRADE_FACILITY: a refused upgrade reports nothing")

	t.assert_true(GameSession.request_adventure_from_exit(&"sewer_gate", &"sewer_region") != null, "an expedition starts")
	_take()
	GameSession.collect_adventure_loot(&"rusty_scrap", 2)
	t.assert_equal(_take(), [[T.COLLECT_ITEM, local, &"rusty_scrap", 2]], "COLLECT_ITEM: the committed quantity")
	GameSession.record_enemy_kill(&"sewer_beetle")
	t.assert_equal(_take(), [[T.KILL_ENEMY, local, &"sewer_beetle", 1]], "KILL_ENEMY: one fact per kill")
	GameSession.record_enemy_kill(&"sewer_beetle", &"")
	t.assert_equal(_take(), [], "KILL_ENEMY: an environment kill without a contributor reports nothing")
	GameSession.discover_escape(&"sewer_ladder")
	t.assert_equal(_take(), [[T.DISCOVER_POINT, local, &"sewer_ladder", 1]], "DISCOVER_POINT: the first discovery")
	GameSession.discover_escape(&"sewer_ladder")
	t.assert_equal(_take(), [], "DISCOVER_POINT: a repeated discovery reports nothing")

func _test_craft(t: Node) -> void:
	_new_game()
	var local := _local()
	var storage := GameSession.settlement.storage
	storage.add_item(&"moss_fiber", 2)
	storage.add_item(&"rusty_scrap", 1)
	_take()
	var bag := GameSession.get_player_state_by_player_id(local).inventory
	var revision_signals := [0]
	var on_bag := func() -> void: revision_signals[0] += 1
	bag.changed.connect(on_bag)
	t.assert_true(GameSession.execute_craft_command(&"field_gear_recipe", local).success, "field gear crafts into the owner's bag")
	bag.changed.disconnect(on_bag)
	t.assert_equal(_of_type(_take(), T.CRAFT_ITEM), [
		[T.CRAFT_ITEM, local, &"leaf_hat", 1], [T.CRAFT_ITEM, local, &"acorn_necklace", 1], [T.CRAFT_ITEM, local, &"seed_ring", 1],
	], "CRAFT_ITEM: one fact per output item with its quantity")
	t.assert_equal(revision_signals[0], 1, "the owner's bag publishes the crafted items once, after the facts")
	t.assert_true(not GameSession.execute_craft_command(&"field_gear_recipe", local).success, "a craft without inputs is refused")
	t.assert_equal(_take(), [], "CRAFT_ITEM: a refused craft reports nothing")
	t.assert_true(not GameSession.execute_craft_command(&"stew_recipe", local).success, "a craft below the facility level is refused")
	t.assert_equal(_take(), [], "CRAFT_ITEM: a locked recipe reports nothing")

func _test_use_item(t: Node) -> void:
	_new_game()
	var local := _local()
	var berries := GameSession.player.inventory.count(&"berry")
	_take()
	t.assert_true(GameSession.execute_use_item_command(GameSession.get_local_peer_id(), &"berry", null, null).success, "a berry is used")
	t.assert_equal(_take(), [[T.USE_ITEM, local, &"berry", 1]], "USE_ITEM: one fact per committed use")
	t.assert_equal(GameSession.player.inventory.count(&"berry"), berries - 1, "the berry was consumed once")
	t.assert_true(not GameSession.execute_use_item_command(GameSession.get_local_peer_id(), &"twig_sword", null, null).success,
		"equipment cannot be used")
	t.assert_true(not GameSession.execute_use_item_command(GameSession.get_local_peer_id(), &"return_seed", null, null).success,
		"a return seed is not a quick-use item")
	GameSession.player.inventory.remove_item(&"berry", GameSession.player.inventory.count(&"berry"))
	t.assert_true(not GameSession.execute_use_item_command(GameSession.get_local_peer_id(), &"berry", null, null).success,
		"a missing item cannot be used")
	t.assert_equal(_take(), [], "USE_ITEM: refused uses report nothing")

func _test_adventure_completion_and_survival(t: Node) -> void:
	_new_game()
	var local := _local()
	GameSession._accumulate_survival(30.0)
	t.assert_equal(_take(), [], "SURVIVE_DURATION: time in the settlement is not counted")
	t.assert_true(GameSession.request_adventure_from_exit(&"sewer_gate", &"sewer_region") != null, "an expedition starts")
	_take()
	for step in [4.5, 4.5, 4.5]:
		GameSession._accumulate_survival(step)
	t.assert_equal(_take(), [[T.SURVIVE_DURATION, local, &"survive_seconds", 13]], "SURVIVE_DURATION: whole seconds in one batch at 10 s")
	GameSession._accumulate_survival(2.75)
	t.assert_equal(_take(), [], "SURVIVE_DURATION: below the batch size nothing is reported yet")
	GameSession.finish_adventure(AdventureSession.Result.NORMAL_ESCAPE)
	var finished := _take()
	t.assert_equal(_of_type(finished, T.SURVIVE_DURATION), [[T.SURVIVE_DURATION, local, &"survive_seconds", 3]],
		"SURVIVE_DURATION: a successful escape flushes the whole seconds and drops the fraction")
	t.assert_equal(_of_type(finished, T.COMPLETE_ADVENTURE), [[T.COMPLETE_ADVENTURE, local, &"sewer_region", 1]],
		"COMPLETE_ADVENTURE: one fact for the escaped region")
	GameSession._accumulate_survival(15.0)
	t.assert_equal(_take(), [], "SURVIVE_DURATION: nothing accrues after the return")

func _test_death(t: Node) -> void:
	_new_game()
	GameSession.set_difficulty(&"normal")
	var local := _local()
	t.assert_true(GameSession.request_adventure_from_exit(&"sewer_gate", &"sewer_region") != null, "an expedition starts for the death check")
	_take()
	GameSession._accumulate_survival(6.4)
	var peer := GameSession.get_local_peer_id()
	var life := GameSession.get_player_runtime(peer).life_id
	var first := GameSession.handle_player_death(peer, GameSession.player.last_safe_position, life)
	var died := _take()
	t.assert_equal(_of_type(died, T.PLAYER_DEATH), [[T.PLAYER_DEATH, local, &"player_death", 1]], "PLAYER_DEATH: the first resolution reports once")
	t.assert_equal(_of_type(died, T.SURVIVE_DURATION), [[T.SURVIVE_DURATION, local, &"survive_seconds", 6]],
		"SURVIVE_DURATION: time until the death is reported before it")
	t.assert_equal(_of_type(died, T.COMPLETE_ADVENTURE), [], "COMPLETE_ADVENTURE: a death completes nothing")
	t.assert_true(GameSession.handle_player_death(peer, GameSession.player.last_safe_position, life) == first,
		"a repeated death callback returns the cached result")
	t.assert_true(not GameSession.handle_player_death(peer, GameSession.player.last_safe_position, life + 7).success,
		"a retired life's callback is ignored")
	t.assert_equal(_take(), [], "PLAYER_DEATH: repeated and retired callbacks report nothing")
	GameSession.complete_respawn(peer)
