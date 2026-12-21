class_name PlayerSkillStateSnapshot
extends RefCounted
## The owner's skill state, sent by the host to that player only (protocol v23,
## S7). One snapshot always carries every fixed slot, so a client replaces its
## whole view at once or not at all:
##
##   {session_id, player_id, connection, revision,
##    slots: [{slot, skill_id, stamina_cost, granted, cooldown, effect}]}
##
## revision grows with every send to the same connection; a client ignores a
## snapshot that is not newer. connection is the host's serial for this owner's
## connection, echoed by PlayerSkillCommand. cooldown and effect are remaining
## seconds (0 when none). Nothing of another player is ever in it.

const KEYS := ["session_id", "player_id", "connection", "revision", "perk_revision", "slots"]
const SLOT_KEYS := ["slot", "skill_id", "stamina_cost", "granted", "cooldown", "effect"]
const MAX_REVISION := 0x7fffffff
const MAX_ID_LENGTH := 64

class SlotState:
	extends RefCounted
	var slot: int
	var skill_id: StringName
	var stamina_cost: float
	var granted: bool
	var cooldown: float
	var effect: float

	func to_payload() -> Dictionary:
		return {"slot": slot, "skill_id": String(skill_id), "stamina_cost": stamina_cost,
			"granted": granted, "cooldown": cooldown, "effect": effect}

var session_id: String = ""
var player_id: StringName = &""
var connection: int = 0
var revision: int = 0
## The owner's PerkState.revision the access and costs were computed from (v24).
var perk_revision: int = 0
## Slot number -> SlotState, every fixed slot present.
var slots: Dictionary[int, SlotState] = {}
var error_message: String = ""

## Builds the host-side snapshot for one player from its live state.
static func capture(p_session_id: String, p_player_id: StringName, p_connection: int, p_revision: int,
		state: PlayerState, access_of: Callable, registry: Node) -> PlayerSkillStateSnapshot:
	var snapshot := PlayerSkillStateSnapshot.new()
	snapshot.session_id = p_session_id
	snapshot.player_id = p_player_id
	snapshot.connection = p_connection
	snapshot.revision = p_revision
	var personal := GameSession.progression.get_personal_progression(p_player_id) if GameSession != null else null
	snapshot.perk_revision = personal.perks.revision if personal != null else 0
	for slot: int in SkillDefinition.SLOTS:
		var skill := registry.get_skill_by_slot(slot) as SkillDefinition
		if skill == null or state == null:
			continue
		var access: SkillAccess = access_of.call(p_player_id, skill.id)
		var entry := SlotState.new()
		entry.slot = slot
		entry.skill_id = skill.id
		entry.stamina_cost = access.stamina_cost if access != null else skill.stamina_cost
		entry.granted = access != null and access.granted
		entry.cooldown = state.skills.remaining(skill.id)
		var effect: ActiveEffect = state.effects.active_effects.get(
			StringName("%s/%s" % [SkillCooldownSaveCodec.effect_source(skill.id), skill.effect_id]))
		entry.effect = effect.remaining if effect != null else 0.0
		snapshot.slots[slot] = entry
	return snapshot

func to_payload() -> Dictionary:
	var entries: Array[Dictionary] = []
	var ordered: Array[int] = []
	ordered.assign(slots.keys())
	ordered.sort()
	for slot in ordered:
		entries.append(slots[slot].to_payload())
	return {"session_id": session_id, "player_id": String(player_id), "connection": connection,
		"revision": revision, "perk_revision": perk_revision, "slots": entries}

## Validates the whole payload against the registry and the expected owner
## before anything is accepted. On any error the result has error_message set
## and must not be applied.
static func from_payload(payload: Variant, registry: Node, expected_player_id: StringName) -> PlayerSkillStateSnapshot:
	var snapshot := PlayerSkillStateSnapshot.new()
	snapshot.error_message = _read(snapshot, payload, registry, expected_player_id)
	return snapshot

static func valid_world_id(value: Variant) -> bool:
	if not value is String or (value as String).is_empty() or (value as String).length() > MAX_ID_LENGTH:
		return false
	for character in value as String:
		if not (character == "_" or character == ":" or (character >= "a" and character <= "z") or (character >= "0" and character <= "9")):
			return false
	return true

static func _read(snapshot: PlayerSkillStateSnapshot, payload: Variant, registry: Node, expected_player_id: StringName) -> String:
	if not payload is Dictionary:
		return "Skill state payload must be a Dictionary"
	var data := payload as Dictionary
	if data.size() != KEYS.size():
		return "Skill state has unexpected fields"
	for key in KEYS:
		if not data.has(key):
			return "Skill state is missing %s" % key
	if not data.session_id is String or not data.player_id is String or not data.connection is int \
			or not data.revision is int or not data.perk_revision is int or not data.slots is Array:
		return "Skill state has a wrong type"
	if (data.session_id as String).is_empty() or (data.session_id as String).length() > PlayerSkillCommand.MAX_SESSION_LENGTH:
		return "Skill state session is malformed"
	if expected_player_id.is_empty() or data.player_id != String(expected_player_id):
		return "Skill state belongs to another player"
	if data.connection <= 0 or data.revision <= 0 or data.revision > MAX_REVISION or data.perk_revision < 0:
		return "Skill state context is out of range"
	var expected_slots: Array = SkillDefinition.SLOTS
	if (data.slots as Array).size() != expected_slots.size():
		return "Skill state slot count is wrong"
	var read: Dictionary[int, SlotState] = {}
	for raw in data.slots:
		var entry_error := _slot_error(raw, registry)
		if not entry_error.is_empty():
			return entry_error
		var entry := SlotState.new()
		entry.slot = raw.slot
		entry.skill_id = StringName(raw.skill_id)
		entry.stamina_cost = float(raw.stamina_cost)
		entry.granted = raw.granted
		entry.cooldown = float(raw.cooldown)
		entry.effect = float(raw.effect)
		if read.has(entry.slot):
			return "Skill state slot is duplicated"
		read[entry.slot] = entry
	for slot in expected_slots:
		if not read.has(slot):
			return "Skill state slot is missing"
	snapshot.session_id = data.session_id
	snapshot.player_id = StringName(data.player_id)
	snapshot.connection = data.connection
	snapshot.revision = data.revision
	snapshot.perk_revision = data.perk_revision
	snapshot.slots = read
	return ""

static func _slot_error(raw: Variant, registry: Node) -> String:
	if not raw is Dictionary:
		return "Skill state slot is not a Dictionary"
	var entry := raw as Dictionary
	if entry.size() != SLOT_KEYS.size():
		return "Skill state slot has unexpected fields"
	for key in SLOT_KEYS:
		if not entry.has(key):
			return "Skill state slot is missing %s" % key
	if not entry.slot is int or not entry.skill_id is String or not entry.granted is bool:
		return "Skill state slot has a wrong type"
	for key in ["stamina_cost", "cooldown", "effect"]:
		if not (entry[key] is float or entry[key] is int) or not is_finite(float(entry[key])) or float(entry[key]) < 0.0:
			return "Skill state slot %s is out of range" % key
	var skill := registry.get_skill_by_slot(entry.slot) as SkillDefinition if registry != null else null
	if skill == null or entry.skill_id != String(skill.id):
		return "Skill state slot does not match the content"
	if skill.slot == SkillDefinition.FIREBALL_SLOT:
		if float(entry.stamina_cost) != 0.0 or float(entry.effect) != 0.0 or float(entry.cooldown) > skill.cooldown_seconds:
			return "Invalid projectile skill state"
		return ""
	var effect := registry.get_definition(skill.effect_id) as EffectDefinition
	if float(entry.stamina_cost) > PlayerSkillResult.MAX_COST or float(entry.cooldown) > skill.cooldown_seconds \
			or effect == null or float(entry.effect) > effect.duration_seconds or float(entry.effect) > float(entry.cooldown):
		return "Skill state slot time is out of range"
	return ""
