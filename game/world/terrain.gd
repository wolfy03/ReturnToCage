class_name Terrain
extends Node3D
## Ground mesh, matching physics, pond, and the grass that covers it.

const CHUNK := 23.0
const TUFTS := 1500
var _grass: ShaderMaterial
var _water_material: ShaderMaterial

func build(layout: MapLayout, visuals: bool) -> void:
	var side := layout.half_extent * 2 + 1
	var body := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var field := HeightMapShape3D.new()
	field.map_width = side
	field.map_depth = side
	field.map_data = layout.heights()
	collision.shape = field
	body.add_child(collision)
	add_child(body)
	for i in 4:
		# The wall can be climbed over by eye, but the world ends there.
		var fence := CollisionShape3D.new()
		var plane := WorldBoundaryShape3D.new()
		var inward := Vector3.FORWARD.rotated(Vector3.UP, i * PI / 2)
		plane.plane = Plane(inward, -(layout.play_limit - 1.6))
		fence.shape = plane
		body.add_child(fence)
	if not visuals:
		return
	_mesh(layout, side)
	if layout.water_size != Vector2.ZERO:
		_water(layout)
	_plant(layout)

func _mesh(layout: MapLayout, side: int) -> void:
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var map := layout.heights()
	points.resize(side * side)
	normals.resize(side * side)
	colors.resize(side * side)
	var shade := _shade_map(layout, side)
	for z in side:
		for x in side:
			var i := z * side + x
			var p := Vector3(x - layout.half_extent, map[i], z - layout.half_extent)
			points[i] = p
			var dx := map[z * side + mini(x + 1, side - 1)] - map[z * side + maxi(x - 1, 0)]
			var dz := map[mini(z + 1, side - 1) * side + x] - map[maxi(z - 1, 0) * side + x]
			normals[i] = Vector3(-dx, 2.0, -dz).normalized()
			var flat := Vector2(p.x, p.z)
			var level := layout.water_at(p.x, p.z)
			colors[i] = Color(1.0 - smoothstep(1.6, 4.0, layout.path_distance(flat)),
					0.0 if level == -INF else 1.0 - smoothstep(level + 0.2, level + 1.0, p.y), shade[i])
			if x < side - 1 and z < side - 1:
				indices.append_array([i, i + 1, i + side, i + 1, i + side + 1, i + side])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var material := ShaderMaterial.new()
	material.shader = preload("res://game/world/shaders/ground.gdshader")
	var view := MeshInstance3D.new()
	view.name = "GroundMesh"
	view.mesh = mesh
	view.material_override = material
	add_child(view)

func _shade_map(layout: MapLayout, side: int) -> PackedFloat32Array:
	var shade := PackedFloat32Array()
	shade.resize(side * side)
	for tree in layout.trees:
		var reach := int(tree.radius * 2.2)
		for z in range(int(tree.at.z) - reach, int(tree.at.z) + reach + 1):
			for x in range(int(tree.at.x) - reach, int(tree.at.x) + reach + 1):
				var i := (z + layout.half_extent) * side + x + layout.half_extent
				if i >= 0 and i < shade.size():
					shade[i] = maxf(shade[i], 1.0 - Vector2(x - tree.at.x, z - tree.at.z).length() / reach)
	return shade

func _water(layout: MapLayout) -> void:
	var plane := PlaneMesh.new()
	plane.size = layout.water_size
	plane.subdivide_width = 60
	plane.subdivide_depth = 60
	var material := ShaderMaterial.new()
	material.shader = preload("res://game/world/shaders/water.gdshader")
	var view := MeshInstance3D.new()
	_water_material = material
	view.name = "Pond"
	view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	view.mesh = plane
	view.material_override = material
	view.position = Vector3(layout.pond_center.x, layout.water_level, layout.pond_center.y)
	add_child(view)

## One world-space wake per co-op slot. A zero strength disables an unused slot.
func update_ripples(heroes: Dictionary[int, PlayerBody]) -> void:
	if _water_material == null:
		return
	var wakes := PackedVector3Array()
	wakes.resize(CoopSession.MAX_PLAYERS)
	for slot in heroes:
		var hero := heroes[slot]
		if hero.mode == PlayerBody.Mode.SWIM:
			var at := hero.global_position
			wakes[slot] = Vector3(at.x, at.z, 0.55 + 0.45 * minf(hero.velocity.length() / 4.8, 1.0))
	_water_material.set_shader_parameter(&"wakes", wakes)

static func _blade_mesh() -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for i in 6:
		var a := i * TAU / 6 + rng.randf_range(-0.4, 0.4)
		var out := Vector3(cos(a), 0, sin(a))
		var side := Vector3(-out.z, 0, out.x) * rng.randf_range(0.035, 0.055)
		var tall := rng.randf_range(0.45, 0.95)
		var root := out * rng.randf_range(0.03, 0.18)
		var mid := root + out * 0.10 + Vector3.UP * tall * 0.55
		var tip := root + out * rng.randf_range(0.22, 0.42) + Vector3.UP * tall
		tool.set_normal(out)
		for v: Array in [[root - side, 0.0], [root + side, 0.0], [mid + side * 0.8, 0.55], [root - side, 0.0], [mid + side * 0.8, 0.55],
				[mid - side * 0.8, 0.55], [mid - side * 0.8, 0.55], [mid + side * 0.8, 0.55], [tip, 1.0]]:
			tool.set_uv(Vector2(0, v[1]))
			tool.add_vertex(v[0])
	return tool.commit()

static func _flower_mesh() -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_normal(Vector3.UP)
	for i in 5:
		var a := i * TAU / 5
		var out := Vector3(cos(a), 0, sin(a))
		var side := Vector3(-out.z, 0, out.x) * 0.055
		var heart := Vector3(0, 0.80, 0)
		var wide := heart + out * 0.12 + Vector3.UP * 0.035
		var tip := heart + out * 0.19 + Vector3.UP * 0.02
		for p: Vector3 in [heart, wide + side, tip, heart, tip, wide - side]:
			tool.set_uv(Vector2(0, 0.9))
			tool.add_vertex(p)
		var next := Vector3(cos(a + TAU / 5), 0, sin(a + TAU / 5))
		for p: Vector3 in [heart + Vector3.UP * 0.045, heart + next * 0.05 + Vector3.UP * 0.03, heart + out * 0.05 + Vector3.UP * 0.03]:
			tool.set_uv(Vector2(1, 0.9))
			tool.add_vertex(p)
	return tool.commit()

func _plant(layout: MapLayout) -> void:
	_grass = ShaderMaterial.new()
	_grass.shader = preload("res://game/world/shaders/grass.gdshader")
	var blade := _blade_mesh()
	var flower := _flower_mesh()
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	var patches := FastNoiseLite.new()
	patches.seed = 3
	patches.frequency = 0.06
	var colors: Array[Color] = [Color(0.95, 0.92, 0.80), Color(0.95, 0.62, 0.12), Color(0.62, 0.36, 0.80), Color(0.90, 0.32, 0.40)]
	var count := ceili(layout.play_limit * 2 / CHUNK)
	for cz in count:
		for cx in count:
			var corner := Vector2(cx, cz) * CHUNK - Vector2.ONE * layout.play_limit
			var centre := corner + Vector2.ONE * CHUNK / 2
			var stems: Array[Transform3D] = []
			var tints: Array[Color] = []
			var blooms: Array[Transform3D] = []
			var petals: Array[Color] = []
			for i in TUFTS:
				var p := corner + Vector2(rng.randf(), rng.randf()) * CHUNK
				if maxf(p.x, p.y) > layout.play_limit:
					continue
				var y := layout.height(p.x, p.y)
				var patch := patches.get_noise_2dv(p)
				var trail := layout.path_distance(p)
				if y < layout.water_at(p.x, p.y) + 0.7 or trail < 2.7 or rng.randf() > 0.85 + patch * 1.6:
					continue
				var tall := (0.75 + rng.randf() * 0.65 + patch * 0.9) * lerpf(0.45, 1.0, smoothstep(2.7, 6.0, trail))
				var place := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(1.15, tall, 1.15)), Vector3(p.x - centre.x, y - 0.03, p.y - centre.y))
				stems.append(place)
				tints.append(Color(0.13, 0.27, 0.045).lerp(Color(0.36, 0.45, 0.10), clampf(0.45 + patch + rng.randf_range(-0.25, 0.25), 0, 1)))
				if rng.randf() < 0.035 + maxf(0.0, patch) * 0.25:
					blooms.append(place.scaled_local(Vector3(0.9, 1.25, 0.9)))
					petals.append(colors[int(absf(patches.get_noise_2dv(p * 0.5 + Vector2(300, 0))) * 9.0) % 4])
			_scatter(blade, stems, tints, centre, 52.0)
			_scatter(flower, blooms, petals, centre, 60.0)

func _scatter(mesh: Mesh, places: Array[Transform3D], tints: Array[Color], centre: Vector2, reach: float) -> void:
	if places.is_empty():
		return
	var many := MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.use_custom_data = true
	many.mesh = mesh
	many.instance_count = places.size()
	for i in places.size():
		many.set_instance_transform(i, places[i])
		many.set_instance_custom_data(i, tints[i])
	var view := MultiMeshInstance3D.new()
	view.multimesh = many
	view.material_override = _grass
	view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	view.position = Vector3(centre.x, 0, centre.y)
	view.visibility_range_end = reach
	view.visibility_range_end_margin = 6.0
	view.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	add_child(view)

func part_grass(at: Vector3) -> void:
	if _grass != null:
		_grass.set_shader_parameter(&"hero", at)
