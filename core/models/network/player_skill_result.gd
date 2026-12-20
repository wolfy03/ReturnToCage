class_name PlayerSkillResult
extends RefCounted
## The host's answer to one PlayerSkillCommand, sent only to its requester
## (protocol v23, S7). It reports the typed SkillUseResult code, the slot, the
## skill and the final cost; it changes no state on the client by itself. The
## owner's cooldowns and effects arrive in PlayerSkillStateSnapshot.

const KEYS := ["sequence", "slot", "code", "skill_id", "stamina_cost"]
const MAX_COST := 100000.0

var sequence: int = -1
var slot: int = 0
var code: SkillUseResult.Code = SkillUseResult.Code.INVALID_SLOT
var skill_id: StringName = &""
var stamina_cost: float = 0.0
var error_message: String = ""

static func from_use(p_sequence: int, result: SkillUseResult) -> PlayerSkillResult:
	var reply := PlayerSkillResult.new()
	reply.sequence = p_sequence
	reply.slot = result.slot
	reply.code = result.code
	reply.skill_id = result.skill_id
	reply.stamina_cost = result.stamina_cost
	return reply

func success() -> bool:
	return code == SkillUseResult.Code.OK

func to_use_result() -> SkillUseResult:
	return SkillUseResult.make(code, slot, skill_id, stamina_cost)

func to_payload() -> Dictionary:
	return {"sequence": sequence, "slot": slot, "code": int(code), "skill_id": String(skill_id), "stamina_cost": stamina_cost}

static func from_payload(payload: Variant, registry: Node) -> PlayerSkillResult:
	var reply := PlayerSkillResult.new()
	if not payload is Dictionary:
		reply.error_message = "Skill result payload must be a Dictionary"
		return reply
	var data := payload as Dictionary
	if data.size() != KEYS.size():
		reply.error_message = "Skill result has unexpected fields"
		return reply
	for key in KEYS:
		if not data.has(key):
			reply.error_message = "Skill result is missing %s" % key
			return reply
	if not data.sequence is int or not data.slot is int or not data.code is int \
			or not data.skill_id is String or not (data.stamina_cost is float or data.stamina_cost is int):
		reply.error_message = "Skill result has a wrong type"
		return reply
	if data.sequence <= 0 or data.sequence > PlayerSkillCommand.MAX_SEQUENCE:
		reply.error_message = "Skill result sequence is out of range"
		return reply
	if data.code < 0 or data.code >= SkillUseResult.Code.size():
		reply.error_message = "Unknown skill result code"
		return reply
	var cost := float(data.stamina_cost)
	if not is_finite(cost) or cost < 0.0 or cost > MAX_COST:
		reply.error_message = "Skill result cost is out of range"
		return reply
	var expected := registry.get_skill_by_slot(data.slot) as SkillDefinition if registry != null else null
	if data.code != SkillUseResult.Code.INVALID_SLOT:
		if expected == null or data.skill_id != String(expected.id):
			reply.error_message = "Skill result does not match its slot"
			return reply
	elif not (data.skill_id as String).is_empty() or expected != null:
		reply.error_message = "Skill result slot is not invalid"
		return reply
	reply.sequence = data.sequence
	reply.slot = data.slot
	reply.code = data.code as SkillUseResult.Code
	reply.skill_id = StringName(data.skill_id)
	reply.stamina_cost = cost
	return reply
