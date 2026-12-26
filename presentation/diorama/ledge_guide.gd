extends MeshInstance3D
## A single cue on the local player's nearest jump target. Coordinates in
## tops are map pixels, with positive Y down and positive Z toward the camera.
const RANGE := 150.0
const LEDGE_DEPTH := GroundSpace.LEDGE_FRONT - GroundSpace.LEDGE_BACK

var _ink := ShaderMaterial.new()
var _arrow_side := 1.0

func _init() -> void:
	name = "LedgeGuide"
	top_level = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE
	mesh = plane
	_ink.shader = preload("res://presentation/diorama/ledge_guide.gdshader")
	_ink.render_priority = -1
	material_override = _ink
	hide()

func project(tops: Array[AABB], feet: Vector2, actor: PlayerActor, unit: float, rise: float) -> void:
	var motion := actor.movement
	if actor.health.current_health <= 0 or motion.mode == MovementComponent.Mode.CLIMB:
		hide()
		return
	var grounded := motion.mode == MovementComponent.Mode.GROUND
	var upward := -motion.jump_velocity if grounded else maxf(-actor.velocity.y, 0.0)
	var peak := feet.y - upward * upward / (2.0 * motion.gravity)
	var target := select_ledge(tops, feet, motion.depth, grounded, peak)
	if target.size.x == 0.0:
		hide()
		return
	var center := target.get_center()
	var direction := 0
	if motion.depth > target.end.z:
		direction = -1
	elif motion.depth < target.position.z:
		direction = 1
	global_position = Vector3(center.x * unit, -center.y * rise + 0.004, center.z * unit)
	scale = Vector3(target.size.x * unit, 1, target.size.z * unit)
	_ink.set_shader_parameter("span", Vector2(target.size.x, target.size.z * sin(GroundSpace.PITCH)))
	_ink.set_shader_parameter("direction", direction)
	# Follow the player without flipping sides every time they cross the center.
	if direction != 0:
		var margin := maxf(0.0, target.size.x * 0.5 - 22.0)
		var offset := feet.x - center.x
		if offset * _arrow_side > maxf(12.0, margin - 30.0):
			_arrow_side *= -1.0
		_ink.set_shader_parameter("arrow_x", clampf(offset + _arrow_side * 42.0, -margin, margin))
	show()

static func select_ledge(tops: Array[AABB], feet: Vector2, depth: float, grounded: bool, peak: float) -> AABB:
	var best := AABB()
	var best_score := INF
	for top in tops:
		if top.size.z != LEDGE_DEPTH or top.position.y < peak - 1.0:
			continue
		var drop := top.position.y - feet.y
		if (grounded and drop >= -1.0) or drop > 90.0:
			continue
		var dx := feet.x - clampf(feet.x, top.position.x, top.end.x)
		var dz := depth - clampf(depth, top.position.z, top.end.z)
		var distance := Vector2(dx, dz).length()
		if distance > RANGE:
			continue
		# Prefer the next step over the takeoff surface while ascending.
		var score := distance + (absf(drop) if grounded else (top.position.y - peak) * 1.6)
		if score < best_score:
			best_score = score
			best = top
	return best
