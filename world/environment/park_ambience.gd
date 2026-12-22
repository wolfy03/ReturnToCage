extends Node2D
## Local to the fitted park image. Coordinates follow its top left corner.
const FLUFF := Color(1.0, 0.99, 0.86, 0.78)
const STEM := Color(0.50, 0.37, 0.15, 0.76)
const INK := Color("604a3d")

var _time := 0.0
var _seeds := PackedVector2Array()
var _wing := PackedVector2Array([Vector2.ZERO, Vector2(4, -10), Vector2(11, -12),
		Vector2(13, -8), Vector2(10, -2), Vector2(6, 1), Vector2(1, 2)])

func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	for i in 28:
		_seeds.append(Vector2(rng.randf_range(0.0, 1720.0), rng.randf_range(210.0, 565.0)))

func _process(delta: float) -> void:
	_time += delta
	queue_redraw()

func _draw() -> void:
	for i in _seeds.size():
		var phase := 2.4 * i + _time * 0.84
		var x := fposmod(_seeds[i].x + _time * (14.0 + i % 5 * 3.0) + 11.0 * sin(phase), 1720.0) - 24.0
		var y := _seeds[i].y + 17.0 * cos(phase * 0.7) + 6.0 * sin(phase * 1.84)
		draw_set_transform(Vector2(x, y), 0.4 + 0.6 * sin(phase))
		if i % 4 == 0:
			# Fan of silk above a trailing seed.
			draw_line(Vector2.ZERO, Vector2(0, 6), FLUFF, 1.1, true)
			draw_circle(Vector2(0, 7), 1.3, STEM, true, -1.0, true)
			for j in range(-3, 4):
				draw_line(Vector2.ZERO, Vector2(0, -5).rotated(j * 0.42), FLUFF, 1.1, true)
		else:
			draw_circle(Vector2.ZERO, 1.5, Color(1.0, 0.96, 0.62, 0.46 + 0.31 * sin(phase)), true, -1.0, true)
	_butterfly(Vector2(300, 425), _time, Color("ffc354"))
	_butterfly(Vector2(1490, 424), _time * 0.87 + 4.2, Color("93d9ff"))

func _butterfly(center: Vector2, t: float, color: Color) -> void:
	# Hover at each end of a winding route between the flowers.
	var phase := t * 0.82 + 0.55 * sin(t * 0.82)
	var pos := center + Vector2(102.0 * sin(phase), 37.0 * sin(phase * 2.0) + 7.0 * cos(4.6 * t))
	var bank := 0.44 * cos(phase)
	var spread := 0.60 + 0.38 * sin(27.0 * t + sin(phase * 2.0))
	for side in [-1.0, 1.0]:
		draw_set_transform(pos, bank, Vector2(side * spread, 1.0))
		draw_circle(Vector2(5, 4), 5, INK, true, -1.0, true)
		draw_circle(Vector2(5, 4), 3.8, color.darkened(0.15), true, -1.0, true)
		draw_colored_polygon(_wing, INK)
		draw_set_transform(pos, bank, Vector2(side * spread, 1.0) * 0.85)
		draw_colored_polygon(_wing, color)
		draw_circle(Vector2(8, -7), 2, Color("fff4c5"), true, -1.0, true)
	draw_set_transform(pos, bank)
	draw_line(Vector2(0, -5), Vector2(0, 6), INK, 2.4, true)
	draw_circle(Vector2(0, -5), 1.9, INK, true, -1.0, true)
