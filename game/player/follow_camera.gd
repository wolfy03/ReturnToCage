class_name FollowCamera
extends SpringArm3D
## Orbit camera. The mouse is captured only while nothing needs a cursor.

const SENSITIVITY := 0.0028
var hero: PlayerBody
var lens := Camera3D.new()
var distance := 6.4
var wheel_zoom := true
var _pitch := -0.24
var _yaw := 0.0

func _init() -> void:
	top_level = true
	collision_mask = 1
	margin = 0.25
	var ball := SphereShape3D.new()
	ball.radius = 0.22
	shape = ball
	lens.fov = 62
	lens.near = 0.08
	lens.far = 420
	add_child(lens)

func follow(target: PlayerBody, heading: float = 0.0) -> void:
	hero = target
	add_excluded_object(hero.get_rid())
	_yaw = heading
	hero.yaw = _yaw
	global_position = hero.global_position + Vector3.UP * 1.15
	spring_length = distance

func look(yaw_value: float, pitch_value: float) -> void:
	_yaw = yaw_value
	_pitch = clampf(pitch_value, -1.25, 0.75)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		look(_yaw - event.relative.x * SENSITIVITY, _pitch - event.relative.y * SENSITIVITY)
	elif event is InputEventMouseButton and event.pressed and wheel_zoom:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			distance = maxf(3.0, distance - 0.7)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			distance = minf(13.0, distance + 0.7)

func _physics_process(delta: float) -> void:
	if hero == null:
		return
	hero.yaw = _yaw
	hero.pitch = _pitch
	rotation = Vector3(_pitch, _yaw, 0)
	global_position = global_position.lerp(hero.global_position + Vector3.UP * 1.15, 1.0 - exp(-16.0 * delta))
	var wide := 1.5 if hero.mode == PlayerBody.Mode.GLIDE else 0.0
	spring_length = lerpf(spring_length, distance + wide, 1.0 - exp(-6.0 * delta))
	lens.fov = lerpf(lens.fov, 70.0 if wide > 0.0 else 62.0, 1.0 - exp(-3.0 * delta))
