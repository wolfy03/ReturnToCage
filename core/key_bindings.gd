class_name KeyBindings
extends RefCounted
## Replace only the primary physical key of actions declared in project.godot.
## Alternate keys and controller events always come from the project.

const ACTIONS := LocalInputContext.GAMEPLAY_ACTIONS + [&"open_inventory"]
const FIXED := [&"pause", &"open_status"]

static func primary(action: StringName) -> Key:
	return (InputMap.action_get_events(action)[0] as InputEventKey).physical_keycode

static func caption(action: StringName) -> String:
	return OS.get_keycode_string(primary(action))

static func _defaults(action: StringName) -> Array:
	return ProjectSettings.get_setting("input/" + String(action)).events

static func _allowed(key: int) -> bool:
	return (key >= KEY_SPACE and key <= KEY_ASCIITILDE) or key in [KEY_SHIFT, KEY_CTRL] \
		or (key >= KEY_KP_0 and key <= KEY_KP_9) \
		or (key >= KEY_F1 and key <= KEY_F12 and key != KEY_F10)

static func _replace(action: StringName, key: Key) -> void:
	var defaults := _defaults(action)
	var event := defaults[0] as InputEventKey
	if event.physical_keycode != key:
		event = InputEventKey.new()
		event.physical_keycode = key
	Input.action_release(action)
	InputMap.action_erase_events(action)
	InputMap.action_add_event(action, event)
	for i in range(1, defaults.size()):
		InputMap.action_add_event(action, defaults[i])

static func rebind(action: StringName, key: Key) -> String:
	if action not in ACTIONS or not _allowed(key):
		return "SETTINGS_KEY_RESERVED"
	for other: StringName in ACTIONS + FIXED:
		if other != action and primary(other) == key:
			return "SETTINGS_KEY_CONFLICT"
	_replace(action, key)
	return ""

static func store_keys(file: ConfigFile) -> void:
	for action: StringName in ACTIONS:
		file.set_value("keys", action, primary(action))

static func restore(file: ConfigFile) -> void:
	# Validate the complete layout before applying it so swapped keys survive a restart.
	var layout: Dictionary[StringName, int] = {}
	for action: StringName in ACTIONS:
		# Older settings stored these four actions with a map-specific prefix.
		var stored := action
		if String(action).begins_with("game_") and not file.has_section_key("keys", action):
			stored = StringName(String(action).replace("game_", "park_"))
		var key: Variant = file.get_value("keys", stored, _defaults(action)[0].physical_keycode)
		if key is not int or not _allowed(key) or key in layout.values():
			layout.clear()
			break
		layout[action] = key
	for action: StringName in ACTIONS:
		var key: Key = layout.get(action, _defaults(action)[0].physical_keycode)
		if key != primary(action):
			_replace(action, key)
