class_name ParkArt
extends RefCounted
## Loads the generated park3d models with the shared vertex-colour material.
## The files come from tools/art3d/build_models.py and carry no textures.

const ROOT := "res://assets/park3d/%s.glb"
static var _materials: Dictionary[StringName, Material] = {}

static func matte(kind: StringName = &"prop") -> StandardMaterial3D:
	if not _materials.has(kind):
		var material := StandardMaterial3D.new()
		material.vertex_color_use_as_albedo = true
		material.roughness = 0.92
		material.metallic_specular = 0.25
		match kind:
			&"fur":
				material.rim_enabled = true
				material.rim = 0.45
				material.rim_tint = 0.7
			&"face":
				material.roughness = 0.25
				material.metallic_specular = 0.6
			&"glow":
				material.emission_enabled = true
				material.emission = Color("ffc65c")
				material.emission_energy_multiplier = 0.0
			&"ghost":
				material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				material.vertex_color_use_as_albedo = false
				material.albedo_color = Color(0.45, 1.0, 0.6, 0.45)
				material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			&"ghost_bad":
				material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				material.vertex_color_use_as_albedo = false
				material.albedo_color = Color(1.0, 0.35, 0.3, 0.45)
				material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_materials[kind] = material
	return _materials[kind] as StandardMaterial3D

static func model(id: String, kind: StringName = &"prop") -> Node3D:
	var root := (load(ROOT % id) as PackedScene).instantiate() as Node3D
	dress(root, kind)
	return root

static func dress(root: Node3D, kind: StringName) -> void:
	for node: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		node.material_override = matte(&"face" if node.name == &"Face" else kind)

static func mesh(id: String) -> Mesh:
	var root := (load(ROOT % id) as PackedScene).instantiate() as Node3D
	var found := (root.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).mesh
	root.free()
	return found

## Static materials would outlive the scene that used them.
static func release() -> void:
	_materials.clear()
	ParkHeroRig.release()
