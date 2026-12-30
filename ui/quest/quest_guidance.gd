class_name QuestGuidance
extends RefCounted
## One local view for the map and overhead badges. Never infer another player's
## personal objectives from shared world state.
signal changed

enum Kind { OFFER, GOAL, TURN_IN }
const GLYPHS := ["!", "◆", "?"]
const COLORS := [Color("ffcf59"), Color("7ee9ff"), Color("8af2a9")]
const HOME := PlayerWorldState.SETTLEMENT_WORLD_ID
const VILLAGE := &"mouse_village_region"
const T := QuestObjectiveDefinition.ObjectiveType

var npcs: Dictionary[StringName, int] = {}
var places: Dictionary[StringName, Array] = {}
var tracked_places: Array[StringName] = []

func update(rows: Array[Dictionary], tracked: StringName) -> void:
	var previous := [npcs, places, tracked_places]
	npcs = {}
	places = {}
	tracked_places = []
	for row in rows:
		var giver: StringName = row.offer_npc if row.offer_npc != &"" else &"milo"
		var receiver: StringName = row.report_npc if row.report_npc != &"" else giver
		match row.status:
			&"AVAILABLE", &"REPEATABLE_AVAILABLE":
				_resident(giver, Kind.OFFER, row, tracked)
			&"REPORT_REQUIRED", &"REWARD_AVAILABLE":
				_resident(receiver, Kind.TURN_IN, row, tracked)
			&"IN_PROGRESS":
				for goal in row.objectives:
					if not goal.active or goal.completed:
						continue
					if goal.type == T.TALK_TO_NPC:
						_resident(goal.target_id, Kind.GOAL, row, tracked)
					elif goal.type == T.UPGRADE_FACILITY:
						_add(HOME, Kind.GOAL, row, tracked, QuestDisplay.goal(goal))
					else:
						for region in goal.regions:
							_add(region, Kind.GOAL, row, tracked, QuestDisplay.goal(goal))
	if previous != [npcs, places, tracked_places]:
		changed.emit()

func _resident(id: StringName, kind: Kind, row: Dictionary, tracked: StringName) -> void:
	if id == &"milo" and not GameSession.camp_available(&"camp_neighbors"):
		return
	npcs[id] = maxi(kind, npcs.get(id, -1))
	var region := VILLAGE if id in [VillageTradeService.KEEPER, VillageTradeService.MERCHANT] else HOME
	_add(region, kind, row, tracked, QuestDisplay.name_for(id))

func _add(region: StringName, kind: Kind, row: Dictionary, tracked: StringName, detail: String) -> void:
	var selected: bool = row.id == tracked
	var entry := {"kind": kind, "tracked": selected, "text": "%s  %s · %s" % [GLYPHS[kind], row.title, detail]}
	var entries: Array = places.get_or_add(region, [])
	if selected and region not in tracked_places:
		tracked_places.append(region)
	var rank := int(kind) + (3 if selected else 0)
	var index := 0
	for other in entries:
		if int(other.kind) + (3 if other.tracked else 0) < rank:
			break
		index += 1
	entries.insert(index, entry)

static func draw_badge(canvas: CanvasItem, center: Vector2, kind: int, font: Font, tracked := false) -> void:
	var ink := Color("17262b")
	canvas.draw_circle(center + Vector2(0, 2), 14, Color(0, 0, 0, 0.5), true, -1, true)
	canvas.draw_circle(center, 14, Color.WHITE if tracked else ink, true, -1, true)
	canvas.draw_circle(center, 12, COLORS[kind], true, -1, true)
	if kind == Kind.GOAL:
		canvas.draw_colored_polygon(PackedVector2Array([center + Vector2(0,-8), center + Vector2(6,0),
			center + Vector2(0,8), center + Vector2(-6,0)]), ink)
		canvas.draw_circle(center, 2, COLORS[kind])
	else:
		canvas.draw_string(font, center + Vector2(-10,7), GLYPHS[kind], HORIZONTAL_ALIGNMENT_CENTER, 20, 20, ink)

class Badge extends Node2D:
	var npc: StringName
	var kind := -1
	var source: QuestGuidance

	func _init(id: StringName, y: float) -> void:
		name = "QuestBadge"
		npc = id
		position.y = y
		z_index = 8

	func _ready() -> void:
		_bind.call_deferred()

	func _bind() -> void:
		if not is_inside_tree():
			return
		var ui := get_tree().get_first_node_in_group(&"quest_interface")
		if ui == null:
			return
		source = ui.guidance
		source.changed.connect(_sync)
		_sync()

	func _sync() -> void:
		kind = source.npcs.get(npc, -1)
		visible = kind >= 0
		queue_redraw()

	func _draw() -> void:
		if kind >= 0:
			QuestGuidance.draw_badge(self, Vector2.ZERO, kind, ThemeDB.fallback_font)
