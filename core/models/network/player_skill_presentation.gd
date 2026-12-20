class_name PlayerSkillPresentation
extends RefCounted
## A committed skill use, shown to the ready peers of the user's world
## (protocol v23, S7). Presentation only: who used which skill, a number that
## removes duplicates, and the world it happened in. No cost, cooldown or effect
## time — those are the owner's private state — and a receiver never runs an
## effect from it.

const KEYS := ["world_id", "world_revision", "peer_id", "skill_id", "sequence"]

var world_id: StringName = &""
var world_revision: int = -1
var peer_id: int = 0
var skill_id: StringName = &""
var sequence: int = -1
var error_message: String = ""

static func make(p_world_id: StringName, p_world_revision: int, p_peer_id: int, p_skill_id: StringName,
		p_sequence: int) -> PlayerSkillPresentation:
	var event := PlayerSkillPresentation.new()
	event.world_id = p_world_id
	event.world_revision = p_world_revision
	event.peer_id = p_peer_id
	event.skill_id = p_skill_id
	event.sequence = p_sequence
	return event

func to_payload() -> Dictionary:
	return {"world_id": String(world_id), "world_revision": world_revision, "peer_id": peer_id,
		"skill_id": String(skill_id), "sequence": sequence}

static func from_payload(payload: Variant, registry: Node) -> PlayerSkillPresentation:
	var event := PlayerSkillPresentation.new()
	if not payload is Dictionary:
		event.error_message = "Skill presentation payload must be a Dictionary"
		return event
	var data := payload as Dictionary
	if data.size() != KEYS.size():
		event.error_message = "Skill presentation has unexpected fields"
		return event
	for key in KEYS:
		if not data.has(key):
			event.error_message = "Skill presentation is missing %s" % key
			return event
	if not data.world_id is String or not data.world_revision is int or not data.peer_id is int \
			or not data.skill_id is String or not data.sequence is int:
		event.error_message = "Skill presentation has a wrong type"
		return event
	if not PlayerSkillStateSnapshot.valid_world_id(data.world_id) or data.world_revision < 0 \
			or data.peer_id <= 0 or data.sequence <= 0 or data.sequence > PlayerSkillCommand.MAX_SEQUENCE:
		event.error_message = "Skill presentation context is out of range"
		return event
	if registry == null or not registry.get_definition(StringName(data.skill_id)) is SkillDefinition:
		event.error_message = "Skill presentation names no skill"
		return event
	event.world_id = StringName(data.world_id)
	event.world_revision = data.world_revision
	event.peer_id = data.peer_id
	event.skill_id = StringName(data.skill_id)
	event.sequence = data.sequence
	return event
