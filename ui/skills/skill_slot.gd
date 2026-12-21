class_name SkillSlot
extends PanelContainer
## One fixed-size hotkey cell. Let the whole surface receive a drag or right click.

var _number := Label.new()
var _title := Label.new()
var _icon := TextureRect.new()
var _status := Label.new()
var _empty := Label.new()
var _editing := false
var _hovered := false

func _init(key: int) -> void:
	name = "Slot%d" % key
	size_flags_horizontal = SIZE_EXPAND_FILL
	size_flags_vertical = SIZE_EXPAND_FILL
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 0)
	add_child(rows)
	var top := HBoxContainer.new()
	rows.add_child(top)
	var bottom := HBoxContainer.new()
	rows.add_child(bottom)
	set_key(KeyBindings.caption(LocalInputContext.SKILL_ACTIONS[key - 1]))
	_number.custom_minimum_size = Vector2(24, 20)
	_number.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_number.add_theme_font_size_override("font_size", 14)
	top.add_child(_number)
	_title.add_theme_font_size_override("font_size", 12)
	_title.clip_text = true
	_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_title.size_flags_horizontal = SIZE_EXPAND_FILL
	top.add_child(_title)
	_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_icon.custom_minimum_size = Vector2(24, 24)
	bottom.add_child(_icon)
	_status.add_theme_font_size_override("font_size", 12)
	_status.clip_text = true
	_status.size_flags_horizontal = SIZE_EXPAND_FILL
	bottom.add_child(_status)
	_empty.text = "+"
	_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_empty.add_theme_font_size_override("font_size", 21)
	add_child(_empty)
	for child: Control in find_children("*", "Control", true, false):
		child.mouse_filter = MOUSE_FILTER_IGNORE
	mouse_entered.connect(_hover.bind(true))
	mouse_exited.connect(_hover.bind(false))

func set_key(caption: String) -> void:
	_number.text = caption

func set_editing(value: bool) -> void:
	_editing = value
	_restyle()

func _hover(value: bool) -> void:
	_hovered = value
	if _editing:
		_restyle()

func _restyle() -> void:
	var empty := _empty.visible
	var edge := Color("5b675d") if empty else Color("a6956d")
	if _editing:
		edge = Color("fff1bc") if _hovered else ItemUIStyle.ACCENT
	var fill := Color("162424") if empty else Color("101b1b")
	var box := ItemUIStyle.box(Color("355748") if _editing and _hovered else fill, edge)
	box.set_content_margin_all(3)
	add_theme_stylebox_override("panel", box)
	_empty.modulate = Color("d7bb7a") if _editing else Color("52655f")
	_number.add_theme_color_override("font_color", ItemUIStyle.MUTED if empty else Color("14201c"))
	var badge := StyleBoxFlat.new()
	badge.bg_color = Color.TRANSPARENT if empty else Color("edcf90")
	badge.set_corner_radius_all(2)
	_number.add_theme_stylebox_override("normal", badge)
	mouse_default_cursor_shape = CURSOR_DRAG if _editing and not empty else CURSOR_ARROW

func display(title: String, icon: Texture2D, status: String, color: Color, locked: bool, hint: String) -> void:
	var empty := title.is_empty()
	if empty != _empty.visible or not has_theme_stylebox_override("panel"):
		_empty.visible = empty
		_restyle()
	_title.text = title
	_title.modulate = ItemUIStyle.MUTED if locked else Color.WHITE
	_icon.texture = icon
	_icon.modulate = Color("888888") if locked else Color.WHITE
	_status.text = status
	_status.add_theme_color_override("font_color", color)
	tooltip_text = hint
