extends RefCounted
## A single instanced mesh for the small scenic details. Author in pixels,
## Y up, with a private seed so scenery never advances the gameplay RNG.
const TrailModels := preload("res://presentation/diorama/trail_models.gd")
const Timber := preload("res://presentation/diorama/timber.gdshader")
const Billboard := preload("res://presentation/diorama/billboard.gd")
const PLANT_COLOR := Color("bdc28f")
const CLOCK_INDEX := 3
const HERBS := [
	preload("res://assets/decorations/forest/dandelion.png"),
	preload("res://assets/decorations/forest/meadow_grass.png"),
	preload("res://assets/decorations/forest/foxtail.png"),
	preload("res://assets/decorations/forest/seed_clock.png"),
	preload("res://assets/decorations/forest/fern.png"),
]
var plants: Array[Sprite3D] = []
var _poses: Array[Transform3D] = []
var _colors: Array[Color] = []
var _rng := RandomNumberGenerator.new()
var _origin := Vector3.ZERO
var _street := false

func build(world: Node2D, parent: Node3D, unit: float, rise: float) -> void:
	_rng.seed = 1739
	var park := world.get_node_or_null("ParkVisuals")
	if park != null:
		var ground := park.get_node("Ground") as NinePatchRect
		_origin.y = -ground.global_position.y * rise / unit
		var left := ground.global_position.x
		var right := left + ground.size.x
		_verge(left, right, true)
		if not GameSession.camp_available(&"camp_archive"):
			_pawprints()
		# Keep flowers outside the broken cage so stems never cross its bars.
		_plant(parent, unit, left + 23, -211, 1.24, HERBS[0])
		_plant(parent, unit, left + 37, -185, 0.86, HERBS[1])
		_meadow(parent, unit, GroundSpace.CAGE_CENTER + 5.12 * GroundSpace.CAGE_TILE, right)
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
				if body.name != &"BrookBed":
					_meadow(parent, unit, start.x, start.x + body.size.x)
		for marker in world.find_children("*", "Marker2D", true, false):
			if marker is TrailLandmark:
				_build_landmark(marker, parent, unit, rise)
		for ladder: ClimbableArea2D in world.find_children("*", "ClimbableArea2D", true, false):
			_origin = Vector3(ladder.top().x, -ladder.top().y * rise / unit, -6)
			_climb(ladder, (ladder.bottom().y - ladder.top().y) * rise / unit + 18)
	_finish(parent, unit)

func build_archive(post: Node2D, parent: Node3D, unit: float, rise: float) -> void:
	var ground := post.get_parent().get_node("ParkVisuals/Ground") as NinePatchRect
	_origin = Vector3(post.global_position.x, -ground.global_position.y * rise / unit, GroundSpace.ARCHIVE_Z)
	_archive()
	for polygon in post.find_children("*", "Polygon2D", false, false):
		polygon.visibility_layer = 0
	_finish(parent, unit)

func _finish(parent: Node3D, unit: float) -> void:
	if _poses.is_empty():
		return
	var material := ShaderMaterial.new()
	material.shader = preload("res://presentation/diorama/street.gdshader") if _street else Timber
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

# Paired impressions leading from the wreck to the forest trail.
func _pawprints() -> void:
	var soil := Color("855831")
	for i in 26:
		var x := 282.0 + i * 29.0
		var z := 26.0 + sin(i * 0.35) * 12.0 + (6.0 if i % 2 else -6.0)
		var pad := Vector3(x, 0.45, z - 0.11 * maxf(0.0, x - 595))
		_box(pad, Vector3(6, 0.45, 8), soil)
		for toe in [-1, 0, 1]:
			_box(pad + Vector3(6 - absf(toe), 0, toe * 4), Vector3(2.5, 0.45, 2.5), soil)

func _meadow(parent: Node3D, unit: float, left: float, right: float) -> void:
	# Plant loose groups beyond the back lane without creating physics nodes.
	var x := left + 42.0
	var variant := 0
	var last_clock := left - 130.0
	while x < right:
		if x - last_clock > 460.0:
			variant = CLOCK_INDEX
		if variant == CLOCK_INDEX:
			last_clock = x
		var scale_factor := _rng.randf_range(0.84, 1.45)
		_plant(parent, unit, x, -211, scale_factor, HERBS[variant])
		for i in _rng.randi_range(1, 2):
			var dx := _rng.randf_range(32, 73) * (-1 if i == 0 else 1)
			if x + dx > left and x + dx < right:
				_plant(parent, unit, x + dx, -187, _rng.randf_range(0.67, 1.14), HERBS[1 if i == 0 else 4])
		x += _rng.randf_range(117, 222)
		variant = (variant + _rng.randi_range(1, 3)) % HERBS.size()

func _plant(parent: Node3D, unit: float, x: float, z: float, factor: float, herb: Texture2D) -> void:
	var plant := Sprite3D.new()
	plant.name = "Meadow"
	plant.pixel_size = unit * factor
	plant.texture = herb
	plant.material_override = Billboard.oak_material(herb)
	plant.offset.y = herb.get_height() * 0.5 - 5
	plant.modulate = PLANT_COLOR
	plants.append(plant)
	# Keep overlapping plants off the same depth plane.
	plant.position = Vector3(x, _origin.y, z + fposmod(x * 0.37, 14.0)) * unit
	plant.flip_h = _rng.randf() < 0.5
	parent.add_child(plant)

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
	_street = true
	if theme == "roadside_3":
		_catch_basin(width)
		return
	if theme == "roadside_1":
		# Full-height posts with two recessed signal faces on each sidewalk.
		for x in [190, width - 190]:
			_box(Vector3(x, 20, -410), Vector3(168, 40, 164), Color("424c55"))
			_box(Vector3(x, 375, -410), Vector3(62, 750, 62), Color("586676"))
			for y in [74, 168, 262]:
				_box(Vector3(x, y, -410), Vector3(66, 46, 66), Color("ffbf36"))
			_box(Vector3(x, 540, -338), Vector3(238, 476, 92), Color("313f4c"))
			for y in [425, 655]:
				_box(Vector3(x, y, -286), Vector3(210, 212, 18), Color("101922"))
				_box(Vector3(x, y+110, -278), Vector3(246, 16, 62), Color("455362"))
				for side in [-1,1]:
					_box(Vector3(x+side*110, y, -272), Vector3(13, 210, 52), Color("293340"))
		return
	# A raised work site entirely behind the road edge.
	_origin.z = 230.0
	_box(Vector3(width*0.5, -19, -624), Vector3(width, 58, 318), Color("897c69"))
	for x in range(0, width, 232):
		_box(Vector3(x+115, 15, -497), Vector3(229, 30, 64), Color("b1aba2"))
	for x in range(198, width, 496):
		for side in [-1,1]:
			var post: float = x + 157 * side
			_box(Vector3(post, 37, -560), Vector3(90, 18, 124), Color("32373b"))
			_box(Vector3(post, 124, -560), Vector3(28, 164, 36), Color("dc521f"))
			_box(Vector3(post, 209, -560), Vector3(49, 12, 44), Color("443c37"))
			_box(Vector3(post, 229, -560), Vector3(34, 30, 34), Color("ffb720"))
			_box(Vector3(post-6, 234, -541), Vector3(8, 15, 3), Color("fff697"))
		for y in [88,161]:
			_box(Vector3(x, y, -529), Vector3(390, 61, 22), Color("fa5920"))
			for i in range(-2,3):
				_box(Vector3(x+i*73, y, -517), Vector3(30, 53, 3), Color("fff3de"), 0, -0.57)
			for side in [-1,1]:
				_box(Vector3(x+side*178, y, -516), Vector3(9, 9, 4), Color("634438"))
	_origin.z = 0.0

func _catch_basin(width: int) -> void:
	# Cutaway through the curb inlet. Leave the player-facing side open.
	var mid := width * 0.5
	var iron := Color("364856")
	var rim := Color("73868b")
	_box(Vector3(mid, 74, -247), Vector3(width, 160, 66), Color("63757a"))
	_box(Vector3(mid, 149, -204), Vector3(width, 16, 26), rim)
	for x in range(0, width, 270):
		_box(Vector3(x+134, 74, -210), Vector3(265, 140, 12), Color("59696a"))
		for i in 19:
			var h := _rng.randf_range(9, 86)
			_box(Vector3(x+_rng.randf_range(0,267), 140-h/2, -203), Vector3(_rng.randf_range(3,17), h, 2), Color("485959"))
		_box(Vector3(x, 110, -197), Vector3(24, 220, 32), iron)
		for y in [36,125,199]:
			_box(Vector3(x, y, -178), Vector3(13, 13, 8), rim, 0, 0.78)
	# Bars curve up at the back of the roof, leaving slots of daylight.
	for x in range(10, width, 94):
		_box(Vector3(x, 212, -220), Vector3(29, 108, 35), iron)
		_box(Vector3(x, 244, -122), Vector3(29, 38, 210), iron)
		_box(Vector3(x, 264, -122), Vector3(23, 4, 208), rim)
		_box(Vector3(x, 241, -16), Vector3(29, 18, 5), Color("945739"))
	_box(Vector3(mid, 274, -242), Vector3(width, 35, 64), iron)
	_box(Vector3(mid, 255, -12), Vector3(width, 18, 30), rim)
	_box(Vector3(mid, 506, -289), Vector3(width, 435, 160), Color("384953"))
	# Recessed outlet with a cast flange and eight bolts above the waterline.
	var outlet := Vector3(width - 135, 72, -174)
	for i in 24:
		var angle := TAU * i / 24.0
		var radial := Vector3.UP.rotated(Vector3.BACK, angle)
		_box(outlet + radial * 28, Vector3(15, 58, 14), Color("101c25"), 0, angle)
		_box(outlet + radial * 54, Vector3(16, 10, 30), iron, 0, angle)
		_box(outlet + radial * 62, Vector3(18, 13, 37), rim, 0, angle)
		if i % 3 == 0:
			_box(outlet + radial * 62 + Vector3.BACK * 20, Vector3(7, 7, 6), iron, 0, angle)
	# Small pockets of sediment along the back wall.
	for i in 95:
		var x := _rng.randf_range(0,width)
		var size := _rng.randf_range(4,20)
		_box(Vector3(x, 2, _rng.randf_range(-189,-154)), Vector3(size, size*0.68, size), Color("827967"), 0.4, x)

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
				var height := (body.position.y - body.size.y / 2 - bridge.position.y) / cos(GroundSpace.BASE_PITCH)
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
