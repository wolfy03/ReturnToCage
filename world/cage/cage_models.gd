class_name CageModels
extends RefCounted
## Model coordinates are in room tiles, Y up, +Z towards the player.
const PAINT := ["267c79", "d65949", "e4a331", "7272b3", "789443"]
const LIGHT := ["79d4c1", "ff9882", "ffd16a", "beb1ec", "b4da76"]
const DARK := "522e24"
const WOOD := "a55f35"
const EDGE := "e49b54"
const CREAM := "ffebbc"
const METAL := "3b5359"
const GOLD := "ffbd46"
const SPOUT := Vector3(-0.055,0.98,0.14)
var _parts := {}

func _part(kind: String, p: Vector3, size: Vector3, color: String, angle := Vector3.ZERO) -> void:
	if not _parts.has(kind):
		_parts[kind] = []
	_parts[kind].append([Transform3D(Basis.from_euler(angle).scaled_local(size), p), Color(color).srgb_to_linear()])

func box(x: float, y: float, z: float, w: float, h: float, d: float, c: String, roll := 0.0) -> void:
	_part("box", Vector3(x,y,z), Vector3(w,h,d), c, Vector3(0,0,roll))

func ball(x: float, y: float, z: float, w: float, h: float, d: float, c: String, roll := 0.0) -> void:
	_part("ball", Vector3(x,y,z), Vector3(w,h,d), c, Vector3(0,0,roll))

func drum(x: float, y: float, z: float, w: float, h: float, c: String, front := false) -> void:
	_part("drum", Vector3(x,y,z), Vector3(w,h,w), c, Vector3(PI/2 if front else 0.0,0,0))

func rim(x: float, y: float, z: float, diameter: float, color: String) -> void:
	_part("rim", Vector3(x,y,z), Vector3.ONE * diameter, color, Vector3(PI/2,0,0))

func finish(label := "Model") -> Node3D:
	var root := Node3D.new()
	root.name = label
	for kind: String in _parts:
		var mesh: PrimitiveMesh
		match kind:
			"drum":
				var cylinder := CylinderMesh.new()
				cylinder.radial_segments = 20
				cylinder.rings = 1
				mesh = cylinder
			"rim":
				var ring := TorusMesh.new()
				ring.inner_radius = 0.438
				ring.outer_radius = 0.5
				ring.rings = 32
				ring.ring_segments = 6
				mesh = ring
			"ball":
				var sphere := SphereMesh.new()
				sphere.radial_segments = 12
				sphere.rings = 6
				mesh = sphere
			_: mesh = BoxMesh.new()
		if kind=="box":
			var lacquer := ShaderMaterial.new()
			lacquer.shader = preload("res://world/cage/lacquer.gdshader")
			mesh.material = lacquer
		else:
			var material := StandardMaterial3D.new()
			material.vertex_color_use_as_albedo = true
			material.roughness = 0.86
			mesh.material = material
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.use_colors = true
		batch.mesh = mesh
		var parts: Array = _parts[kind]
		batch.instance_count = parts.size()
		for i in parts.size():
			batch.set_instance_transform(i, parts[i][0])
			batch.set_instance_color(i, parts[i][1])
		var node := MultiMeshInstance3D.new()
		node.multimesh = batch
		root.add_child(node)
	return root

func _wheel(x: float, y: float, z: float, r: float, color: String, recessed := false) -> void:
	drum(x,y,z-r*0.27,r*1.92,r*0.17,color,true)
	drum(x,y,z-r*0.17,r*1.68,r*0.08,"583332",true)
	for i in 24:
		var a := TAU * i / 24
		box(x+sin(a)*r*0.87,y+cos(a)*r*0.87,z,r*0.18,r*0.12,r*0.67,EDGE if i%2 else CREAM,-a)
	for i in 4:
		box(x,y,z-r*0.11,r*1.75,r*0.074,r*0.1,color,i*PI/4.0)
	rim(x,y,z+r*0.33,r*2,color)
	rim(x,y,z+r*0.344,r*1.83,GOLD)
	if recessed:
		drum(x,y,z-r*0.105,r*0.31,r*0.075,GOLD,true)
		drum(x,y,z-r*0.025,r*0.16,r*0.026,CREAM,true)
	else:
		drum(x,y,z,r*0.37,r*0.65,GOLD,true)
		drum(x,y,z+r*0.34,r*0.21,r*0.12,CREAM,true)

func _face(x: float, y: float, z: float, s: float) -> void:
	for side in [-1,1]:
		drum(x+side*s*0.35,y+s*0.31,z,s*0.36,s*0.12,EDGE,true)
		drum(x+side*s*0.35,y+s*0.31,z+s*0.07,s*0.23,s*0.04,"ff9675",true)
	ball(x,y,z+s*0.07,s,s*0.86,s*0.27,GOLD)
	for side in [-1,1]:
		ball(x+side*s*0.20,y+s*0.05,z+s*0.21,s*0.095,s*0.14,s*0.06,DARK)
		ball(x+side*s*0.11,y-s*0.13,z+s*0.21,s*0.32,s*0.24,s*0.11,CREAM)
	ball(x,y-s*0.067,z+s*0.27,s*0.12,s*0.09,s*0.06,"963e34")

# A torn opening with a few wire ends still attached to the crossbar.
func _breach(x: float, y: float, z: float) -> void:
	for side in [-1,1]:
		var edge := Vector2(x+side*1.16,y)
		var bend := edge + Vector2(side*0.25,1.18)
		_rail(edge,bend,z,0.075,METAL)
		_rail(bend,edge+Vector2(0,2.55),z,0.075,METAL)
		_rail(edge+Vector2(0,2.55),Vector2(x,y+2.42),z,0.066,METAL)
		for j in 2:
			var start := Vector2(x+side*(0.48+j*0.31),y+2.48)
			_rail(start,start+Vector2(side*0.15,-0.18-j*0.19),z,0.045,"708d90")

# The right corner took the impact. All wires share the same folded roof.
var _dent := 1.0

func _roof(x: float) -> float:
	return 4.95 - _dent * (0.055 * (x + 5.0) + 1.96 * maxf(0.0, 1.0 - absf(x - 3.0) / 2.0))

func _rail(a: Vector2, b: Vector2, z: float, gauge: float, paint: String) -> void:
	var mid := (a + b) * 0.5
	box(mid.x, mid.y, z, a.distance_to(b) + gauge * 0.45, gauge, gauge, paint, (b - a).angle())

func exterior(layout: CageLayout) -> Node3D:
	var rank := layout.repaired
	_dent = [1.0, 0.85, 0.48, 0.0][rank]
	var teal := "116965"
	var mint := "56c7b1"
	var iron := "31444a"
	var gate := GroundSpace.CAGE_GATE
	box(0,0.5,-1.65,10,1,3.3,teal)
	box(0,0.55,0.02,9.91,0.55,0.08,"289588")
	for h in [0.15,1.02]:
		box(0,h,-1.65,10.24,0.16,3.54,mint)
	box(0,1.09,-1.65,9.85,0.18,3.12,EDGE)
	var rng := RandomNumberGenerator.new()
	rng.seed = 601
	for i in 68:
		var z := -3.03 if i%2 else -0.15
		box(rng.randf_range(-4.8,4.8),1.17,z,0.21,0.07,0.12,CREAM if i%3 else GOLD,rng.randf_range(-0.32,0.32))
	for z in [0.0, -3.2]:
		for x in [-5.0, 1.0, 3.0]:
			var end: float = 1.0 if x < 0 else x + 2.0
			var a := Vector2(x, _roof(x))
			var b := Vector2(end, _roof(end))
			_rail(a, b, z, 0.18, teal)
			_rail(a + Vector2(0,0.09), b + Vector2(0,0.09), z, 0.055, mint)
		for side in [-5.0,5.0]:
			_rail(Vector2(side,1), Vector2(side,_roof(side)), z, 0.19, teal)
			ball(side,_roof(side),z,0.3,0.24,0.3,GOLD)
	for i in range(-16,17):
		var x := i * 0.302
		var top := _roof(x)
		box(x,(top+1)/2,-3.2,0.055,top-1,0.06,iron)
		box(x,top,-1.6,0.065,0.074,3.34,iron)
		var foot := Vector2(x, 3.65 if absf(x-gate)<1.21 else 1.05)
		var head := Vector2(x, top)
		if rank < 2 and i in [8,9,10,11,12]:
			# Torn ends splay outwards around the hole.
			var bend := -0.36 if i < 10 else 0.39
			_rail(foot, foot + Vector2(bend,0.34+0.15*(i%3)), 0, 0.06, iron)
			_rail(head, head + Vector2(bend,-0.51), 0, 0.06, iron)
		else:
			var kink := foot.lerp(head,0.48)
			if rank < 2:
				kink.x -= 0.38 * clampf((x-0.7)/2.0,0,1)
			_rail(foot,kink,0,0.034,"709598")
			_rail(kink,head,0,0.034,"709598")
	for side in [-5.0,5.0]:
		box(side,_roof(side),-1.6,0.21,0.21,3.41,teal)
		for j in range(1,10):
			box(side,(_roof(side)+1)/2,-j*0.32,0.05,_roof(side)-1,0.05,iron)
	if rank < 2:
		_rail(Vector2(-5,3.76),Vector2(1,3.58),0.035,0.1,iron)
		_rail(Vector2(1,3.58),Vector2(2.1,2.49),0.035,0.1,iron)
		_rail(Vector2(4.95,3.35),Vector2(3.82,2.14),0.035,0.1,iron)
	else:
		box(0,3.63,0.035,10.04,0.095,0.1,iron)
		for side in [-1,1]:
			box(gate+side*1.18,2.36,0.04,0.095,2.58,0.11,teal)
			box(gate+side*1.18,1.23,0.08,0.18,0.16,0.16,GOLD)
	if rank < 3:
		# Carry handle wrenched loose at one end.
		_rail(Vector2(-2,4.8),Vector2(-2.21,5.43),-1.6,0.2,teal)
		_rail(Vector2(-2.21,5.43),Vector2(0.14,6.02),-1.6,0.25,teal)
		_rail(Vector2(0.14,6.02),Vector2(0.34,5.53),-1.6,0.18,teal)
	else:
		for x in [-2.0,0.35]:
			box(x,5.25,-1.6,0.18,0.64,0.21,teal)
		box(-0.825,5.56,-1.6,2.54,0.2,0.23,teal)
		box(0,4.95,-1.6,10.05,0.12,0.12,iron)
		for x in [-4.85,4.85]:
			box(x,4.82,0.06,0.43,0.35,0.2,mint)
			drum(x,4.82,0.18,0.15,0.05,GOLD,true)
	for x in [-2,0.35]:
		box(x,_roof(x),-1.6,0.4,0.24,0.54,GOLD)
	if rank == 0:
		for i in 3:
			_rail(Vector2(3.2+0.18*(i%2),1.08-i*0.3),Vector2(3.2+0.18*((i+1)%2),0.78-i*0.3),0.13,0.065,iron)
	else:
		# A metal strap bridges the cracked base. Keep the repair visible.
		box(0,0.57,0.075,10.05,0.21,0.09,mint)
		box(3.3,0.57,0.14,1.13,0.79,0.1,"57777c")
		for x in [2.95,3.65]:
			for y in [0.34,0.8]:
				drum(x,y,0.215,0.11,0.06,GOLD,true)
		for x in [-4.83,4.83]:
			box(x,0.55,0.1,0.33,0.87,0.15,teal)
	if rank < 2:
		_breach(gate,1.1,0.07)
	# The wire hatch has folded down over the plastic tray lip.
	for i in range(-4,5):
		_part("box",Vector3(gate+i*0.25,0.57,0.35),Vector3(0.04,1.27,0.045),METAL,Vector3(-0.46,0,0))
	for i in 4:
		box(gate,1.12-i*0.35,0.1+i*0.17,2.13,0.062,0.067,"769597",-0.025 if rank<2 else 0.0)
	var shell := finish("HamsterCage")
	# Map the entire private floor into the tray without moving the public door.
	var contents := Node3D.new()
	contents.name = "Contents"
	contents.position = Vector3(-4.81,1.19,-3.04)
	contents.scale = Vector3(9.62/layout.size.x,0.61,2.87/layout.size.y)
	shell.add_child(contents)
	contents.add_child(CageModels.new().wreckage(layout))
	var pieces := Node3D.new()
	pieces.name = "Furniture"
	contents.add_child(pieces)
	for item in layout.items:
		var model := placed(item)
		# The emissive shade represents a lit lamp without lighting the whole map.
		if model.has_node("Glow"):
			model.get_node("Glow").free()
		pieces.add_child(model)
	return shell

static func position_piece(model: Node3D, item: Dictionary) -> void:
	var center := Rect2(CageLayout.bounds(item)).get_center()
	model.position = Vector3(center.x,0,center.y)
	model.rotation.y = -item.turn*PI*0.5

static func placed(item: Dictionary) -> Node3D:
	var model := CageModels.new().furniture(item.kind,item.color)
	position_piece(model,item)
	if item.get("active",false):
		apply_switch(model,item.kind,1.0)
	return model

func furniture(kind: String, paint := 0) -> Node3D:
	var c: String = PAINT[paint]
	var light: String = LIGHT[paint]
	var moving := CageModels.new()
	var pivot := Vector3.ZERO
	match kind:
		"bed":
			box(0,0.26,0,2.9,0.36,1.81,WOOD)
			for side in [-1,1]:
				box(side*1.36,0.45,0,0.16,0.88,1.88,EDGE)
				for z in [-0.85,0.85]:
					ball(side*1.36,0.91,z,0.2,0.24,0.2,GOLD)
			box(0,0.5,0,2.56,0.28,1.75,CREAM)
			box(0.30,0.68,0,1.97,0.2,1.82,c)
			box(0.30,0.49,0.915,1.97,0.45,0.06,c)
			box(-0.56,0.79,0,0.27,0.08,1.87,light)
			ball(-0.985,0.73,0,0.59,0.34,1.53,"fff6d2")
			for x in [0.0,0.55,1.1]:
				for z in [-0.56,0,0.56]:
					box(x,0.785,z,0.15,0.02,0.14,light)
		"wheel":
			box(0,0.09,0,1.65,0.18,0.86,WOOD)
			box(0,0.63,-0.36,0.22,1.18,0.16,EDGE)
			pivot.y = 1.1
			moving._wheel(0,0,0,0.96,c,true)
		"house":
			box(0,0.6,0,1.72,1.18,1.75,EDGE)
			for j in 5:
				box(0,0.15+j*0.225,0.88,1.72,0.024,0.018,WOOD)
			for side in [-1,1]:
				box(side*0.48,1.40,0,1.15,0.2,1.95,c,-side*0.53)
				box(side*0.48,1.40,0.945,1.15,0.22,0.09,light,-side*0.53)
			for r in [1.1,0.91]:
				drum(0,0.50,0.91+(1.1-r)*0.17,r,0.04,CREAM if r>1 else DARK,true)
			box(0,0.27,0.952,0.9,0.54,0.04,DARK)
		"sofa":
			box(0,0.32,0,2.87,0.43,0.92,c)
			box(0,0.77,-0.34,2.85,0.83,0.29,c)
			for s in [-1,1]:
				box(1.31*s,0.56,0,0.29,0.62,0.97,c)
				box(s*0.59,0.55,0.12,1.14,0.2,0.7,light)
				box(s*0.91,0.89,-0.03,0.51,0.51,0.23,CREAM if s>0 else GOLD,0.22*s)
				box(s*1.23,0.1,0,0.17,0.21,0.76,DARK)
		"table","stool":
			var width := 1.88 if kind=="table" else 0.83
			for s in [-1,1]:
				for j in [-1,1]:
					box(s*width*0.37,0.32,j*0.32,0.12,0.64,0.12,WOOD)
			box(0,0.61,0,width,0.16,0.88,EDGE)
			if kind=="table":
				box(-0.28,0.71,0,0.46,0.05,0.91,c)
				pivot = Vector3(0.42,0.81,0)
				moving.drum(0,0,0,0.31,0.14,CREAM)
				moving.drum(0,0.14,0,0.25,0.008,DARK)
				moving.rim(0.18,0.01,0,0.18,CREAM)
			else:
				pivot.y = 0.73
				moving.box(0,0,0,width,0.14,0.87,c)
		"shelf":
			box(0,0.91,-0.4,1.89,1.81,0.13,DARK)
			for x in [-0.89,0.89]:
				box(x,0.94,0,0.13,1.88,0.87,WOOD)
			for j in 4:
				var y := 0.10+0.6*j
				box(0,y,0,1.97,0.12,0.92,EDGE)
				if j<3:
					for k in 8:
						var h := 0.31+0.055*((k+j)%4)
						box(-0.72+k*0.2,y+0.06+h/2,-0.025,0.178,h,0.52,[c,light,CREAM,"c74736",GOLD][(k+3*j)%5])
						box(-0.72+k*0.2,y+0.15,0.24,0.166,0.03,0.02,CREAM)
		"lamp":
			drum(0,0.08,0,0.67,0.15,WOOD)
			drum(0,0.78,0,0.09,1.38,GOLD)
			for i in 6:
				if i>0 and i<5:
					moving.drum(0,1.19+i*0.079,0,0.92-i*0.068,0.095,CREAM)
				else:
					drum(0,1.19+i*0.079,0,0.92-i*0.068,0.095,c)
			ball(0,1.68,0,0.13,0.16,0.13,GOLD)
		"plant":
			drum(0,0.28,0,0.59,0.54,c)
			drum(0,0.51,0,0.73,0.15,light)
			drum(0,0.59,0,0.63,0.04,DARK)
			for j in 7:
				var a := TAU*j/7
				ball(cos(a)*0.23,0.85+(j%3)*0.09,sin(a)*0.23,0.25,0.76,0.28,["478950","97b83c","2d7547"][j%3],-cos(a)*0.68)
			ball(0,1.36,0,0.27,0.29,0.27,GOLD)
			pivot.y = 1.36
			for i in 8:
				var a := TAU*i/8
				moving.ball(0.22*sin(a),0.16*cos(a),-0.15*cos(a),0.18,0.29,0.24,"ff8069" if i%2 else "ffd4b0",-a)
		"waterer":
			# The left half of the base is the hamster's drinking step.
			box(0,0.08,0,1.88,0.16,0.89,WOOD)
			box(0,0.17,0,1.93,0.08,0.94,EDGE)
			box(-0.45,0.225,0,0.91,0.04,0.78,c)
			box(0.51,1.02,-0.33,0.25,1.66,0.18,WOOD)
			box(0.51,1.48,-0.23,0.78,0.18,0.15,light)
			# Inverted glass reservoir, fill line and graduated markings.
			drum(0.51,1.53,0.04,0.62,0.38,"56cce5")
			drum(0.51,1.88,0.04,0.625,0.028,"bdf7fa")
			ball(0.51,1.89,0.04,0.62,0.31,0.62,"ace7ee")
			drum(0.51,2.02,0.04,0.48,0.054,c)
			drum(0.51,2.08,0.04,0.39,0.018,light)
			box(0.35,1.60,0.315,0.043,0.41,0.025,"edffff")
			for i in 4:
				box(0.63,1.35+0.135*i,0.337,0.14 if i%2==0 else 0.09,0.025,0.02,"206982")
			drum(0.51,1.16,0.04,0.69,0.079,c)
			drum(0.51,1.245,0.04,0.69,0.025,light)
			drum(0.51,1.03,0.04,0.38,0.06,METAL)
			box(0.25,1.06,0.14,0.62,0.098,0.1,"adc3c8",0.26)
			box(0.25,1.09,0.195,0.57,0.022,0.016,"eafcff",0.26)
			ball(SPOUT.x,SPOUT.y,SPOUT.z,0.13,0.13,0.13,METAL)
			ball(SPOUT.x-0.024,SPOUT.y+0.016,SPOUT.z+0.049,0.047,0.045,0.04,"eafcff")
		"dish":
			drum(0,0.13,0,0.83,0.26,c)
			drum(0,0.25,0,0.94,0.12,light)
			drum(0,0.32,0,0.77,0.03,DARK)
			for i in 12:
				ball(cos(i*2.4)*i*0.026,0.37,sin(i*2.4)*i*0.026,0.17,0.15,0.23,GOLD if i%2 else CREAM,i)
		"rug":
			box(0,0.018,0,2.76,0.036,1.94,c)
			box(0,0.038,0,2.57,0.012,1.76,CREAM)
			box(0,0.046,0,2.48,0.01,1.67,light)
			for i in range(-2,3):
				_part("box",Vector3(i*0.48,0.055,0),Vector3(0.32,0.01,0.32),c,Vector3(0,PI/4,0))
			for side in [-1,1]:
				for j in 15:
					box(1.419*side,0.024,-0.89+j*0.127,0.13,0.03,0.058,CREAM)
		"fence":
			for h in [0.31,0.71]:
				box(0,h,-0.07,2,0.15,0.14,WOOD)
			for i in 5:
				box(-0.8+i*0.4,0.49,0.06,0.27,0.98,0.15,c)
				box(-0.8+i*0.4,0.98,0.06,0.19,0.19,0.15,light,PI/4)
				drum(-0.8+i*0.4,0.71,0.153,0.07,0.04,GOLD,true)
	var model := finish(kind)
	if not moving._parts.is_empty():
		var part := moving.finish("Moving")
		part.position = pivot
		part.visible = kind != "plant"
		model.add_child(part)
	if kind == "lamp":
		var glow := OmniLight3D.new()
		glow.name = "Glow"
		glow.position.y = 1.18
		glow.light_color = Color("ffbf65")
		glow.omni_range = 4.0
		glow.light_energy = 0.0
		glow.visible = false
		model.add_child(glow)
	return model

static func apply_switch(model: Node3D, kind: String, amount: float) -> void:
	match kind:
		"lamp":
			var glow := model.get_node("Glow") as OmniLight3D
			glow.visible = amount > 0
			glow.light_energy = 5.0*amount
			var mesh := model.get_node("Moving").get_child(0) as MultiMeshInstance3D
			var material := mesh.multimesh.mesh.material as StandardMaterial3D
			material.emission_enabled = glow.visible
			material.emission = Color("ffbc48")
			material.emission_energy_multiplier = 2.5*amount
		"plant":
			var flower := model.get_node("Moving") as Node3D
			flower.visible = amount > 0
			flower.scale = Vector3.ONE*maxf(amount,0.01)
		"fence":
			model.scale.y = lerpf(1.0,0.06,amount)

func ballpoint() -> Node3D:
	# Model units here are map pixels, along the X axis.
	for section in [[-12,97,10,"4879bf"],[43,15,11,"1d3f74"],[-65,11,9,"a8c7db"],[-74,8,5,METAL],[55,9,7,"ccdeed"]]:
		_part("drum",Vector3(section[0],6,0),Vector3(section[2],section[1],section[2]),section[3],Vector3(0,0,PI/2))
	box(28,12,1,40,2,3,"dbe7f1")
	box(45,10,1,4,5,3,"dbe7f1")
	box(-17,9,3.5,67,1,1,"a8d8f3")
	for i in 6:
		box(-53+i*3,6,0,1,10.5,10.5,"223e6a")
	return finish("Ballpoint")

func wreckage(layout: CageLayout) -> Node3D:
	var rng := RandomNumberGenerator.new()
	rng.seed = 947
	for pile: Rect2i in layout.debris():
		var center := Rect2(pile).get_center()
		var x := center.x
		var z := center.y
		for i in 55:
			var p := Vector3(x+rng.randf_range(-1.6,1.6),rng.randf_range(0.04,0.19),z+rng.randf_range(-1.22,1.22))
			_part("box",p,Vector3(rng.randf_range(0.12,0.66),0.08,0.16),[CREAM,WOOD,EDGE][i%3],Vector3(0,rng.randf_range(-PI,PI),rng.randf_range(-0.42,0.42)))
		match CageLayout.WRECKS.find(pile):
			0: # Buckled running wheel with missing tread and a detached axle.
				for i in range(3,22):
					var a := TAU*i/24
					var p := Vector3(x+cos(a)*1.24,0.53+sin(a)*0.32,z+sin(a))
					_part("box",p,Vector3(0.22,0.42,0.34),"d45332" if i%3 else GOLD,Vector3(0,-a,0.21))
					if i%4 == 0:
						_part("box",p.lerp(Vector3(x,0.53,z),0.5),Vector3(1.22,0.09,0.1),METAL,Vector3(0,-a,0.22*sin(a)))
				drum(x,0.59,z,0.46,0.5,GOLD)
				box(x+0.9,0.31,z+0.84,1.47,0.17,0.19,METAL,-0.23)
			1: # Crumpled grille pinning the cracked feeder to the floor.
				for i in 12:
					box(x-1.9+i*0.32,0.33,z-0.27,0.06,0.065,1.82,METAL)
				for offset in [-1.1,0.46]:
					box(x,0.34,z+offset,4.1,0.085,0.09,METAL)
				_part("drum",Vector3(x,0.83,z),Vector3(0.78,2.2,0.78),"84cdda",Vector3(0,0,1.46))
				_part("drum",Vector3(x-1.12,0.95,z),Vector3(0.9,0.28,0.9),"c95038",Vector3(0,0,1.46))
				box(x+1.54,0.31,z+0.84,0.89,0.17,0.14,"b9dce5",0.42)
				box(x-0.22,0.83,z+0.39,0.065,0.54,0.045,METAL,0.58)
			2: # Two collapsed halves of the hideout roof.
				for i in 4:
					box(x-1.04+i*0.52,0.55,z-0.58,0.46,1.08,0.19,WOOD,0.22)
				box(x-0.82,0.69,z,1.73,0.18,1.86,"bb4934",0.58)
				box(x+0.8,0.38,z+0.14,1.71,0.21,1.82,"ce5b3d",-0.24)
				box(x+0.68,0.42,z+1.06,1.88,0.17,0.19,EDGE,-0.24)
	return finish("Wreckage")

func interior(size := CageLayout.SIZE, repaired := 0) -> Node3D:
	var w := float(size.x)
	var d := float(size.y)
	var rng := RandomNumberGenerator.new()
	rng.seed = 317
	box(w/2,-0.4,d/2,w+0.5,0.67,d+0.5,"572c24")
	box(w/2,-0.15,d/2,w+0.43,0.2,d+0.43,EDGE)
	for z in size.y*2:
		for x in range(-1,size.x/4):
			var left := maxf(0,x*4+(z%3)*1.35)
			var right := minf(w,(x+1)*4+(z%3)*1.35)
			if right <= left: continue
			var tone: String = ["d79959","e0a260","d69253","e8ae6d","d99a57"][rng.randi_range(0,4)]
			box((left+right)/2,-0.06,z*0.5+0.25,right-left-0.013,0.12,0.486,tone)
			if right-left>1:
				for i in 3:
					box(rng.randf_range(left+0.45,right-0.45),0.002,z*0.5+rng.randf_range(0.05,0.45),rng.randf_range(0.3,0.87),0.005,0.012,"c38246")
	var floor_model := finish("Floor")
	_parts = {}
	for span in [Vector2(-0.2,6.82),Vector2(9.18,w+0.2)]:
		var middle: float = (span.x+span.y)/2
		var length: float = span.y-span.x
		box(middle,1.75,-0.46,length,3.65,0.19,"3a6662")
		for y in [0.18,0.89]:
			box(middle,y,-0.16,length,0.2,0.38,"255857")
			box(middle,y+0.09,-0.13,length,0.05,0.43,"69b7a1")
	box(w/2,3.53,-0.16,w+0.52,0.2,0.38,"255857")
	for i in range(size.x*5/2+1):
		var x := i*0.40
		if absf(x-8) < 1.18:
			box(x,3.0,-0.26,0.052,1.08,0.075,"b0c5a7")
			continue
		box(x,1.8,-0.26,0.052,3.6,0.075,"b0c5a7")
		if i%5==0: box(x,1.86,-0.16,0.15,3.72,0.18,"21625b")
	if repaired < 2:
		_breach(8,0,-0.17)
	else:
		for x in [6.82,9.18]:
			box(x,1.24,-0.17,0.11,2.48,0.12,METAL)
		box(8,2.48,-0.17,2.48,0.11,0.12,METAL)
	for x in [-0.12,w+0.12]:
		box(x,0.24,d/2,0.26,0.68,d+0.25,"226364")
		box(x,0.61,d/2,0.31,0.1,d+0.27,"6dc3ac")
		for z in size.y+1:
			box(x,0.85,z,0.11,0.67,0.11,METAL)
		box(x,1.13,d/2,0.12,0.14,d+0.22,"387b72")
	box(w/2,-0.2,d+0.19,w+0.66,0.63,0.32,"226364")
	box(w/2,0.11,d+0.19,w+0.7,0.09,0.35,"83d2ac")
	floor_model.add_child(finish("Walls"))
	return floor_model
