extends MeshInstance3D
## A horizontal footprint independent of the sprite's facing, tilt and scale.
var _ink := ShaderMaterial.new()

func _init() -> void:
	name = "ContactShadow"
	top_level = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE
	mesh = plane
	_ink.shader = preload("res://presentation/diorama/contact_shadow.gdshader")
	material_override = _ink
	hide()

func place(point: Vector3, width: float, lift: float, opacity: float, local := false) -> void:
	var falloff := clampf(lift / (width * 3.2), 0.0, 1.0)
	var diameter := width * (1.0 - falloff * (0.22 if local else 0.43))
	global_position = point + Vector3.UP * 0.008
	scale = Vector3(diameter, 1, diameter * 0.62)
	var strength := 1.40 - falloff * 0.35 if local else 1.0 - falloff * 0.85
	_ink.set_shader_parameter("strength", opacity * strength)
	show()

# Terrain tops are in map pixels, with Y increasing downwards.
func project(tops: Array[AABB], feet: Vector2, depth: float, width: float,
		unit: float, rise: float, opacity: float, local := false, prediction := Vector3.INF) -> void:
	var predicted := prediction.is_finite()
	var lift := 0.0
	if predicted:
		lift = absf(prediction.y - feet.y)
		feet = Vector2(prediction.x, prediction.y)
		depth = prediction.z
	var floor_y := INF
	var surface: AABB
	for top in tops:
		if feet.x < top.position.x or feet.x > top.end.x or depth < top.position.z or depth > top.end.z:
			continue
		if top.position.y >= feet.y - 1.0 and top.position.y < floor_y:
			floor_y = top.position.y
			surface = top
	if not is_finite(floor_y):
		hide()
		return
	_ink.set_shader_parameter("bounds", Vector4(surface.position.x, surface.position.z,
			surface.end.x, surface.end.z) * unit)
	var ledge := surface.size.z == GroundSpace.LEDGE_FRONT - GroundSpace.LEDGE_BACK
	var ring := smoothstep(1.0, 8.0, floor_y - feet.y) if local and ledge else 0.0
	if predicted:
		ring = 1.0 if ledge else 0.62
		# Keep the projected ellipse readable at the near lip of a ledge.
		depth = clampf(depth, surface.position.z + 10.0, surface.end.z - 10.0)
	_ink.set_shader_parameter("ring", opacity * ring)
	place(Vector3(feet.x * unit, -floor_y * rise, depth * unit),
			width * unit, maxf(lift, floor_y - feet.y) * rise, opacity, local)
