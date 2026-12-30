class_name MapLayout
extends RefCounted
## Immutable after construction. Each session shares one plan across its state,
## physics, rendering and network handshake. Coordinates on the ground use X/Z.

var map_id: StringName
var legacy_save := ""  ## Only a map that predates map IDs may read untagged saves.
var spawn := Vector2.ZERO
var half_extent := 32
var play_limit := 28.0
var build_height := Vector2(-5.0, 80.0)
var water_level := -INF
var pond_center := Vector2.ZERO
var water_size := Vector2.ZERO
var paths: Array[PackedVector2Array] = []
var npcs: Dictionary = {}
var quest_defs: Dictionary = {}
var landmarks: Dictionary = {}
var scenery: Array[Dictionary] = []
var acorn_spots: Array[Dictionary] = []
var soundtrack: Array[Array] = []
var subtitle_key := "GAME_TITLE"
var title_image: Texture2D
var trees: Array[Dictionary] = []
var props: Array[Dictionary] = []
var nodes: Dictionary[StringName, Dictionary] = {}
var acorn_ids: Array[StringName] = []
var foes: Dictionary[StringName, Dictionary] = {}
var _heights := PackedFloat32Array()

func is_valid() -> bool:
	return String(map_id).is_valid_identifier() and half_extent >= play_limit and play_limit > 3.0 \
			and build_height.is_finite() and build_height.x <= build_height.y \
			and _heights.size() == (half_extent * 2 + 1) ** 2 \
			and maxf(absf(spawn.x), absf(spawn.y)) < play_limit - 1.6 \
			and (water_size == Vector2.ZERO and water_level == -INF or
				water_size.x > 0 and water_size.y > 0 and is_finite(water_level))

func text_key(kind: String, id: StringName, suffix: String = "") -> String:
	return "MAP_%s_%s_%s%s" % [String(map_id).to_upper(), kind, String(id).to_upper(), suffix]

func text(kind: String, id: StringName, suffix: String = "") -> String:
	return LocalizationManager.text(text_key(kind, id, suffix))

func save_path() -> String:
	return legacy_save if not legacy_save.is_empty() else "user://map_%s.json" % map_id

func build_heights() -> void:
	_heights.resize((half_extent * 2 + 1) ** 2)
	var index := 0
	for z in range(-half_extent, half_extent + 1):
		for x in range(-half_extent, half_extent + 1):
			_heights[index] = _shape(Vector2(x, z))
			index += 1

func _shape(_point: Vector2) -> float:
	return 0.0

func heights() -> PackedFloat32Array:
	return _heights

## The water mesh occupies this X/Z rectangle. Low ground elsewhere is dry.
func water_at(x: float, z: float) -> float:
	if water_size == Vector2.ZERO or absf(x - pond_center.x) > water_size.x * 0.5 or absf(z - pond_center.y) > water_size.y * 0.5:
		return -INF
	return water_level

func path_distance(p: Vector2) -> float:
	var best := INF
	for line in paths:
		for i in line.size() - 1:
			best = minf(best, p.distance_to(Geometry2D.get_closest_point_to_segment(p, line[i], line[i + 1])))
	return best

## Height of the ground triangle under a point, as physics sees it.
func height(x: float, z: float) -> float:
	var side := half_extent * 2 + 1
	var u := clampf(x + half_extent, 0.0, side - 1.001)
	var v := clampf(z + half_extent, 0.0, side - 1.001)
	var i := int(v) * side + int(u)
	var a := lerpf(_heights[i], _heights[i + 1], u - int(u))
	var b := lerpf(_heights[i + side], _heights[i + side + 1], u - int(u))
	return lerpf(a, b, v - int(v))

func on_ground(p: Vector2, lift: float = 0.0) -> Vector3:
	return Vector3(p.x, height(p.x, p.y) + lift, p.y)

func _tree(model: String, p: Vector2, scale: float, yaw: float, radius: float) -> void:
	trees.append({"model": model, "at": on_ground(p, -0.7 * scale), "scale": scale, "yaw": yaw, "radius": radius})

func _prop(model: String, p: Vector2, yaw: float, radius: float, scale: float = 1.0, lift: float = 0.0) -> void:
	props.append({"model": model, "at": on_ground(p, lift), "yaw": deg_to_rad(yaw), "radius": radius, "scale": scale})

func add_acorn(spot: Dictionary) -> void:
	acorn_ids.append(StringName("acorn_%d" % acorn_ids.size()))
	acorn_spots.append(spot)

func stamp() -> int:
	return hash([map_id, spawn, half_extent, play_limit, build_height, water_level, pond_center, water_size, _heights, trees,
			props, nodes, acorn_spots, foes, npcs, quest_defs, landmarks])
