class_name CageLayout
extends RefCounted
## Personal furniture blueprint. X/Z and the model origin use grid units.
const SIZE := Vector2i(16, 10)
# Independent gains. Equal ranks reproduce the exact version 3 footprints.
const CLEAN_GAIN := [Vector2i.ZERO, Vector2i(4,0), Vector2i(4,2), Vector2i(8,2)]
const REPAIR_GAIN := [Vector2i.ZERO, Vector2i(4,0), Vector2i(4,3), Vector2i(8,3)]
const REPAIRS := ["repair_tray", "repair_wire", "repair_roof"]
const WRECKS := [Rect2i(12,0,4,3), Rect2i(6,7,5,3), Rect2i(0,0,4,3)]
const ORDERS := ["clear_wheel", "pen", "clear_house"]
var cleared := 0
var repaired := 0
var has_pen := false
var damaged := false
var size: Vector2i:
	get: return dimensions(cleared, repaired)

static func dimensions(clean: int, repair: int) -> Vector2i:
	return SIZE + CLEAN_GAIN[clean] + REPAIR_GAIN[repair]

func repair() -> bool:
	if not writable or repaired >= REPAIRS.size():
		return false
	repaired += 1
	if save():
		_history.clear()
		return true
	repaired -= 1
	return false

static func profile_path() -> String:
	var id := NetworkManager.local_profile_player_id()
	if id.is_empty():
		return ""
	if GameSession.progression.unlocked_flags.has(&"crash_landing"):
		return "user://cage_%s_%s.json" % [id, GameSession.session_id.sha256_text()]
	return "user://cage_%s.json" % id

func debris() -> Array:
	return WRECKS.slice(cleared) if damaged else []

func collect_pen() -> bool:
	if not writable or cleared != 1 or has_pen:
		return false
	has_pen = true
	if save():
		return true
	has_pen = false
	return false

func expand() -> bool:
	if not writable or cleared >= ORDERS.size() or (cleared == 1 and not has_pen):
		return false
	var previous := has_pen
	has_pen = false
	cleared += 1
	if save():
		_history.clear()
		return true
	cleared -= 1
	has_pen = previous
	return false

const DOOR := Rect2i(7, 0, 2, 2)
const RADIUS := 0.31
const COLORS := 5
const SWITCHES := ["lamp", "plant", "fence"]
const ITEMS := {
	"bed": [3, 2, 1.3, "UI_CAGE_BED"],
	"wheel": [2, 1, 2.1, "UI_CAGE_WHEEL"],
	"house": [2, 2, 1.85, "UI_CAGE_HIDE"],
	"sofa": [3, 1, 1.1, "UI_CAGE_SOFA"],
	"table": [2, 1, 0.8, "UI_CAGE_TABLE"],
	"stool": [1, 1, 0.7, "UI_CAGE_STOOL"],
	"shelf": [2, 1, 1.9, "UI_CAGE_SHELF"],
	"lamp": [1, 1, 1.6, "UI_CAGE_LAMP"],
	"plant": [1, 1, 1.3, "UI_CAGE_PLANT"],
	"dish": [1, 1, 0.4, "UI_CAGE_DISH"],
	"rug": [3, 2, 0.05, "UI_CAGE_RUG"],
	"fence": [2, 1, 1.0, "UI_CAGE_FENCE"],
	"waterer": [2, 1, 2.12, "UI_CAGE_WATERER"],
}
var items: Array[Dictionary] = []
# Ownership includes placed furniture. Only positions participate in undo.
var _owned := {}
var _history: Array = []
var _path := ""
var writable := false

static func piece(kind: String, x: int, z: int, turn := 0, color := 0) -> Dictionary:
	return {"kind": kind, "x": x, "z": z, "turn": turn, "color": color}

static func bounds(item: Dictionary) -> Rect2i:
	var spec: Array = ITEMS[item.kind]
	var size := Vector2i(spec[0], spec[1])
	if item.turn % 2:
		size = Vector2i(size.y, size.x)
	return Rect2i(Vector2i(item.x, item.z), size)

func grant(kind: String) -> void:
	if ITEMS.has(kind):
		_owned[kind] = _owned.get(kind, 0) + 1

func available(kind: String) -> int:
	var count: int = _owned.get(kind, 0)
	for item in items:
		if item.kind == kind:
			count -= 1
	return count

func can_walk(point: Vector2) -> bool:
	if not Rect2(Vector2.ZERO, size).grow(-RADIUS).has_point(point):
		return false
	for pile: Rect2i in debris():
		if Rect2(pile).grow(RADIUS).has_point(point):
			return false
	for item in items:
		if item.kind == "fence" and item.get("active", false):
			continue
		if item.kind != "rug" and Rect2(bounds(item)).grow(RADIUS).has_point(point):
			return false
	return true

## Keep closed footprints reserved in the construction path test so that
## lowering a fence never makes it possible to build a trap around it.
func switch(index: int, actor: Vector2) -> bool:
	if index < 0 or index >= items.size() or items[index].kind not in SWITCHES:
		return false
	var item := items[index].duplicate()
	var enabled := not bool(item.get("active", false))
	if item.kind == "fence" and not enabled and Rect2(bounds(item)).grow(RADIUS).has_point(actor):
		return false
	if enabled or item.kind == "plant":
		item.active = true
	else:
		item.erase("active")
	items[index] = item
	return true

## Choose a free patch of a rug even when furniture covers its center.
func rug_spot(item: Dictionary, actor: Vector2) -> Vector2:
	var rect := bounds(item)
	var best := Vector2.INF
	for x in range(rect.position.x,rect.end.x):
		for z in range(rect.position.y,rect.end.y):
			var point := Vector2(x+0.5,z+0.5)
			if actor.distance_squared_to(point) < actor.distance_squared_to(best) and can_walk(point):
				best = point
	return best

## Distance to the footprint. A rug beneath another object remains selectable
## by cycling through nearby actions if a free patch is within reach.
func nearby(actor: Vector2, facing: Vector2) -> Array[int]:
	var scores := {}
	var result: Array[int] = []
	for i in items.size():
		var rect := Rect2(bounds(items[i]))
		var offset := actor.clamp(rect.position, rect.end) - actor
		var distance := offset.length()
		if distance > 1.05:
			continue
		if items[i].kind == "rug" and actor.distance_to(rug_spot(items[i],actor)) > 1.65:
			continue
		var priority := 0.85 if items[i].kind == "rug" else 0.0
		scores[i] = distance - 0.24 * facing.dot(offset.normalized()) + priority
		result.append(i)
	result.sort_custom(func(a: int, b: int) -> bool: return scores[a] < scores[b])
	return result

## A one-cell path must remain from the door to every walkable tile, even
## after a whole run of dividers has been built. Rugs occupy their own layer.
func problem(candidate: Dictionary, replace: int, actor: Vector2) -> String:
	return _check(candidate, replace, actor, true)

func _check(candidate: Dictionary, replace: int, actor: Vector2, check_paths: bool) -> String:
	var rect := bounds(candidate)
	if not Rect2i(Vector2i.ZERO, size).encloses(rect):
		return "UI_CAGE_OUT"
	if rect.intersects(DOOR):
		return "UI_CAGE_DOOR_CLEAR"
	for pile: Rect2i in debris():
		if rect.intersects(pile):
			return "UI_CAGE_DEBRIS"
	var rug: bool = candidate.kind == "rug"
	if not rug and Rect2(rect).grow(RADIUS).has_point(actor):
		return "UI_CAGE_OCCUPIED"
	var blocked := {}
	for index in items.size():
		if index == replace:
			continue
		var old := bounds(items[index])
		if (items[index].kind == "rug") == rug and old.intersects(rect):
			return "UI_CAGE_OCCUPIED"
		if check_paths and not rug and items[index].kind != "rug":
			_mark(old, blocked)
	if check_paths and not rug:
		_mark(rect, blocked)
		# A wall along today's boundary must not seal off tomorrow's extension.
		for level in range(cleared, CLEAN_GAIN.size()):
			var occupied := blocked.duplicate()
			if damaged:
				for i in range(level, WRECKS.size()):
					_mark(WRECKS[i], occupied)
			for repair_level in range(repaired, REPAIR_GAIN.size()):
				if not _connected(occupied.duplicate(), dimensions(level, repair_level)):
					return "UI_CAGE_PATH"
	return ""

static func _mark(rect: Rect2i, blocked: Dictionary) -> void:
	for x in range(rect.position.x, rect.end.x):
		for z in range(rect.position.y, rect.end.y):
			blocked[Vector2i(x, z)] = true

static func _connected(visited: Dictionary, dimensions: Vector2i) -> bool:
	var open := [DOOR.position]
	visited[DOOR.position] = true
	var room := Rect2i(Vector2i.ZERO, dimensions)
	while not open.is_empty():
		var cell: Vector2i = open.pop_back()
		for step: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var neighbor := cell + step
			if room.has_point(neighbor) and not visited.has(neighbor):
				visited[neighbor] = true
				open.append(neighbor)
	return visited.size() == dimensions.x * dimensions.y

func place(candidate: Dictionary, replace: int, actor: Vector2) -> bool:
	if replace < -1 or replace >= items.size() or not ITEMS.has(candidate.get("kind")):
		return false
	if replace < 0 and available(candidate.kind) <= 0:
		return false
	if replace >= 0 and items[replace].kind != candidate.kind:
		return false
	if not problem(candidate, replace, actor).is_empty():
		return false
	_before_change()
	if replace < 0:
		items.append(candidate.duplicate())
	else:
		items[replace] = candidate.duplicate()
	return true

func remove(index: int) -> bool:
	if index < 0 or index >= items.size():
		return false
	_before_change()
	items.remove_at(index)
	return true

func _before_change() -> void:
	_history.append(items.duplicate())
	if _history.size() > 40:
		_history.pop_front()

func undo(actor: Vector2) -> bool:
	if _history.is_empty():
		return false
	var current := items
	items = _history.back()
	if not can_walk(actor):
		items = current
		return false
	_history.pop_back()
	return true

func open(path: String) -> void:
	cleared = 0
	repaired = 0
	has_pen = false
	damaged = true
	_path = path
	_history.clear()
	items = []
	_owned.clear()
	writable = not path.is_empty()
	if not writable or not FileAccess.file_exists(path):
		return
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > 262144:
		writable = false
		return
	var data: Variant = JSON.parse_string(file.get_as_text())
	# Leave unreadable or future versions untouched.
	writable = _restore(data)
	if not writable:
		items.clear()
		_owned.clear()

func _restore(data: Variant) -> bool:
	if not data is Dictionary or (data.get("version") != 1 and data.get("version") != 2 and data.get("version") != 3 and data.get("version") != 4) or not data.get("items") is Array:
		return false
	# Preserve pre-restoration furniture and the paths between pieces.
	damaged = data.items.is_empty()
	if data.version >= 3:
		var level: Variant = data.get("cleared")
		if not (level is int or level is float) or not is_finite(level) or level != floor(level) or level < 0 or level >= CLEAN_GAIN.size():
			return false
		if not data.get("pen") is bool or not data.get("damaged") is bool:
			return false
		cleared = int(level)
		var rank: Variant = level if data.version == 3 else data.get("repaired")
		if not (rank is int or rank is float) or not is_finite(rank) or rank != floor(rank) or rank < 0 or rank >= REPAIR_GAIN.size():
			return false
		repaired = int(rank)
		has_pen = data.pen
		damaged = data.damaged
		if has_pen and cleared != 1:
			return false
	if data.items.size() > size.x * size.y * 2:
		return false
	items = []
	for raw: Variant in data.items:
		if not raw is Dictionary or not raw.get("kind") is String or not ITEMS.has(raw.kind):
			return false
		for key in ["x", "z", "color", "turn"]:
			var v: Variant = raw.get(key)
			if not (v is int or v is float) or not is_finite(v) or v != floor(v) or v < 0 or v > size.x:
				return false
		if raw.turn >= 4 or raw.color >= COLORS:
			return false
		var item := piece(raw.kind, raw.x, raw.z, raw.turn, raw.color)
		if raw.kind in SWITCHES and raw.get("active") is bool and raw.active:
			item.active = true
		# The list is in creation order. After moves, a prefix may have a sealed
		# tile filled by a later piece. Only fresh edits need a connectivity test.
		if not _check(item, -1, Vector2(8, 1), false).is_empty():
			return false
		items.append(item)
		if data.version == 1:
			grant(item.kind)
	if data.version >= 2:
		if not data.get("owned") is Dictionary:
			return false
		for kind in data.owned:
			var count: Variant = data.owned[kind]
			if not ITEMS.has(kind) or not (count is int or count is float) or not is_finite(count) or count != floor(count) or count < 0 or count > 2147483647:
				return false
			_owned[kind] = int(count)
		for kind in ITEMS:
			if available(kind) < 0:
				return false
	return true

func save() -> bool:
	if not writable:
		return false
	var temp := _path + ".tmp"
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify({"version": 4, "repaired": repaired, "items": items, "owned": _owned,
		"cleared": cleared, "pen": has_pen, "damaged": damaged}))
	file.flush()
	var ok := file.get_error() == OK
	file.close()
	return ok and DirAccess.rename_absolute(temp, _path) == OK
