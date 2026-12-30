extends VBoxContainer
## Read the same gates and passages as the playable scenes on every opening.
signal travelled

const HOME := PlayerWorldState.SETTLEMENT_WORLD_ID
const CELL := Vector2(144, 134)
const VIEW := Vector2(1008, 402)
const GOLD := Color("ffd383")
const MINT := Color("9edbbb")
var links: Dictionary[StringName, Array] = {}
var points: Dictionary[StringName, Vector2] = {}
var _cells: Dictionary[StringName, Vector2i] = {}
var _current: StringName
var _hover: StringName
var _board := Control.new()
var _scroll := ScrollContainer.new()
var _location := Label.new()
var _hint := Label.new()
var _guide := Label.new()
var _guidance: QuestGuidance

func _enter_tree() -> void:
	GameSession.debug_map_warp_changed.connect(_refresh)

func _exit_tree() -> void:
	GameSession.debug_map_warp_changed.disconnect(_refresh)

func _ready() -> void:
	name = "WorldMap"
	var header := HBoxContainer.new()
	add_child(header)
	_location.add_theme_color_override("font_color", GOLD)
	_location.size_flags_horizontal = SIZE_EXPAND_FILL
	header.add_child(_location)
	_guide.add_theme_color_override("font_color", Color("95eaff"))
	_guide.size_flags_horizontal = SIZE_EXPAND_FILL
	_guide.clip_text = true
	header.add_child(_guide)
	_hint.add_theme_color_override("font_color", MINT)
	header.add_child(_hint)
	_scroll.custom_minimum_size = VIEW
	add_child(_scroll)
	_scroll.add_child(_board)
	_board.draw.connect(_draw_board)
	_board.gui_input.connect(_on_board_input)
	_board.mouse_exited.connect(_set_hover.bind(&""))
	visibility_changed.connect(_refresh)
	_refresh()

func _refresh() -> void:
	if not is_visible_in_tree():
		return
	var world := GameSession.get_local_player_world()
	_current = HOME if world == null or world.region_id.is_empty() else world.region_id
	_location.text = tr("HUD_MAP_LOCATION") + "   /   " + _title(_current)
	var ui := get_tree().get_first_node_in_group(&"quest_interface") as QuestInterface
	if ui != null and _guidance != ui.guidance:
		_guidance = ui.guidance
		_guidance.changed.connect(_refresh_goals)
	_refresh_goals()
	_hint.text = "HUD_MAP_WARP" if GameSession.debug_map_warp else "HUD_QUEST_KEY"
	_set_hover(&"")
	rebuild(ContentRegistry.all_definitions())
	_board.queue_redraw()
	_center_on_player.call_deferred()

func _refresh_goals() -> void:
	if not is_visible_in_tree() or _guidance == null:
		return
	var regions := PackedStringArray()
	for region in _guidance.tracked_places:
		regions.append(_title(region))
	_guide.text = "" if regions.is_empty() else LocalizationManager.text("HUD_QUEST_FOLLOW", {"name": ", ".join(regions)})
	_guide.tooltip_text = _guide.text
	_board.tooltip_text = _tooltip(_hover)
	_board.queue_redraw()

func _tooltip(id: StringName) -> String:
	if id == &"":
		return ""
	var lines := PackedStringArray([_title(id)])
	if _guidance != null:
		for entry in _guidance.places.get(id, []):
			lines.append(entry.text)
	return "\n".join(lines)

func _center_on_player() -> void:
	var offset: Vector2 = points.get(_current, Vector2.ZERO) - VIEW * 0.5
	_scroll.scroll_horizontal = maxi(0, roundi(offset.x))
	_scroll.scroll_vertical = maxi(0, roundi(offset.y))

func _title(id: StringName) -> String:
	if id == HOME:
		return tr("SIGN_SETTLEMENT")
	var region := ContentRegistry.get_definition(id) as RegionDefinition
	if region == null:
		return String(id)
	var key := ContentText.key(region, &"display_name")
	return tr(key) if LocalizationManager.has_text(key) else region.display_name

func _link(a: StringName, b: StringName) -> void:
	if a == b or not links.has(b) or b in links[a]:
		return
	links[a].append(b)
	links[b].append(a)

func rebuild(definitions: Array[ContentDefinition]) -> void:
	links.clear()
	links[HOME] = []
	for definition in definitions:
		if definition is RegionDefinition:
			links[definition.id] = []
	for definition in definitions:
		if definition is SettlementExitDefinition:
			for region in definition.connected_region_ids:
				_link(HOME, ExpeditionRoute.entrance(definition.id, region))
	for id in links:
		for passage: StringName in ExpeditionRoute.PASSAGE_MARKERS:
			_link(id, ExpeditionRoute.destination(id, passage))
	_cells.clear()
	# Keep the busiest gate on the main row. Fold side paths back above it.
	links[HOME].sort_custom(func(a: StringName, b: StringName) -> bool:
		if links[a].size() == links[b].size():
			return String(a) < String(b)
		return links[a].size() > links[b].size())
	_place(HOME, Vector2i(0, 1), 1)
	var ids := links.keys()
	ids.sort()
	for id: StringName in ids:
		if not _cells.has(id):
			var free := Vector2i(2, 2)
			while free in _cells.values():
				free.x += 1
			_place(id, free, 1)
	points.clear()
	var origin := Vector2i.ZERO
	for cell in _cells.values():
		origin = origin.min(cell)
	var extent := VIEW
	for id in _cells:
		var center := (Vector2(_cells[id] - origin) + Vector2(0.5, 0.37)) * CELL
		points[id] = center
		extent = extent.max(center + CELL * Vector2(0.5, 0.63))
	_board.custom_minimum_size = extent.ceil()

func _place(id: StringName, cell: Vector2i, step: int) -> void:
	while cell in _cells.values():
		cell.y += 1
	_cells[id] = cell
	var branch := 0
	for other: StringName in links[id]:
		if _cells.has(other):
			continue
		if branch == 0:
			_place(other, cell + Vector2i(step, 0), step)
		else:
			var turn := -1 if cell.x >= 3 else 1
			_place(other, cell + Vector2i(0, branch * turn), turn)
		branch += 1

func _set_hover(id: StringName) -> void:
	if _hover == id:
		return
	_hover = id
	_board.tooltip_text = _tooltip(id)
	_board.mouse_default_cursor_shape = CURSOR_POINTING_HAND if GameSession.debug_map_warp and id != &"" and id != _current else CURSOR_ARROW
	_board.queue_redraw()

func _on_board_input(event: InputEvent) -> void:
	if not event is InputEventMouse:
		return
	var target := &""
	for id in points:
		if Rect2(points[id] - Vector2(68, 38), Vector2(136, 114)).has_point(event.position):
			target = id
			break
	_set_hover(target)
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		_board.accept_event()
		if GameSession.debug_map_warp and target != &"" and target != _current:
			_warp.call_deferred(target)

func _warp(id: StringName) -> void:
	if not is_visible_in_tree() or not GameSession.debug_map_warp:
		return
	if GameSession.debug_travel(id):
		travelled.emit()
	else:
		_hint.text = "HUD_MAP_FAILED"

func _draw_board() -> void:
	_board.draw_rect(Rect2(Vector2.ZERO, _board.size), Color("10201f"))
	for x in range(12, int(_board.size.x), 24):
		for y in range(12, int(_board.size.y), 24):
			_board.draw_circle(Vector2(x, y), 1, Color("25403b"))
	for a in links:
		for b: StringName in links[a]:
			if String(a) < String(b):
				_board.draw_line(points[a], points[b], Color("354f41"), 7, true)
				_board.draw_dashed_line(points[a], points[b], Color("d8bc7e"), 2.5, 6, true)
	for id in points:
		_marker(id, points[id])

func _marker(id: StringName, p: Vector2) -> void:
	var active := id == _current
	var color := GOLD if active else (MINT if not links[id].is_empty() else Color("94a3a1"))
	if id == _hover:
		color = Color.WHITE
	_board.draw_circle(p, 33, Color("10201f"), true, -1, true)
	if active:
		_board.draw_circle(p, 35, GOLD, false, 1.5, true)
	_board.draw_circle(p, 29, color, true, -1, true)
	_board.draw_circle(p, 26, Color("51452e") if active else Color("233e37"), true, -1, true)
	_landmark(id, p)
	if _guidance != null and _guidance.places.has(id):
		var lead: Dictionary = _guidance.places[id][0]
		if lead.tracked:
			_board.draw_circle(p, 39, Color("7ee9ff"), false, 2.0, true)
		QuestGuidance.draw_badge(_board, p + Vector2(27, -25), lead.kind, get_theme_default_font(), lead.tracked)
	var parts := _title(id).split(" · ", false, 1)
	if links[id].is_empty():
		parts.insert(0, tr("HUD_MAP_ISOLATED"))
	for line in parts.size():
		var minor := line == 0 and parts.size() > 1
		var font_size := 13 if minor else 16
		var font := get_theme_default_font()
		var text := parts[line]
		while font_size > 11 and font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > 138:
			font_size -= 1
		var at := p + Vector2(-69, 51 + line * 20)
		_board.draw_rect(Rect2(at + Vector2(0, -16), Vector2(138, 20)), Color("10201f"))
		_board.draw_string(font, at, text, HORIZONTAL_ALIGNMENT_CENTER, 138, font_size,
				Color("90b4a6") if minor else (color if active or id == _hover else Color("f3edda")))

func _landmark(id: StringName, p: Vector2) -> void:
	# Small pixel silhouettes keep the routes legible against the dotted grid.
	var key := String(id)
	if id == HOME or key.contains("village"):
		_board.draw_rect(Rect2(p + Vector2(-12, -3), Vector2(24, 16)), Color("f6da93"))
		for i in 6:
			_board.draw_rect(Rect2(p + Vector2(-3 - i * 2, -15 + i * 2), Vector2(6 + i * 4, 3)), Color("e98654"))
		_board.draw_rect(Rect2(p + Vector2(-4, 3), Vector2(8, 10)), Color("633d2b"))
	elif id in ExpeditionRoute.ROADS:
		_board.draw_rect(Rect2(p - Vector2(16, 10), Vector2(32, 20)), Color("8c9499"))
		for y in [-10, 8]:
			_board.draw_rect(Rect2(p + Vector2(-16, y), Vector2(32, 2)), GOLD)
		for x in [-14, -3, 8]:
			_board.draw_rect(Rect2(p + Vector2(x, -1), Vector2(6, 2)), Color.WHITE)
	elif key.contains("sewer"):
		_board.draw_circle(p, 15, Color("94aeb0"))
		_board.draw_circle(p, 11, Color("112428"))
		for x in [-6, 0, 6]:
			_board.draw_line(p + Vector2(x, -10), p + Vector2(x, 10), Color("94aeb0"), 3)
	else:
		var water := key.contains("brook") or key.contains("path_2")
		var leaf := Color("efa55c") if key.contains("path") else Color("9ade87")
		if key.contains("ridge") or key.contains("treetop"):
			for i in 10:
				var width := 2 + i * 2
				_board.draw_rect(Rect2(p + Vector2(-width, -16 + i * 3), Vector2(width * 2, 3)),
						Color("f5e9c3") if i < 4 else Color("789e93"))
			return
		if key.contains("orchard") or key.contains("path_3"):
			_board.draw_rect(Rect2(p + Vector2(-3, 0), Vector2(6, 16)), Color("d19f69"))
			for offset: Vector2 in [Vector2(-8, -2), Vector2(8, -2), Vector2(0, -10)]:
				_board.draw_circle(p + offset, 9, leaf)
			if key.contains("orchard"):
				for offset: Vector2 in [Vector2(-10, -2), Vector2(8, -6), Vector2(-2, -11), Vector2(2, 1)]:
					_board.draw_circle(p + offset, 3, Color("cc5141"))
			return
		for side in [-1, 1]:
			var base := p + Vector2(side * 7, 8 if water else 13)
			_board.draw_rect(Rect2(base - Vector2(2, 9), Vector2(4, 10)), Color("d19f69"))
			var height := 7 if side > 0 else 5
			for i in height:
				var width := 2 + i
				_board.draw_rect(Rect2(base - Vector2(width, (height - i) * 3 + 5), Vector2(width * 2, 3)), leaf if side > 0 else leaf.darkened(0.3))
		if water:
			_board.draw_line(p + Vector2(-14, 12), p + Vector2(14, 12), Color("86cedb"), 4)
