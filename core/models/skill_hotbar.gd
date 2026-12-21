class_name SkillHotbar
extends RefCounted
## Number keys select skills or consumable item types. A definition's slot remains the existing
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

func entry_at(key: int) -> ContentDefinition:
	if not KEYS.has(key) or _ids[key - 1].is_empty():
		return null
	return ContentRegistry.get_definition(_ids[key - 1])

func skill_at(key: int) -> SkillDefinition:
	return entry_at(key) as SkillDefinition

## Bind types, never stacks. Depletion, sorting and transfers keep the shortcut.
static func can_bind(entry: ContentDefinition) -> bool:
	if entry is SkillDefinition:
		return ContentRegistry.get_skill_by_slot(entry.slot) == entry
	return entry is ItemDefinition and ItemDisplayCategory.for_item(entry) == ItemDisplayCategory.Kind.CONSUMABLE \
		and entry.category != ItemDefinition.ItemCategory.RETURN_ITEM and entry.is_consumable()

func key_for(id: StringName) -> int:
	return 0 if id.is_empty() else _ids.find(id) + 1

## A skill can be prepared before unlocking it. This never grants access.
func assign(key: int, id: StringName) -> bool:
	if not KEYS.has(key) or _ids[key - 1] == id:
		return false
	if not id.is_empty():
		if not can_bind(ContentRegistry.get_definition(id)):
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

## Save v8 reader check. The writer always stores eight distinct texts, so any
## other shape is a damaged save. An ID that no longer names a bindable skill or
## consumable is not damage: content may change, and restore() leaves that key empty.
static func save_error(data: Variant, owner: String) -> String:
	if not data is Array or data.size() != KEYS.size():
		return "Invalid skill hotbar for %s" % owner
	var seen: Dictionary[String, bool] = {}
	for raw: Variant in data:
		if not raw is String:
			return "Invalid skill hotbar entry for %s" % owner
		if not raw.is_empty():
			if seen.has(raw):
				return "Duplicate skill hotbar entry for %s: %s" % [owner, raw]
			seen[raw] = true
	return ""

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
