class_name QuestIntentCommand
extends RefCounted
## One client quest/achievement intent (protocol v21, STEP 5-4). It carries
## only what the player asked for — never progress, a reward or an outcome:
## the action, its target ID, the run the requester saw, a sequence and the
## world it was made in. The host re-checks everything else.
##
## TALK opens an approved conversation with a resident (target = NPC ID).
## ACCEPT (target = quest, expected_run = the run the requester saw before
## accepting, 0 for a quest never started), REPORT and CLAIM (expected_run =
## the current run) act inside that conversation. CLAIM_ACHIEVEMENT (target =
## achievement) is owner-only and needs no conversation; its expected_run is 0.
##
## Like PlayerDodgeCommand, the sequence is parsed separately from the rest:
## a malformed command still occupied its sequence number, so the host
## consumes the sequence first and only then rejects the payload.

## v38 SELL_LOOT always draws from this expedition. SELL only draws from the bag.
enum Action { TALK, ACCEPT, REPORT, CLAIM, CLAIM_ACHIEVEMENT, BUY, SELL, SELL_LOOT, SELL_BATCH, BUY_BATCH }

const KEYS := ["action", "target_id", "expected_run", "quantity", "sequence", "world_id", "world_revision"]
const MAX_ID_LENGTH := 64
const MAX_SEQUENCE := 0x7fffffff
const MAX_RUN := 0x7fffffff

var action: Action = Action.TALK
var target_id: StringName = &""
var expected_run: int = 0
var quantity: int = 0
var batch: VillageTradeBatch
var sequence: int = -1
var world_id: StringName = &""
var world_revision: int = -1
var error_message: String = ""

static func make(p_action: Action, p_target_id: StringName, p_expected_run: int, p_sequence: int,
		p_world_id: StringName, p_world_revision: int, p_quantity: int = 0) -> QuestIntentCommand:
	var command := QuestIntentCommand.new()
	command.action = p_action
	command.target_id = p_target_id
	command.expected_run = p_expected_run
	command.quantity = p_quantity
	command.sequence = p_sequence
	command.world_id = p_world_id
	command.world_revision = p_world_revision
	return command

static func uses_run(p_action: Action) -> bool:
	return p_action in [Action.ACCEPT, Action.REPORT, Action.CLAIM]

static func needs_conversation(p_action: Action) -> bool:
	return uses_run(p_action) or is_trade(p_action)

static func is_trade(p_action: Action) -> bool:
	return p_action in [Action.BUY, Action.SELL, Action.SELL_LOOT] or is_batch(p_action)

static func is_batch(p_action: Action) -> bool:
	return p_action in [Action.SELL_BATCH, Action.BUY_BATCH]

func returns_loot() -> bool:
	return (action == Action.TALK and target_id == VillageTradeService.MERCHANT) or action in [Action.SELL_LOOT, Action.SELL_BATCH]

func to_payload() -> Dictionary:
	var data := {
		"action": int(action),
		"target_id": String(target_id),
		"expected_run": expected_run,
		"quantity": quantity,
		"sequence": sequence,
		"world_id": String(world_id),
		"world_revision": world_revision,
	}
	if batch != null:
		data["purchase" if batch.buying else "sale"] = batch.to_payload()
	return data

## Always returns a command. sequence is filled whenever the payload carries a
## usable one, even if another field is wrong; error_message names the first
## problem.
static func from_payload(payload: Variant) -> QuestIntentCommand:
	var command := QuestIntentCommand.new()
	if not payload is Dictionary:
		command.error_message = "Quest intent payload must be a Dictionary"
		return command
	var data := payload as Dictionary
	var raw_sequence: Variant = data.get("sequence")
	if raw_sequence is int and raw_sequence > 0 and raw_sequence <= MAX_SEQUENCE:
		command.sequence = raw_sequence
	command.error_message = _payload_error(data)
	if not command.error_message.is_empty():
		return command
	command.action = int(data.action) as Action
	command.target_id = StringName(data.target_id)
	command.expected_run = data.expected_run
	command.quantity = data.quantity
	if is_batch(command.action):
		var buying := command.action == Action.BUY_BATCH
		command.batch = VillageTradeBatch.from_payload(data.purchase if buying else data.sale, buying)
		if command.batch == null:
			command.error_message = "Invalid trade selection"
	command.world_id = StringName(data.world_id)
	command.world_revision = data.world_revision
	return command

static func _payload_error(data: Dictionary) -> String:
	var has_rows: bool = data.get("action") is int and data.action in [Action.SELL_BATCH, Action.BUY_BATCH]
	if data.size() != KEYS.size() + int(has_rows):
		return "Quest intent has unexpected fields"
	for key in KEYS:
		if not data.has(key):
			return "Quest intent is missing %s" % key
	for key in ["action", "expected_run", "quantity", "sequence", "world_revision"]:
		if not data[key] is int:
			return "Quest intent %s must be an integer" % key
	for key in ["target_id", "world_id"]:
		if not data[key] is String:
			return "Quest intent %s must be a string" % key
	if data.sequence <= 0 or data.sequence > MAX_SEQUENCE:
		return "Quest intent sequence is out of range"
	if data.action < Action.TALK or data.action > Action.BUY_BATCH:
		return "Unknown quest intent action"
	if not _valid_id(data.target_id, false) or not _valid_id(data.world_id, true):
		return "Quest intent IDs are malformed"
	if data.world_revision < 0:
		return "Quest intent world revision is negative"
	if has_rows:
		if not data.has("purchase" if data.action == Action.BUY_BATCH else "sale"):
			return "Missing trade selection"
		if data.target_id != String(VillageTradeService.MERCHANT) or data.quantity != 0:
			return "Batch trade requires the merchant and per-item quantities"
	elif is_trade(data.action as Action):
		if data.quantity < 1 or data.quantity > VillageTradeService.MAX_QUANTITY:
			return "Trade quantity is out of range"
	elif data.quantity != 0:
		return "Only trades may specify a quantity"
	if uses_run(data.action as Action):
		if data.expected_run < 0 or data.expected_run > MAX_RUN:
			return "Quest intent run is out of range"
	elif data.expected_run != 0:
		return "This quest intent carries no run"
	return ""

## Content IDs are snake_case; a world ID may also hold the ":" of
## "adventure:<region>".
static func _valid_id(value: String, world: bool) -> bool:
	if value.is_empty() or value.length() > MAX_ID_LENGTH:
		return false
	for character in value:
		if not (character == "_" or (world and character == ":") or (character >= "a" and character <= "z") or (character >= "0" and character <= "9")):
			return false
	return true
