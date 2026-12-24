class_name PlayerVisual
extends Node2D
## Draw the strike in ground coordinates outside the flipped sprite transform.

@onready var presenter: PlayerAnimationPresenter = %PlayerAnimationPresenter

func configure(actor: PlayerActor) -> void:
	if presenter != null:
		presenter.configure(actor)

var _showing_swing := false

func _process(_delta: float) -> void:
	var swinging := not presenter.swing_direction.is_zero_approx()
	if swinging or _showing_swing:
		queue_redraw()
	_showing_swing = swinging

func _draw() -> void:
	var aim := presenter.swing_direction
	if aim.is_zero_approx() or not is_instance_valid(presenter.actor):
		return
	var t := presenter.swing_phase
	var pitch := sin(GroundSpace.PITCH)
	var center := Vector2(0.0, presenter.actor.movement.depth * pitch)
	var radius := presenter.swing_radius
	var fade := clampf(1.0 - maxf(0.0, t - 0.78) * 1.35, 0.0, 1.0)
	# A fine glint during wind-up grows into a tapered crescent on impact.
	var power := clampf((t + 0.1) * 4.0, 0.0, 1.0)
	var span := lerpf(0.28, 0.83, power)
	var arc := PackedVector2Array()
	var inner := PackedVector2Array()
	var turn := -1.0 if presenter.current_combo_step() == 1 else 1.0
	var sweep := (clampf(t, 0.0, 1.0) - 0.5) * 0.45 * turn
	for i in 25:
		var u := float(i) / 24.0
		var ray := aim.rotated(lerpf(-span, span, u) + sweep)
		ray.y *= pitch
		var edge := radius * (0.83 + power * 0.17) - 6.0 * absf(2.0 * u - 1.0)
		arc.append(center + ray * edge)
		inner.append(center + ray * (edge - sin(PI * u) * (2.0 + 9.0 * power)))
	inner.reverse()
	var ribbon := arc + inner
	draw_colored_polygon(ribbon, Color(1.0, 0.56, 0.13, fade * 0.7))
	draw_polyline(arc, Color(1.0, 0.88, 0.48, fade * 0.45), 4.0)
	draw_polyline(arc, Color(1.0, 1.0, 0.85, fade), 1.5)
	if power > 0.0:
		var tip := arc[12]
		var size := 6.0 * power * fade
		draw_line(tip - Vector2.RIGHT * size, tip + Vector2.RIGHT * size, Color(1, 1, 0.8, fade), 1.5)
		draw_line(tip - Vector2.DOWN * size, tip + Vector2.DOWN * size, Color(1, 1, 0.8, fade), 1.5)

