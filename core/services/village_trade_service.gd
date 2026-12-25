class_name VillageTradeService
extends RefCounted
## The shop and the host share this price list. One request exchanges one
## unit of goods. Expedition loot is still at risk until the player escapes.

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

static func exchange(bag: InventoryModel, id: StringName, buying: bool) -> CommandResult:
	var cost := price(id, buying)
	if cost == 0 or bag == null:
		return CommandResult.make(false, "DIALOGUE_TRADE_INVALID", [], &"invalid_goods")
	var stones := ItemStack.new(CURRENCY, cost)
	var goods := ItemStack.new(id, 1)
	var payment := stones if buying else goods
	if bag.count(payment.item_id) < payment.quantity:
		return CommandResult.make(false, "DIALOGUE_TRADE_POOR" if buying else "DIALOGUE_TRADE_MISSING", [], &"insufficient_items")
	var result := bag.exchange([payment], [goods if buying else stones])
	if not result.success:
		return CommandResult.make(false, "DIALOGUE_TRADE_FULL", [], &"inventory_rejected")
	return CommandResult.make(true, "DIALOGUE_TRADE_BOUGHT" if buying else "DIALOGUE_TRADE_SOLD")
