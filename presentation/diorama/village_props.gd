extends "res://presentation/diorama/trail_models.gd"
## Hand-held models share the village's wood, enamel and grain palette.
const Mouse := preload("res://presentation/diorama/village_mouse.gd")

func make_tool(kind: StringName) -> Node3D:
	var holder := Node3D.new()
	holder.name = kind
	match kind:
		&"water":
			# Pivot at the handle, with the nozzle at (24, 6).
			rim(1, 0, 0, 10, METAL)
			drum(9, -1, 0, 13, 11, "208f99")
			drum(9, 4, 0, 14, 2, "88ddcc")
			drum(9, -6, 0, 14, 2, METAL)
			box(18, 0, 0, 4, 16, 4, "38b4b5", -0.81)
			box(24, 6, 0, 8, 3, 6, GOLD, -0.81)
			ball(9, -1, 6, 4, 4, 2, CREAM)
		&"basket":
			rim(7, 0, 0, 16, WOOD)
			drum(7, -4, 0, 19, 8, EDGE)
			for h in [-7, -2]:
				drum(7, h, 0, 20, 2, WOOD)
			for i in 5:
				ball(i * 3 + 1, 1 + i % 2 * 3, i % 2 * 4, 6, 6, 6, BERRY if i % 2 else "ed5c45")
				ball(i * 3 + 2, 4 + i % 2 * 3, i % 2 * 4, 4, 2, 2, SAGE, 0.6)
		&"sweep":
			box(0, 3, 0, 2.8, 34, 3, WOOD)
			for i in range(-3, 4):
				box(i * 1.7, -16, 0, 2, 12, 4, GOLD if i % 2 else THATCH, i * 0.1)
			box(0, -12, 0, 10, 3, 6, BERRY)
		&"sickle":
			box(7, 0, 0, 18, 3, 3, WOOD)
			for i in 9:
				var angle := i * 0.35
				box(16 + sin(angle) * 7, 7 - cos(angle) * 7, 0, 4, 3, 2, "d2e4e3", angle)
		&"sack":
			ball(8, -1, 0, 19, 21, 14, "eabc76")
			ball(8, 10, 0, 11, 6, 8, CREAM)
			drum(8, 8, 0, 10, 3, BERRY)
			for i in 4:
				ball(7 + i % 2 * 2, -5 + i * 2, 7, 2, 4, 2, WOOD, 0.6 if i % 2 else -0.6)
		&"butterfly":
			ball(0, 0, 0, 2, 8, 2, DARK)
			for side in [-1, 1]:
				ball(side * 4, 2, 0, 7, 10, 2, "ff9b25", -side * 0.55)
				ball(side * 3, -3, 0, 6, 5, 2, GOLD)
				ball(side * 5, 4, 1, 3, 3, 1, CREAM)
	holder.add_child(finish("Tool"))
	if kind in [&"water", &"sweep", &"sickle"]:
		var water := kind == &"water"
		var mesh := SphereMesh.new()
		mesh.radial_segments = 8
		mesh.rings = 4
		var material := StandardMaterial3D.new()
		material.albedo_color = Color("83eeff") if water else Color("f8be5b")
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mesh.material = material
		for i in 10:
			var speck := MeshInstance3D.new()
			speck.mesh = mesh
			speck.scale = Vector3(2.4, 4, 2.4) if water else Vector3(3, 1.6, 2)
			holder.add_child(speck)
	return holder

static func animate(holder: Node3D, kind: StringName, mouse: Mouse, clock: float, elapsed: float) -> void:
	holder.position = mouse.paw
	holder.scale = Vector3(mouse.direction, 1, 1)
	var tool := holder.get_child(0) as Node3D
	var stroke := mouse.effort
	match kind:
		&"water":
			tool.rotation.z = -stroke * 0.54
			tool.position.y = stroke * 4.5
		&"basket", &"sack":
			tool.position.y = -stroke * 4.5
			tool.rotation.z = -stroke * 0.21
		&"sweep":
			tool.rotation.z = 0.26 + stroke * 0.66
		&"sickle":
			tool.rotation.z = -0.2 - stroke * 0.96
		&"butterfly":
			tool.position = Vector3(19 + 10 * sin(clock * 2), 30 + 7 * cos(clock * 4), 3)
			tool.scale.x = 0.15 + absf(sin(clock * 14))
	for i in range(1, holder.get_child_count()):
		var speck := holder.get_child(i) as Node3D
		var t := fmod(elapsed * 2.2 + i * 0.1, 1.0)
		speck.visible = stroke > 0.52
		if kind == &"water":
			var spout := tool.transform * Vector3(24, 6, 0)
			speck.position = spout + Vector3(t * (14 + i % 3 * 4), 12 * t - 20 * t * t, 57 * t)
		else:
			speck.position = Vector3(16 + 15 * t, -16 + 35 * t * (1 - t), i % 3 * 3)
