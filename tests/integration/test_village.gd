extends RefCounted

const InputProbe := preload("res://tests/integration/test_inventory_windows.gd")
const A := QuestIntentCommand.Action
const STONE := VillageTradeService.CURRENCY
const NOTE := &"village_message"
const PICK := &"village_berries"

var _t: Node
var _ui: QuestInterface
var _actor: PlayerActor
var _service: QuestReplicationService

func run(t: Node) -> void:
	_t = t
	_boundaries()
	var boot := preload("res://core/boot.tscn").instantiate() as AppRoot
	t.add_child(boot)
	await t.get_tree().process_frame
	await InputProbe.click(t, boot.new_game_button)
	_ui = boot.get_node("UILayer/QuestInterface")
	_service = _ui._service
	var entered := NetworkManager.request_enter_region(&"forest_gate", &"forest_region")
	t.assert_true(entered.success, "visit the village via the real forest")
	await InputProbe._frames(t)
	_actor = NetworkManager.authoritative_actor(GameSession.get_local_peer_id())
	if entered.success and _actor != null:
		await _visit()
	else:
		t.assert_true(false, "village visitor spawned")
	boot.queue_free()
	await t.get_tree().process_frame
	SceneRouter.register_world_layer(null)
	GameSession.start_new_game()

func _boundaries() -> void:
	var bag := InventoryModel.new(1, Callable(ContentRegistry, "get_item"))
	bag.add_item(&"berry", 2)
	var before := bag.to_slot_dict()
	for id in [&"return_seed", &"twig_sword", STONE, &"unknown"]:
		_t.assert_true(not VillageTradeService.exchange(bag, id, false).success, "no sale outside the list")
	_t.assert_true(not VillageTradeService.exchange(bag, &"berry", true).success, "cannot buy without stones")
	_t.assert_true(not VillageTradeService.exchange(bag, &"berry", false).success, "sale needs room for change")
	_t.assert_equal(bag.to_slot_dict(), before, "failed trades preserve every slot")
	bag.remove_item(&"berry", 1)
	_t.assert_true(VillageTradeService.exchange(bag, &"berry", false).success and bag.count(STONE) == 1,
		"a sale may reuse the emptied slot")
	var payload := QuestIntentCommand.make(A.BUY, &"berry", 1, 7, &"adventure:forest_region", 1).to_payload()
	_t.assert_true(not QuestIntentCommand.from_payload(payload).error_message.is_empty(), "trades cannot carry a run")
	payload.expected_run = 0
	payload.price = 0
	_t.assert_true(not QuestIntentCommand.from_payload(payload).error_message.is_empty(), "clients cannot set prices")

func _talk(id: StringName) -> void:
	_ui.close()
	var target := _actor.get_parent().get_node(NodePath(id)) as InteractionTarget
	_actor.global_position = target.global_position
	_actor.velocity = Vector2.ZERO
	_actor.movement.depth = target.gather_depth
	for frame in 5:
		await _t.get_tree().physics_frame
	await InputProbe._frames(_t)
	_t.assert_equal(_actor.interaction.current_target, target, "resident in reach")
	var key := InputMap.action_get_events(&"interact")[0] as InputEventKey
	await InputProbe.key(_t, key.physical_keycode)
	_t.assert_true(_ui._approved and _ui._npc == id, "E opens approved dialogue at %s" % id)

func _press(id: String) -> void:
	var button := _ui._dialogue.find_child(id, true, false) as Button
	_t.assert_true(button != null and button.is_visible_in_tree() and not button.disabled, "can press " + id)
	if button != null:
		_ui._dialogue.ensure_control_visible(button)
		await InputProbe._frames(_t)
		await InputProbe.click(_t, button)

func _visit() -> void:
	var bag := GameSession.get_local_player().inventory
	await _talk(&"bori")
	await _capture("quests")
	await _press("DIALOGUE_ACCEPT_village_message")
	await _press("DIALOGUE_ACCEPT_village_berries")
	_t.assert_true(_service.quest_view(NOTE).run == 1 and _service.quest_view(PICK).run == 1, "accept both errands")
	_service.request_trade(A.SELL, &"berry")
	_t.assert_equal(bag.count(&"berry"), 2, "wrong resident cannot trade")
	await _talk(&"podo")
	_t.assert_true(_service.quest_view(NOTE).completed, "merchant conversation delivers message")
	await _press("Sell_berry")
	_t.assert_equal([bag.count(&"berry"), bag.count(STONE)], [1, 1], "sale updates personal bag")
	await _talk(&"bori")
	await _press("DIALOGUE_REPORT_village_message")
	await _capture("report")
	await _press("DIALOGUE_CLAIM_village_message")
	_service.request_quest_action(A.CLAIM, NOTE, 1)
	_t.assert_equal(bag.count(STONE), 7, "the six-stone reward cannot be collected twice")
	await _talk(&"podo")
	await _capture("shop")
	await _press("Buy_berry")
	_t.assert_equal([bag.count(&"berry"), bag.count(STONE)], [2, 5], "buy consumes the advertised price")
	_t.assert_equal(_service.quest_view(PICK).objectives[0].progress, 0, "bought berries are not gathered berries")
	_actor.global_position.x -= 300
	_service.request_trade(A.SELL, &"berry")
	_t.assert_equal(bag.count(&"berry"), 2, "leaving the merchant stops trade before the modal even closes")
	_ui.close()
	for bush: String in ["forest_hedgerow_berry", "forest_orchard_berry"]:
		var target := _actor.get_parent().get_node(NodePath(bush)) as InteractionTarget
		_actor.global_position = target.global_position
		_actor.movement.depth = target.gather_depth
		_t.assert_true(target.interact(_actor) and not target.enabled, "pick one berry at " + bush)
	await _talk(&"bori")
	await _press("DIALOGUE_REPORT_village_berries")
	await _press("DIALOGUE_CLAIM_village_berries")
	await _press("DIALOGUE_ACCEPT_AGAIN_village_berries")
	_t.assert_equal([bag.count(STONE), bag.count(&"mushroom_stew"), _service.quest_view(PICK).run], [9, 1, 2],
		"repeatable harvest pays once and starts a fresh run")
	_ui.close()
	_t.assert_true(NetworkManager.request_escape_at_point(&"mouse_village").success, "return with purchases")
	await InputProbe._frames(_t)
	_t.assert_true(_service.quest_view(NOTE).reward_claimed and GameSession.get_local_player().inventory.count(STONE) == 9,
		"village progress and purchases survive escape")
	var path := "user://village_%d.json" % Time.get_ticks_usec()
	_t.assert_true(SaveManager.save_game(path), "village state saves back in the settlement")
	GameSession.start_new_game()
	_t.assert_true(SaveManager.load_game(path), "load the village save")
	_t.assert_true(_service.quest_view(NOTE).reward_claimed and _service.quest_view(PICK).run == 2 \
		and GameSession.get_local_player().inventory.count(STONE) == 9, "owner bag and both quest runs restored")
	DirAccess.remove_absolute(path)

func _capture(file: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--village-evidence="):
			var directory := argument.trim_prefix("--village-evidence=")
			DirAccess.make_dir_recursive_absolute(directory)
			await InputProbe._frames(_t)
			await RenderingServer.frame_post_draw
			_t.get_viewport().get_texture().get_image().save_png(directory.path_join(file + ".png"))
