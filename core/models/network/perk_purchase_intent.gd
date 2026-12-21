class_name PerkPurchaseIntent
extends RefCounted
## One client perk purchase request (protocol v24, P7). It names the star, the
## rank and perk revision the requester saw, a sequence, and the session, world
## and connection it was made in. The host derives the player from the
## connection and decides cost and effects; the client names neither.
##
## Like the other intents, the sequence is parsed separately so a malformed
## request still consumes its number.

const KEYS := ["perk_id", "expected_rank", "expected_revision", "sequence", "session_id", "connection", "world_id", "world_revision"]
const MAX_SEQUENCE := 0x7fffffff
const MAX_ID_LENGTH := 64

var perk_id: StringName = &""
var expected_rank: int = 0
var expected_revision: int = 0
var sequence: int = -1
var session_id: String = ""
var connection: int = 0
var world_id: StringName = &""
var world_revision: int = -1
var error_message: String = ""

static func make(p_perk_id: StringName, p_expected_rank: int, p_expected_revision: int, p_sequence: int,
		p_session_id: String, p_connection: int, p_world_id: StringName, p_world_revision: int) -> PerkPurchaseIntent:
	var intent := PerkPurchaseIntent.new()
	intent.perk_id = p_perk_id
	intent.expected_rank = p_expected_rank
	intent.expected_revision = p_expected_revision
	intent.sequence = p_sequence
	intent.session_id = p_session_id
	intent.connection = p_connection
	intent.world_id = p_world_id
	intent.world_revision = p_world_revision
	return intent

func to_payload() -> Dictionary:
	return {
		"perk_id": String(perk_id), "expected_rank": expected_rank, "expected_revision": expected_revision,
		"sequence": sequence, "session_id": session_id, "connection": connection,
		"world_id": String(world_id), "world_revision": world_revision,
	}

static func from_payload(payload: Variant) -> PerkPurchaseIntent:
	var intent := PerkPurchaseIntent.new()
	if not payload is Dictionary:
		intent.error_message = "Perk intent payload must be a Dictionary"
		return intent
	var data := payload as Dictionary
	var raw_sequence: Variant = data.get("sequence")
	if raw_sequence is int and raw_sequence > 0 and raw_sequence <= MAX_SEQUENCE:
		intent.sequence = raw_sequence
	intent.error_message = _payload_error(data)
	if not intent.error_message.is_empty():
		return intent
	intent.perk_id = StringName(data.perk_id)
	intent.expected_rank = data.expected_rank
	intent.expected_revision = data.expected_revision
	intent.session_id = data.session_id
	intent.connection = data.connection
	intent.world_id = StringName(data.world_id)
	intent.world_revision = data.world_revision
	return intent

static func valid_content_id(value: Variant) -> bool:
	if not value is String or (value as String).is_empty() or (value as String).length() > MAX_ID_LENGTH:
		return false
	for character in value as String:
		if not (character == "_" or (character >= "a" and character <= "z") or (character >= "0" and character <= "9")):
			return false
	return true

static func _payload_error(data: Dictionary) -> String:
	if data.size() != KEYS.size():
		return "Perk intent has unexpected fields"
	for key in KEYS:
		if not data.has(key):
			return "Perk intent is missing %s" % key
	for key in ["expected_rank", "expected_revision", "sequence", "connection", "world_revision"]:
		if not data[key] is int:
			return "Perk intent %s must be an integer" % key
	for key in ["perk_id", "session_id", "world_id"]:
		if not data[key] is String:
			return "Perk intent %s must be a string" % key
	if data.sequence <= 0 or data.sequence > MAX_SEQUENCE:
		return "Perk intent sequence is out of range"
	if not valid_content_id(data.perk_id):
		return "Perk intent perk ID is malformed"
	if (data.session_id as String).is_empty() or (data.session_id as String).length() > PlayerSkillCommand.MAX_SESSION_LENGTH:
		return "Perk intent session is malformed"
	if not PlayerSkillStateSnapshot.valid_world_id(data.world_id):
		return "Perk intent world is malformed"
	if data.expected_rank < 0 or data.expected_revision < 0 or data.connection <= 0 or data.world_revision < 0:
		return "Perk intent context is out of range"
	return ""
