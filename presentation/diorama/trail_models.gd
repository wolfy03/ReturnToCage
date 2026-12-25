extends CageModels
## Diorama measurements in pixels. Reuse the settlement's lacquer and lathed parts.
const Kind := TrailLandmark.Kind
const THATCH := "e79938"
const SAGE := "5d913c"
const BERRY := "bc3542"

func make(kind: Kind) -> Node3D:
	match kind:
		Kind.SIGN:
			_sign()
		Kind.ARCH:
			_arch()
		Kind.COTTAGE, Kind.BAKERY:
			_cottage(kind == Kind.BAKERY)
		Kind.MARKET:
			_market()
		Kind.WELL:
			_well()
		Kind.BOARD:
			_board()
		Kind.MILL:
			return _mill()
		Kind.CART:
			_cart()
	return finish()

# CylinderMesh is two units tall. Keep authored sizes consistent with boxes.
func drum(x: float, y: float, z: float, w: float, h: float, c: String, front := false) -> void:
	super.drum(x, y, z, w, h * 0.5, c, front)

func _sign() -> void:
	box(0, 35, 0, 9, 70, 9, WOOD)
	box(0, 53, 6, 57, 22, 6, DARK)
	box(0, 54, 10, 54, 19, 3, PAINT[0])
	box(10, 54, 13, 20, 3, 2, CREAM)
	for side: int in [-1, 1]:
		box(17, 54 + side * 3, 13, 10, 3, 2, CREAM, -side * 0.72)
	_face(-12, 55, 12, 17)
	ball(0, 73, 0, 15, 15, 15, GOLD)
	for i in 5:
		ball(i * 7 - 14, 5, i % 2 * 5, 12, 10, 11, SAGE)

func _lantern(x: float, y: float, z: float) -> void:
	drum(x, y + 13, z, 2, 14, DARK)
	drum(x, y, z, 12, 16, "ffdb6a")
	for side: int in [-1, 1]:
		drum(x, y + side * 9, z, 15, 4, METAL)
		box(x + side * 6, y, z, 1.5, 16, 2, WOOD)

func garden() -> Node3D:
	# Cabbages and carrots spill out of the raised beds by the front fence.
	for row in 2:
		box(row * 195, 4, 0, 170, 8, 44, DARK)
		for side: int in [-1, 1]:
			box(row * 195, 5, side * 22, 174, 10, 4, EDGE)
			box(row * 195 + side * 85, 5, 0, 4, 10, 44, WOOD)
		for i in range(-3, 4):
			for z in [-10, 10]:
				var x := row * 195 + i * 23
				if row == 0:
					ball(x, 11, z, 14, 16, 14, "fe7321")
					for j in [-1, 0, 1]:
						ball(x + j * 4, 23, z, 5, 14, 6, SAGE, -j * 0.47)
				else:
					ball(x, 14, z, 18, 15, 18, "a5c64a")
					for j in [-1, 1]:
						ball(x + j * 7, 13, z + 3, 8, 14, 14, SAGE, -j * 0.65)
	return finish("KitchenGarden")

func wheat() -> Node3D:
	for i in 85:
		var x := i * 4
		var h := 20 + 5 * sin(i * 3.7) + 4 * sin(i * 0.18)
		var z := 19 * sin(i * 2.55)
		var bend := sin(i * 0.42) * 0.32
		box(x, h / 2, z, 1.6, h, 1.6, THATCH)
		ball(x, h + 4, z, 6, 17, 6, GOLD if i % 3 else "ffda78", bend)
		ball(x - 3, h * 0.6, z, 4, 15, 4, "b3ab39", 0.6)
	return finish("Wheat")

func _arch() -> void:
	for side: int in [-1, 1]:
		drum(side * 76, 58, 0, 15, 116, WOOD)
		drum(side * 76, 9, 0, 24, 18, DARK)
		box(side * 61, 82, 0, 9, 52, 9, EDGE, side * 0.73)
		_lantern(side * 94, 79, 0)
		_flowers(side * 64, 15)
	box(0, 104, 0, 208, 12, 15, DARK)
	box(0, 113, 0, 216, 8, 22, PAINT[0])
	for i in range(-4, 5):
		var h := 68 + i * i * 2
		box(i * 16, h + 10, 9, 18, 2, 2, WOOD, i * 0.24)
		box(i * 16, h + 4, 10, 11, 12, 2, PAINT[(i + 4) % 5])
		box(i * 16, h - 2, 10, 8, 8, 2, PAINT[(i + 4) % 5], PI / 4)
	drum(0, 114, 13, 53, 7, DARK, true)
	drum(0, 114, 17, 47, 4, PAINT[0], true)
	_face(0, 115, 20, 35)

func _flowers(x: float, z: float) -> void:
	drum(x, 7, z, 24, 14, "ac5028")
	drum(x, 14, z, 28, 4, EDGE)
	for i in range(-2, 3):
		var y := 24 + 4 * cos(i * 3.0)
		ball(x + i * 5, 18, z, 9, y - 10, 9, SAGE, -i * 0.4)
		ball(x + i * 6, y, z + 3, 8, 8, 7, CREAM if i % 2 else BERRY)
		ball(x + i * 6, y + 1, z + 6, 4, 4, 4, GOLD)

func _round_window(x: float, y: float, z: float) -> void:
	drum(x, y, z, 32, 8, DARK, true)
	drum(x, y, z + 5, 25, 3, "ffd566", true)
	box(x, y, z + 8, 3, 26, 3, WOOD)
	box(x, y, z + 8, 26, 3, 3, WOOD)

func _door(z: float, paint: String) -> void:
	for layer in 2:
		var width := 50 - 10 * layer
		var tint := DARK if layer == 0 else paint
		box(0, 17, z + layer * 4, width, 34, 8, tint)
		drum(0, 34, z + layer * 4, width, 8, tint, true)
	for x in range(-14, 16, 7):
		box(x, 18, z + 8, 1, 34, 1, DARK)
	drum(0, 37, z + 9, 14, 2, DARK, true)
	drum(0, 37, z + 11, 10, 2, GOLD, true)
	ball(13, 20, z + 11, 6, 6, 6, GOLD)
	box(0, 2, z + 12, 58, 4, 19, EDGE)

func _cottage(bakery: bool) -> void:
	var paint: String = PAINT[1 if bakery else 0]
	box(0, 41, 0, 142, 82, 102, "f5cf87")
	box(0, 7, 0, 152, 14, 112, WOOD)
	for side: int in [-1, 1]:
		box(side * 69, 43, 52, 9, 84, 9, WOOD)
		_round_window(side * 47, 44, 54)
		box(side * 47, 26, 60, 36, 5, 13, EDGE)
		_flowers(side * 57, 73)
	_door(56, paint)
	# Overlapping rings of scalloped shingles form an acorn cap.
	ball(0, 95, 0, 181, 73, 154, "ae4022" if bakery else "c57a27")
	for row in 5:
		var radius := 85 - row * 12
		var count := 24 - row * 3
		for i in count:
			var a := TAU * (i + 0.5 * (row % 2)) / count
			var color: String = [THATCH, "f1bb53", "cd712a"][(i + row) % 3]
			if bakery:
				color = ["a7352a", "d84b2f", "e56636"][(i + row) % 3]
			ball(radius * cos(a), 83 + row * 13, radius * sin(a) * 0.89, 42, 31, 40, color)
	ball(0, 142, 0, 69, 28, 64, WOOD)
	box(4, 160, 0, 13, 36, 13, DARK, -0.32)
	ball(-15, 164, 0, 48, 13, 23, SAGE, -0.4)
	if bakery:
		box(-57, 127, -24, 24, 70, 22, WOOD)
		box(-57, 162, -24, 31, 9, 28, DARK)
		for i in 3:
			ball(88, 9 + i * 13, 43, 33, 17, 31, "d8ae6e", i * 0.08)

func _market() -> void:
	for side: int in [-1, 1]:
		box(side * 62, 40, 0, 8, 80, 9, WOOD)
		_lantern(side * 69, 61, 26)
	box(0, 14, 18, 130, 28, 40, WOOD)
	for i in range(-5, 6):
		var color := BERRY if i % 2 else CREAM
		box(i * 14, 86, 0, 14, 7, 86, color)
		box(i * 14, 79, 41, 14, 14, 5, color)
		drum(i * 14, 73, 41, 14, 5, color, true)
		box(i * 11, 14, 40, 10, 24, 3, EDGE)
	for i in range(-1, 2):
		box(i * 40, 30, 18, 38, 7, 36, DARK)
		for j in 9:
			var x := i * 40 + (j % 3 - 1) * 11
			var z := 9 + floori(j / 3.0) * 10
			ball(x, 38, z, 11, 12, 11, [BERRY, GOLD, "86b044"][i + 1])
			ball(x + 2, 44, z, 7, 3, 4, SAGE, 0.5)
	_face(0, 16, 43, 23)

func _board() -> void:
	for side: int in [-1, 1]:
		box(side * 38, 40, 0, 8, 80, 10, DARK)
	box(0, 53, 0, 98, 58, 11, WOOD)
	box(0, 53, 6, 88, 48, 3, "70371d")
	box(0, 84, 0, 113, 8, 31, PAINT[0])
	for i in range(-1, 2):
		var x := i * 26
		var y := 52 + 5 * (i % 2)
		box(x, y, 9, 22, 29, 2, CREAM, i * 0.14)
		for j in 3:
			box(x, y - 8 + 4 * j, 11, 14 - j * 2, 1.6, 1, WOOD, i * 0.14)
		ball(x, y + 11, 11, 5, 5, 4, BERRY)
	_lantern(-53, 61, 13)
	_flowers(-40, 18)

func _well() -> void:
	drum(0, 13, 0, 66, 26, "948574")
	drum(0, 26, 0, 73, 6, "c4b59b")
	drum(0, 30, 0, 54, 1, "216e77")
	for i in 12:
		var a := TAU * i / 12
		ball(31 * cos(a), 25, 31 * sin(a), 18, 13, 18, "a29988" if i % 2 else "c4b59b")
	for side: int in [-1, 1]:
		box(side * 32, 46, 0, 6, 66, 8, WOOD)
		box(side * 20, 83, 0, 49, 7, 64, "538f75", -side * 0.45)
	box(0, 61, 0, 83, 6, 6, DARK)
	drum(0, 50, 0, 2, 20, CREAM)
	drum(0, 38, 0, 16, 12, EDGE)

func _mill() -> Node3D:
	drum(0, 70, 0, 122, 140, "ecc68a")
	for h in [8, 78, 136]:
		drum(0, h, 0, 127, 11, WOOD)
	ball(0, 139, 0, 157, 94, 151, PAINT[0])
	drum(0, 138, 0, 164, 9, DARK)
	ball(0, 187, 0, 21, 24, 21, GOLD)
	_door(62, PAINT[1])
	_round_window(0, 101, 60)
	var mill := finish()
	var sails := CageModels.new()
	for i in 4:
		var a := i * PI / 2
		sails.box(-sin(a) * 48, cos(a) * 48, 0, 5, 96, 5, DARK, a)
		for j in 7:
			var p := Vector2(9, 33 + j * 10).rotated(a)
			sails.box(p.x, p.y, 1, 17, 9, 2, CREAM if j < 6 else PAINT[1], a)
	sails.drum(0, 0, 0, 22, 15, WOOD, true)
	sails.ball(0, 0, 9, 13, 13, 9, GOLD)
	var rotor := sails.finish("Sails")
	rotor.position = Vector3(0, 144, 88)
	mill.add_child(rotor)
	rotor.ready.connect(func() -> void:
		rotor.create_tween().set_loops().tween_property(rotor, "rotation:z", -TAU, 16.0).as_relative()
	, CONNECT_ONE_SHOT)
	return mill

func _cart() -> void:
	for i in range(-3, 4):
		ball(i * 16, 47, 0, 26, 87, 73, CREAM if i % 2 else THATCH)
	for j in 3:
		box(0, 23 + j * 9, 0, 123, 8, 78, WOOD if j % 2 else EDGE)
	for side: int in [-1, 1]:
		_wheel(side * 42, 20, 43, 20, DARK)
	box(77, 15, 0, 48, 6, 7, WOOD, -0.18)
	_lantern(-62, 53, 34)
	_face(0, 54, 40, 28)
