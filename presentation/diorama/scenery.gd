extends RefCounted
## A single instanced mesh for the small scenic details. Author in pixels,
## Y up, with a private seed so scenery never advances the gameplay RNG.
const TrailModels := preload("res://presentation/diorama/trail_models.gd")
const Timber := preload("res://presentation/diorama/timber.gdshader")
const Billboard := preload("res://presentation/diorama/billboard.gd")
const TREE_COLOR := Color("bdc28f")
var trees: Array[Sprite3D] = []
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
		var cage := CageModels.new().exterior()
		cage.scale = Vector3.ONE * 30.0 * unit
		cage.position = _origin * unit
		parent.add_child(cage)
		_origin.x = world.get_node("save_post").global_position.x
		_origin.z = GroundSpace.ARCHIVE_Z
		_archive()
		for polygon in world.get_node("save_post").find_children("*", "Polygon2D", false, false):
			polygon.visibility_layer = 0
	else:
		var fork := world.get_node_or_null("RegionPoints/ForkPassage") as Marker2D
		for body in world.find_children("*", "StaticBody2D", true, false):
			if body is FieldPlatform and body.terrain_theme.begins_with("roadside_") and body.size.y >= 64:
				_origin.y = -(body.global_position.y - body.size.y * 0.5) * rise / unit
				_roadside(int(body.size.x), body.terrain_theme)
			if body is FieldPlatform and body.terrain_theme == "forest_grass_dirt" and body.size.y >= 64:
				var start: Vector2 = body.global_position - body.size * 0.5
				_origin.y = -start.y * rise / unit
				if body.name != &"BrookBed":
					_verge(start.x, start.x + body.size.x)
				_trail_verge(body, fork)
				for x in range(int(start.x) + 48, int(start.x + body.size.x), 137):
					var factor := _rng.randf_range(0.43, 1.17)
					if body.name == &"CanopyRidge":
						factor += 0.68
					if body.name != &"BrookBed":
						_tree(parent, unit, x, -211, factor)
		for marker in world.find_children("*", "Marker2D", true, false):
			if marker is TrailLandmark:
				_build_landmark(marker, parent, unit, rise)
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
	# Vary neighboring silhouettes without advancing the scenery random stream.
	var suffix: String = ["", "_2", "_3", "_4"][posmod(floori(x / 137.0), 4)]
	tree.texture = load("res://assets/decorations/forest/gather/oak%s.png" % suffix)
	tree.material_override = Billboard.oak_material(tree.texture)
	tree.offset.y = tree.texture.get_height() * 0.5 - 2
	tree.modulate = TREE_COLOR
	trees.append(tree)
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

func _roadside(width: int, theme: String) -> void:
	# Keep props beyond the playable lanes. Only the curb slabs support jumps.
	var rail := Color("828e99")
	for x in range(20, width, 120):
		_box(Vector3(x, 27, -190), Vector3(9, 54, 10), rail.darkened(0.38))
		_box(Vector3(x, 52, -183), Vector3(8, 6, 4), Color("ffba42"))
	for y in [30, 40]:
		_box(Vector3(width / 2.0, y, -181), Vector3(width, 10, 5), rail if y == 40 else rail.darkened(0.18))
	for x in range(110, width, 220):
		var z := 162 if x % 440 == 110 else -153
		_box(Vector3(x, 2, z), Vector3(32, 4, 30), Color("393c47"))
		for i in 7:
			var size := 22 - 2 * i
			var color := Color("fff0d5") if i in [2, 5] else Color("ef6322")
			_box(Vector3(x, 7 + i * 5, z), Vector3(size, 5, size), color)
	if theme == "roadside_2":
		for x in [350, 800, 1250]:
			for dx in [-78, 78]:
				_box(Vector3(x + dx, 43, -148), Vector3(10, 86, 10), rail)
				_box(Vector3(x + dx, 90, -148), Vector3(14, 12, 14), Color("ffae26"))
			_box(Vector3(x, 60, -141), Vector3(188, 32, 6), Color("fff1da"))
			for dx in range(-75, 76, 30):
				_box(Vector3(x + dx, 60, -136), Vector3(15, 31, 4), Color("ed5321"), 0, -0.47)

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

func _build_landmark(marker: TrailLandmark, parent: Node3D, unit: float, rise: float) -> void:
	var model := TrailModels.new().make(marker.kind)
	model.name = marker.name
	model.position = Vector3(marker.global_position.x * unit, -marker.global_position.y * rise, marker.depth * unit)
	model.scale = Vector3.ONE * unit
	parent.add_child(model)
	if marker.kind == TrailLandmark.Kind.ARCH:
		_origin = Vector3(0, model.position.y / unit, 0)
		var beds := TrailModels.new().garden()
		beds.position = Vector3(145, 0, 292)
		model.add_child(beds)
		var wheat := TrailModels.new().wheat()
		wheat.position = Vector3(1040, 0, 289)
		model.add_child(wheat)
		var left := marker.global_position.x
		for limits: Vector2 in [Vector2(44, 385), Vector2(555, 740), Vector2(1040, 1380), Vector2(1480, 1630)]:
			_fence(left + limits.x, left + limits.y, 160, 23)
		_fence(left - 120, left + 1680, -186, 38)

func _trail_verge(body: FieldPlatform, fork: Marker2D) -> void:
	var left := body.global_position.x - body.size.x / 2
	match body.name:
		&"FernBank":
			for i in 26:
				var x := left + 30 + i * 52
				var z := 154 if i % 3 == 0 else -159
				for j in range(-2, 3):
					var angle := j * 0.46
					var h := 15 + 9 * sin(i * 1.3)
					for n in range(1, 6):
						var point := Vector2(0, n * h * 0.34).rotated(angle)
						_box(Vector3(x + point.x, point.y, z + j), Vector3(14 - n * 2, 5, 4), Color("9db944") if n > 3 else Color("569137"), 0, angle)
		&"BrookBed":
			for log_name in ["BrookLogWest", "BrookLogMid", "BrookLogEast"]:
				var bridge := body.get_parent().get_node_or_null(log_name) as FieldPlatform
				if bridge == null:
					continue
				var height := (body.position.y - body.size.y / 2 - bridge.position.y) / cos(GroundSpace.PITCH)
				for side in [-1, 1]:
					var x: float = bridge.global_position.x + side * (bridge.size.x / 2 - 22)
					_box(Vector3(x, height / 2, bridge.depth - 33), Vector3(15, height, 15), Color("6d422b"))
					_box(Vector3(x, 6, bridge.depth - 33), Vector3(19, 7, 19), Color("a68f68"))
			for i in 18:
				var z := -188 + i * 22
				for side in [-1, 1]:
					var x: float = body.global_position.x + side * (158 + sin(i) * 25)
					_box(Vector3(x, 1, z), Vector3(14, 5, 10), Color("8e8c72"), 0.3, 0.2)
		&"Orchard":
			if fork != null:
				_fence(left + 670, fork.global_position.x - 90, -173, 32)
				_fence(fork.global_position.x + 90, left + body.size.x, -173, 32)
			else:
				_fence(left + 670, left + body.size.x, -173, 32)
			for i in 9:
				var x := left + 730 + i * 73
				if fork != null and absf(x - fork.global_position.x) < 110.0:
					continue
				_box(Vector3(x, 28, -153), Vector3(62, 34, 27), Color("456d29"), 0.2, 0.1)
				for j in 8:
					_box(Vector3(x + j * 7 - 24, 31 + sin(i + j * 4) * 12, -137), Vector3(6, 7, 6), Color("de4153"), 0, 0.3)
