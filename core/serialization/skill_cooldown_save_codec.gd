class_name SkillCooldownSaveCodec
extends RefCounted
## Save v7 form of one player's skill cooldowns (S3):
## players[id].player_state.skill_cooldowns.
##
##   [{"skill_id": "skill_sprint", "remaining": 8.0}]
##
## Entries are written in skill ID order, so the same state always writes the
## same file. Only remaining seconds are saved: stamina, peer IDs and network
## sequences are runtime values. The effect a skill applied stays in
## active_effects under the source "skill:<skill_id>" and is restored by the
## ordinary effect path; read() only cross-checks it.
##
## read() is strict and is called before a staged session is accepted. Any
## error is fatal to the staged candidate, so the live session is kept and the
## ordinary backup recovery chooses the next valid file.

const KEYS: Array[String] = ["skill_id", "remaining"]
const FIELD := "skill_cooldowns"
const EFFECT_SOURCE_PREFIX := "skill:"

static func to_save(state: SkillState) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if state == null:
		return result
	for skill_id in state.active_skill_ids():
		result.append({"skill_id": String(skill_id), "remaining": state.remaining(skill_id)})
	return result

## The effect source a skill uses for the effect it applies.
static func effect_source(skill_id: StringName) -> StringName:
	return StringName(EFFECT_SOURCE_PREFIX + String(skill_id))

## Reads raw cooldown records into `state` after checking them against the
## registry and the already restored `effects`. Returns "" on success; on error
## `state` is left unchanged.
static func read(raw: Variant, state: SkillState, effects: EffectRuntimeModel, registry: Node, label: String) -> String:
	if not raw is Array:
		return "Invalid Save v7 skill cooldowns: %s" % label
	var values: Dictionary[StringName, float] = {}
	for entry in raw:
		if not entry is Dictionary:
			return "Invalid Save v7 skill cooldown record: %s" % label
		var record: Dictionary = entry
		for key in record:
			if not key is String or not KEYS.has(key):
				return "Unknown field in Save v7 skill cooldown: %s" % label
		for key in KEYS:
			if not record.has(key):
				return "Missing field in Save v7 skill cooldown: %s.%s" % [label, key]
		if not record.skill_id is String or String(record.skill_id).is_empty():
			return "Invalid Save v7 skill cooldown ID: %s" % label
		var skill_id := StringName(record.skill_id)
		var skill_label := "%s/%s" % [label, skill_id]
		if values.has(skill_id):
			return "Duplicate Save v7 skill cooldown: %s" % skill_label
		var skill := registry.get_definition(skill_id) as SkillDefinition if registry != null else null
		if skill == null:
			return "Unknown skill in Save v7 skill cooldown: %s" % skill_label
		if not SaveData.is_number(record.remaining):
			return "Invalid Save v7 skill cooldown time: %s" % skill_label
		var remaining := float(record.remaining)
		if remaining <= 0.0 or remaining > skill.cooldown_seconds:
			return "Save v7 skill cooldown time out of range: %s" % skill_label
		values[skill_id] = remaining
	var effect_error := _effect_error(values, effects, registry, label)
	if not effect_error.is_empty():
		return effect_error
	if state == null or not state.restore(values):
		return "Cannot restore Save v7 skill cooldowns: %s" % label
	return ""

## A skill effect is only valid while its skill is cooling down for at least as
## long: S4 starts both together and S2 advances both under one gate.
static func _effect_error(values: Dictionary[StringName, float], effects: EffectRuntimeModel, registry: Node, label: String) -> String:
	if effects == null:
		return ""
	for active: ActiveEffect in effects.active_effects.values():
		var source := String(active.source_id)
		if not source.begins_with(EFFECT_SOURCE_PREFIX):
			continue
		var skill_id := StringName(source.substr(EFFECT_SOURCE_PREFIX.length()))
		var effect_label := "%s/%s" % [label, source]
		var skill := registry.get_definition(skill_id) as SkillDefinition if registry != null and not skill_id.is_empty() else null
		if skill == null:
			return "Save v7 skill effect has an unknown skill source: %s" % effect_label
		if active.persistent or active.definition == null or active.definition.id != skill.effect_id:
			return "Save v7 skill effect does not match its skill: %s" % effect_label
		if not values.has(skill_id) or values[skill_id] < active.remaining:
			return "Save v7 skill cooldown is shorter than its effect: %s" % effect_label
	return ""
