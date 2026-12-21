class_name SkillHotbar
extends RefCounted
## Number keys select skill IDs. A definition's slot remains the existing
## combat/network command, independent of its position on this player's bar.

const KEYS: Array[int] = [1, 2, 3, 4, 5, 6, 7, 8]
const FIELD := "skill_hotbar"
const CLIENT_PATH := "user://client_skill_hotbars.cfg"

var _ids: Array[StringName] = []

func _init() -> void:
	reset()

func reset() -> void:
	_ids.resize(KEYS.size())
	_ids.fill(&"")
	for slot: int in SkillDefinition.SLOT_STATS:
		var skill := ContentRegistry.get_skill_by_slot(slot)
		if skill != null:
			_ids[slot - 1] = skill.id

func skill_at(key: int) -> SkillDefinition:
	if not KEYS.has(key) or _ids[key - 1].is_empty():
		return null
	return ContentRegistry.get_definition(_ids[key - 1]) as SkillDefinition

func key_for(id: StringName) -> int:
	return 0 if id.is_empty() else _ids.find(id) + 1

## A skill can be prepared before unlocking it. This never grants access.
func assign(key: int, id: StringName) -> bool:
	if not KEYS.has(key) or _ids[key - 1] == id:
		return false
	if not id.is_empty():
		var skill := ContentRegistry.get_definition(id) as SkillDefinition
		if skill == null or ContentRegistry.get_skill_by_slot(skill.slot) != skill:
			return false
		var old := key_for(id)
		if old > 0:
			_ids[old - 1] = _ids[key - 1]
	_ids[key - 1] = id
	return true

func to_array() -> Array[String]:
	var result: Array[String] = []
	for id in _ids:
		result.append(String(id))
	return result

func restore(data: Variant) -> void:
	if not data is Array or data.size() != KEYS.size():
		reset()
		return
	_ids.fill(&"")
	for key in KEYS:
		var raw: Variant = data[key - 1]
		if raw is String and not raw.is_empty() and key_for(raw) == 0:
			assign(key, raw)

## A joining client never writes the host's save. Keep its own shortcuts
## locally per profile and saved world, without changing the skill protocol.
func client_preferences(player_id: StringName, session: String, write: bool) -> void:
	if player_id.is_empty() or session.is_empty():
		return
	var config := ConfigFile.new()
	var error := config.load(CLIENT_PATH)
	if error != OK and error != ERR_FILE_NOT_FOUND:
		push_warning("Could not read client skill shortcuts")
		return
	var key := session.uri_encode()
	if write:
		config.set_value(player_id, key, to_array())
		if config.save(CLIENT_PATH) != OK:
			push_warning("Could not save client skill shortcuts")
	elif config.has_section_key(player_id, key):
		restore(config.get_value(player_id, key))
