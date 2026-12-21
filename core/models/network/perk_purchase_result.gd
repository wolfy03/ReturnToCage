class_name PerkPurchaseResult
extends RefCounted
## The host's answer to one PerkPurchaseIntent, sent to its requester only
## (protocol v24, P7). code is one of GameSession's machine-readable perk codes,
## or "invalid" for a malformed or out-of-context request. The new ranks and
## points arrive separately in the owner's PerkStateSnapshot.

const KEYS := ["sequence", "perk_id", "code", "revision"]
const CODES: Array[String] = ["ok", "no_authority", "busy", "invalid_player", "no_actor", "dead", "transition", "expedition",
	"hurt", "stale", "no_points", "prerequisite", "max_rank", "unknown_perk", "invalid"]

var sequence: int = -1
var perk_id: StringName = &""
var code: StringName = &"invalid"
## The owner's perk revision after the request (unchanged on refusal).
var revision: int = 0
var error_message: String = ""

static func make(p_sequence: int, p_perk_id: StringName, p_code: StringName, p_revision: int) -> PerkPurchaseResult:
	var result := PerkPurchaseResult.new()
	result.sequence = p_sequence
	result.perk_id = p_perk_id
	result.code = p_code
	result.revision = p_revision
	return result

func success() -> bool:
	return code == &"ok"

func to_payload() -> Dictionary:
	return {"sequence": sequence, "perk_id": String(perk_id), "code": String(code), "revision": revision}

static func from_payload(payload: Variant) -> PerkPurchaseResult:
	var result := PerkPurchaseResult.new()
	if not payload is Dictionary:
		result.error_message = "Perk result payload must be a Dictionary"
		return result
	var data := payload as Dictionary
	if data.size() != KEYS.size():
		result.error_message = "Perk result has unexpected fields"
		return result
	for key in KEYS:
		if not data.has(key):
			result.error_message = "Perk result is missing %s" % key
			return result
	if not data.sequence is int or not data.perk_id is String or not data.code is String or not data.revision is int:
		result.error_message = "Perk result has a wrong type"
		return result
	if data.sequence <= 0 or data.sequence > PerkPurchaseIntent.MAX_SEQUENCE or data.revision < 0:
		result.error_message = "Perk result context is out of range"
		return result
	if not CODES.has(data.code):
		result.error_message = "Unknown perk result code"
		return result
	if not (data.perk_id as String).is_empty() and not PerkPurchaseIntent.valid_content_id(data.perk_id):
		result.error_message = "Perk result perk ID is malformed"
		return result
	result.sequence = data.sequence
	result.perk_id = StringName(data.perk_id)
	result.code = StringName(data.code)
	result.revision = data.revision
	return result
