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
	_batch_boundaries()
	_purchase_boundaries()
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
		t.assert_true(not NetworkManager.request_enter_region(ForestRoute.EAST, &"forest_fern").success, "cannot travel from spawn")
		for i in range(1, ForestRoute.REGIONS.size()):
			if ForestRoute.REGIONS[i] == &"mouse_village_region" and not await _visit_treetop():
				break
			if not await _cross(ForestRoute.EAST, ForestRoute.REGIONS[i]):
				break
		if GameSession.get_local_player_world().region_id == &"mouse_village_region":
			await _visit()
	else:
		t.assert_true(false, "village visitor spawned")
	boot.queue_free()
	await t.get_tree().process_frame
	SceneRouter.register_world_layer(null)
	GameSession.start_new_game()
	if OS.get_cmdline_user_args().has("--village-only"):
		# Let the audio mixer release the settlement loop before standalone exit.
		for frame in 20:
			await t.get_tree().process_frame

func _boundaries() -> void:
	var bag := InventoryModel.new(1, Callable(ContentRegistry, "get_item"))
	bag.add_item(&"berry", 2)
	var before := bag.to_slot_dict()
	for id in [&"return_seed", &"twig_sword", STONE, &"unknown"]:
		_t.assert_true(not VillageTradeService.exchange(bag, id, false).success, "no sale outside the list")
	_t.assert_true(not VillageTradeService.exchange(bag, &"berry", true).success, "cannot buy without stones")
	_t.assert_true(not VillageTradeService.exchange(bag, &"berry", false).success, "sale needs room for change")
	_t.assert_equal(bag.to_slot_dict(), before, "failed trades preserve every slot")
	_t.assert_equal(VillageTradeService.maximum(bag, &"berry", false), 2, "selling all frees the only slot")
	_t.assert_true(not VillageTradeService.fits(bag, &"berry", false, false, 1), "a smaller sale may not fit")
	_t.assert_true(VillageTradeService.exchange(bag, &"berry", false, 2).success and bag.count(STONE) == 2,
		"a sale may reuse the emptied slot")
	bag.add_item(STONE, 28)
	_t.assert_equal(VillageTradeService.maximum(bag, &"berry", true), 0, "payment slot cannot hold 15 berries")
	_t.assert_true(not VillageTradeService.exchange(bag, &"berry", true, 15).success and bag.count(STONE) == 30,
		"no partial purchase or charge")
	var large := InventoryModel.new(4, Callable(ContentRegistry, "get_item"))
	large.add_item(STONE, 24)
	var changes := []
	large.changed.connect(func() -> void: changes.append(true))
	_t.assert_true(VillageTradeService.exchange(large, &"berry", true, 12).success, "multi-stack purchase")
	_t.assert_equal([large.count(&"berry"), large.count(STONE), changes.size()], [12, 0, 1], "single commit")
	var loot := InventoryModel.new(2, Callable(ContentRegistry, "get_item"))
	loot.add_item(&"berry", 2)
	bag.clear()
	bag.add_item(&"berry", 2)
	_t.assert_true(not VillageTradeService.sell_loot(loot, bag, &"berry").success, "no room for loot payment")
	_t.assert_true(not VillageTradeService.sell_loot(loot, bag, &"return_seed").success, "protected loot cannot be sold")
	_t.assert_equal([bag.count(&"berry"), loot.count(&"berry")], [2, 2], "both sources survive failed transfers")
	var command := QuestIntentCommand.make(A.SELL_LOOT, &"berry", 0, 8, &"adventure:forest_region", 1, 2)
	var reply := QuestIntentResult.make(command, true, &"ok", "")
	reply.loot[&"berry"] = 1
	var raw: Dictionary = JSON.parse_string(reply.encode())
	var decoded := QuestIntentResult.decode(true, raw, command)
	_t.assert_true(decoded != null and decoded.loot_count(&"berry") == 1, "private loot round trip")
	var ordinary := QuestIntentCommand.make(A.SELL, &"berry", 0, 8, &"adventure:forest_region", 1, 2)
	var unrelated := raw.duplicate(true)
	unrelated.action = A.SELL
	_t.assert_true(QuestIntentResult.decode(true, unrelated, ordinary) == null, "ordinary bag replies cannot carry loot")
	var old := raw.duplicate(true)
	old.erase("quantity")
	_t.assert_true(QuestIntentResult.decode(true, old, command) == null, "v39 reply lacks quantity")
	old.quantity = 1
	_t.assert_true(QuestIntentResult.decode(true, old, command) == null, "reject a different quantity")
	for invalid in [{"berry": -1}, {"berry": 1.2}, {"twig_sword": 1}, {"fake": 1}, []]:
		raw.loot = invalid
		_t.assert_true(QuestIntentResult.decode(true, raw, command) == null, "invalid shop data rejected")
	var payload := QuestIntentCommand.make(A.BUY, &"berry", 1, 7, &"adventure:forest_region", 1, 2).to_payload()
	_t.assert_true(not QuestIntentCommand.from_payload(payload).error_message.is_empty(), "trades cannot carry a run")
	payload.expected_run = 0
	_t.assert_equal(QuestIntentCommand.from_payload(payload).quantity, 2, "batch request round trip")
	for invalid in [0, -1, 2.5, "2", VillageTradeService.MAX_QUANTITY + 1]:
		payload.quantity = invalid
		_t.assert_true(not QuestIntentCommand.from_payload(payload).error_message.is_empty(), "invalid quantity")
	payload.quantity = 2
	payload.price = 0
	_t.assert_true(not QuestIntentCommand.from_payload(payload).error_message.is_empty(), "clients cannot set prices")

func _batch_boundaries() -> void:
	var bag := InventoryModel.new(1, Callable(ContentRegistry, "get_item"))
	var loot := InventoryModel.new(2, Callable(ContentRegistry, "get_item"))
	bag.add_item(&"berry", 2)
	loot.add_item(&"berry", 2)
	loot.add_item(&"mushroom_stew", 1)
	var sale := VillageTradeBatch.new(false)
	sale.add(&"berry", 1, false)
	sale.add(&"berry", 1, true)
	sale.add(&"mushroom_stew", 1, true)
	var before := [bag.to_slot_dict(), loot.to_slot_dict()]
	_t.assert_true(not VillageTradeService.sell_batch(loot, bag, sale).success, "no room for total")
	_t.assert_equal([bag.to_slot_dict(), loot.to_slot_dict()], before, "both inventories unchanged")
	var command := QuestIntentCommand.make(A.SELL_BATCH, &"podo", 0, 8, &"adventure:mouse_village_region", 1)
	command.batch = sale
	var payload := command.to_payload()
	var parsed := QuestIntentCommand.from_payload(payload)
	_t.assert_true(parsed.error_message.is_empty() and parsed.batch.total() == 4, "two sources, different unit prices")
	for invalid in [[], [["berry", 0, true]], [["berry", -1, true]], [["berry", 2.5, true]],
			[["berry", 1, 1]], [["berry", 1, true, 9]], [["berry", 1, true], ["berry", 2, true]],
			[["return_seed", 1, false]], [["clean_pebble", 1, true]], [["twig_sword", 1, false]]]:
		payload.sale = invalid
		_t.assert_true(not QuestIntentCommand.from_payload(payload).error_message.is_empty(), "invalid sale rejected")
	payload.erase("sale")
	_t.assert_true(not QuestIntentCommand.from_payload(payload).error_message.is_empty(), "missing selection")
	sale = VillageTradeBatch.new(false)
	sale.add(&"berry", 2, false)
	sale.add(&"mushroom_stew", 2, true)
	_t.assert_true(not VillageTradeService.sell_batch(loot, bag, sale).success, "stale loot quantity")
	_t.assert_equal([bag.to_slot_dict(), loot.to_slot_dict()], before, "no partial sale")
	loot.add_item(&"mushroom_stew", 1)
	var seen := []
	var observe := func() -> void: seen.append([bag.count(STONE), loot.count(&"mushroom_stew")])
	bag.changed.connect(observe)
	_t.assert_true(VillageTradeService.sell_batch(loot, bag, sale).success, "sale frees payment slot")
	bag.changed.disconnect(observe)
	_t.assert_equal(seen, [[6, 0]], "one notification after both inventories commit")

func _purchase_boundaries() -> void:
	var order := VillageTradeBatch.new(true)
	_t.assert_true(order.add(&"berry", 2) and order.add(&"mushroom_stew", 1), "two lines")
	_t.assert_true(not order.add(&"water_drop", 1, true), "a purchase cannot use expedition loot")
	var command := QuestIntentCommand.make(A.BUY_BATCH, &"podo", 0, 9, &"adventure:mouse_village_region", 1)
	command.batch = order
	var payload := command.to_payload()
	var parsed := QuestIntentCommand.from_payload(payload)
	_t.assert_true(parsed.error_message.is_empty() and parsed.batch.buying and parsed.batch.total() == 8,
		"purchase round trip uses buy prices")
	for invalid in [[], [["berry", 0]], [["berry", 1.2]], [["berry", -1]], [["berry", 1, false]],
			[["berry", 1], ["berry", 2]], [["clean_pebble", 1]], [["twig_sword", 1]], [["berry", 1, 0]],
			[["berry", VillageTradeService.MAX_QUANTITY + 1]]]:
		payload.purchase = invalid
		_t.assert_true(not QuestIntentCommand.from_payload(payload).error_message.is_empty(), "invalid purchase line")
	payload.erase("purchase")
	payload.sale = [["berry", 1, false]]
	_t.assert_true(not QuestIntentCommand.from_payload(payload).error_message.is_empty(), "no sale data on a purchase")
	var small := InventoryModel.new(1, Callable(ContentRegistry, "get_item"))
	small.add_item(STONE, 8)
	var before := small.to_slot_dict()
	_t.assert_true(not VillageTradeService.buy_batch(small, order, true).success, "combined order needs two slots")
	_t.assert_true(not VillageTradeService.buy_batch(small, order).success, "no partial purchases")
	_t.assert_equal(small.to_slot_dict(), before, "neither a partial charge nor the first item")
	var bag := InventoryModel.new(2, Callable(ContentRegistry, "get_item"))
	bag.add_item(STONE, 8)
	_t.assert_true(VillageTradeService.buy_batch(bag, order, true).success and bag.count(STONE) == 8,
		"preview reuses the emptied payment slot without charging")
	bag.remove_item(STONE, 1)
	_t.assert_true(not VillageTradeService.buy_batch(bag, order).success and bag.count(STONE) == 7,
		"host checks balance again after the preview")
	bag.add_item(STONE, 1)
	var changes := []
	bag.changed.connect(func() -> void: changes.append(true))
	_t.assert_true(VillageTradeService.buy_batch(bag, order).success, "full order fits after payment")
	_t.assert_equal([bag.count(STONE), bag.count(&"berry"), bag.count(&"mushroom_stew"), changes.size()],
		[0, 2, 1, 1], "one atomic purchase")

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
	if not GameSession.camp_available(&"camp_storage"):
		await _capture("marker_" + String(id))
	var key := InputMap.action_get_events(&"interact")[0] as InputEventKey
	await InputProbe.key(_t, key.physical_keycode)
	_t.assert_true(_ui._approved and _ui._npc == id, "E opens approved dialogue at %s" % id)

func _press(id: String, quantity: int = 1) -> void:
	var button := _ui._dialogue.find_child(id, true, false) as Button
	_t.assert_true(button != null and button.is_visible_in_tree() and not button.disabled, "can press " + id)
	if button != null:
		_ui._dialogue.ensure_control_visible(button)
		await InputProbe._frames(_t)
		await InputProbe.click(_t, button)
		var panel := _ui._quantity
		if panel.visible and quantity > 0:
			if quantity > 1:
				await InputProbe.key(_t, KEY_0 + quantity, 48 + quantity)
			_t.assert_equal(panel._field.text, str(quantity), "type quantity for " + id)
			_t.assert_true(not panel._confirm.disabled, "can confirm " + id)
			await InputProbe.click(_t, panel._confirm)

func _quote(bag: InventoryModel) -> void:
	await _press("Buy_berry", 0)
	var panel := _ui._quantity
	_t.assert_true(panel.visible and panel._maximum == 3, "seven pebbles buy at most three berries")
	await InputProbe.click(_t, panel._plus)
	_t.assert_equal(panel._field.text, "2", "increase quantity")
	await InputProbe.click(_t, panel._max_button)
	_t.assert_true(panel._field.text == "3" and panel._total.text.contains("6"), "preview full price")
	await _capture("quantity")
	await InputProbe.click(_t, panel._minus)
	_t.assert_equal(panel._field.text, "2", "decrease quantity")
	panel.focus_quantity()
	await InputProbe.key(_t, KEY_4, 52)
	_t.assert_true(panel._confirm.disabled, "cannot confirm overspending")
	await InputProbe.key(_t, KEY_ESCAPE)
	_t.assert_true(not panel.visible and _ui._approved and bag.count(STONE) == 7, "cancel only the quote")

func _batch_sale(bag: InventoryModel, loot: InventoryModel) -> void:
	var panel := _ui._batch
	await _press("BatchSale")
	_t.assert_true(panel.visible and panel._confirm.disabled, "clear selection on open")
	await InputProbe.click(_t, panel._all)
	_t.assert_true(not panel._confirm.disabled and panel._all.disabled, "select all")
	await InputProbe.key(_t, KEY_ESCAPE)
	_t.assert_true(not panel.visible and _ui._approved and bag.count(STONE) == 4, "cancel returns to shop")
	await _press("BatchSale")
	await InputProbe.click(_t, panel._all)
	await InputProbe.click(_t, panel._clear)
	_t.assert_true(panel._confirm.disabled, "clearing selection disables confirmation")
	for entry in panel._entries:
		_t.assert_true(entry.id != STONE, "found currency is not sold")
		if entry.id == &"berry" and not entry.from_loot:
			await InputProbe.click(_t, entry.box)
			await InputProbe.click(_t, entry.minus)
		if entry.id == &"moss_fiber" and entry.from_loot:
			entry.field.grab_focus()
			entry.field.select_all()
			await InputProbe.key(_t, KEY_4, 52)
			_t.assert_true(panel._confirm.disabled, "invalid quantity blocks entire sale")
			entry.field.select_all()
			await InputProbe.key(_t, KEY_2, 50)
	_t.assert_true(panel._selection.total() == 3 and not panel._confirm.disabled, "two selected lines")
	await _capture("batch")
	await InputProbe.click(_t, panel._confirm)
	_t.assert_equal([bag.count(STONE), bag.count(&"berry"), loot.count(&"berry"), loot.count(&"moss_fiber")],
		[7, 1, 1, 1], "combined payment without touching unselected loot")

func _batch_buy(bag: InventoryModel) -> void:
	var panel := _ui._batch
	await _press("BatchBuy")
	_t.assert_true(panel.visible and panel._confirm.disabled and panel._entries.size() == VillageTradeService.GOODS.size(),
		"shop includes unowned goods and starts with nothing selected")
	await InputProbe.click(_t, panel._all)
	_t.assert_true(panel._confirm.disabled, "selecting more than the purse allows blocks purchase")
	await InputProbe.key(_t, KEY_ESCAPE)
	_t.assert_true(not panel.visible and _ui._approved and bag.count(STONE) == 11, "cancel purchase without charge")
	await _press("BatchBuy")
	for entry in panel._entries:
		if entry.id in [&"berry", &"mushroom_stew"]:
			await InputProbe.click(_t, entry.box)
		if entry.id == &"water_drop":
			await InputProbe.click(_t, entry.plus)
			await InputProbe.click(_t, entry.plus)
			await InputProbe.click(_t, entry.minus)
	_t.assert_true(panel._selection.total() == 10 and not panel._confirm.disabled, "three goods cost ten pebbles")
	await InputProbe._hover(_t, panel._title.get_global_rect().get_center())
	await _capture("purchase")
	await InputProbe.click(_t, panel._confirm)
	_t.assert_equal([bag.count(&"berry"), bag.count(&"water_drop"), bag.count(&"mushroom_stew"), bag.count(STONE)],
		[2, 3, 1, 1], "spend sale proceeds across multiple goods at once")

func _cross(passage: StringName, destination: StringName) -> bool:
	var target := _actor.get_parent().get_node(NodePath(passage)) as InteractionTarget
	_actor.global_position = target.global_position
	_actor.velocity = Vector2.ZERO
	_actor.movement.depth = 0.0
	if passage == ForestRoute.FORK:
		_t.assert_true(target.is_in_range(_actor), "fork reaches the main lane")
		_actor.movement.depth = GroundSpace.FRONT
		_t.assert_true(not target.is_in_range(_actor), "fork stops short of the foreground")
		_actor.movement.depth = GroundSpace.BACK
	for frame in 5:
		await _t.get_tree().physics_frame
	_t.assert_equal(_actor.interaction.current_target, target, "passage in reach")
	_t.assert_true(not NetworkManager.request_enter_region(passage, &"sewer_region").success, "cannot skip maps")
	var key := InputMap.action_get_events(&"interact")[0] as InputEventKey
	await InputProbe.key(_t, key.physical_keycode)
	await InputProbe._frames(_t)
	_actor = NetworkManager.authoritative_actor(GameSession.get_local_peer_id())
	var arrived := _actor != null and SceneRouter.current_world_id() == PlayerWorldState.adventure_world_id(destination)
	_t.assert_true(arrived, "interact to enter " + destination)
	return arrived

func _visit_treetop() -> bool:
	var session := GameSession.adventure.active_session
	_t.assert_true(not NetworkManager.request_enter_region(ForestRoute.FORK, &"forest_path_1").success,
		"cannot enter the side path from the west edge of the orchard")
	for id: StringName in [&"forest_path_1", &"forest_path_2", &"forest_path_3", &"forest_treetop"]:
		if id == &"forest_treetop":
			_t.assert_true(not NetworkManager.request_enter_region(ForestRoute.EAST, id).success,
				"cannot enter the treetop from the roots")
		if not await _cross(ForestRoute.FORK if id == &"forest_path_1" else ForestRoute.EAST, id):
			return false
	for id: StringName in [&"forest_path_3", &"forest_path_2", &"forest_path_1", &"forest_orchard"]:
		if not await _cross(ForestRoute.WEST, id):
			return false
		if id == &"forest_path_3":
			var landing := _actor.get_parent().get_node("Terrain/Branch26") as FieldPlatform
			_t.assert_true(absf(_actor.position.x - landing.position.x) <= landing.size.x / 2.0
				and absf(_actor.position.y + 17.0 - (landing.position.y - landing.size.y / 2.0)) < 2.0,
				"return from the treetop lands on the highest branch")
	var fork := _actor.get_parent().get_node(NodePath(ForestRoute.FORK)) as InteractionTarget
	_t.assert_true(fork.is_in_range(_actor), "return to the orchard at the fork, away from the village passage")
	_t.assert_equal(GameSession.adventure.active_session, session, "the whole detour shares one expedition")
	return true

func _visit() -> void:
	var bag := GameSession.get_local_player().inventory
	await _talk(&"bori")
	await _capture("quests")
	_t.assert_equal(_actor.get_parent().get_node("bori/QuestBadge").kind, QuestGuidance.Kind.TURN_IN, "Bori prioritizes reporting above other offers")
	_t.assert_true(_service.quest_view(&"lost_hamster").completed, "arriving and talking to Bori completes the search")
	await _press("DIALOGUE_REPORT_lost_hamster")
	await _press("DIALOGUE_CLAIM_lost_hamster")
	await _press("DIALOGUE_ACCEPT_village_crate")
	_t.assert_equal(_actor.get_parent().get_node("podo/QuestBadge").kind, QuestGuidance.Kind.GOAL, "Podo is the next conversation")
	_t.assert_true(_ui.guidance.tracked_places == [&"mouse_village_region"], "the crate leads to the market")
	_t.assert_true(GameSession.camp_available(&"camp_archive") and not GameSession.camp_available(&"camp_storage"), "only the archive is earned")
	await _press("DIALOGUE_ACCEPT_village_message")
	await _press("DIALOGUE_ACCEPT_village_berries")
	_t.assert_true(_service.quest_view(NOTE).run == 1 and _service.quest_view(PICK).run == 1, "accept both errands")
	_service.request_trade(A.SELL, &"berry")
	_t.assert_equal(bag.count(&"berry"), 2, "wrong resident cannot trade")
	await _talk(&"podo")
	_t.assert_true(_service.quest_view(NOTE).completed, "merchant conversation delivers message")
	_t.assert_true(not _actor.get_parent().get_node("podo/QuestBadge").visible, "Podo no longer needs a conversation")
	await _press("Sell_berry")
	_t.assert_equal([bag.count(&"berry"), bag.count(STONE)], [1, 1], "sale updates personal bag")
	await _talk(&"bori")
	await _press("DIALOGUE_REPORT_village_crate")
	await _press("DIALOGUE_CLAIM_village_crate")
	_t.assert_true(GameSession.camp_available(&"camp_storage") and not GameSession.camp_available(&"camp_bench"), "Podo supplies a crate")
	await _press("DIALOGUE_REPORT_village_message")
	await _capture("report")
	await _press("DIALOGUE_CLAIM_village_message")
	_service.request_quest_action(A.CLAIM, NOTE, 1)
	_t.assert_equal(bag.count(STONE), 7, "the six-stone reward cannot be collected twice")
	await _talk(&"podo")
	await _capture("shop")
	await _quote(bag)
	await _press("Buy_berry", 3)
	_t.assert_equal([bag.count(&"berry"), bag.count(STONE)], [4, 1], "buy consumes the advertised batch price")
	await _press("Sell_berry", 2)
	_t.assert_equal([bag.count(&"berry"), bag.count(STONE)], [2, 3], "sell a partial stack")
	_t.assert_equal(_service.quest_view(PICK).objectives[0].progress, 0, "bought berries are not gathered berries")
	_actor.global_position.x -= 300
	_service.request_trade(A.SELL, &"berry")
	_t.assert_equal(bag.count(&"berry"), 2, "leaving the merchant stops trade before the modal even closes")
	_ui.close()
	if not await _cross(ForestRoute.WEST, &"forest_orchard"):
		return
	for bush: String in ["forest_hedgerow_berry", "forest_orchard_berry"]:
		var target := _actor.get_parent().get_node(NodePath(bush)) as InteractionTarget
		_actor.global_position = target.global_position
		_actor.movement.depth = target.gather_depth
		_t.assert_true(target.interact(_actor) and not target.enabled, "pick one berry at " + bush)
	var manager := _actor.get_parent().get_node("LootSpawnManager") as LootSpawnManager
	for id: StringName in [&"moss_fiber", STONE]:
		var entity := manager.spawn_loot(ItemStack.new(id, 3), _actor.global_position, Callable(), Vector2.INF, _actor.movement.depth)
		_t.assert_true(manager.server_try_pickup(_actor.peer_id, entity).success, "pick up dropped " + id)
	if not await _cross(ForestRoute.EAST, &"mouse_village_region"):
		return
	if not await _cross(ForestRoute.WEST, &"forest_orchard"):
		return
	_t.assert_true(not _actor.get_parent().has_node("forest_hedgerow_berry") and
		not _actor.get_parent().has_node("forest_orchard_berry"), "harvested bushes stay depleted on return")
	if not await _cross(ForestRoute.EAST, &"mouse_village_region"):
		return
	var loot := GameSession.village_loot_for_peer(_actor.peer_id)
	await _talk(&"podo")
	await _capture("expedition")
	await _press("SellLoot_berry")
	_t.assert_equal([loot.count(&"berry"), bag.count(&"berry"), bag.count(STONE)], [1, 2, 4],
		"sale only removes a gathered berry, even with an identical bag item")
	await _batch_sale(bag, loot)
	await _press("SellLoot_moss_fiber")
	var sold := _ui._dialogue.find_child("SellLoot_moss_fiber", true, false) as Button
	_t.assert_true(sold != null and sold.disabled, "depleted loot stays disabled in its original row")
	await _press("SellLoot_clean_pebble", 3)
	_t.assert_equal([loot.count(&"moss_fiber"), loot.count(STONE), bag.count(STONE)], [0, 0, 11],
		"drop payment and found currency reach bag")
	_service.request_trade(A.SELL_LOOT, &"water_drop")
	_t.assert_equal([bag.count(&"water_drop"), bag.count(STONE)], [1, 11], "no fallback to bag on empty loot")
	await _batch_buy(bag)
	_t.assert_true(_service.quest_view(PICK).completed, "sale preserves gathering credit")
	await _talk(&"bori")
	await _press("DIALOGUE_REPORT_village_berries")
	await _press("DIALOGUE_CLAIM_village_berries")
	await _press("DIALOGUE_ACCEPT_AGAIN_village_berries")
	_t.assert_equal([bag.count(STONE), bag.count(&"mushroom_stew"), _service.quest_view(PICK).run], [5, 2, 2],
		"repeatable harvest pays once and starts a fresh run")
	_ui.close()
	_t.assert_true(NetworkManager.request_escape_at_point(&"mouse_village").success, "return with purchases")
	await InputProbe._frames(_t)
	_t.assert_true(_service.quest_view(NOTE).reward_claimed and GameSession.get_local_player().inventory.count(STONE) == 5,
		"village progress and purchases survive escape")
	var storage := GameSession.settlement.storage
	_t.assert_equal([storage.count(&"berry"), storage.count(&"moss_fiber"), storage.count(STONE)], [1, 0, 0],
		"only unsold expedition loot reaches storage")
	var path := "user://village_%d.json" % Time.get_ticks_usec()
	var cage_path := CageLayout.profile_path()
	_t.assert_true(SaveManager.save_game(path), "village state saves back in the settlement")
	GameSession.start_new_game()
	_t.assert_true(not GameSession.camp_available(&"camp_archive") and CageLayout.profile_path() != cage_path, "fresh crash and separate cage")
	_t.assert_true(SaveManager.load_game(path), "load the village save")
	_t.assert_true(GameSession.camp_available(&"camp_storage") and not GameSession.camp_available(&"camp_bench") and CageLayout.profile_path() == cage_path, "restore earned features and the same cage")
	_t.assert_true(_service.quest_view(NOTE).reward_claimed and _service.quest_view(PICK).run == 2 \
		and GameSession.get_local_player().inventory.count(STONE) == 5 \
		and GameSession.get_local_player().inventory.count(&"mushroom_stew") == 2, "purchase and quest rewards restored")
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
