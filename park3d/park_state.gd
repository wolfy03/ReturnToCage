class_name ParkState
extends RefCounted
## Everything the 3D park remembers, and the only place that changes it.
##
## Scene nodes send intents to the commands below and redraw from the signals.
## A command validates completely before it changes anything and answers with a
## CommandResult, so in a shared park the host runs the same calls for its guests.

signal items_changed
signal tools_changed
signal quests_changed
signal acorns_changed
signal kills_changed
signal structure_added(record: Dictionary)
signal structure_removed(id: int)

const VERSION := 2
var layout: ParkLayout
var items: Dictionary[StringName, int] = {}
var tools: Dictionary[StringName, bool] = {}
var quests: Dictionary[StringName, bool] = {}   ## accepted id -> completed
var acorns: Dictionary[StringName, bool] = {}
var markers: Dictionary[StringName, bool] = {}
var depleted: Dictionary[StringName, float] = {}
var structures: Array[Dictionary] = []
var kills: Dictionary[StringName, int] = {}
var health := ParkRules.HEALTH      ## of the player who owns the save
var best_glide := 0.0
var seconds := 0.0
var position := Vector3.ZERO
var _next_structure := 1

func _init(p_layout: ParkLayout) -> void:
	layout = p_layout
	for id in ParkRules.ITEMS:
		items[id] = 0
	position = layout.on_ground(ParkLayout.start(), 0.6)

func tick(delta: float) -> void:
	seconds += delta

static func _deny(code: StringName) -> CommandResult:
	return CommandResult.make(false, "", [], code)

func max_stamina() -> float:
	@warning_ignore("integer_division")
	return ParkRules.BASE_STAMINA + acorns.size() / ParkRules.ACORNS_PER_UPGRADE * ParkRules.STAMINA_PER_UPGRADE

# ------------------------------------------------------------------- items

func can_afford(cost: Dictionary) -> bool:
	return cost.keys().all(func(id: StringName) -> bool: return items.get(id, 0) >= cost[id])

func _pay(cost: Dictionary) -> void:
	for id: StringName in cost:
		items[id] -= cost[id]
	items_changed.emit()

func _grant(gain: Dictionary) -> void:
	for id: StringName in gain:
		items[id] = mini(ParkRules.MAX_ITEM, items[id] + gain[id])
	items_changed.emit()

func is_node_ready(id: StringName) -> bool:
	return layout.nodes.has(id) and depleted.get(id, -1.0) <= seconds

## message carries the gathered amount's item id; read the amount from gather_yield.
func gather_yield(id: StringName) -> int:
	var rule: Dictionary = ParkRules.NODES[layout.nodes[id].kind]
	return rule.amount * (2 if tools.has(rule.get("bonus_tool", &"")) else 1)

func can_gather(id: StringName) -> CommandResult:
	if not is_node_ready(id):
		return _deny(&"park_node_empty")
	var rule: Dictionary = ParkRules.NODES[layout.nodes[id].kind]
	if rule.has("needs_tool") and not tools.has(rule.needs_tool):
		return _deny(&"park_needs_pick")
	if items[rule.item] >= ParkRules.MAX_ITEM:
		return _deny(&"park_bag_full")
	return CommandResult.make(true)

func gather(id: StringName) -> CommandResult:
	var result := can_gather(id)
	if not result.success:
		return result
	var rule: Dictionary = ParkRules.NODES[layout.nodes[id].kind]
	depleted[id] = seconds + rule.respawn
	_grant({rule.item: gather_yield(id)})
	return CommandResult.make(true)

func collect_acorn(id: StringName) -> CommandResult:
	if id not in layout.acorn_ids or acorns.has(id):
		return _deny(&"park_node_empty")
	acorns[id] = true
	acorns_changed.emit()
	return CommandResult.make(true)

func craft(tool: StringName) -> CommandResult:
	if not ParkRules.TOOLS.has(tool) or tools.has(tool):
		return _deny(&"park_already_made")
	if not can_afford(ParkRules.TOOLS[tool]):
		return _deny(&"park_need_materials")
	tools[tool] = true
	_pay(ParkRules.TOOLS[tool])
	tools_changed.emit()
	return CommandResult.make(true)

## One berry from the shared bag. The caller heals whoever ate it.
func eat() -> CommandResult:
	if items[ParkRules.BERRY] <= 0:
		return _deny(&"park_no_berry")
	_pay({ParkRules.BERRY: 1})
	return CommandResult.make(true)

func defeat(kind: StringName) -> void:
	kills[kind] = kills.get(kind, 0) + 1
	_grant(ParkRules.FOES[kind].loot)
	kills_changed.emit()
	quests_changed.emit()

## A bed is where a fainted hero wakes, the closest one to where it fell.
func wake_place(fell: Vector3) -> Vector3:
	var best := layout.on_ground(ParkLayout.start(), 0.6)
	var away := INF
	for record in structures:
		if record.piece == &"bed" and fell.distance_to(record.at) < away:
			away = fell.distance_to(record.at)
			best = record.at + Vector3(0, 0.9, 0)
	return best

# --------------------------------------------------------------- building

static func _same_slot(a: Dictionary, piece: StringName, at: Vector3, yaw: int) -> bool:
	if (a.at as Vector3).distance_to(at) > 0.3:
		return false
	var snap: String = ParkRules.PIECES[piece].snap
	if ParkRules.PIECES[a.piece].snap != snap:
		return false
	# Opposite walls share one slot; a floor, a ramp and a roof may share a cell.
	return posmod(a.yaw - yaw, 2) == 0 if snap == "edge" else a.piece == piece

func can_place(piece: StringName, at: Vector3, yaw: int) -> CommandResult:
	if not ParkRules.PIECES.has(piece) or not at.is_finite() or yaw < 0 or yaw > 3 \
			or maxf(absf(at.x), absf(at.z)) > ParkLayout.PLAY - 3.0 or at.y < -5.0 or at.y > 80.0:
		return _deny(&"park_bad_spot")
	if structures.size() >= ParkRules.MAX_STRUCTURES:
		return _deny(&"park_build_limit")
	for record in structures:
		if _same_slot(record, piece, at, yaw):
			return _deny(&"park_bad_spot")
	if not can_afford(ParkRules.PIECES[piece].cost):
		return _deny(&"park_need_materials")
	return CommandResult.make(true)

func place(piece: StringName, at: Vector3, yaw: int) -> CommandResult:
	var result := can_place(piece, at, yaw)
	if not result.success:
		return result
	var record := {"id": _next_structure, "piece": piece, "at": at, "yaw": yaw}
	_next_structure += 1
	structures.append(record)
	_pay(ParkRules.PIECES[piece].cost)
	structure_added.emit(record)
	quests_changed.emit()
	return result

## Taking a piece down returns everything it cost.
func remove(id: int) -> CommandResult:
	for index in structures.size():
		if structures[index].id == id:
			var record := structures[index]
			structures.remove_at(index)
			_grant(ParkRules.PIECES[record.piece].cost)
			structure_removed.emit(id)
			quests_changed.emit()
			return CommandResult.make(true)
	return _deny(&"park_bad_spot")

func count_pieces(piece: StringName) -> int:
	return structures.reduce(func(sum: int, record: Dictionary) -> int: return sum + int(record.piece == piece), 0)

# ----------------------------------------------------------------- quests

func reach(marker: StringName) -> void:
	if not markers.has(marker):
		markers[marker] = true
		quests_changed.emit()

func record_glide(distance: float) -> void:
	if is_finite(distance) and distance > best_glide:
		best_glide = distance
		quests_changed.emit()

## The quest an NPC talks about now, or an empty name when there is none.
func quest_of(npc: StringName) -> StringName:
	for id: StringName in ParkRules.QUESTS:
		var rule: Dictionary = ParkRules.QUESTS[id]
		if rule.npc == npc and not quests.get(id, false) \
				and rule.get("after", []).all(func(other: StringName) -> bool: return quests.get(other, false)):
			return id
	return &""

## [have, need] pairs, in the goal's order.
func progress(id: StringName) -> Array:
	var rows := []
	var goal: Dictionary = ParkRules.QUESTS[id].goal
	for kind: String in goal:
		match kind:
			"deliver":
				for item: StringName in goal.deliver:
					rows.append([ParkRules.item_name(item), mini(items[item], goal.deliver[item]), goal.deliver[item]])
			"tool":
				rows.append([ParkRules.text("TOOL", goal.tool), int(tools.has(goal.tool)), 1])
			"pieces":
				for piece: StringName in goal.pieces:
					rows.append([ParkRules.text("PIECE", piece), mini(count_pieces(piece), goal.pieces[piece]), goal.pieces[piece]])
			"reach":
				rows.append([ParkRules.text("MARK", goal.reach), int(markers.has(goal.reach)), 1])
			"glide":
				rows.append([LocalizationManager.text("PARK_GOAL_GLIDE"), mini(int(best_glide), goal.glide), goal.glide])
			"defeat":
				for foe: StringName in goal.defeat:
					rows.append([ParkRules.foe_name(foe), mini(kills.get(foe, 0), goal.defeat[foe]), goal.defeat[foe]])
			"acorns":
				rows.append([LocalizationManager.text("PARK_ACORNS"), mini(acorns.size(), goal.acorns), goal.acorns])
	return rows

func is_goal_met(id: StringName) -> bool:
	return progress(id).all(func(row: Array) -> bool: return row[1] >= row[2])

func accept(id: StringName) -> CommandResult:
	if not ParkRules.QUESTS.has(id) or quests.has(id) or quest_of(ParkRules.QUESTS[id].npc) != id:
		return _deny(&"park_bad_quest")
	quests[id] = false
	quests_changed.emit()
	return CommandResult.make(true)

func complete(id: StringName) -> CommandResult:
	if quests.get(id, true) or not is_goal_met(id):
		return _deny(&"park_bad_quest")
	quests[id] = true
	_pay(ParkRules.QUESTS[id].goal.get("deliver", {}))
	_grant(ParkRules.QUESTS[id].reward)
	quests_changed.emit()
	return CommandResult.make(true)

func active_quests() -> Array[StringName]:
	return quests.keys().filter(func(id: StringName) -> bool: return not quests[id])

# ------------------------------------------------------------------- save

func to_dict() -> Dictionary:
	var names := func(source: Dictionary) -> Array: return source.keys().map(func(id: StringName) -> String: return String(id))
	return {
		"version": VERSION, "health": health, "kills": _plain(kills), "seconds": seconds, "best_glide": best_glide,
		"position": [position.x, position.y, position.z],
		"items": _plain(items), "tools": names.call(tools), "quests": _plain(quests),
		"acorns": names.call(acorns), "markers": names.call(markers), "depleted": _plain(depleted),
		"structures": structures.map(func(r: Dictionary) -> Dictionary:
			return {"piece": String(r.piece), "at": [r.at.x, r.at.y, r.at.z], "yaw": r.yaw}),
	}

static func _plain(source: Dictionary) -> Dictionary:
	var result := {}
	for id: StringName in source:
		result[String(id)] = source[id]
	return result

static func _number(value: Variant, low: float, high: float) -> bool:
	return (value is float or value is int) and is_finite(value) and value >= low and value <= high

static func _point(value: Variant) -> bool:
	return value is Array and value.size() == 3 and value.all(func(n: Variant) -> bool: return _number(n, -200, 200))

## A damaged file gives null; nothing in it is repaired or guessed.
static func from_dict(data: Variant, p_layout: ParkLayout) -> ParkState:
	if not data is Dictionary or data.get("version") != 1 and data.get("version") != VERSION:
		return null
	if data.version == 1:            # written before there were foes
		data = data.duplicate()
		data.merge({"health": ParkRules.HEALTH, "kills": {}}, true)
	if not _number(data.get("health"), 0, ParkRules.HEALTH):
		return null
	if not _number(data.get("seconds"), 0, 1e9) or not _number(data.get("best_glide"), 0, 1e6) or not _point(data.get("position")):
		return null
	for key: String in ["items", "quests", "depleted", "kills"]:
		if not data.get(key) is Dictionary:
			return null
	for key: String in ["tools", "acorns", "markers", "structures"]:
		if not data.get(key) is Array:
			return null
	var state := ParkState.new(p_layout)
	state.seconds = data.seconds
	state.best_glide = data.best_glide
	state.health = data.health
	for id: String in data.kills:
		if not ParkRules.FOES.has(StringName(id)) or not _number(data.kills[id], 0, 1e6):
			return null
		state.kills[StringName(id)] = int(data.kills[id])
	state.position = Vector3(data.position[0], data.position[1], data.position[2])
	for id: String in data.items:
		if StringName(id) not in ParkRules.ITEMS or not _number(data.items[id], 0, ParkRules.MAX_ITEM):
			return null
		state.items[StringName(id)] = int(data.items[id])
	for id: String in data.quests:
		if not ParkRules.QUESTS.has(StringName(id)) or not data.quests[id] is bool:
			return null
		state.quests[StringName(id)] = data.quests[id]
	for id: String in data.depleted:
		if not p_layout.nodes.has(StringName(id)) or not _number(data.depleted[id], 0, 1e9):
			return null
		state.depleted[StringName(id)] = data.depleted[id]
	for id: Variant in data.tools:
		if not id is String or not ParkRules.TOOLS.has(StringName(id)):
			return null
		state.tools[StringName(id)] = true
	for id: Variant in data.acorns:
		if not id is String or StringName(id) not in p_layout.acorn_ids:
			return null
		state.acorns[StringName(id)] = true
	for id: Variant in data.markers:
		if not id is String:
			return null
		state.markers[StringName(id)] = true
	if data.structures.size() > ParkRules.MAX_STRUCTURES:
		return null
	for record: Variant in data.structures:
		if not record is Dictionary or not record.get("piece") is String or not ParkRules.PIECES.has(StringName(record.piece)) \
				or not _point(record.get("at")) or not _number(record.get("yaw"), 0, 3):
			return null
		state.structures.append({"id": state._next_structure, "piece": StringName(record.piece),
				"at": Vector3(record.at[0], record.at[1], record.at[2]), "yaw": int(record.yaw)})
		state._next_structure += 1
	return state

# ---------------------------------------------------------------- sharing

## The save plus the host's piece numbers, for a guest that joins.
func to_guest() -> Dictionary:
	var data := to_dict()
	data["ids"] = structures.map(func(r: Dictionary) -> int: return r.id)
	return data

static func from_host(data: Dictionary, p_layout: ParkLayout) -> ParkState:
	var state := from_dict(data, p_layout)
	var ids: Variant = data.get("ids")
	if state == null or not ids is Array or ids.size() != state.structures.size():
		return null
	for index in ids.size():
		state.structures[index].id = int(ids[index])
	return state

## What changes often, small enough to send whole.
func changes() -> Dictionary:
	var data := to_dict()
	for key: String in ["structures", "position", "health"]:
		data.erase(key)
	return data

## A guest's copy follows the host. Damaged news is dropped as a whole.
func follow(news: Dictionary) -> bool:
	var data := news.duplicate()
	data.merge({"structures": [], "position": [0, 0, 0], "health": health})
	var fresh := from_dict(data, layout)
	if fresh == null:
		return false
	var more := fresh.acorns.size() != acorns.size()
	var made := fresh.tools.size() != tools.size()
	seconds = fresh.seconds
	best_glide = fresh.best_glide
	items = fresh.items
	tools = fresh.tools
	quests = fresh.quests
	acorns = fresh.acorns
	markers = fresh.markers
	depleted = fresh.depleted
	kills = fresh.kills
	items_changed.emit()
	quests_changed.emit()
	if made:
		tools_changed.emit()
	if more:
		acorns_changed.emit()
	return true

func follow_piece(record: Dictionary) -> void:
	if ParkRules.PIECES.has(record.get("piece")) and record.get("at") is Vector3 and record.at.is_finite() and record.get("yaw") is int and record.get("id") is int:
		structures.append(record)
		structure_added.emit(record)
		quests_changed.emit()

func forget_piece(id: int) -> void:
	for index in structures.size():
		if structures[index].id == id:
			structures.remove_at(index)
			structure_removed.emit(id)
			quests_changed.emit()
			return
