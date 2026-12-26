class_name VillageSale
extends RefCounted
## One quantity per source and item. Prices never travel with the request.

var _bag: Dictionary[StringName, int] = {}
var _loot: Dictionary[StringName, int] = {}

func add(id: StringName, quantity: int, from_loot: bool) -> bool:
	var source := _loot if from_loot else _bag
	if source.has(id) or not VillageTradeService.valid_amount(quantity, VillageTradeService.price(id, false)):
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
			var price := VillageTradeService.price(id, false)
			if not VillageTradeService.valid_amount(source[id], price):
				return 0
			value += price * source[id]
	return value if value <= 0x7fffffff else 0

func to_payload() -> Array:
	var rows := []
	for from_loot: bool in [false, true]:
		for stack in items(from_loot):
			rows.append([String(stack.item_id), stack.quantity, from_loot])
	return rows

static func from_payload(rows: Variant) -> VillageSale:
	if not rows is Array or rows.is_empty() or rows.size() > VillageTradeService.GOODS.size() * 2:
		return null
	var sale := VillageSale.new()
	for row in rows:
		if not row is Array or row.size() != 3 or not row[0] is String or row[0].length() > 64 \
				or not row[1] is int or not row[2] is bool or not sale.add(StringName(row[0]), row[1], row[2]):
			return null
	return sale if sale.total() > 0 else null
