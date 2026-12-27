extends RefCounted
## Extrude authored rectangles around the gameplay plane. Thin ledges
## project backwards to keep their front lip clear of actors below.
const CrossingFlow := preload("res://world/adventure/crossing_flow.gd")
const Surface := preload("res://presentation/diorama/ground.gdshader")
const ForestSurfaces := preload("res://assets/terrain/forest_surfaces.png")
const FOREST_TILES := ["forest_grass_dirt", "forest_soil", "forest_fallen_log", "forest_tree_root"]
var underground := false
var wide_view := false
var crossing := false
var tops: Array[AABB] = []

func build(region: Node2D, stage: Node3D, unit: float, rise: float) -> Rect2:
	var bounds := Rect2()
	var park := region.get_node_or_null("ParkVisuals")
	var fork := region.get_node_or_null("RegionPoints/ForkPassage") as Marker2D
	var bodies := region.find_children("*", "StaticBody2D", true, false)
	for body: StaticBody2D in bodies:
		if not body is FieldPlatform and (park == null or body.get_parent() != region):
			continue
		var shapes := body.find_children("*", "CollisionShape2D", false, false)
		if shapes.is_empty():
			continue
		var shape := shapes[0] as CollisionShape2D
		if not shape.shape is RectangleShape2D:
			continue
		var size: Vector2 = shape.shape.size
		var rect := Rect2(shape.global_position - size * 0.5, size)
		var theme := "park"
		if body is FieldPlatform:
			theme = body.terrain_theme
		var wall := size.y > size.x
		var floor_tile := GroundSpace.is_ground(size)
		var sewer := theme == "sewer_concrete"
		underground = underground or sewer or theme == "roadside_3"
		if not wall:
			bounds = rect if not bounds.has_area() else bounds.merge(rect)
		var front := GroundSpace.LEDGE_FRONT
		var back := GroundSpace.LEDGE_BACK
		if floor_tile:
			front = 218.0
			back = -215.0
			# Extend the surface beyond the camera without changing movement limits.
			if theme.begins_with("roadside_"):
				front = 850.0
				wide_view = true
				if theme == "roadside_1":
					crossing = true
					back = -6600.0
					front = 6600.0
				elif theme == "roadside_2":
					back = -235.0
		elif wall:
			back = -216.0
		elif body is FieldPlatform:
			front += body.depth
			back += body.depth
		if not wall:
			tops.append(AABB(Vector3(rect.position.x, rect.position.y, back), Vector3(size.x, 0, front - back)))
		var box := BoxMesh.new()
		box.size = Vector3(size.x * unit, size.y * rise, (front - back) * unit)
		var block := MeshInstance3D.new()
		block.name = body.name
		block.mesh = box
		block.position = Vector3(rect.get_center().x * unit, -rect.get_center().y * rise, (front + back) * 0.5 * unit)
		var material := ShaderMaterial.new()
		material.shader = Surface
		material.set_shader_parameter("path", floor_tile)
		material.set_shader_parameter("stone", sewer)
		if theme == "roadside_1":
			material.set_shader_parameter("sidewalk_width", CrossingFlow.SIDEWALK_WIDTH)
		if theme.begins_with("roadside_"):
			material.set_shader_parameter("road", theme.get_slice("_", 1).to_int())
		if floor_tile and fork != null:
			material.set_shader_parameter("fork_x", fork.global_position.x)
		if body.name == &"BrookBed":
			material.set_shader_parameter("brook_span", Vector2(rect.get_center().x, size.x))
		var tile := FOREST_TILES.find(theme)
		if tile >= 0:
			material.set_shader_parameter("forest_tile", tile)
			material.set_shader_parameter("forest_atlas", ForestSurfaces)
		material.set_shader_parameter("block_size", box.size / unit)
		material.set_shader_parameter("ledge", not floor_tile and not wall)
		material.set_shader_parameter("edge", front)
		block.material_override = material
		stage.add_child(block)
		body.visibility_layer = 0
	if park != null:
		park.get_node("Ground").visibility_layer = 0
		park.get_node("Ledge").visibility_layer = 0
	return bounds
