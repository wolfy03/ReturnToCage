extends Node3D
## Crossing coordinates are in terrain pixels. The shared world clock lets
## late arrivals see the same light and queue, without networking each car.
const Flow := preload("res://world/adventure/crossing_flow.gd")
const BLUE := "28bfff"
const RED := "ff3842"
const WARNING_SECONDS := 5.0
# Seven-segment masks, clockwise from the top, then the middle bar.
const DIGITS := [0x3f, 0x06, 0x5b, 0x4f, 0x66, 0x6d, 0x7d, 0x07, 0x7f, 0x6f]
const PAINT := ["db5541", "ffbf41", "4d9895", "3775b8", "ede2cc", "95394d"]
var cars: Array[Node3D] = []
var walk := Node3D.new()
var wait := Node3D.new()
var remaining_seconds := -1
var _timer_blue := false
var _digits: Array[Node3D] = []
var _materials := {}
var _glass := ShaderMaterial.new()

func build(width: float) -> void:
	_glass.shader = preload("res://presentation/diorama/car_glass.gdshader")
	add_child(walk)
	add_child(wait)
	for x: float in [190.0, width - 190.0]:
		_signal(x)
	for lane in 2:
		for j in Flow.COUNT:
			var car := _car(PAINT[lane * Flow.COUNT + j])
			car.position.x = Flow.lane_x(width, lane)
			car.scale = Vector3.ONE * Flow.CAR_SCALE
			car.rotation.y = PI * lane
			add_child(car)
			cars.append(car)
	_process(0.0)

func _process(_delta: float) -> void:
	show_phase(Flow.phase())

func show_phase(seconds: float) -> void:
	var crossing_open := seconds < Flow.WALK
	var remaining := (Flow.WALK if crossing_open else Flow.PERIOD) - seconds
	# Only the walking pictogram blinks. Neither the timer nor the red
	# light should flicker or trigger an early change in traffic.
	var warning_elapsed := WARNING_SECONDS - remaining
	walk.visible = crossing_open and (warning_elapsed < 0.0 or fposmod(warning_elapsed, 1.0) >= 0.5)
	wait.visible = not crossing_open
	_countdown(ceili(remaining), crossing_open)
	var distance := Flow.distance_at(seconds)
	for i in cars.size():
		cars[i].position.z = Flow.car_z(i, distance)
		cars[i].visible = absf(cars[i].position.z) < 5150.0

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

func _timer_panel(x: float) -> void:
	_box(self, Vector3(x, 228, -338), Vector3(238, 148, 92), "313f4c")
	_box(self, Vector3(x, 228, -286), Vector3(210, 134, 18), "101922")
	for offset in [-44, 44]:
		var digit := Node3D.new()
		add_child(digit)
		_digits.append(digit)
		digit.position = Vector3(x + offset, 228, -273)
		for pos: Vector2 in [Vector2(0,52), Vector2(29,26), Vector2(29,-26),
				Vector2(0,-52), Vector2(-29,-26), Vector2(-29,26), Vector2.ZERO]:
			var size := Vector3(48, 10, 3) if pos.x == 0 else Vector3(10, 42, 3)
			_box(digit, Vector3(pos.x, pos.y, 0), size, BLUE, true)

func _countdown(value: int, crossing_open: bool) -> void:
	if value == remaining_seconds and crossing_open == _timer_blue:
		return
	_timer_blue = crossing_open
	remaining_seconds = value
	var light := _material(BLUE if crossing_open else RED, true)
	for i in _digits.size():
		var number := floori(value / 10.0) if i % 2 == 0 else value % 10
		for bar in 7:
			var segment := _digits[i].get_child(bar) as MeshInstance3D
			segment.visible = (DIGITS[number] & (1 << bar)) != 0
			segment.material_override = light

func _signal(x: float) -> void:
	_timer_panel(x)
	# Both pictograms remain legible behind the glass. Only one is lit.
	for moving: bool in [true, false]:
		var face := Node3D.new()
		add_child(face)
		face.position = Vector3(x, 413 if moving else 643, -274)
		face.scale = Vector3.ONE * 1.55
		_symbol(face, moving, "1d354b" if moving else "49262d")
		var light := Node3D.new()
		if moving:
			walk.add_child(light)
		else:
			wait.add_child(light)
		light.transform = face.transform
		light.position.z += 5
		_symbol(light, moving, BLUE if moving else RED)

func _symbol(root: Node3D, moving: bool, color: String) -> void:
	_box(root, Vector3(6 if moving else 0, 38, 0), Vector3(17,17,2), color, true)
	_box(root, Vector3(0,10,0), Vector3(16,34,2), color, true).rotation.z = -0.25 if moving else 0.0
	for side in [-1,1]:
		var leg := 13 if moving else 8
		_box(root, Vector3(side*leg,-23,0), Vector3(11,42,2), color, true).rotation.z = side*0.62 if moving else 0.0
		_box(root, Vector3(side*17,10,0), Vector3(9,32,2), color, true).rotation.z = side*0.96 if moving else side*0.13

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
