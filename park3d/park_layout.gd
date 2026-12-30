class_name ParkLayout
extends RefCounted
## Deterministic park plan: ground height, paths, and where everything stands.
## Pure data, so the rules and the tests can use it without a scene.

const HALF := 130          ## ground half extent
const PLAY := 92.0         ## the stone wall
const WATER := -1.35
const POND := Vector2(46, -34)
const PATH: Array[Vector2] = [Vector2(12, 130), Vector2(14, 92), Vector2(20, 62), Vector2(8, 36), Vector2(-16, 22),
	Vector2(-24, -4), Vector2(-14, -34), Vector2(-20, -64), Vector2(-28, -92), Vector2(-30, -130)]
const PATH_EAST: Array[Vector2] = [Vector2(8, 36), Vector2(34, 26), Vector2(66, 22), Vector2(92, 26), Vector2(130, 28)]

var trees: Array[Dictionary] = []
var props: Array[Dictionary] = []
var nodes: Dictionary[StringName, Dictionary] = {}
var acorn_ids: Array[StringName] = []
var foes: Dictionary[StringName, Dictionary] = {}
var _noise := FastNoiseLite.new()
var _fine := FastNoiseLite.new()
var _heights := PackedFloat32Array()

func _init() -> void:
	_noise.seed = 41
	_noise.frequency = 0.013
	_fine.seed = 7
	_fine.frequency = 0.07
	_heights.resize((HALF * 2 + 1) ** 2)
	var index := 0
	for z in range(-HALF, HALF + 1):
		for x in range(-HALF, HALF + 1):
			_heights[index] = _shape(Vector2(x, z))
			index += 1
	_plan()

func heights() -> PackedFloat32Array:
	return _heights

static func path_distance(p: Vector2) -> float:
	var best := INF
	for line: Array[Vector2] in [PATH, PATH_EAST]:
		for i in line.size() - 1:
			best = minf(best, p.distance_to(Geometry2D.get_closest_point_to_segment(p, line[i], line[i + 1])))
	return best

func _shape(p: Vector2) -> float:
	var hill := _noise.get_noise_2dv(p) * 5.5 + _fine.get_noise_2dv(p) * 0.35
	hill = lerpf(0.0, hill, smoothstep(9.0, 26.0, p.length()))
	hill += 2.6 * exp(-p.distance_squared_to(Vector2(-55, -56)) / 420.0)
	hill = lerpf(hill * 0.45, hill, smoothstep(2.0, 13.0, path_distance(p)))
	var rim := p.distance_to(POND) + _fine.get_noise_2dv(p * 0.6) * 5.0
	hill = lerpf(-4.2, hill, smoothstep(8.0, 27.0, rim))
	return lerpf(hill, 0.4, smoothstep(PLAY - 12.0, PLAY - 2.0, maxf(absf(p.x), absf(p.y))))

## Height of the ground triangle under a point, as physics sees it.
func height(x: float, z: float) -> float:
	var side := HALF * 2 + 1
	var u := clampf(x + HALF, 0.0, side - 1.001)
	var v := clampf(z + HALF, 0.0, side - 1.001)
	var i := int(v) * side + int(u)
	var a := lerpf(_heights[i], _heights[i + 1], u - int(u))
	var b := lerpf(_heights[i + side], _heights[i + side + 1], u - int(u))
	return lerpf(a, b, v - int(v))

func on_ground(p: Vector2, lift: float = 0.0) -> Vector3:
	return Vector3(p.x, height(p.x, p.y) + lift, p.y)

func _clear(p: Vector2, radius: float) -> bool:
	if path_distance(p) < 3.4 + radius * 0.5 or p.distance_to(POND) < 24.0 or height(p.x, p.y) < WATER + 0.6:
		return false
	for tree in trees:
		if p.distance_to(Vector2(tree.at.x, tree.at.z)) < radius + tree.radius:
			return false
	for prop in props:
		if p.distance_to(Vector2(prop.at.x, prop.at.z)) < radius + prop.radius:
			return false
	for npc: StringName in ParkRules.NPCS:
		if p.distance_to(ParkRules.NPCS[npc].at) < radius + 2.0:
			return false
	return true

func _tree(model: String, p: Vector2, scale: float, yaw: float, radius: float) -> void:
	trees.append({"model": model, "at": on_ground(p, -0.7 * scale), "scale": scale, "yaw": yaw, "radius": radius})

func _prop(model: String, p: Vector2, yaw: float, radius: float, scale: float = 1.0, lift: float = 0.0) -> void:
	props.append({"model": model, "at": on_ground(p, lift), "yaw": deg_to_rad(yaw), "radius": radius, "scale": scale})

func _plan() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261230
	_tree("oak_giant", Vector2.ZERO, 1.0, 0.0, 8.0)
	_prop("cage", Vector2(28, 58), 205, 7, 1.0, -0.1)
	_prop("bench", Vector2(-2, 41), 200, 10)
	_prop("bench", Vector2(-32, -20), 78, 10)
	_prop("picnic_table", Vector2(-50, 30), 24, 13)
	_prop("picnic_basket", Vector2(-40, 43), -40, 5)
	_prop("soda_can", Vector2(-35.5, 37), 0, 2)
	_prop("trash_bin", Vector2(-23, 14), 0, 4)
	_prop("football", Vector2(52, 40), 20, 4)
	_prop("log", Vector2(-20, 58), 35, 7)
	_prop("log", Vector2(56, -4), -20, 7)
	_prop("stump", Vector2(16, 14), 0, 3)
	_prop("stump", Vector2(-60, 5), 0, 3, 1.4)
	for p: Vector2 in [Vector2(23.5, 74), Vector2(1, 28), Vector2(-28, 0), Vector2(-9.5, -50), Vector2(50, 28.5)]:
		_prop("lamp_post", p, 0, 2)
	for i in 7:
		var a := i * 0.9 + 0.4
		_prop("rock_%d" % (i % 3), Vector2(-55, -56) + Vector2.from_angle(a) * (6.0 + i * 1.7), i * 67, 4, 1.0 + 0.25 * (i % 4))
	# Wood by region: birches around the pond, oaks elsewhere.
	var tries := 0
	while trees.size() < 27 and tries < 4000:
		tries += 1
		var p := Vector2(rng.randf_range(-82, 82), rng.randf_range(-82, 82))
		if not _clear(p, 9.0):
			continue
		var birch := p.distance_to(POND) < 44.0
		var model: String = "birch" if birch else ["oak_a", "oak_b"][rng.randi() % 2]
		_tree(model, p, rng.randf_range(0.85, 1.2), rng.randf() * TAU, 4.0)
	for i in 26:
		var p := _spot(rng, 3.0)
		if i % 2 == 0:
			_prop("mushroom", p, rng.randf() * 360, 1.5, rng.randf_range(0.7, 1.7), -0.05)
		else:
			_prop("rock_%d" % (i % 3), p, rng.randf() * 360, 3.0, rng.randf_range(0.5, 1.1))
	var plan := {&"twig": 34, &"pebble": 20, &"moss": 22, &"berry": 14, &"scrap": 7}
	for kind: StringName in plan:
		for i: int in plan[kind]:
			var p := Vector2.ZERO
			if i < 3 and kind != &"scrap":
				# A first handful within sight of the start.
				p = Vector2(20 - i * 4.5, 50 - 5.0 * plan.keys().find(kind) - i)
				if path_distance(p) < 1.5:
					p.x += 6.0
			elif kind == &"scrap" and i < 4:
				p = Vector2(-50, -48) + Vector2.from_angle(i * 1.7) * 13.0
			elif kind == &"twig" or kind == &"moss":
				var tree: Dictionary = trees[rng.randi() % trees.size()]
				p = Vector2(tree.at.x, tree.at.z) + Vector2.from_angle(rng.randf() * TAU) * (tree.radius + rng.randf_range(1.0, 5.0))
				if height(p.x, p.y) < WATER + 0.3 or maxf(absf(p.x), absf(p.y)) > 86.0:
					p = _spot(rng, 1.5)
			else:
				p = _spot(rng, 1.5)
			nodes[StringName("%s_%d" % [kind, i])] = {"kind": kind, "at": on_ground(p), "yaw": rng.randf() * TAU}
	for i in 24:
		acorn_ids.append(StringName("acorn_%d" % i))
	# Foes keep to their own corners, away from the start and the neighbours.
	for camp: Array in [[&"caterpillar", Vector2(38, 62), 3], [&"caterpillar", Vector2(-10, 74), 2], [&"sewer_beetle", Vector2(62, 8), 3], [&"sewer_beetle", Vector2(-70, 8), 2],
			[&"frog", Vector2(22, -44), 3], [&"sewer_rat", Vector2(-66, 52), 3], [&"sewer_rat", Vector2(70, 56), 3], [&"cave_spider", Vector2(-66, -62), 4],
			[&"pigeon_diver", Vector2(-14, -76), 2], [&"pigeon_diver", Vector2(-66, 32), 1]]:
		for i: int in camp[2]:
			var at: Vector2 = camp[1]
			for attempt in 60:
				at = camp[1] + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(1.0, 7.0 + attempt * 0.12)
				if height(at.x, at.y) > WATER + 0.5 and maxf(absf(at.x), absf(at.y)) < PLAY - 4.0 and foes.values().all(func(f: Dictionary) -> bool: return Vector2(f.at.x, f.at.z).distance_to(at) > 2.2) \
						and trees.all(func(tree: Dictionary) -> bool: return Vector2(tree.at.x, tree.at.z).distance_to(at) > tree.radius + 1.0) \
						and props.all(func(prop: Dictionary) -> bool: return Vector2(prop.at.x, prop.at.z).distance_to(at) > prop.radius + 0.6):
					break
			foes[StringName("foe_%d" % foes.size())] = {"kind": camp[0], "at": on_ground(at)}

## Two games with the same stamp share every tree, node and foe.
func stamp() -> int:
	return hash([trees, props, nodes, acorn_ids, foes])

func _spot(rng: RandomNumberGenerator, radius: float) -> Vector2:
	for attempt in 200:
		var p := Vector2(rng.randf_range(-84, 84), rng.randf_range(-84, 84))
		if _clear(p, radius):
			return p
	return Vector2(30, 70)

static func start() -> Vector2:
	return Vector2(23, 51)
