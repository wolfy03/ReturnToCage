class_name TreeCanopy
extends RefCounted
## Per-world model sockets and shared near/far leaf meshes.

const FAR_CROWN := 48.0
var _crowns: Dictionary[String, MultiMesh] = {}
var _tip_cache: Dictionary[String, Array] = {}
var _leaf_materials: Dictionary[String, ShaderMaterial] = {}

func branch_tips(model: String) -> Array:
	if not _tip_cache.has(model):
		var root := (load(GameArt.ROOT % model) as PackedScene).instantiate()
		var found := []
		for i in 64:
			var tip := root.find_child("Tip%d" % i, true, false) as Node3D
			if tip == null:
				break
			found.append(tip.transform)
		root.free()
		_tip_cache[model] = found
	return _tip_cache[model]

static func _leaf_mesh() -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ring := [Vector3(0, 0, 0), Vector3(0.24, 0.07, 0.25), Vector3(0.27, 0.05, 0.6), Vector3(0, -0.12, 1.0), Vector3(-0.27, 0.05, 0.6), Vector3(-0.24, 0.07, 0.25)]
	for i in 6:
		for p: Vector3 in [Vector3(0, -0.03, 0.45), ring[i], ring[(i + 1) % 6]]:
			tool.set_uv(Vector2(p.x + 0.5, p.z))
			tool.add_vertex(p)
	tool.generate_normals()
	return tool.commit()

## Two crowns per tree model, shared by every tree of that kind: a full one up
## close and one of fewer, larger leaves from [constant FAR_CROWN] on.
func crown(model: String, close: bool = true) -> MultiMeshInstance3D:
	var key := model + ("" if close else "_far")
	if not _crowns.has(key):
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(model)
		var birch := model == "birch"
		var many := MultiMesh.new()
		many.transform_format = MultiMesh.TRANSFORM_3D
		many.use_custom_data = true
		many.mesh = _leaf_mesh()
		var tips := branch_tips(model)
		var each := int((110 if birch else 150) * (1.0 if close else 0.4))
		many.instance_count = tips.size() * each
		var top := 0.0
		for tip: Transform3D in tips:
			top = maxf(top, tip.origin.y)
		var index := 0
		for tip: Transform3D in tips:
			var size := (2.3 if birch else 3.5) * tip.basis.get_scale().x
			for i in each:
				var d := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized()
				d.y = absf(d.y) if rng.randf() < 0.55 else d.y
				var at := tip.origin + Vector3.UP * size * 0.28 + d * Vector3(size, size * 0.66, size) * pow(rng.randf(), 0.28)
				var facing := Basis.looking_at(-(d + Vector3(0, -0.45, 0)).normalized(), Vector3(0.01, 1, 0.02))
				facing = facing.rotated(d, rng.randf_range(-1.2, 1.2)) * Basis(Vector3.BACK, rng.randf_range(-0.7, 0.7))
				many.set_instance_transform(index, Transform3D(facing.scaled(Vector3.ONE * rng.randf_range(1.0, 1.65) * (0.72 if birch else 1.0) * (1.0 if close else 1.5)), at))
				var normal := (d + Vector3.UP * 0.35).normalized() * 0.5 + Vector3.ONE * 0.5
				var bright := clampf(0.12 + 0.5 * at.y / top + 0.3 * d.y + rng.randf_range(-0.2, 0.2), 0, 1)
				many.set_instance_custom_data(index, Color(normal.x, normal.y, normal.z, bright))
				index += 1
		_crowns[key] = many
	var view := MultiMeshInstance3D.new()
	view.multimesh = _crowns[key]
	if close:
		view.visibility_range_end = FAR_CROWN
	else:
		view.visibility_range_begin = FAR_CROWN
	view.material_override = _leaf_material(model, close)
	return view

func _leaf_material(model: String, close: bool) -> ShaderMaterial:
	var key := model + str(close)
	if not _leaf_materials.has(key):
		var material := ShaderMaterial.new()
		material.shader = preload("res://game/world/shaders/leaves.gdshader")
		material.set_shader_parameter(&"fade", 1.0 if close else 0.0)
		if model == "birch":
			material.set_shader_parameter(&"dark", Color("5d7a24"))
			material.set_shader_parameter(&"light", Color("e0c545"))
		elif model == "oak_b":
			material.set_shader_parameter(&"dark", Color("7a4a1c"))
			material.set_shader_parameter(&"light", Color("e09a3a"))
		_leaf_materials[key] = material
	return _leaf_materials[key]
