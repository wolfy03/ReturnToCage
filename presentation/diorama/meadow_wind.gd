extends Node3D
## A travelling gust bends nearby plants together and lifts tufts off ripe heads.
const Billboard := preload("res://presentation/diorama/billboard.gd")
const Scenery := preload("res://presentation/diorama/scenery.gd")
const CLOCK := preload("res://assets/decorations/forest/seed_clock.png")
const HEAD := Vector2(13, 38) # (69, 34) relative to the centred 112 x 144 sprite.
var _plants: Array[Sprite3D] = []
var _camera: Camera3D
var _rng := RandomNumberGenerator.new()
var _time := 0.0
var _next_release := 1.8
var _unit: float
var _texture: ImageTexture

func setup(stage: Node3D, camera: Camera3D, unit: float) -> bool:
	_camera = camera
	_unit = unit
	_rng.randomize()
	for card in stage.get_children():
		if not card is Sprite3D or not card.texture in Scenery.HERBS:
			continue
		if card.material_override == null:
			card.material_override = Billboard.oak_material(card.texture)
		card.material_override.set_shader_parameter("meadow", true)
		_plants.append(card)
	return not _plants.is_empty()

func _process(delta: float) -> void:
	_time += delta
	for plant in _plants:
		if not is_instance_valid(plant) or not plant.visible:
			continue
		var x := plant.position.x
		var wave := _time - x * 0.23
		var gust := smoothstep(-0.45, 0.95, sin(wave * 1.27 - 1.6) + 0.3 * sin(wave * 0.73))
		var flutter := sin(_time * 3.6 + x * 4.1) * 0.013
		var lean := 0.016 + gust * 0.078 + sin(wave * 2.15) * 0.032 + flutter
		var size := plant.texture.get_size()
		var bend := lean * size.y * plant.pixel_size
		var sign_x := -1.0 if plant.flip_h else 1.0
		plant.material_override.set_shader_parameter("meadow_sway", Vector2(bend, sign_x * lean * size.y / size.x))
		if plant.texture != CLOCK or _time < _next_release or gust < 0.65:
			continue
		var head := plant.offset + Vector2(HEAD.x * sign_x, HEAD.y)
		var h := 0.965 - 34.0 / size.y
		head.x += lean * size.y * h * (1.0 - 0.58 * (1.0 - h))
		var origin := plant.transform * (Vector3(head.x, head.y, 0) * plant.pixel_size)
		if _camera.is_position_in_frustum(to_global(origin)):
			_release(origin)
			_next_release = _time + _rng.randf_range(6.0, 11.0)

func _release(origin: Vector3) -> void:
	for i in _rng.randi_range(2, 4):
		var seed := Sprite3D.new()
		seed.texture = _tuft()
		seed.pixel_size = _unit * _rng.randf_range(0.85, 1.3)
		seed.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		seed.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		seed.billboard = BaseMaterial3D.BILLBOARD_DISABLED
		seed.position = origin
		seed.modulate.a = 0.0
		add_child(seed)
		var start := origin + Vector3(_rng.randf_range(-8, 14), _rng.randf_range(1, 16), 2) * _unit
		var flight := Vector3(_rng.randf_range(260, 430), _rng.randf_range(-75, 25), _rng.randf_range(40, 145)) * _unit
		var phase := _rng.randf_range(0, TAU)
		var tween := seed.create_tween()
		tween.tween_interval(i * _rng.randf_range(0.17, 0.36))
		tween.tween_method(_drift.bind(seed, start, flight, phase), 0.0, 1.0, _rng.randf_range(4.5, 6.2))
		tween.tween_callback(seed.queue_free)

func _drift(t: float, seed: Sprite3D, start: Vector3, flight: Vector3, phase: float) -> void:
	var arc := sin(PI * t)
	var lift := 46.0 * sin(PI * pow(t, 0.65)) + 11.0 * arc * sin(phase + 14.0 * t)
	var drift := t + 0.035 * arc * sin(phase + 10.0 * t)
	seed.position = start + flight * drift + Vector3.UP * lift * _unit
	seed.rotation.z = -0.38 + 0.48 * sin(phase + 11.0 * t)
	seed.modulate.a = 0.92 * smoothstep(0, 0.065, t) * (1.0 - smoothstep(0.72, 1.0, t))

func _tuft() -> ImageTexture:
	if _texture == null:
		var img := Image.create(11, 13, false, Image.FORMAT_RGBA8)
		for y in 5:
			for x in range(-5, 6):
				if abs(x) + y == 5 or (x % 2 == 0 and abs(x) + 2 * y == 6) or x == 0:
					img.set_pixel(x + 5, y, Color("fffde4"))
		for y in range(5, 13):
			img.set_pixel(5, y, Color("eee4bc") if y < 10 else Color("9f6532"))
		_texture = ImageTexture.create_from_image(img)
	return _texture
