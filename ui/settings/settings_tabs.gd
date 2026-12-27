class_name SettingsTabs
extends VBoxContainer
## Both the title screen and the in-game System page use this control.
## The HUD inserts its session-only rules above the local gameplay options.

signal bindings_changed
signal ui_scale_changed

enum Page { GAMEPLAY, AUDIO, DISPLAY, KEYS, LANGUAGE }
const TITLES := ["SETTINGS_GAMEPLAY", "SETTINGS_AUDIO", "SETTINGS_DISPLAY", "SETTINGS_KEYS", "SETTINGS_LANGUAGE"]
const VOLUME_LABELS := ["SETTINGS_MASTER", "SETTINGS_AMBIENCE", "SETTINGS_EFFECTS", "SETTINGS_MUSIC"]
const ACTION_LABELS := {
	&"move_left": "SETTINGS_LEFT", &"move_right": "SETTINGS_RIGHT",
	&"move_up": "SETTINGS_UP", &"move_down": "SETTINGS_DOWN",
	&"jump": "SETTINGS_JUMP", &"primary_attack": "SETTINGS_ATTACK",
	&"dodge": "SETTINGS_DODGE", &"interact": "SETTINGS_INTERACT",
	&"use_quick_item": "SETTINGS_QUICK", &"open_inventory": "HUD_INVENTORY",
	&"open_equipment": "HUD_EQUIPMENT", &"open_perks": "HUD_PERKS",
	&"open_map": "HUD_MAP", &"open_quest_journal": "HUD_QUESTS", &"open_achievement_journal": "HUD_JOURNAL",
}

var tabs: Array[Button] = []
var pages: Array[VBoxContainer] = []
var session_rules := VBoxContainer.new()
var language_option := LanguageOptionButton.new()
var prompts := CheckButton.new()
var amounts := CheckButton.new()
var mute := CheckButton.new()
var _preview := AudioStreamPlayer.new()
var _preview_end := Timer.new()
var _preview_buttons: Array[Button] = []
var sliders: Array[HSlider] = []
var _readouts: Array[Label] = []
var _dragging := false
var display_mode := OptionButton.new()
var resolution := OptionButton.new()
var vsync := CheckButton.new()
var limit := OptionButton.new()
var ui_scale := OptionButton.new()
var camera_angle := OptionButton.new()
var bindings: Dictionary[StringName, Button] = {}
var reset := Button.new()
var _listening: StringName = &""
var _resolution_hint: Label
var _hint := Label.new()
var _error := Label.new()
var _slot_labels: Array[Label] = []

func _ready() -> void:
	LocalSettings.initialize()
	add_theme_constant_override("separation", 14)
	custom_minimum_size = Vector2(580, 390)
	var strip := HBoxContainer.new()
	add_child(strip)
	var group := ButtonGroup.new()
	for title: String in TITLES:
		var tab := Button.new()
		tab.text = title
		tab.custom_minimum_size.y = 42
		tab.size_flags_horizontal = SIZE_EXPAND_FILL
		tab.toggle_mode = true
		tab.button_group = group
		tab.add_theme_stylebox_override("pressed", ItemUIStyle.box(Color("edd398"), Color("fff1c9"), 2))
		for state: String in ["font_pressed_color", "font_hover_pressed_color"]:
			tab.add_theme_color_override(state, Color("20281f"))
		tab.pressed.connect(select.bind(tabs.size()))
		strip.add_child(tab)
		tabs.append(tab)
		var page := VBoxContainer.new()
		page.add_theme_constant_override("separation", 10)
		add_child(page)
		pages.append(page)
	session_rules.add_theme_constant_override("separation", 10)
	pages[Page.GAMEPLAY].add_child(session_rules)
	_toggle(Page.GAMEPLAY, "SETTINGS_PROMPTS", prompts)
	_toggle(Page.GAMEPLAY, "SETTINGS_AMOUNTS", amounts)
	_toggle(Page.AUDIO, "SETTINGS_MUTE", mute)
	for i in LocalSettings.BUSES.size():
		_volume(i)
	_build_preview()
	pages[Page.DISPLAY].add_theme_constant_override("separation", 7)
	display_mode.add_item("SETTINGS_WINDOWED", LocalSettings.DisplayMode.WINDOWED)
	display_mode.add_item("SETTINGS_FULLSCREEN", LocalSettings.DisplayMode.FULLSCREEN)
	display_mode.add_item("SETTINGS_BORDERLESS", LocalSettings.DisplayMode.BORDERLESS)
	display_mode.item_selected.connect(_select_display_mode)
	_row(Page.DISPLAY, "SETTINGS_DISPLAY_MODE", display_mode)
	resolution.item_selected.connect(_select_resolution)
	_row(Page.DISPLAY, "SETTINGS_RESOLUTION", resolution)
	_toggle(Page.DISPLAY, "SETTINGS_VSYNC", vsync)
	for fps: int in LocalSettings.FRAME_LIMITS:
		limit.add_item("SETTINGS_UNLIMITED" if fps == 0 else str(fps))
	limit.item_selected.connect(_apply.unbind(1))
	_row(Page.DISPLAY, "SETTINGS_LIMIT", limit)
	for percent: int in LocalSettings.UI_SCALES:
		ui_scale.add_item("SETTINGS_SCALE_DEFAULT" if percent == 100 else "%d%%" % percent, percent)
	ui_scale.item_selected.connect(_select_ui_scale)
	_row(Page.DISPLAY, "SETTINGS_UI_SCALE", ui_scale)
	for degrees in range(GroundSpace.MIN_ANGLE, GroundSpace.MAX_ANGLE + 1):
		camera_angle.add_item("%d°" % degrees, degrees)
	camera_angle.item_selected.connect(_select_camera_angle)
	_row(Page.DISPLAY, "SETTINGS_CAMERA_ANGLE", camera_angle)
	_resolution_hint = _note(pages[Page.DISPLAY], "SETTINGS_WINDOW_HINT")
	_build_keys()
	_row(Page.LANGUAGE, "SETTINGS_LANGUAGE", language_option)
	_note(pages[Page.LANGUAGE], "SETTINGS_LANGUAGE_HINT")
	_error.text = "SETTINGS_SAVE_ERROR"
	_error.add_theme_color_override("font_color", Color("ffae9c"))
	add_child(_error)
	_error.hide()
	visibility_changed.connect(_visibility_changed)
	get_window().size_changed.connect(_window_resized, CONNECT_DEFERRED)
	select(Page.GAMEPLAY)
	refresh()

func _row(page: Page, title: String, control: Control) -> void:
	var row := HBoxContainer.new()
	row.custom_minimum_size.y = 37 if page == Page.DISPLAY else 44
	pages[page].add_child(row)
	var label := Label.new()
	label.text = title
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(label)
	control.custom_minimum_size.x = 274
	control.size_flags_vertical = SIZE_SHRINK_CENTER
	row.add_child(control)

func _toggle(page: Page, title: String, button: CheckButton) -> void:
	button.text = title
	button.custom_minimum_size.y = 37 if page == Page.DISPLAY else 44
	button.toggled.connect(_apply.unbind(1))
	pages[page].add_child(button)

func _note(parent: Control, title: String) -> Label:
	var label := Label.new()
	label.text = title
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color", ItemUIStyle.MUTED)
	parent.add_child(label)
	return label

func _volume(index: int) -> void:
	var row := HBoxContainer.new()
	_row(Page.AUDIO, VOLUME_LABELS[index], row)
	var slider := HSlider.new()
	slider.size_flags_horizontal = SIZE_EXPAND_FILL
	slider.custom_minimum_size.y = 30
	row.add_child(slider)
	sliders.append(slider)
	var readout := Label.new()
	readout.custom_minimum_size.x = 62
	readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(readout)
	_readouts.append(readout)
	slider.drag_started.connect(func() -> void: _dragging = true)
	slider.value_changed.connect(func(value: float) -> void:
		readout.text = "%d%%" % int(value)
		LocalSettings.set_volume(LocalSettings.BUSES[index], int(value))
		if not _dragging:
			_save()
	)
	slider.drag_ended.connect(func(changed: bool) -> void:
		_dragging = false
		if changed:
			_save()
	)

func _build_preview() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	pages[Page.AUDIO].add_child(row)
	add_child(_preview)
	add_child(_preview_end)
	_preview_end.one_shot = true
	_preview_end.timeout.connect(_preview.stop)
	pages[Page.AUDIO].hidden.connect(_preview.stop)
	for title: String in ["SETTINGS_PREVIEW_FLOW", "SETTINGS_PREVIEW_DROP"]:
		var button := Button.new()
		button.size_flags_horizontal = SIZE_EXPAND_FILL
		button.custom_minimum_size.y = 40
		button.text = title
		button.pressed.connect(_play_sample.bind(_preview_buttons.size() == 0))
		row.add_child(button)
		_preview_buttons.append(button)

func _play_sample(flow: bool) -> void:
	_preview.stop()
	_preview.bus = &"Ambience" if flow else &"Effects"
	_preview.volume_db = -12.0 if flow else -9.0
	_preview.stream = load("res://assets/audio/sewer/sewer_flow.ogg" if flow else "res://assets/audio/sewer/drip_tunnel.ogg")
	_preview.play()
	_preview_end.start(3.0)

func _build_keys() -> void:
	var page := pages[Page.KEYS]
	var actions := HBoxContainer.new()
	page.add_child(actions)
	_hint.size_flags_horizontal = SIZE_EXPAND_FILL
	_hint.add_theme_color_override("font_color", ItemUIStyle.ACCENT)
	actions.add_child(_hint)
	reset.text = "SETTINGS_RESET_KEYS"
	reset.pressed.connect(_reset_keys)
	actions.add_child(reset)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.y = 246
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	page.add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 6)
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_right", 10)
	scroll.add_child(margin)
	margin.add_child(grid)
	for action: StringName in KeyBindings.ACTIONS:
		var row := HBoxContainer.new()
		row.size_flags_horizontal = SIZE_EXPAND_FILL
		grid.add_child(row)
		var label := Label.new()
		label.size_flags_horizontal = SIZE_EXPAND_FILL
		if action in LocalInputContext.SKILL_ACTIONS:
			_slot_labels.append(label)
		else:
			label.text = ACTION_LABELS[action]
		row.add_child(label)
		var button := Button.new()
		bindings[action] = button
		button.custom_minimum_size = Vector2(100, 36)
		button.pressed.connect(_listen.bind(action))
		row.add_child(button)
	_refresh_slots()

func _refresh_slots() -> void:
	for i in _slot_labels.size():
		_slot_labels[i].text = LocalizationManager.text("SETTINGS_SLOT", {"slot": i + 1})

func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		_refresh_slots()
		_refresh_resolutions.call_deferred()

func select(page: Page) -> void:
	_cancel()
	for i in tabs.size():
		pages[i].visible = i == page
	tabs[page].button_pressed = true
	if page == Page.DISPLAY:
		_refresh_resolutions()

func _visibility_changed() -> void:
	if is_visible_in_tree():
		refresh()
	else:
		select(Page.GAMEPLAY)

func refresh() -> void:
	prompts.set_pressed_no_signal(LocalSettings.show_prompts)
	amounts.set_pressed_no_signal(LocalSettings.show_amounts)
	mute.set_pressed_no_signal(LocalSettings.muted)
	display_mode.select(display_mode.get_item_index(LocalSettings.display_mode))
	_refresh_resolutions()
	vsync.set_pressed_no_signal(LocalSettings.vsync)
	limit.select(LocalSettings.FRAME_LIMITS.find(LocalSettings.fps_limit))
	ui_scale.select(ui_scale.get_item_index(LocalSettings.ui_scale))
	camera_angle.select(camera_angle.get_item_index(GroundSpace.camera_angle))
	for button in _preview_buttons:
		button.disabled = LocalSettings.muted
	for i in sliders.size():
		var percent := LocalSettings.volumes[LocalSettings.BUSES[i]]
		sliders[i].set_value_no_signal(percent)
		_readouts[i].text = "%d%%" % percent
	language_option.refresh()
	_cancel()

func _window_resized() -> void:
	if resolution.is_visible_in_tree():
		_refresh_resolutions()

func _refresh_resolutions() -> void:
	resolution.clear()
	if LocalSettings.display_mode == LocalSettings.DisplayMode.FULLSCREEN:
		_resolution_hint.text = "SETTINGS_FULL_HINT"
		var screen := LocalSettings.monitor_size()
		var base := get_window().content_scale_size
		var options := LocalSettings.fullscreen_options(screen, base)
		for preset in options:
			var caption := _format_size(options[preset])
			if preset == LocalSettings.FullResolution.NATIVE:
				caption = LocalizationManager.text("SETTINGS_NATIVE", {"size": caption})
			resolution.add_item(caption, preset)
		resolution.select(maxi(0, resolution.get_item_index(LocalSettings.full_resolution)))
	elif LocalSettings.display_mode == LocalSettings.DisplayMode.BORDERLESS:
		_resolution_hint.text = "SETTINGS_BORDERLESS_HINT"
		var screen := LocalSettings.monitor_size()
		resolution.add_item(LocalizationManager.text("SETTINGS_NATIVE", {"size": _format_size(screen)}))
		resolution.set_item_metadata(0, Vector2i.ZERO)
		for size in LocalSettings.window_options(screen):
			if size == screen:
				continue
			resolution.add_item(_format_size(size))
			resolution.set_item_metadata(resolution.item_count - 1, size)
			if size == LocalSettings.borderless_size:
				resolution.select(resolution.item_count - 1)
	else:
		_resolution_hint.text = "SETTINGS_WINDOW_HINT"
		var current := get_window().size
		if DisplayServer.get_name() == "headless" and LocalSettings.window_size != Vector2i.ZERO:
			current = LocalSettings.window_size
		var sizes := LocalSettings.window_options(LocalSettings.window_bounds())
		if current not in sizes:
			# A user can drag the window to a size that isn't a saved preset.
			sizes.append(current)
		for size in sizes:
			resolution.add_item(_format_size(size))
			resolution.set_item_metadata(resolution.item_count - 1, size)
		resolution.select(sizes.find(current))
	resolution.disabled = resolution.item_count < 2

func _format_size(size: Vector2i) -> String:
	return "%d × %d" % [size.x, size.y]

func _select_camera_angle(index: int) -> void:
	GroundSpace.camera_angle = camera_angle.get_item_id(index)
	_save()

func _select_ui_scale(index: int) -> void:
	LocalSettings.ui_scale = ui_scale.get_item_id(index)
	ui_scale_changed.emit()
	_save()

func _select_display_mode(index: int) -> void:
	LocalSettings.display_mode = display_mode.get_item_id(index) as LocalSettings.DisplayMode
	LocalSettings.apply_display()
	_save()
	_refresh_resolutions.call_deferred()

func _select_resolution(index: int) -> void:
	if LocalSettings.display_mode == LocalSettings.DisplayMode.FULLSCREEN:
		LocalSettings.full_resolution = resolution.get_item_id(index) as LocalSettings.FullResolution
	elif LocalSettings.display_mode == LocalSettings.DisplayMode.BORDERLESS:
		LocalSettings.borderless_size = resolution.get_item_metadata(index)
	else:
		LocalSettings.window_size = resolution.get_item_metadata(index)
	LocalSettings.apply_display(true)
	_save()
	_refresh_resolutions.call_deferred()

func _apply() -> void:
	LocalSettings.show_prompts = prompts.button_pressed
	LocalSettings.show_amounts = amounts.button_pressed
	LocalSettings.muted = mute.button_pressed
	for button in _preview_buttons:
		button.disabled = LocalSettings.muted
	LocalSettings.set_volume("Master", LocalSettings.volumes["Master"])
	var display_changed: bool = LocalSettings.vsync != vsync.button_pressed or LocalSettings.fps_limit != LocalSettings.FRAME_LIMITS[limit.selected]
	LocalSettings.vsync = vsync.button_pressed
	LocalSettings.fps_limit = LocalSettings.FRAME_LIMITS[limit.selected]
	if display_changed:
		LocalSettings.apply_display()
		_refresh_resolutions.call_deferred()
	_save()

func _save() -> void:
	_error.visible = not LocalSettings.save()

func _listen(action: StringName) -> void:
	_cancel()
	_listening = action
	bindings[action].text = "…"
	_hint.text = "SETTINGS_PRESS_KEY"
	set_process_input(true)

func _cancel() -> void:
	set_process_input(false)
	_listening = &""
	_hint.text = "SETTINGS_KEYS_HINT"
	for action: StringName in bindings:
		bindings[action].text = KeyBindings.caption(action)

func _reset_keys() -> void:
	KeyBindings.restore(ConfigFile.new())
	_finish_change()

func _finish_change() -> void:
	_cancel()
	_save()
	bindings_changed.emit()

func _input(event: InputEvent) -> void:
	if _listening == &"" or not is_visible_in_tree() or not event is InputEventKey:
		return
	get_viewport().set_input_as_handled()
	if not event.pressed or event.echo:
		return
	if event.physical_keycode == KEY_ESCAPE:
		_cancel()
		return
	var error := KeyBindings.rebind(_listening, event.physical_keycode)
	if not error.is_empty():
		_hint.text = error
		return
	_finish_change()
