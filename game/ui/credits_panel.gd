class_name CreditsPanel
extends ColorRect
## Project-specific notices live in a single imported resource. Engine notices
## come from the running build so a Godot upgrade also updates the licenses.

const CREDITS := preload("res://credits/credits.json")
const TABS := ["CREDITS_ASSETS", "CREDITS_NOTICES", "CREDITS_LICENSES"]
var _buttons: Array[Button] = []
var _back := Button.new()
var _content := RichTextLabel.new()
var _previous: Control

func _ready() -> void:
	hide()
	color = Color(0.09, 0.13, 0.10, 0.70)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var card := PanelContainer.new()
	add_child(card)
	card.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	card.anchor_left = 0.15
	card.anchor_right = 0.85
	card.anchor_top = 0.07
	card.anchor_bottom = 0.93
	card.add_theme_stylebox_override("panel", GameTheme.card(GameTheme.PAPER, 0.99, 26))
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 15)
	card.add_child(column)
	var header := HBoxContainer.new()
	column.add_child(header)
	var title := Label.new()
	title.text = "GAME_CREDITS"
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 30)
	header.add_child(title)
	_back.text = "GAME_BACK"
	_back.pressed.connect(close)
	header.add_child(_back)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 8)
	column.add_child(tabs)
	var group := ButtonGroup.new()
	for key: String in TABS:
		var button := Button.new()
		button.text = key
		button.toggle_mode = true
		button.button_group = group
		button.size_flags_horizontal = SIZE_EXPAND_FILL
		button.add_theme_stylebox_override("pressed", GameTheme.card(GameTheme.INK, 1.0, 10))
		button.pressed.connect(select.bind(_buttons.size()))
		tabs.add_child(button)
		_buttons.append(button)
	_content.size_flags_vertical = SIZE_EXPAND_FILL
	_content.selection_enabled = true
	_content.focus_mode = FOCUS_ALL
	_content.auto_translate_mode = AUTO_TRANSLATE_MODE_DISABLED
	_content.add_theme_color_override("default_color", GameTheme.INK)
	_content.add_theme_color_override("selection_color", Color("cae5ab"))
	_content.add_theme_constant_override("line_separation", 4)
	column.add_child(_content)

func open() -> void:
	_previous = get_viewport().gui_get_focus_owner()
	show()
	select(0)
	_buttons[0].grab_focus()

func close() -> void:
	hide()
	if is_instance_valid(_previous):
		_previous.grab_focus()

func _input(event: InputEvent) -> void:
	if visible and event.is_action_pressed(&"pause"):
		get_viewport().set_input_as_handled()
		close()

func _heading(title: String) -> void:
	_content.push_font_size(21)
	_content.push_color(Color("416633"))
	_content.add_text(title + "\n")
	_content.pop()
	_content.pop()

func select(index: int) -> void:
	_buttons[index].button_pressed = true
	_content.clear()
	match index:
		0:
			var language := LocalizationManager.get_current_language()
			for entry: Dictionary in CREDITS.data.entries:
				_heading(entry.title)
				_content.add_text(entry.author + "   ·   " + entry.license + "\n")
				_content.add_text(entry.get(language, entry.en) + "\n")
				_content.push_font_size(14)
				_content.push_color(Color("635e4d"))
				_content.add_text(entry.source.uri_decode() + "\n")
				if entry.has("license_url"):
					_content.add_text(entry.license_url + "\n")
				_content.pop()
				_content.pop()
				_content.newline()
		1:
			for component: Dictionary in Engine.get_copyright_info():
				_heading(component.name)
				for part: Dictionary in component.parts:
					_content.add_text("© " + "\n© ".join(part.copyright) + "\n")
					_content.add_text(part.license + "\n")
				_content.newline()
		2:
			_heading("Godot Engine")
			_content.add_text(Engine.get_license_text() + "\n\n")
			for entry: Dictionary in CREDITS.data.entries:
				if entry.has("notice"):
					_heading(entry.title)
					_content.add_text(entry.notice + "\n\n")
			var licenses := Engine.get_license_info()
			for key: String in licenses:
				_heading(key)
				_content.add_text(licenses[key] + "\n\n")
	_content.scroll_to_line(0)
