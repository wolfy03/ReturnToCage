extends Node2D
## Draw in world space so the swarm stays among the trees as the camera moves.
var background: EnvironmentPresenter
var _time := 0.0
var _night := 0.0

func _ready() -> void:
	top_level = true
	z_index = -39
	material = CanvasItemMaterial.new()
	material.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD

func _process(delta: float) -> void:
	_time += delta
	if background.night > 0.0 or _night > 0.0:
		_night = background.night
		queue_redraw()

func _draw() -> void:
	if _night <= 0.0:
		return
	var view := get_viewport().canvas_transform.affine_inverse() * get_viewport_rect()
	for i in range(floori(view.position.x / 35.0) - 1, ceili(view.end.x / 35.0) + 1):
		var phase := i * 2.39
		var pulse := pow(0.5 + 0.5 * sin(phase + _time * 1.8), 2.0) * _night
		var pos := Vector2(i * 35.0 + 17.0 * sin(phase + _time * 0.7),
				390.0 + 96.0 * sin(i * 19.32) + 13.0 * cos(phase + _time))
		for radius in [10.0, 6.0, 3.0, 1.2]:
			draw_circle(pos, radius, Color(0.85, 1.0, 0.34, pulse / radius), true, -1.0, true)
