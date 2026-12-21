class_name ConstellationStar
extends Button
## One star of the constellation map (P8). Presentation only: it shows what the
## view tells it and reports a press; it never reads or changes perk state.
##
## Locked: a hollow star with a padlock. Available: an accent ring. Invested: a
## filled star with its rank. Selected: a separate outer focus ring.

enum Look { LOCKED, AVAILABLE, INVESTED, INVESTED_AVAILABLE, MAXED }

const SIZE := Vector2(56, 56)
const GOLD := Color(1.0, 0.84, 0.42)
const PALE := Color(0.72, 0.76, 0.86)
const LOCKED_COLOR := Color(0.48, 0.5, 0.58)
const ACCENT := Color(0.55, 0.92, 1.0)

var perk_id: StringName
var look: Look = Look.LOCKED
var rank: int = 0
var max_rank: int = 1
var selected: bool = false

func _init() -> void:
	custom_minimum_size = SIZE
	size = SIZE
	flat = true
	focus_mode = Control.FOCUS_ALL
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	text = ""

func show_state(p_look: Look, p_rank: int, p_max_rank: int, p_selected: bool) -> void:
	if look == p_look and rank == p_rank and max_rank == p_max_rank and selected == p_selected:
		return
	look = p_look
	rank = p_rank
	max_rank = p_max_rank
	selected = p_selected
	queue_redraw()

func _draw() -> void:
	var center := size / 2.0
	var radius := minf(size.x, size.y) * 0.36
	if selected or has_focus():
		draw_arc(center, radius + 10.0, 0.0, TAU, 40, Color(1, 1, 1, 0.95), 2.5, true)
	if look == Look.AVAILABLE or look == Look.INVESTED_AVAILABLE:
		draw_arc(center, radius + 5.0, 0.0, TAU, 40, ACCENT, 3.0, true)
	var points := _star_points(center, radius, radius * 0.45)
	match look:
		Look.LOCKED:
			draw_polyline(points + PackedVector2Array([points[0]]), LOCKED_COLOR, 2.0, true)
			_draw_lock(center + Vector2(radius * 0.62, radius * 0.55))
		Look.AVAILABLE:
			draw_polyline(points + PackedVector2Array([points[0]]), PALE, 2.5, true)
		_:
			draw_colored_polygon(points, GOLD)
			draw_polyline(points + PackedVector2Array([points[0]]), Color(1, 1, 1, 0.9), 1.5, true)
	if rank > 0:
		var font := get_theme_default_font()
		var label := "%d/%d" % [rank, max_rank]
		var font_size := 14
		var width := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		var at := Vector2(center.x - width / 2.0, size.y + 2.0)
		draw_string_outline(font, at, label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 4, Color(0, 0, 0, 0.85))
		draw_string(font, at, label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, GOLD)

func _draw_lock(at: Vector2) -> void:
	var body := Rect2(at - Vector2(6, 2), Vector2(12, 9))
	draw_rect(body, LOCKED_COLOR)
	draw_arc(at - Vector2(0, 2), 4.0, PI, TAU, 12, LOCKED_COLOR, 2.0, true)

static func _star_points(center: Vector2, outer: float, inner: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	for index in 10:
		var angle := -PI / 2.0 + index * PI / 5.0
		var r := outer if index % 2 == 0 else inner
		points.append(center + Vector2(cos(angle), sin(angle)) * r)
	return points
