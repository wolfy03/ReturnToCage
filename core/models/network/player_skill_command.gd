class_name PlayerSkillCommand
extends RefCounted
## One client skill request (protocol v23, S7). It names the slot and the
## context the requester saw — never a cost, an effect, a perk or a result. The
## host derives the sender from the connection and re-checks everything.
##
## Context: the session, the host-issued connection serial (from the owner's
## PlayerSkillStateSnapshot), the world and its revision, and the life the
## request was made in. A request from an earlier session, connection, world or
## life is discarded by the host.
##
## Like PlayerDodgeCommand, the sequence is parsed separately: a malformed
## command still occupied its number, so the host consumes the sequence first and
## only then rejects the payload.

const KEYS := ["slot", "sequence", "session_id", "connection", "world_id", "world_revision", "life_id"]
const MAX_SEQUENCE := 0x7fffffff
const MAX_SESSION_LENGTH := 64
const MAX_WORLD_LENGTH := 64

var slot: int = 0
var aim := Vector2.ZERO
var sequence: int = -1
var session_id: String = ""
var connection: int = 0
var world_id: StringName = &""
var world_revision: int = -1
var life_id: int = -1
var error_message: String = ""

static func make(p_slot: int, p_sequence: int, p_session_id: String, p_connection: int,
		p_world_id: StringName, p_world_revision: int, p_life_id: int) -> PlayerSkillCommand:
	var command := PlayerSkillCommand.new()
	command.slot = p_slot
	command.sequence = p_sequence
	command.session_id = p_session_id
	command.connection = p_connection
	command.world_id = p_world_id
	command.world_revision = p_world_revision
	command.life_id = p_life_id
	return command

func is_valid_after(previous_sequence: int) -> bool:
	return sequence > 0 and sequence > previous_sequence

func to_payload() -> Dictionary:
	var data := {
		"slot": slot, "sequence": sequence, "session_id": session_id, "connection": connection,
		"world_id": String(world_id), "world_revision": world_revision, "life_id": life_id,
	}
	if slot == SkillDefinition.FIREBALL_SLOT:
		data.aim = aim
	return data

## Always returns a command. sequence is filled whenever the payload carries a
## usable one, even if another field is wrong; error_message names the first
## problem.
static func from_payload(payload: Variant) -> PlayerSkillCommand:
	var command := PlayerSkillCommand.new()
	if not payload is Dictionary:
		command.error_message = "Skill command payload must be a Dictionary"
		return command
	var data := payload as Dictionary
	var raw_sequence: Variant = data.get("sequence")
	if raw_sequence is int and raw_sequence > 0 and raw_sequence <= MAX_SEQUENCE:
		command.sequence = raw_sequence
	command.error_message = _payload_error(data)
	if not command.error_message.is_empty():
		return command
	command.slot = data.slot
	if command.slot == SkillDefinition.FIREBALL_SLOT:
		command.aim = data.aim
	command.session_id = data.session_id
	command.connection = data.connection
	command.world_id = StringName(data.world_id)
	command.world_revision = data.world_revision
	command.life_id = data.life_id
	return command

static func _payload_error(data: Dictionary) -> String:
	var projectile: bool = data.get("slot") is int and data.slot == SkillDefinition.FIREBALL_SLOT
	if projectile and (not data.get("aim") is Vector2 or not GroundSpace.valid_aim(data.aim)):
		return "Invalid projectile direction"
	if data.size() != KEYS.size() + (1 if projectile else 0):
		return "Skill command has unexpected fields"
	for key in KEYS:
		if not data.has(key):
			return "Skill command is missing %s" % key
	for key in ["slot", "sequence", "connection", "world_revision", "life_id"]:
		if not data[key] is int:
			return "Skill command %s must be an integer" % key
	for key in ["session_id", "world_id"]:
		if not data[key] is String:
			return "Skill command %s must be a string" % key
	if data.sequence <= 0 or data.sequence > MAX_SEQUENCE:
		return "Skill command sequence is out of range"
	if not SkillDefinition.SLOTS.has(data.slot):
		return "Skill command slot is out of range"
	if (data.session_id as String).is_empty() or (data.session_id as String).length() > MAX_SESSION_LENGTH:
		return "Skill command session is malformed"
	if not PlayerSkillStateSnapshot.valid_world_id(data.world_id):
		return "Skill command world is malformed"
	if data.connection <= 0 or data.world_revision < 0 or data.life_id < 0:
		return "Skill command context is out of range"
	return ""
