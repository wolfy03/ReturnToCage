extends "res://presentation/diorama/billboard.gd"
## Keep using the village's original sprite frames. Pose the card about its feet
## in local diorama pixels, leaving the authored marker at the resident's home.
var ground := Vector2.ZERO
var direction := 1
var activity := &"idle"
var body_height := 40.0
var paw := Vector3.ZERO
var effort := 0.0
var _lift := 0.0
var _tilt := 0.0

func pose(point: Vector2, side: int, action: StringName, elapsed: float, speaking: bool) -> void:
	var sprite := source as AnimatedSprite2D
	ground = point
	direction = side
	activity = action
	body_height = 96.0 * sprite.global_transform.y.length()
	var clip := &"walk" if action == &"walk" else &"idle"
	if sprite.animation != clip:
		sprite.play(clip)
	effort = 0.0
	_lift = 0.0
	_tilt = 0.0
	match action:
		&"walk":
			_lift = absf(sin(elapsed * PI * 3.0)) * 1.6
			_tilt = 0.06
		&"talk":
			var beat := maxf(0, sin(elapsed * 6.0))
			_tilt = beat * (0.13 if speaking else 0.055)
			_lift = beat * 1.9 if speaking else 0.0
		&"play":
			var hop := clampf((fmod(elapsed, 2.0) - 0.4) / 0.58, 0.0, 1.0)
			_lift = 4.0 * hop * (1.0 - hop) * 14.0
			_tilt = -0.16 + hop * 0.1
		&"water", &"sweep", &"reap", &"basket", &"sack":
			var period := 2.5 if action == &"water" else 1.6
			effort = smoothstep(0.1, 0.85, 0.5 - 0.5 * cos(TAU * elapsed / period))
			_tilt = effort * (0.34 if action == &"reap" else 0.21)
	var reach := body_height * 0.23
	paw = Vector3(point.x + side * (reach + sin(_tilt) * body_height * 0.43),
		(body_height * 0.41 + _lift) * _rise, point.y + 4)

func _sync() -> void:
	super._sync()
	if not visible:
		return
	billboard = BaseMaterial3D.BILLBOARD_DISABLED
	flip_h = direction < 0
	rotation.z = -direction * _tilt
	position = Vector3(ground.x, _lift * _rise, ground.y) + basis.y.normalized() * body_height * 0.5 * _rise

func _sync_shadow() -> void:
	var village := get_parent() as Node3D
	var unit := village.global_basis.x.length()
	shadow.place(village.to_global(Vector3(ground.x, 0, ground.y)),
			body_height * unit, _lift * unit, modulate.a)
