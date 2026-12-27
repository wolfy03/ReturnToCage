extends Node3D
## Crossing coordinates are in terrain pixels. The shared world clock lets
## late arrivals see the same light and queue, without networking each car.
const GREEN := 20.0
const PERIOD := 30.0
const SPACING := 3200.0
const COUNT := 3
const BRAKE := 1.6
const PAINT := ["db5541", "ffbf41", "4d9895", "3775b8", "ede2cc", "95394d"]
var cars: Array[Node3D] = []
var walk := Node3D.new()
var wait := Node3D.new()
var _materials := {}
var _glass := ShaderMaterial.new()

func build(width: float) -> void:
	_glass.shader = preload("res://presentation/diorama/car_glass.gdshader")
	add_child(walk)
	add_child(wait)
	for x: float in [190.0, width - 190.0]:
		_signal(x)
	for lane in 2:
		for j in COUNT:
			var car := _car(PAINT[lane * COUNT + j])
			car.position.x = width * (0.3 if lane == 0 else 0.7)
			car.rotation.y = PI * lane
			add_child(car)
			cars.append(car)
	_process(0.0)

func _process(_delta: float) -> void:
	# A game day contains a whole number of cycles.
	show_phase(fposmod(GameSession.time_of_day() * GameSession.DAY_SECONDS, PERIOD))

func show_phase(seconds: float) -> void:
	walk.visible = seconds < GREEN
	wait.visible = not walk.visible
	var t := maxf(0, seconds - GREEN)
	var duration := PERIOD - GREEN
	# Integral of a trapezoidal speed profile, stopping exactly at the line.
	var travel := t - BRAKE * 0.5
	if t < BRAKE:
		travel = t * t / (2 * BRAKE)
	elif t > duration - BRAKE:
		travel = duration - BRAKE - pow(duration - t, 2) / (2 * BRAKE)
	var loop := SPACING * COUNT
	var distance := loop * travel / (duration - BRAKE)
	for i in cars.size():
		var direction := 1 if i < COUNT else -1
		var stop := -1000.0 if direction == 1 else -1140.0
		var z := fposmod(stop + distance - (i % COUNT) * SPACING + loop * 0.5, loop) - loop * 0.5
		cars[i].position.z = z * direction
		cars[i].visible = absf(z) < 2900

func _material(hex: String, lit := false) -> StandardMaterial3D:
	var key := hex + ("+" if lit else "")
	if not _materials.has(key):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(hex)
		mat.roughness = 0.46
		if lit:
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_materials[key] = mat
	return _materials[key]

func _part(root: Node3D, mesh: Mesh, at: Vector3, color: String, lit := false) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.material_override = _material(color, lit)
	part.position = at
	if lit:
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(part)
	return part

func _box(root: Node3D, at: Vector3, size: Vector3, color: String, lit := false) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	return _part(root, mesh, at, color, lit)

func _signal(x: float) -> void:
	for group: Node3D in [walk, wait]:
		var active: bool = group == walk
		var color := "47ff9c" if active else "ff3948"
		_box(group, Vector3(x + (6 if active else 0), 212, -320), Vector3(16,16,4), color, true)
		_box(group, Vector3(x,184,-320), Vector3(16,34,4), color, true).rotation.z = -0.25 if active else 0.0
		for side in [-1,1]:
			var leg := 13 if active else 8
			_box(group, Vector3(x+side*leg,151,-320), Vector3(11,42,4), color, true).rotation.z = side*0.62 if active else 0.0
			_box(group, Vector3(x+side*17,184,-320), Vector3(9,32,4), color, true).rotation.z = side*0.96 if active else side*0.13

# Join chamfered horizontal profiles into a faceted shell. Profiles contain
# half-width, rear Z, front Z and elevation, from bottom to top.
func _shell(root: Node3D, profiles: Array[Vector4], color: String) -> MeshInstance3D:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_smooth_group(-1)
	var previous: Array[Vector3] = []
	for p in profiles:
		var w := p.x
		var r := p.y
		var f := p.z
		var h := p.w
		var ring: Array[Vector3] = [
			Vector3(-w+42,h,r), Vector3(w-42,h,r), Vector3(w,h,r+52), Vector3(w,h,f-52),
			Vector3(w-42,h,f), Vector3(-w+42,h,f), Vector3(-w,h,f-52), Vector3(-w,h,r+52)]
		if not previous.is_empty():
			for i in 8:
				var j := (i+1)%8
				for vertex in [previous[i],previous[j],ring[j],previous[i],ring[j],ring[i]]:
					surface.add_vertex(vertex)
		previous = ring
	for i in range(1,7):
		surface.add_vertex(previous[0])
		surface.add_vertex(previous[i])
		surface.add_vertex(previous[i+1])
	surface.generate_normals()
	return _part(root, surface.commit(), Vector3.ZERO, color)

func _car(paint: String) -> Node3D:
	var car := Node3D.new()
	_shell(car, [Vector4(234,-514,511,54),Vector4(260,-535,536,110),
		Vector4(258,-523,530,175),Vector4(228,-485,475,212)], paint)
	_shell(car, [Vector4(224,-433,300,213),Vector4(192,-303,99,355)], "254359").material_override = _glass
	_shell(car, [Vector4(198,-317,109,353),Vector4(177,-292,87,370)], paint)
	# Door pillars, wing mirrors and wheel hubs.
	for side in [-1,1]:
		_box(car, Vector3(side*209,283,-81), Vector3(14,148,26), "192631").rotation.z = side*0.22
		_box(car, Vector3(side*249,231,192), Vector3(62,32,52), paint)
		for axle in [-335,335]:
			for hub in [false,true]:
				var tire := CylinderMesh.new()
				tire.radial_segments = 16
				tire.rings = 1
				tire.top_radius = 49 if hub else 88
				tire.bottom_radius = tire.top_radius
				tire.height = 10 if hub else 56
				_part(car, tire, Vector3(side*(271 if hub else 240),88,axle), "a0adb1" if hub else "20242c").rotation.z = PI/2
		_box(car, Vector3(side*152,152,531),Vector3(100,39,12),"fff2c5",true)
		_box(car, Vector3(side*147,152,-533),Vector3(111,36,12),"ea3430",true)
		_box(car, Vector3(side*91,220,294),Vector3(148,8,9),"1e2a33").rotation.z = 0.045
		_box(car, Vector3(side*190,151,539),Vector3(21,36,4),"ffaf47",true)
		_box(car, Vector3(side*151,157,539),Vector3(42,7,4),"ffffff",true)
		_box(car, Vector3(side*164,99,547),Vector3(55,11,5),"a8b3bd")
		_box(car, Vector3(side*167,157,-541),Vector3(47,8,5),"ffae72",true)
	for z in [-536,537]:
		_box(car, Vector3(0,98,z), Vector3(419,29,16),"303845")
		_box(car, Vector3(0,97,z), Vector3(104,32,20),"e9e6cc")
	for z in [-547,548]:
		for i in [-32,-18,0,14,28]:
			_box(car, Vector3(i,97,z), Vector3(8,14,2), "465368")
	for y in [134,148,162]:
		_box(car, Vector3(0,y,535),Vector3(161,9,11),"1d2937")
	return car
