class_name LocalSettings
extends RefCounted
## Installation preferences share the language file, independently of game saves.

enum DisplayMode { WINDOWED, FULLSCREEN, BORDERLESS }
enum FullResolution { NATIVE, BASE, NATIVE_16_9, BASE_16_9 }

const WINDOW_SIZES: Array[Vector2i] = [
	Vector2i(800, 450), Vector2i(960, 540), Vector2i(1152, 648), Vector2i(1280, 720),
	Vector2i(1366, 768), Vector2i(1440, 810), Vector2i(1600, 900), Vector2i(1920, 810),
	Vector2i(1920, 1080), Vector2i(1920, 1200), Vector2i(2240, 945), Vector2i(2560, 1080),
	Vector2i(2560, 1440), Vector2i(2560, 1600), Vector2i(3440, 1440), Vector2i(3840, 2160),
]
const UI_SCALES := [80, 90, 100, 110, 120]
const FRAME_LIMITS := [0, 30, 60, 90, 120, 144, 165, 240]
const BUSES := ["Master", "Ambience", "Effects", "Music"]

static var show_prompts := true
static var show_amounts := true
static var muted := false
static var volumes: Dictionary[String, int] = {}
static var display_mode := DisplayMode.WINDOWED
## Zero follows the current monitor.
static var borderless_size := Vector2i.ZERO
static var _before_borderless := Rect2i()
## Zero leaves the startup size (including --resolution) to the engine.
static var window_size := Vector2i.ZERO
static var full_resolution := FullResolution.NATIVE
static var vsync := true
static var fps_limit := 0
static var ui_scale := 100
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
	var legacy_mode := DisplayMode.FULLSCREEN if _flag(file, "display", "fullscreen", false) else DisplayMode.WINDOWED
	var mode: Variant = file.get_value("display", "mode", legacy_mode)
	display_mode = mode if mode is int and mode in DisplayMode.values() else DisplayMode.WINDOWED
	window_size = _load_size(file, "window_size")
	borderless_size = _load_size(file, "borderless_size")
	var preset: Variant = file.get_value("display", "full_resolution", FullResolution.NATIVE)
	full_resolution = preset if preset is int and preset in FullResolution.values() else FullResolution.NATIVE
	vsync = _flag(file, "display", "vsync", true)
	var percent: Variant = file.get_value("display", "ui_scale", 100)
	ui_scale = percent if percent is int and percent in UI_SCALES else 100
	var angle: Variant = file.get_value("display", "camera_angle", GroundSpace.DEFAULT_ANGLE)
	GroundSpace.camera_angle = angle if angle is int else GroundSpace.DEFAULT_ANGLE
	var limit: Variant = file.get_value("display", "fps_limit", 0)
	fps_limit = limit if limit is int and limit in FRAME_LIMITS else 0
	apply_display(true)
	KeyBindings.restore(file)

static func _load_size(file: ConfigFile, key: String) -> Vector2i:
	var size: Variant = file.get_value("display", key, Vector2i.ZERO)
	return size if size is Vector2i and size in WINDOW_SIZES else Vector2i.ZERO

static func _flag(file: ConfigFile, section: String, key: String, fallback: bool) -> bool:
	var raw: Variant = file.get_value(section, key, fallback)
	return raw if raw is bool else fallback

static func set_volume(bus: String, percent: int) -> void:
	volumes[bus] = percent
	var index := AudioServer.get_bus_index(bus)
	if index >= 0:
		AudioServer.set_bus_mute(index, percent == 0 or (index == 0 and muted))
		AudioServer.set_bus_volume_linear(index, percent / 100.0)

static func window_options(bounds: Vector2i) -> Array[Vector2i]:
	var options: Array[Vector2i] = []
	for size in WINDOW_SIZES:
		if size.x <= bounds.x and size.y <= bounds.y:
			options.append(size)
	return options

static func window_bounds() -> Vector2i:
	if DisplayServer.get_name() == "headless":
		return WINDOW_SIZES.back()
	var area := DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen())
	var frame := DisplayServer.window_get_size_with_decorations() - DisplayServer.window_get_size()
	return area.size - frame

## Native draws directly at screen resolution. Base renders the logical canvas
## first, then stretches it to the same screen. KEEP adds bars on wider displays.
static func fullscreen_options(screen: Vector2i, base: Vector2i) -> Dictionary[int, Vector2i]:
	var options: Dictionary[int, Vector2i] = {FullResolution.NATIVE: screen}
	var factor := minf(float(screen.x) / base.x, float(screen.y) / base.y)
	if factor > 1.0:
		options[FullResolution.BASE] = Vector2i((Vector2(screen) / factor).floor())
	var fitted := Vector2i((Vector2(base) * factor).floor())
	# Avoid near-duplicate options on 1366 × 768 displays.
	if (screen - fitted).length() > 2.0:
		options[FullResolution.NATIVE_16_9] = fitted
		if factor > 1.0:
			options[FullResolution.BASE_16_9] = base
	return options

static func monitor_size() -> Vector2i:
	if DisplayServer.get_name() == "headless":
		return WINDOW_SIZES.back()
	return DisplayServer.screen_get_size(DisplayServer.window_get_current_screen())

static func _set_borderless(window: Window, enabled: bool, resize: bool) -> void:
	if enabled == window.borderless and not (enabled and resize):
		return
	if not enabled:
		window.borderless = false
		if _before_borderless.has_area():
			window.size = _before_borderless.size
			window.position = _before_borderless.position
			_before_borderless = Rect2i()
		return
	if not window.borderless:
		window.mode = Window.MODE_WINDOWED
		_before_borderless = Rect2i(window.position, window.size)
		window.borderless = true
	var screen := window.current_screen
	var bounds := DisplayServer.screen_get_size(screen)
	window.size = borderless_size
	window.position = DisplayServer.screen_get_position(screen) + (bounds - borderless_size) / 2

static func apply_display(resize: bool = false) -> void:
	Engine.max_fps = fps_limit
	if DisplayServer.get_name() == "headless":
		return
	var window := (Engine.get_main_loop() as SceneTree).root
	var fullscreen := display_mode == DisplayMode.FULLSCREEN
	var borderless := display_mode == DisplayMode.BORDERLESS
	if borderless and borderless_size != Vector2i.ZERO:
		var bounds := monitor_size()
		if borderless_size == bounds or borderless_size not in window_options(bounds):
			borderless_size = Vector2i.ZERO
	# Windows treats an exactly screen-sized undecorated window as exclusive.
	# Use Godot's multi-window fullscreen mode for the native borderless choice.
	var target := Window.MODE_WINDOWED
	if fullscreen:
		target = Window.MODE_EXCLUSIVE_FULLSCREEN
	elif borderless and borderless_size == Vector2i.ZERO:
		target = Window.MODE_FULLSCREEN
	var was_borderless := window.borderless
	var was_fullscreen := window.mode in [Window.MODE_FULLSCREEN, Window.MODE_EXCLUSIVE_FULLSCREEN]
	if was_fullscreen and window.mode != target:
		window.mode = Window.MODE_WINDOWED
	_set_borderless(window, borderless and target == Window.MODE_WINDOWED, resize)
	if target != Window.MODE_WINDOWED and window.mode != target:
		window.mode = target
	if fullscreen:
		var screen := DisplayServer.screen_get_size(window.current_screen)
		if not fullscreen_options(screen, window.content_scale_size).has(full_resolution):
			full_resolution = FullResolution.NATIVE
	var render_at_base := fullscreen and full_resolution in [FullResolution.BASE, FullResolution.BASE_16_9]
	var keep_aspect := fullscreen and full_resolution in [FullResolution.NATIVE_16_9, FullResolution.BASE_16_9]
	window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP if keep_aspect else Window.CONTENT_SCALE_ASPECT_EXPAND
	window.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT if render_at_base else Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	if display_mode == DisplayMode.WINDOWED and (resize or was_fullscreen or was_borderless) and window_size != Vector2i.ZERO:
		if window.mode == Window.MODE_MAXIMIZED:
			window.mode = Window.MODE_WINDOWED
		var options := window_options(window_bounds())
		if not options.is_empty():
			if window_size not in options:
				window_size = options.back()
			var area := DisplayServer.screen_get_usable_rect(window.current_screen)
			window.size = window_size
			var frame_offset := window.position - window.get_position_with_decorations()
			window.position = area.get_center() - window.get_size_with_decorations() / 2 + frame_offset
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)

static func save() -> bool:
	var file := ConfigFile.new()
	file.load(LocalizationManager.settings_path)
	file.set_value("gameplay", "prompts", show_prompts)
	file.set_value("gameplay", "amounts", show_amounts)
	file.set_value("audio", "muted", muted)
	for bus: String in BUSES:
		file.set_value("audio", bus, volumes[bus])
	file.set_value("display", "mode", display_mode)
	if file.has_section_key("display", "fullscreen"):
		file.erase_section_key("display", "fullscreen")
	file.set_value("display", "borderless_size", borderless_size)
	file.set_value("display", "window_size", window_size)
	file.set_value("display", "full_resolution", full_resolution)
	file.set_value("display", "vsync", vsync)
	file.set_value("display", "fps_limit", fps_limit)
	file.set_value("display", "ui_scale", ui_scale)
	file.set_value("display", "camera_angle", GroundSpace.camera_angle)
	KeyBindings.store_keys(file)
	return file.save(LocalizationManager.settings_path) == OK
