class_name QuestIntentResult
extends RefCounted
## One result of a quest intent. The machine code and request identity are
## independent of the message shown to the requester.

const KEYS := ["sequence", "action", "target_id", "expected_run", "quantity", "code", "message", "loot"]
var sequence: int
var action: QuestIntentCommand.Action
var target_id: StringName
var expected_run: int
var quantity: int
var success: bool
var code: StringName
var message: String
## Owner-only counts for an approved shop visit or successful loot sale.
var loot: Dictionary[StringName, int] = {}

static func make(command: QuestIntentCommand, ok: bool, reason_code: StringName, text: String) -> QuestIntentResult:
	var result := QuestIntentResult.new()
	result.sequence = command.sequence
	result.action = command.action
	result.target_id = command.target_id
	result.expected_run = command.expected_run
	result.quantity = command.quantity
	result.success = ok
	result.code = &"ok" if ok else (&"rejected" if reason_code.is_empty() else reason_code)
	result.message = text
	return result

func loot_count(id: StringName) -> int:
	return loot.get(id, 0)

func loot_items() -> Array[ItemStack]:
	var items: Array[ItemStack] = []
	for id in loot:
		items.append(ItemStack.new(id, loot[id]))
	return items

func encode() -> String:
	return JSON.stringify({"sequence": sequence, "action": int(action), "target_id": String(target_id),
		"expected_run": expected_run, "quantity": quantity, "code": String(code), "message": message, "loot": loot})

## v21 extension of an existing result RPC. Decode only the dedicated command
## type, never status/toast text. The caller must still match its pending intent.
static func decode(ok: bool, raw: Variant, command: QuestIntentCommand) -> QuestIntentResult:
	if command == null or not raw is Dictionary or raw.size() != KEYS.size():
		return null
	for key in KEYS:
		if not raw.has(key):
			return null
	for key in ["sequence", "action", "expected_run", "quantity"]:
		if not SaveData.is_integer(raw[key]) or int(raw[key]) != int(command.get(key)):
			return null
	if not raw.target_id is String or raw.target_id != String(command.target_id) \
			or not raw.code is String or not QuestIntentCommand._valid_id(raw.code, false) \
			or (raw.code == "ok") != ok or not raw.message is String:
		return null
	if not raw.loot is Dictionary or raw.loot.size() > VillageTradeService.GOODS.size() + 1:
		return null
	if not raw.loot.is_empty() and (not ok or not command.returns_loot()):
		return null
	var result := make(command, ok, StringName(raw.code), raw.message)
	for key in raw.loot:
		if not key is String or not QuestIntentCommand._valid_id(key, false):
			return null
		var id := StringName(key)
		var count: Variant = raw.loot[key]
		if VillageTradeService.loot_price(id) <= 0 or not SaveData.is_integer(count) or count < 1 \
				or count > InventoryModel.MAX_CAPACITY * ContentRegistry.get_item(id).max_stack:
			return null
		result.loot[id] = int(count)
	return result
