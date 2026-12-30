class_name ParkLayout
extends MapLayout
## Park-specific terrain, population, quests and presentation.

const PATH: Array[Vector2] = [Vector2(12, 130), Vector2(14, 92), Vector2(20, 62), Vector2(8, 36), Vector2(-16, 22),
	Vector2(-24, -4), Vector2(-14, -34), Vector2(-20, -64), Vector2(-28, -92), Vector2(-30, -130)]
const PATH_EAST: Array[Vector2] = [Vector2(8, 36), Vector2(34, 26), Vector2(66, 22), Vector2(92, 26), Vector2(130, 28)]

## goal kinds: deliver (items are handed over), tool, pieces, reach, glide,
## acorns, defeat.
## Goals are combined; after names the quests that must be done first.
const QUESTS := {
	&"wood": {"npc": &"hazel", "goal": {"deliver": {GameRules.WOOD: 6}}, "reward": {GameRules.STONE: 4, GameRules.MOSS: 3}},
	&"axe": {"npc": &"hazel", "after": [&"wood"], "goal": {"tool": &"axe"}, "reward": {GameRules.WOOD: 10}},
	&"shelter": {"npc": &"hazel", "after": [&"axe"], "goal": {"pieces": {&"floor": 1, &"wall": 2, &"roof": 1}}, "reward": {GameRules.MOSS: 8}},
	&"berries": {"npc": &"barley", "goal": {"deliver": {GameRules.BERRY: 9}}, "reward": {GameRules.WOOD: 8, GameRules.STONE: 4}},
	&"summit": {"npc": &"chestnut", "goal": {"reach": &"summit"}, "reward": {GameRules.WOOD: 4, GameRules.MOSS: 5}},
	&"flight": {"npc": &"chestnut", "after": [&"summit"], "goal": {"tool": &"glider", "glide": 50}, "reward": {GameRules.BERRY: 6, GameRules.SCRAP: 1}},
	&"scrap": {"npc": &"pinecone", "goal": {"deliver": {GameRules.SCRAP: 3}}, "reward": {GameRules.MOSS: 10, GameRules.STONE: 6}},
	&"pests": {"npc": &"barley", "after": [&"berries"], "goal": {"defeat": {&"caterpillar": 2, &"sewer_beetle": 2}}, "reward": {GameRules.SCRAP: 2, GameRules.MOSS: 4}},
	&"webs": {"npc": &"pinecone", "after": [&"scrap"], "goal": {"defeat": {&"cave_spider": 2}}, "reward": {GameRules.STONE: 8, GameRules.SCRAP: 2}},
	&"raiders": {"npc": &"chestnut", "after": [&"flight"], "goal": {"defeat": {&"sewer_rat": 3, &"pigeon_diver": 1}}, "reward": {GameRules.WOOD: 10, GameRules.BERRY: 6}},
	&"home": {"npc": &"hazel", "after": [&"shelter", &"flight"], "goal": {"pieces": {&"bed": 1, &"lantern": 1}, "acorns": 9}, "reward": {GameRules.BERRY: 12}},
}
const NPCS := {
	&"hazel": {"model": "squirrel", "at": Vector2(9, 10)},
	&"chestnut": {"model": "chipmunk", "at": Vector2(-37, 31)},
	&"barley": {"model": "mouse", "at": Vector2(25, -20)},
	&"pinecone": {"model": "hedgehog", "at": Vector2(-47, -44)},
}

var _noise := FastNoiseLite.new()
var _fine := FastNoiseLite.new()

func _init() -> void:
	map_id = &"park"
	legacy_save = "user://park3d_save.json"
	spawn = Vector2(23, 51)
	half_extent = 130
	play_limit = 92.0
	water_level = -1.35
	pond_center = Vector2(46, -34)
	water_size = Vector2(72, 72)
	paths = [PackedVector2Array(PATH), PackedVector2Array(PATH_EAST)]
	npcs = NPCS
	quest_defs = QUESTS
	landmarks = {&"summit": {"center": Vector2.ZERO, "radius": 16.0, "min_height": 26.0}}
	title_image = preload("res://assets/game/title.webp")
	subtitle_key = "MAP_PARK_SUBTITLE"
	soundtrack = [["res://assets/game/audio/acorn_road.ogg", &"Music", -9.0],
			["res://assets/game/audio/breeze.ogg", &"Ambience", -12.0]]
	_noise.seed = 41
	_noise.frequency = 0.013
	_fine.seed = 7
	_fine.frequency = 0.07
	build_heights()
	_plan()
	_plan_acorns()
	_plan_edge()

func _shape(p: Vector2) -> float:
	var hill := _noise.get_noise_2dv(p) * 5.5 + _fine.get_noise_2dv(p) * 0.35
	hill = lerpf(0.0, hill, smoothstep(9.0, 26.0, p.length()))
	hill += 2.6 * exp(-p.distance_squared_to(Vector2(-55, -56)) / 420.0)
	hill = lerpf(hill * 0.45, hill, smoothstep(2.0, 13.0, path_distance(p)))
	var rim := p.distance_to(pond_center) + _fine.get_noise_2dv(p * 0.6) * 5.0
	hill = lerpf(-4.2, hill, smoothstep(8.0, 27.0, rim))
	return lerpf(hill, 0.4, smoothstep(play_limit - 12.0, play_limit - 2.0, maxf(absf(p.x), absf(p.y))))

func _clear(p: Vector2, radius: float) -> bool:
	if path_distance(p) < 3.4 + radius * 0.5 or p.distance_to(pond_center) < 24.0 or height(p.x, p.y) < water_level + 0.6:
		return false
	for tree in trees:
		if p.distance_to(Vector2(tree.at.x, tree.at.z)) < radius + tree.radius:
			return false
	for prop in props:
		if p.distance_to(Vector2(prop.at.x, prop.at.z)) < radius + prop.radius:
			return false
	for npc: StringName in npcs:
		if p.distance_to(npcs[npc].at) < radius + 2.0:
			return false
	return true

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
		var birch := p.distance_to(pond_center) < 44.0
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
				if height(p.x, p.y) < water_level + 0.3 or maxf(absf(p.x), absf(p.y)) > 86.0:
					p = _spot(rng, 1.5)
			else:
				p = _spot(rng, 1.5)
			nodes[StringName("%s_%d" % [kind, i])] = {"kind": kind, "at": on_ground(p), "yaw": rng.randf() * TAU}
	# Foes keep to their own corners, away from the start and the neighbours.
	for camp: Array in [[&"caterpillar", Vector2(38, 62), 3], [&"caterpillar", Vector2(-10, 74), 2], [&"sewer_beetle", Vector2(62, 8), 3], [&"sewer_beetle", Vector2(-70, 8), 2],
			[&"frog", Vector2(22, -44), 3], [&"sewer_rat", Vector2(-66, 52), 3], [&"sewer_rat", Vector2(70, 56), 3], [&"cave_spider", Vector2(-66, -62), 4],
			[&"pigeon_diver", Vector2(-14, -76), 2], [&"pigeon_diver", Vector2(-66, 32), 1]]:
		for i: int in camp[2]:
			var at: Vector2 = camp[1]
			for attempt in 60:
				at = camp[1] + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(1.0, 7.0 + attempt * 0.12)
				if height(at.x, at.y) > water_level + 0.5 and maxf(absf(at.x), absf(at.y)) < play_limit - 4.0 and foes.values().all(func(f: Dictionary) -> bool: return Vector2(f.at.x, f.at.z).distance_to(at) > 2.2) \
						and trees.all(func(tree: Dictionary) -> bool: return Vector2(tree.at.x, tree.at.z).distance_to(at) > tree.radius + 1.0) \
						and props.all(func(prop: Dictionary) -> bool: return Vector2(prop.at.x, prop.at.z).distance_to(at) > prop.radius + 0.6):
					break
			foes[StringName("foe_%d" % foes.size())] = {"kind": camp[0], "at": on_ground(at)}

func _spot(rng: RandomNumberGenerator, radius: float) -> Vector2:
	for attempt in 200:
		var p := Vector2(rng.randf_range(-84, 84), rng.randf_range(-84, 84))
		if _clear(p, radius):
			return p
	return Vector2(30, 70)

func _plan_acorns() -> void:
	for index in trees.size():
		var tips: Array = [1, 5, 13, 21, 29] if index == 0 else [1 + 4 * (index % 5)]
		for tip: int in tips:
			if acorn_spots.size() < 21:
				add_acorn({"tree": index, "tip": tip, "lift": 1.55 if index == 0 else 0.75})
	for at: Vector3 in [on_ground(Vector2(-50.28, 30.62), 9.4), on_ground(Vector2(-55, -56), 0.6), on_ground(Vector2(-20, 58), 1.0)]:
		add_acorn({"at": at})

func _plan_edge() -> void:
	for side in 4:
		var turn := Basis(Vector3.UP, side * PI / 2)
		for i in range(-5, 5):
			var at := turn * Vector3(i * 20 + 10, 0, play_limit)
			if path_distance(Vector2(at.x, at.z)) >= 6.0:
				at.y = height(at.x, at.z) - 0.3
				scenery.append({"model": "park_wall", "transform": Transform3D(turn, at)})
		for i in 8:
			var at := turn * Vector3(-98 + i * 27 + (side * 7) % 11, 0, 110 + (i * 13 + side * 5) % 14)
			if path_distance(Vector2(at.x, at.z)) < 7.0:
				continue
			at.y = height(at.x, at.z) - 0.3
			var basis := Basis(Vector3.UP, i * 2.1).scaled(Vector3.ONE * (1.15 + 0.1 * (i % 3)))
			scenery.append({"model": ["oak_a", "oak_b", "oak_a"][(i + side) % 3],
					"crown": true, "transform": Transform3D(basis, at)})
