extends RefCounted
## A single instanced mesh for the small scenic details. Author in pixels,
## Y up, with a private seed so scenery never advances the gameplay RNG.
const Timber := preload("res://presentation/diorama/timber.gdshader")
const Billboard := preload("res://presentation/diorama/billboard.gd")
var _poses: Array[Transform3D] = []
var _colors: Array[Color] = []
var _rng := RandomNumberGenerator.new()
var _origin := Vector3.ZERO

func build(world: Node2D, parent: Node3D, unit: float, rise: float) -> void:
	_rng.seed = 1739
	var park := world.get_node_or_null("ParkVisuals")
	if park != null:
		var ground := park.get_node("Ground") as NinePatchRect
		_origin.y = -ground.global_position.y * rise / unit
		var left := ground.global_position.x
		var right := left + ground.size.x
		_fence(left, right, 174.0, 31.0)
		_fence(left, right, -192.0, 42.0)
		_verge(left, right, true)
		for x in [-25, 401, 706, 939, 1250, 1400]:
			_tree(parent, unit, x, -211, _rng.randf_range(1.05, 1.55))
		_origin.x = GroundSpace.HOUSE_X
		_origin.z = GroundSpace.HOUSE_Z
		_cottage()
		_origin.x = world.get_node("save_post").global_position.x
		_origin.z = GroundSpace.ARCHIVE_Z
		_archive()
		for polygon in world.get_node("save_post").find_children("*", "Polygon2D", false, false):
			polygon.visibility_layer = 0
	else:
		for body in world.find_children("*", "StaticBody2D", true, false):
			if body is FieldPlatform and body.terrain_theme == "forest_grass_dirt" and body.size.y >= 64:
				var start: Vector2 = body.global_position - body.size * 0.5
				_origin.y = -start.y * rise / unit
				_verge(start.x, start.x + body.size.x)
				for x in range(int(start.x) + 48, int(start.x + body.size.x), 137):
					_tree(parent, unit, x, -211, _rng.randf_range(0.43, 1.17))
		for ladder: ClimbableArea2D in world.find_children("*", "ClimbableArea2D", true, false):
			_origin = Vector3(ladder.top().x, -ladder.top().y * rise / unit, -6)
			_climb(ladder, (ladder.bottom().y - ladder.top().y) * rise / unit + 18)
	if _poses.is_empty():
		return
	var material := ShaderMaterial.new()
	material.shader = Timber
	var mesh := BoxMesh.new()
	mesh.material = material
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.mesh = mesh
	batch.instance_count = _poses.size()
	for i in _poses.size():
		batch.set_instance_transform(i, _poses[i])
		batch.set_instance_color(i, _colors[i].srgb_to_linear())
	var props := MultiMeshInstance3D.new()
	props.name = "Scenery"
	props.multimesh = batch
	props.scale = Vector3.ONE * unit
	parent.add_child(props)

func _tree(parent: Node3D, unit: float, x: float, z: float, factor: float) -> void:
	var tree := Sprite3D.new()
	tree.name = "Woodland"
	tree.pixel_size = unit * factor
	tree.texture = load("res://assets/decorations/forest/gather/oak.png")
	tree.material_override = Billboard.oak_material(tree.texture)
	tree.offset.y = tree.texture.get_height() * 0.5 - 2
	tree.modulate = Color("bdc28f")
	# Keep overlapping crowns off the same depth plane.
	tree.position = Vector3(x, _origin.y, z + fposmod(x * 0.37, 14.0)) * unit
	tree.flip_h = _rng.randf() < 0.5
	parent.add_child(tree)

func _box(at: Vector3, size: Vector3, color: Color, tilt := 0.0, roll := 0.0) -> void:
	var basis := Basis(Vector3.BACK, roll) * Basis(Vector3.RIGHT, tilt)
	_poses.append(Transform3D(basis.scaled_local(size), _origin + at))
	_colors.append(color)

func _fence(left: float, right: float, z: float, height: float) -> void:
	for y: float in [height * 0.28, height * 0.7]:
		_box(Vector3((left + right) / 2, y, z), Vector3(right - left, 4, 4), Color("68381f"))
	for x in range(int(left) + 6, int(right) - 4, 13):
		var h := height + _rng.randf_range(-4, 4)
		var color := Color("a66634").darkened(_rng.randf_range(0, 0.35))
		var roll := _rng.randf_range(-0.09, 0.09)
		_box(Vector3(x, h / 2, z + 4), Vector3(8, h, 5), color, 0, roll)
		_box(Vector3(x, height * 0.7, z + 7), Vector3(2, 2, 1), Color("422c20"))
		_box(Vector3(x - 2, h * 0.46, z + 6.6), Vector3(0.9, h * 0.78, 0.35), color.lightened(0.14), 0, roll)

func _verge(left: float, right: float, park := false) -> void:
	for i in int((right - left) * 0.32):
		var x := _rng.randf_range(left + 4, right - 4)
		var z := _rng.randf_range(110, 203) * (-1 if i % 2 else 1)
		if park and z < 0 and absf(x - 184) < 116:
			continue
		var h := _rng.randf_range(4, 15)
		for blade in range(-1, 2):
			var color := Color("b2b742").darkened(_rng.randf_range(0, 0.6))
			_box(Vector3(x + blade * 3, h * 0.35, z), Vector3(2, h, 2), color, 0, -blade * 0.52)
		if i % 7 == 0:
			var petal := Color("fff3be") if i % 4 else Color("ffa51f")
			_box(Vector3(x, h, z), Vector3(5, 3, 4), petal, 0, 0.25)
		if i % 3 == 0:
			_box(Vector3(x, 0, z * 0.62), Vector3(h * 0.65, 2, 4), Color("977047"), 0.23, 0.08)

func _archive() -> void:
	_box(Vector3(0, 4, 0), Vector3(39, 8, 25), Color("51402e"))
	_box(Vector3(0, 22, 0), Vector3(29, 32, 16), Color("744126"))
	_box(Vector3(0, 24, 9), Vector3(23, 24, 3), Color("1b5661"))
	_box(Vector3(0, 24, 11), Vector3(9, 9, 1), Color("ffcc54"), 0, PI / 4)
	_box(Vector3(0, 40, 0), Vector3(39, 5, 24), Color("a56432"))
	for side in [-1, 1]:
		_box(Vector3(side * 8, 46, 0), Vector3(16, 4, 18), Color("ffe7ac"), 0.38, side * 0.16)
	_box(Vector3(3, 45, 8), Vector3(3, 3, 10), Color("ae3923"), 0.5)

func _climb(area: ClimbableArea2D, length: float) -> void:
	area.visibility_layer = 0
	if area.definition.kind == ClimbableDefinition.Kind.ROPE:
		_box(Vector3(0, -length / 2, 0), Vector3(4, length, 4), Color("e7c386"))
		for y in range(0, int(length), 18):
			_box(Vector3(0, -y, 0), Vector3(7, 5, 7), Color("ad7441"), 0, 0.2)
	else:
		for x in [-16, 16]:
			_box(Vector3(x, -length / 2, 0), Vector3(5, length, 5), Color("c98d49"))
		for y in range(0, int(length), 24):
			_box(Vector3(0, -y, 0), Vector3(33, 4, 4), Color("edc175"))

func _cottage() -> void:
	var timber := Color("62351f")
	_box(Vector3(0, 6, -28), Vector3(217, 12, 83), Color("75624c"))
	_box(Vector3(0, 47, -32), Vector3(208, 78, 64), Color("d8a15c"))
	for x in [-102, -29, 29, 102]:
		_box(Vector3(x, 46, 4), Vector3(9, 80, 10), timber)
	for y in [14, 74, 83]:
		_box(Vector3(0, y, 5), Vector3(216, 6, 12), timber)
	for side in [-1, 1]:
		var x: int = side * 65
		_box(Vector3(x, 45, 4), Vector3(46, 43, 5), timber)
		_box(Vector3(x, 45, 7), Vector3(38, 35, 3), Color("ffc956"))
		for dx in [-12, 0, 12]:
			_box(Vector3(x + dx, 45, 10), Vector3(3, 38, 3), timber)
		for y in [38, 52]:
			_box(Vector3(x, y, 11), Vector3(43, 3, 2), timber)
		_box(Vector3(x, 23, 9), Vector3(54, 5, 13), Color("79401e"))
	for x in range(-20, 21, 8):
		_box(Vector3(x, 41, 6), Vector3(7.5, 59, 6), Color("955027").darkened(_rng.randf() * 0.22))
	for y in [21, 60]:
		_box(Vector3(0, y, 10), Vector3(48, 5, 3), timber)
	_box(Vector3(14, 36, 14), Vector3(5, 5, 5), Color("ffbc4d"))
	for i in 3:
		_box(Vector3(0, 10 - i * 4, 16 + i * 8), Vector3(60 + i * 6, 5, 10), Color("996037"))
	# Staggered cedar shakes, overlapping towards the eaves.
	_box(Vector3(0, 104, -25), Vector3(246, 8, 103), timber, 0.54)
	for row in 7:
		for col in 20:
			var color := Color("d2893f").darkened(_rng.randf_range(0.02, 0.31))
			var p := Vector3((col - 9.5) * 12 + (row % 2) * 4, 86 + row * 7.2, 17 - row * 12)
			_box(p, Vector3(11.8, 5, 18 + _rng.randf_range(-1, 2)), color, 0.44)
			_box(p + Vector3(-4, 2.25, 1.4), Vector3(1.4, 1, 15), color.lightened(0.12), 0.44)
	_box(Vector3(0, 134, -59), Vector3(252, 9, 10), timber)
	_box(Vector3(73, 132, -45), Vector3(23, 44, 21), Color("874332"))
	_box(Vector3(73, 154, -45), Vector3(29, 7, 27), Color("5a392e"))
