extends PanelContainer

const SUN := preload("res://ui/hud/sun.svg")
const MOON := preload("res://ui/hud/moon.svg")

var network: MultiplayerPanel
var icon := TextureRect.new()
var readout := Label.new()
var _minute := -1

func _ready() -> void:
	name = "WorldClock"
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_TOP_RIGHT)
	grow_horizontal = GROW_DIRECTION_BEGIN
	offset_top = 14
	offset_right = -18
	var frame := ItemUIStyle.box(Color("172827ef"), Color("c7a76b"))
	frame.content_margin_left = 11
	frame.content_margin_right = 13
	frame.shadow_size = 4
	frame.shadow_color = Color("080b0d60")
	add_theme_stylebox_override("panel", frame)
	var row := HBoxContainer.new()
	row.mouse_filter = MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 9)
	add_child(row)
	icon.mouse_filter = MOUSE_FILTER_IGNORE
	icon.custom_minimum_size = Vector2(30, 30)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	row.add_child(icon)
	readout.mouse_filter = MOUSE_FILTER_IGNORE
	readout.custom_minimum_size.x = 62
	readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	readout.add_theme_font_size_override("font_size", 21)
	readout.add_theme_color_override("font_color", Color("fff5dc"))
	row.add_child(readout)
	_refresh()

func _process(_delta: float) -> void:
	if is_visible_in_tree():
		_refresh()

func _refresh() -> void:
	var inset := 18.0
	if is_instance_valid(network) and network.visible:
		inset = (get_viewport_rect().size.x - network.left_edge()) / get_parent().scale.x + 10.0
	if offset_right != -inset:
		position.x = get_parent().size.x - inset - size.x
	var time := GameSession.time_of_day()
	var minute := floori(time * 1440.0)
	if minute != _minute:
		_minute = minute
		readout.text = "%02d:%02d" % [floori(minute / 60.0), minute % 60]
	var texture := MOON if EnvironmentPresenter.night_weight(time) >= 0.5 else SUN
	if icon.texture != texture:
		icon.texture = texture
