class_name VitalGauge
extends HBoxContainer

const HEALTH := preload("res://ui/hud/health.svg")
const MANA := preload("res://ui/hud/mana.svg")
const STAMINA := preload("res://ui/hud/stamina.svg")

var bar := ProgressBar.new()
var amount := Label.new()
var _readout := BoxContainer.new()

func _init(caption: String, icon: Texture2D, color: Color) -> void:
	size_flags_horizontal = SIZE_EXPAND_FILL
	size_flags_vertical = SIZE_SHRINK_CENTER
	add_theme_constant_override("separation", 7)
	var emblem := TextureRect.new()
	emblem.texture = icon
	emblem.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	emblem.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	emblem.custom_minimum_size = Vector2(32, 32)
	add_child(emblem)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 4)
	add_child(column)
	column.add_child(_readout)
	var title := Label.new()
	title.text = caption
	title.add_theme_color_override("font_color", color.lightened(0.42))
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	_readout.add_child(title)
	amount.add_theme_color_override("font_color", Color("fff8e7"))
	_readout.add_child(amount)
	bar.show_percentage = false
	bar.custom_minimum_size.y = 14
	bar.step = 0.0
	var background := StyleBoxFlat.new()
	background.bg_color = Color("0c1112")
	background.set_corner_radius_all(3)
	bar.add_theme_stylebox_override("background", background)
	var fill := StyleBoxFlat.new()
	fill.bg_color = color
	fill.set_corner_radius_all(3)
	fill.border_width_top = 2
	fill.border_color = color.lightened(0.44)
	fill.shadow_color = color.darkened(0.45)
	fill.shadow_offset.y = 2
	fill.shadow_size = 1
	bar.add_theme_stylebox_override("fill", fill)
	column.add_child(bar)
	bar.draw.connect(_draw_ticks)

func set_compact(compact: bool) -> void:
	if _readout.vertical == compact:
		return
	_readout.vertical = compact
	_readout.add_theme_constant_override("separation", 0 if compact else 4)

func _draw_ticks() -> void:
	for i in range(1, 10):
		var x := roundf(bar.size.x * i / 10.0)
		bar.draw_line(Vector2(x, 0), Vector2(x, bar.size.y), Color(0, 0, 0, 0.26), 1.0)

func display(current: float, maximum: float) -> void:
	amount.visible = LocalSettings.show_amounts
	bar.max_value = maxf(maximum, 1.0)
	bar.value = clampf(current, 0.0, maximum)
	amount.text = "%.0f / %.0f" % [bar.value, maximum] if maximum > 0.0 else "—"
