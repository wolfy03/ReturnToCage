extends Node3D
## Local choreography. Each stop has an arrival time, a dwell and a walk
## to the next stop. Both speakers use the same clock, even after a long frame.
const Mouse := preload("res://presentation/diorama/village_mouse.gd")
const Props := preload("res://presentation/diorama/village_props.gd")
const PERIOD := 40.0
const PITCH := GroundSpace.BASE_PITCH

class Stop:
	var at: float
	var point: Vector2
	var hold: float
	var task: StringName
	var facing: int
	var carry: StringName

	func _init(time: float, place: Vector2, duration: float, action: StringName,
			side: int, walking_prop := &"") -> void:
		at = time
		point = place
		hold = duration
		task = action
		facing = side
		carry = walking_prop

var village: Node2D
var residents: Dictionary[StringName, Mouse] = {}
var routes: Dictionary[StringName, Array] = {}
var _props: Dictionary[StringName, Node3D] = {}
var _bubble: Label
var _speaking := false
var _clock := 0.0
var _round := 0
var _stations: Dictionary[StringName, Vector2] = {}
var _visitor_x := INF
var _badges: Dictionary[StringName, Node2D] = {}

func setup(root: Node2D, unit: float, rise: float) -> void:
	name = "VillageLife"
	village = root
	position = Vector3(root.global_position.x * unit, -root.global_position.y * rise, 0)
	scale = Vector3.ONE * unit
	for kind: StringName in [&"water", &"basket", &"sweep", &"sack", &"butterfly", &"sickle"]:
		var prop := Props.new().make_tool(kind)
		_props[kind] = prop
		prop.hide()
		add_child(prop)

func begin() -> void:
	_bubble = _speech_bubble()
	village.add_child(_bubble)
	present(0.0, 0)

func bind_mouse(sprite: AnimatedSprite2D, marker: FieldDecoration) -> void:
	var mouse := Mouse.new()
	add_child(mouse)
	mouse.bind(sprite, 1.0, 1.0 / cos(PITCH))
	mouse.enable_shadow([])
	mouse.name = marker.name
	residents[marker.name] = mouse
	var home := Vector2(marker.position.x, marker.depth)
	routes[marker.name] = _route(marker.name, home)
	if marker.name in [&"Merchant", &"QuestGiver"]:
		_stations[marker.name] = home
		var id := VillageTradeService.MERCHANT if marker.name == &"Merchant" else VillageTradeService.KEEPER
		var badge := village.get_parent().get_node_or_null("%s/QuestBadge" % id) as Node2D
		if badge != null:
			_badges[marker.name] = badge

func _route(role: StringName, home: Vector2) -> Array[Stop]:
	# The garden and wheat are just beyond the low fence along the front lane.
	var gate := (village.get_node("Welcome") as TrailLandmark).position.x
	var well := (village.get_node("Well") as TrailLandmark).position.x
	var cart := (village.get_node("Caravan") as TrailLandmark).position.x
	match role:
		&"Greeter":
			return [
				Stop.new(0, Vector2(gate + 91, 124), 5, &"water", 1, &"water"),
				Stop.new(7, Vector2(gate + 182, 124), 4, &"water", 1, &"water"),
				Stop.new(13, Vector2(gate + 270, 124), 5, &"water", 1),
				Stop.new(20, Vector2(gate + 304, 64), 7, &"talk", 1),
				Stop.new(31, home, 5, &"idle", 1, &"water"),
			]
		&"Merchant":
			return [
				Stop.new(0, Vector2(well - 34, -24), 7, &"talk", 1),
				Stop.new(10, home, 7, &"basket", -1, &"basket"),
				Stop.new(20, Vector2(gate + 368, 64), 7, &"talk", -1),
				Stop.new(29, home, 7, &"basket", 1),
			]
		&"QuestGiver":
			return [
				Stop.new(0, Vector2(well + 34, -24), 7, &"talk", -1),
				Stop.new(10, home, 6, &"sweep", -1, &"sweep"),
				Stop.new(18, home + Vector2(-69, 21), 6, &"sweep", 1),
				Stop.new(26, home, 10, &"idle", -1),
			]
		&"Child":
			return [
				Stop.new(0, home, 2, &"play", -1, &"butterfly"),
				Stop.new(4, home + Vector2(-92, 96), 3, &"play", 1),
				Stop.new(10, Vector2(gate + 1110, 59), 7, &"talk", 1),
				Stop.new(20, home, 4, &"play", 1, &"butterfly"),
				Stop.new(27, Vector2(gate + 1250, 12), 6, &"play", -1, &"butterfly"),
				Stop.new(37, home, 3, &"play", -1),
			]
		&"Miller":
			return [
				Stop.new(0, Vector2(gate + 1200, 94), 7, &"reap", 1),
				Stop.new(10, Vector2(gate + 1174, 59), 7, &"talk", -1),
				Stop.new(21, home, 3, &"idle", -1, &"sack"),
				Stop.new(27, Vector2(cart - 32, -28), 4, &"sack", 1),
				Stop.new(34, home, 2, &"idle", -1),
			]
	return [Stop.new(0, home, PERIOD, &"idle", 1)]

func _process(delta: float) -> void:
	# Start in the garden as the village comes into view. No off-screen catch-up.
	var camera := get_viewport().get_camera_3d()
	if camera == null or camera.position.x < position.x - camera.size:
		return
	var manager := village.get_parent().get_node("PlayerSpawnManager") as PlayerSpawnManager
	var visitor := manager.get_actor(GameSession.get_local_peer_id())
	_visitor_x = visitor.global_position.x - village.global_position.x if visitor != null else INF
	_clock += delta
	if _clock >= PERIOD:
		_round += 1
		_clock = fmod(_clock, PERIOD)
	present(_clock, _round)

func present(time: float, cycle: int) -> void:
	_speaking = false
	# Return to the counter on approach. Only the local presentation changes.
	var tools: Array[StringName] = []
	var attending := &""
	var weight := 0.0
	for role in _stations:
		var distance := absf(_stations[role].x - _visitor_x)
		if distance < 200.0:
			attending = role
			weight = 1.0 - smoothstep(100.0, 200.0, distance)
	for role in residents:
		var stops: Array[Stop] = routes[role]
		var index := 0
		while index + 1 < stops.size() and stops[index + 1].at <= time:
			index += 1
		var current := stops[index]
		var next := stops[(index + 1) % stops.size()]
		var end := next.at if next.at > current.at else PERIOD
		var elapsed := time - current.at
		var mouse := residents[role]
		var point := current.point
		var side := current.facing
		var action := current.task
		var tool := action
		if elapsed >= current.hold and point != next.point:
			var fraction := (elapsed - current.hold) / (end - current.at - current.hold)
			point = point.lerp(next.point, fraction)
			side = 1 if next.point.x >= current.point.x else -1
			action = &"walk"
			tool = current.carry
		if role == attending:
			var home := _stations[role]
			side = 1 if home.x > point.x else -1
			point = point.lerp(home, weight)
			action = &"walk" if point.distance_to(home) > 2.0 else &"idle"
			if action == &"idle":
				side = 1 if _visitor_x > home.x else -1
			tool = &""
		elif action == &"talk" and ((current.at == 0 and attending != &"") \
				or (current.at == 20 and attending == &"Merchant")):
			action = &"idle"
		var speaking := false
		if action == &"talk":
			var turn := floori(elapsed / 3.5)
			speaking = side == (1 if turn == 0 else -1) and fmod(elapsed, 3.5) < 3.2
			if speaking:
				_say(_line(current.at, turn, cycle), point, mouse, side)
		mouse.pose(point, side, action, elapsed, speaking)
		# Only the badge follows the local animation. Interaction remains at the counter.
		if _badges.has(role):
			var head := point.y * sin(GroundSpace.PITCH) - mouse.body_height
			var offset := Vector2(point.x, head - 22)
			if _speaking and _bubble.get_rect().grow(16).has_point(offset):
				offset.y = _bubble.position.y - 18
			_badges[role].global_position = village.to_global(offset)
		if action == &"play":
			tool = &"butterfly"
		elif action == &"reap":
			tool = &"sickle"
		if _props.has(tool):
			tools.append(tool)
			Props.animate(_props[tool], tool, mouse, time, elapsed)
	for key in _props:
		_props[key].visible = tools.has(key)
	_bubble.visible = _speaking

func _line(start: float, turn: int, cycle: int) -> String:
	var alternate := cycle % 2 != 0
	if start == 0.0:
		if alternate:
			return "DIALOGUE_MICE_RAIN" if turn == 0 else "DIALOGUE_MICE_LAUNDRY"
		return "DIALOGUE_MICE_BERRIES" if turn == 0 else "DIALOGUE_MICE_JAM"
	if start == 10.0:
		if alternate:
			return "DIALOGUE_MICE_WIND" if turn == 0 else "DIALOGUE_MICE_SAILS"
		return "DIALOGUE_MICE_BREAD" if turn == 0 else "DIALOGUE_MICE_CRUST"
	if alternate:
		return "DIALOGUE_MICE_LEAVES" if turn == 0 else "DIALOGUE_MICE_SOUP"
	return "DIALOGUE_MICE_CARROT" if turn == 0 else "DIALOGUE_MICE_CRUNCH"

func _say(key: String, point: Vector2, mouse: Mouse, side: int) -> void:
	_speaking = true
	if _bubble.text != key:
		_bubble.text = key
		_bubble.reset_size()
	# Keep the center lane clear when talking in front of the player.
	var bottom := minf(-61, point.y * sin(GroundSpace.PITCH) - mouse.body_height - 15)
	var x := point.x - _bubble.size.x / 2 - side * 15
	_bubble.position = Vector2(x, bottom - _bubble.size.y).round()
	_bubble.get_child(0).position = Vector2(point.x - _bubble.position.x, _bubble.size.y - 1)

func _speech_bubble() -> Label:
	var label := Label.new()
	label.name = "Chatter"
	label.clip_contents = false
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 12)
	label.add_theme_color_override("font_color", Color("472919"))
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color("fff3cf")
	panel.border_color = Color("743f25")
	panel.set_border_width_all(1)
	panel.set_corner_radius_all(8)
	panel.set_content_margin_all(6)
	panel.content_margin_left = 11
	panel.content_margin_right = 11
	panel.shadow_color = Color("44231155")
	panel.shadow_size = 2
	label.add_theme_stylebox_override("normal", panel)
	var tail := Polygon2D.new()
	tail.polygon = PackedVector2Array([-7, -2, 7, -2, 0, 8])
	tail.color = panel.bg_color
	label.add_child(tail)
	label.hide()
	return label
