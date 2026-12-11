class_name QuestIntentResult
extends RefCounted
## One result of a quest intent. The machine code and request identity are
## independent of the message shown to the requester.

const KEYS := ["sequence", "action", "target_id", "expected_run", "code", "message"]
var sequence: int
var action: QuestIntentCommand.Action
var target_id: StringName
var expected_run: int
var success: bool
var code: StringName
var message: String

static func make(command: QuestIntentCommand, ok: bool, reason_code: StringName, text: String) -> QuestIntentResult:
	var result := QuestIntentResult.new()
	result.sequence = command.sequence
	result.action = command.action
	result.target_id = command.target_id
	result.expected_run = command.expected_run
	result.success = ok
	result.code = &"ok" if ok else (&"rejected" if reason_code.is_empty() else reason_code)
	result.message = text
	return result

func encode() -> String:
	return JSON.stringify({"sequence": sequence, "action": int(action), "target_id": String(target_id),
		"expected_run": expected_run, "code": String(code), "message": message})

## v21 extension of an existing result RPC. Decode only the dedicated command
## type, never status/toast text. The caller must still match its pending intent.
static func decode(ok: bool, raw: Variant, command: QuestIntentCommand) -> QuestIntentResult:
	if command == null or not raw is Dictionary or raw.size() != KEYS.size():
		return null
	for key in KEYS:
		if not raw.has(key):
			return null
	for key in ["sequence", "action", "expected_run"]:
		if not SaveData.is_integer(raw[key]) or int(raw[key]) != int(command.get(key)):
			return null
	if not raw.target_id is String or raw.target_id != String(command.target_id) \
			or not raw.code is String or not QuestIntentCommand._valid_id(raw.code, false) \
			or (raw.code == "ok") != ok or not raw.message is String:
		return null
	return make(command, ok, StringName(raw.code), raw.message)
