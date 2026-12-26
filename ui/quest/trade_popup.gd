class_name TradePopup
extends ColorRect

func _build_body(width: int) -> VBoxContainer:
	hide()
	color = Color("100f0bbb")
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var center := CenterContainer.new()
	center.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(center)
	center.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	panel.mouse_filter = MOUSE_FILTER_STOP
	panel.custom_minimum_size.x = width
	var style := ItemUIStyle.box(Color("2d2a20"), ItemUIStyle.ACCENT, 2)
	style.set_content_margin_all(22)
	style.set_corner_radius_all(7)
	panel.add_theme_stylebox_override("panel", style)
	center.add_child(panel)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 14)
	panel.add_child(body)
	return body

func _row(body: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	body.add_child(row)
	return row

func _label(parent: Control, heading := false) -> Label:
	var label := QuestUIWidgets.label(parent, "", heading)
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	return label

func _number_field(controls: Control) -> LineEdit:
	var field := LineEdit.new()
	field.alignment = HORIZONTAL_ALIGNMENT_CENTER
	field.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	field.size_flags_horizontal = SIZE_EXPAND_FILL
	field.add_theme_font_size_override("font_size", 22)
	field.add_theme_color_override("font_color", ItemUIStyle.TEXT)
	field.add_theme_stylebox_override("normal", ItemUIStyle.box(Color("191a14"), ItemUIStyle.MUTED))
	field.add_theme_stylebox_override("focus", ItemUIStyle.box(Color.TRANSPARENT, ItemUIStyle.ACCENT, 2))
	controls.add_child(field)
	return field

static func _parse_amount(value: String) -> int:
	if value.length() > 7 or not value.is_valid_int() or value.begins_with("+"):
		return 0
	return maxi(0, value.to_int())

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		accept_event()
		hide()
