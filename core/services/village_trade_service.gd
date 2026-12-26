class_name VillageTradeService
extends RefCounted
## The shop and the host share unit prices. One request commits the entire batch.
## A loot sale transfers only the proceeds into the bag.

# Largest possible inventory using the authored stack ceiling.
const MAX_QUANTITY := InventoryModel.MAX_CAPACITY * 999
const MERCHANT := &"podo"
const KEEPER := &"bori"
const CURRENCY := &"clean_pebble"
const GOODS: Array[StringName] = [
	&"berry", &"water_drop", &"mushroom_stew", &"health_potion", &"mana_potion",
	&"stamina_potion", &"arrow", &"moss_fiber", &"tree_bark", &"rusty_scrap",
]

static func price(id: StringName, buying: bool) -> int:
	if not GOODS.has(id):
		return 0
	var item := ContentRegistry.get_item(id)
	var stone := ContentRegistry.get_item(CURRENCY)
	if item == null or item is EquipmentDefinition or item.quest_protected or not item.discardable \
			or item.base_value <= 0 or stone == null or stone.base_value <= 0:
		return 0
	var cost := maxi(2, ceili(float(item.base_value) / stone.base_value))
	return cost if buying else maxi(1, floori(cost * 0.5))

static func loot_price(id: StringName) -> int:
	# A found pebble is already money. Move it to the bag at face value.
	if id != CURRENCY:
		return price(id, false)
	var stone := ContentRegistry.get_item(id)
	return 1 if stone != null and not stone is EquipmentDefinition and not stone.quest_protected and stone.discardable else 0

static func valid_amount(quantity: int, unit: int) -> bool:
	return quantity > 0 and quantity <= MAX_QUANTITY and unit > 0 and quantity * unit <= 0x7fffffff

## The bag spends anonymous stacks from the last slot backward. Emptying one
## may make a larger exchange fit even when a smaller one would fail.
static func maximum(bag: InventoryModel, id: StringName, buying: bool, loot_count: int = -1) -> int:
	var unit := loot_price(id) if loot_count >= 0 else price(id, buying)
	if unit <= 0 or bag == null:
		return 0
	var output := ItemStack.new(id if buying else CURRENCY, 1)
	var stack_size := ContentRegistry.get_item(output.item_id).max_stack
	var payment := CURRENCY if buying else id
	var pay_each := unit if buying else 1
	var get_each := 1 if buying else unit
	var freed_at: Array[int] = []
	var available := maxi(loot_count, 0)
	var room := 0
	var slots := bag.slots()
	slots.reverse()
	for stack in slots:
		if stack == null:
			room += stack_size
		elif InventoryModel.stacks_match_for_merge(stack, output):
			room += stack_size - stack.quantity
		elif loot_count < 0 and stack.item_id == payment and stack.instance_id.is_empty():
			available += stack.quantity
			freed_at.append(available)
	var limit := mini(MAX_QUANTITY, floori(float(available) / pay_each))
	limit = mini(limit, floori(float(0x7fffffff) / unit))
	# Start with all payment slots free. Discard any that the candidate
	# quantity cannot empty, then recompute the smaller capacity.
	while true:
		var fit := mini(limit, floori(float(room + freed_at.size() * stack_size) / get_each))
		if freed_at.is_empty() or fit * pay_each >= freed_at.back():
			return fit
		freed_at.pop_back()
	return 0

static func fits(bag: InventoryModel, id: StringName, buying: bool, from_loot: bool, quantity: int) -> bool:
	var unit := loot_price(id) if from_loot else price(id, buying)
	if not valid_amount(quantity, unit):
		return false
	var stones := ItemStack.new(CURRENCY, unit * quantity)
	var goods := ItemStack.new(id, quantity)
	if from_loot:
		return bag.preview_exchange([], [stones]).success
	return bag.preview_exchange([stones if buying else goods], [goods if buying else stones]).success

static func buy_batch(bag: InventoryModel, purchase: VillageTradeBatch, preview: bool = false) -> CommandResult:
	var cost := purchase.total() if purchase != null and purchase.buying else 0
	if bag == null or cost <= 0:
		return CommandResult.make(false, "DIALOGUE_TRADE_INVALID", [], &"invalid_goods")
	if bag.count(CURRENCY) < cost:
		return CommandResult.make(false, "DIALOGUE_TRADE_POOR", [], &"insufficient_items")
	var payment: Array[ItemStack] = [ItemStack.new(CURRENCY, cost)]
	var goods := purchase.items(false)
	var result := bag.preview_exchange(payment, goods) if preview else bag.exchange(payment, goods)
	if not result.success:
		return CommandResult.make(false, "DIALOGUE_TRADE_FULL", [], &"inventory_rejected")
	return CommandResult.make(true, "DIALOGUE_TRADE_BOUGHT")

static func sell_batch(loot: InventoryModel, bag: InventoryModel, sale: VillageTradeBatch) -> CommandResult:
	var total := sale.total() if sale != null and not sale.buying else 0
	if total <= 0 or bag == null:
		return CommandResult.make(false, "DIALOGUE_TRADE_INVALID", [], &"invalid_goods")
	var personal := sale.items(false)
	var expedition := sale.items(true)
	for stack in personal:
		if bag.count(stack.item_id) < stack.quantity:
			return CommandResult.make(false, "DIALOGUE_TRADE_MISSING", [], &"insufficient_items")
	for stack in expedition:
		if loot == null or loot.count(stack.item_id) < stack.quantity:
			return CommandResult.make(false, "DIALOGUE_LOOT_MISSING", [], &"insufficient_items")
	var proceeds: Array[ItemStack] = [ItemStack.new(CURRENCY, total)]
	var result := bag.exchange(personal, proceeds) if expedition.is_empty() else loot.transfer_to(bag, expedition, proceeds, personal)
	if not result.success:
		return CommandResult.make(false, "DIALOGUE_TRADE_FULL", [], &"inventory_rejected")
	return CommandResult.make(true, "DIALOGUE_TRADE_SOLD")

static func sell_loot(loot: InventoryModel, bag: InventoryModel, id: StringName, quantity: int = 1) -> CommandResult:
	var value := loot_price(id)
	if value == 0 or loot == null or bag == null or bag == loot:
		return CommandResult.make(false, "DIALOGUE_TRADE_INVALID", [], &"invalid_goods")
	if not valid_amount(quantity, value):
		return CommandResult.make(false, "DIALOGUE_TRADE_INVALID", [], &"invalid_quantity")
	if loot.count(id) < quantity:
		return CommandResult.make(false, "DIALOGUE_LOOT_MISSING", [], &"insufficient_items")
	# Stage both layouts together. Never substitute the same item from the bag.
	var result := loot.transfer_to(bag, [ItemStack.new(id, quantity)], [ItemStack.new(CURRENCY, value * quantity)])
	if not result.success:
		return CommandResult.make(false, "DIALOGUE_TRADE_FULL", [], &"inventory_rejected")
	return CommandResult.make(true, "DIALOGUE_LOOT_MOVED" if id == CURRENCY else "DIALOGUE_TRADE_SOLD")

static func exchange(bag: InventoryModel, id: StringName, buying: bool, quantity: int = 1) -> CommandResult:
	var cost := price(id, buying)
	if cost == 0 or bag == null:
		return CommandResult.make(false, "DIALOGUE_TRADE_INVALID", [], &"invalid_goods")
	if not valid_amount(quantity, cost):
		return CommandResult.make(false, "DIALOGUE_TRADE_INVALID", [], &"invalid_quantity")
	var stones := ItemStack.new(CURRENCY, cost * quantity)
	var goods := ItemStack.new(id, quantity)
	var payment := stones if buying else goods
	if bag.count(payment.item_id) < payment.quantity:
		return CommandResult.make(false, "DIALOGUE_TRADE_POOR" if buying else "DIALOGUE_TRADE_MISSING", [], &"insufficient_items")
	var result := bag.exchange([payment], [goods if buying else stones])
	if not result.success:
		return CommandResult.make(false, "DIALOGUE_TRADE_FULL", [], &"inventory_rejected")
	return CommandResult.make(true, "DIALOGUE_TRADE_BOUGHT" if buying else "DIALOGUE_TRADE_SOLD")
