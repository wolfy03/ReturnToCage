class_name VillageTradeBatch
extends RefCounted
## One quantity per source and item. The action determines prices on the host.

var buying: bool
var _bag: Dictionary[StringName, int] = {}
var _loot: Dictionary[StringName, int] = {}

func _init(p_buying: bool) -> void:
	buying = p_buying

func add(id: StringName, quantity: int, from_loot: bool = false) -> bool:
	if buying and from_loot:
		return false
	var source := _loot if from_loot else _bag
	if source.has(id) or not VillageTradeService.valid_amount(quantity, VillageTradeService.price(id, buying)):
		return false
	source[id] = quantity
	return true

func items(from_loot: bool) -> Array[ItemStack]:
	var source := _loot if from_loot else _bag
	var result: Array[ItemStack] = []
	for id in source:
		result.append(ItemStack.new(id, source[id]))
	return result

func total() -> int:
	var value := 0
	for source in [_bag, _loot]:
		for id: StringName in source:
			var price := VillageTradeService.price(id, buying)
			if not VillageTradeService.valid_amount(source[id], price):
				return 0
			value += price * source[id]
	return value if value <= 0x7fffffff else 0

func to_payload() -> Array:
	var rows := []
	for from_loot: bool in [false, true]:
		for stack in items(from_loot):
			var row := [String(stack.item_id), stack.quantity]
			if not buying:
				row.append(from_loot)
			rows.append(row)
	return rows

static func from_payload(rows: Variant, purchase: bool) -> VillageTradeBatch:
	var limit := VillageTradeService.GOODS.size() * (1 if purchase else 2)
	if not rows is Array or rows.is_empty() or rows.size() > limit:
		return null
	var batch := VillageTradeBatch.new(purchase)
	for row in rows:
		if not row is Array or row.size() != (2 if purchase else 3) or not row[0] is String \
				or row[0].length() > 64 or not row[1] is int or (not purchase and not row[2] is bool):
			return null
		if not batch.add(StringName(row[0]), row[1], false if purchase else row[2]):
			return null
	return batch if batch.total() > 0 else null
