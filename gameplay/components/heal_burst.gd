class_name HealBurst
extends Node2D
## Visual only. Follow the caster as the restorative light rises.

const DURATION := 0.8
var _age := 0.0

static func play(actor: PlayerActor) -> void:
	var burst := HealBurst.new()
	burst.z_index = 8
	actor.add_child(burst)

func _process(delta: float) -> void:
	_age += delta
	if _age >= DURATION:
		queue_free()
	else:
		queue_redraw()

func _draw() -> void:
	var t := _age / DURATION
	var glow := minf(1.0, (1.0 - t) * 2.0)
	draw_set_transform(Vector2(0, 16), 0.0, Vector2(1, 0.27))
	var radius := 22.0 + 21.0 * ease(t, 0.4)
	draw_circle(Vector2.ZERO, radius, Color(0.21, 1, 0.59, 0.35 * glow))
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 48, Color(0.64, 1, 0.74, glow), 2.5)
	draw_set_transform(Vector2.ZERO)
	for i in 7:
		var p := fmod(t + i * 0.43, 1.0)
		var center := Vector2((1 if i % 2 else -1) * (18 + 4 * (i % 4)), 14 - 64 * p)
		var length := 4.0 * sin(p * PI)
		var tint := Color(1, 0.92, 0.51, glow * sin(p * PI))
		draw_line(center - Vector2.UP * length, center + Vector2.UP * length, tint, 2)
		draw_line(center - Vector2.RIGHT * length, center + Vector2.RIGHT * length, tint, 2)
	var point := Vector2(0, -24 - 39 * ease(t, 0.5))
	for i in 4:
		draw_circle(point, 22 - 4 * i, Color(0.1, 1, 0.48, 0.12 * glow))
	for width in [11, 7]:
		var color := Color(0.04, 0.66, 0.37, glow) if width == 11 else Color(0.92, 1, 0.76, glow)
		for axis in [Vector2.UP, Vector2.RIGHT]:
			draw_line(point - axis * 11, point + axis * 11, color, width)
