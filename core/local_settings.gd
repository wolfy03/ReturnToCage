class_name LocalSettings
extends RefCounted
## Installation preferences share the language file, independently of game saves.

const FRAME_LIMITS := [0, 30, 60, 90, 120, 144, 165, 240]
const BUSES := ["Master", "Ambience", "Effects"]

static var show_prompts := true
static var show_amounts := true
static var muted := false
static var volumes: Dictionary[String, int] = {}
static var fullscreen := false
static var vsync := true
static var fps_limit := 0
static var _initialized := false

static func initialize() -> void:
	if not _initialized:
		var file := ConfigFile.new()
		file.load(LocalizationManager.settings_path)
		apply_config(file)

static func apply_config(file: ConfigFile) -> void:
	_initialized = true
	show_prompts = _flag(file, "gameplay", "prompts", true)
	show_amounts = _flag(file, "gameplay", "amounts", true)
	muted = _flag(file, "audio", "muted", false)
	for bus: String in BUSES:
		var raw: Variant = file.get_value("audio", bus, 100)
		set_volume(bus, clampi(raw, 0, 100) if raw is int else 100)
	fullscreen = _flag(file, "display", "fullscreen", false)
	vsync = _flag(file, "display", "vsync", true)
	var limit: Variant = file.get_value("display", "fps_limit", 0)
	fps_limit = limit if limit is int and limit in FRAME_LIMITS else 0
	apply_display()
	KeyBindings.restore(file)

static func _flag(file: ConfigFile, section: String, key: String, fallback: bool) -> bool:
	var raw: Variant = file.get_value(section, key, fallback)
	return raw if raw is bool else fallback

static func set_volume(bus: String, percent: int) -> void:
	volumes[bus] = percent
	var index := AudioServer.get_bus_index(bus)
	if index >= 0:
		AudioServer.set_bus_mute(index, percent == 0 or (index == 0 and muted))
		AudioServer.set_bus_volume_linear(index, percent / 100.0)

static func apply_display() -> void:
	Engine.max_fps = fps_limit
	if DisplayServer.get_name() == "headless":
		return
	var mode := DisplayServer.window_get_mode()
	if fullscreen != (mode in [DisplayServer.WINDOW_MODE_FULLSCREEN, DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN]):
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)

static func save() -> bool:
	var file := ConfigFile.new()
	file.load(LocalizationManager.settings_path)
	file.set_value("gameplay", "prompts", show_prompts)
	file.set_value("gameplay", "amounts", show_amounts)
	file.set_value("audio", "muted", muted)
	for bus: String in BUSES:
		file.set_value("audio", bus, volumes[bus])
	file.set_value("display", "fullscreen", fullscreen)
	file.set_value("display", "vsync", vsync)
	file.set_value("display", "fps_limit", fps_limit)
	KeyBindings.store_keys(file)
	return file.save(LocalizationManager.settings_path) == OK
