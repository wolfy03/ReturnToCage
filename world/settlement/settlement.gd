extends Node2D

signal camp_changed

const PARK_VISUALS_SCENE := "res://world/settlement/settlement_park_visuals.tscn"
const MILO_VISUAL_SCENE := "res://world/settlement/milo.tscn"
const RESIDENT_VISUAL_SCENE := "res://world/settlement/field_mouse.tscn"
const WORKBENCH_TEXTURE := "res://assets/decorations/settlement/workbench.png"
const FLOOR_SIZE := Vector2(1500, 70)
const LEDGE_SIZE := Vector2(240, 24)
const CENTERED_LABEL_WIDTH := 280.0

## Presentation-only background preset. Kept as a plain path so the scene never
## references background textures directly and the server runtime never loads them.
@export_file("*.tres") var environment_path: String = "res://world/environment/presets/settlement_park_environment.tres"
@export var environment_loading_color: Color = Color("96cdea")
var server_runtime_mode: bool = false
var environment_presenter: EnvironmentPresenter

func configure_server_runtime(p_world_id: StringName, _region_id: StringName = &"") -> void:
	server_runtime_mode = true
	var manager := get_node_or_null("PlayerSpawnManager") as PlayerSpawnManager
	if manager != null:
		manager.world_id = p_world_id
		manager.authoritative_runtime = true
	(get_node("LootSpawnManager") as LootSpawnManager).configure_world(p_world_id)
	_remove_runtime_duplicate_services()

func _ready() -> void:
	# Client visual environment only. ServerWorldRuntime instantiates this same
	# scene with server_runtime_mode set, and must never build or load backgrounds.
	if not server_runtime_mode:
		_create_environment()
	var floor_body := WorldHelpers.add_platform(self, Vector2(700, 570), FLOOR_SIZE, Color("435047"))
	var ledge_body := WorldHelpers.add_platform(self, Vector2(650, 425), LEDGE_SIZE, Color("596451"))
	WorldHelpers.add_label(self, "SIGN_SETTLEMENT", Vector2(38, 38), Color("294530"))
	_create_exits()
	_create_cage_door()
	_refresh_camp()
	GameSession.shared_progression_changed.connect(_refresh_camp.unbind(1))
	if not server_runtime_mode:
		_create_park_visuals(floor_body, ledge_body)
	(get_node("PlayerSpawnManager") as PlayerSpawnManager).initialize_spawns()
	if not server_runtime_mode:
		add_child((load("res://presentation/diorama/diorama.tscn") as PackedScene).instantiate())
		_refresh_cage()

# Shared flags only grow during a session. A party member can earn one while
# others are still here, so add the new target on both the host and mirrors.
func _refresh_camp() -> void:
	var before := get_child_count()
	if GameSession.camp_available(&"camp_archive") and not has_node("save_post"):
		_create_save_post()
		if not server_runtime_mode:
			_center_label(WorldHelpers.add_label($save_post, "SIGN_ARCHIVE_POST", Vector2(0, -65)))
			if has_node("Diorama"):
				$Diorama.add_archive($save_post)
	if GameSession.camp_available(&"camp_storage") and not has_node("storage_chest"):
		_create_storage(to_local($PlacementMarkers/StorageChest.global_position))
	if GameSession.camp_available(&"camp_bench") and not has_node("workbench"):
		_create_facility(to_local($PlacementMarkers/Workbench.global_position))
	if GameSession.camp_available(&"camp_neighbors") and not has_node("milo"):
		_create_npc(to_local($PlacementMarkers/Milo.global_position))
	if has_node("ParkVisuals"):
		_update_trail_art()
	if before != get_child_count():
		camp_changed.emit()

# Like the room blueprint, this quest prop belongs to the local profile.
func _refresh_cage() -> void:
	if not is_inside_tree() or not has_node("Diorama/Stage/Set"):
		return
	var layout := CageLayout.new()
	layout.open(CageLayout.profile_path())
	var diorama := get_node("Diorama")
	var stage := diorama.get_node("Stage/Set")
	var previous := stage.get_node_or_null("HamsterCage")
	if previous != null:
		previous.free()
	var cage := CageModels.new().exterior(layout)
	cage.scale = Vector3(GroundSpace.CAGE_TILE, GroundSpace.CAGE_TILE*0.81, GroundSpace.CAGE_DEPTH)*diorama.UNIT
	cage.position = Vector3(GroundSpace.CAGE_CENTER*diorama.UNIT,
			-$ParkVisuals/Ground.global_position.y*diorama.RISE, GroundSpace.HOUSE_Z*diorama.UNIT)
	stage.add_child(cage)
	if has_node("lost_pen") or not layout.writable or layout.cleared != 1 or layout.has_pen:
		return
	var target := WorldHelpers.add_interaction(self, &"lost_pen", "PROMPT_CAGE_PEN",
			Vector2(1325,517), Vector2(108,50), Color.TRANSPARENT, 4)
	target.gather_depth = 12
	var model := CageModels.new().ballpoint()
	model.scale = Vector3.ONE * diorama.UNIT
	model.position = Vector3(target.position.x*diorama.UNIT,-(target.position.y+18)*diorama.RISE,target.gather_depth*diorama.UNIT)
	model.rotation.y = -0.23
	diorama.get_node("Stage/Set").add_child(model)
	var label := WorldHelpers.add_label(target,"SIGN_CAGE_PEN",Vector2(0,-42))
	_center_label(label)
	target.activated.connect(func(actor: Node) -> void:
		if not actor is PlayerActor or not actor.is_local_player() or not target.is_in_range(actor) or has_node("CageRoom"):
			return
		# Re-read after other trips indoors so recent furniture edits survive.
		layout.open(CageLayout.profile_path())
		if layout.collect_pen():
			target.enabled = false
			target.queue_free()
			model.queue_free()
			GameSession.notifications.notify_player(GameSession.get_local_player_id(),"UI_CAGE_PEN_FOUND")
	)

func _create_cage_door() -> void:
	var door := WorldHelpers.add_interaction(self, &"cage_door", "PROMPT_CAGE_ENTER",
		Vector2(GroundSpace.HOUSE_X, 514), Vector2(54, 58), Color.TRANSPARENT, 4)
	door.gather_depth = GroundSpace.HOUSE_Z + 8.0
	# The server uses the same reach check for recovery while the owner is inside.
	if server_runtime_mode:
		return
	door.activated.connect(func(actor: Node) -> void:
		if actor is PlayerActor and actor.is_local_player() and door.is_in_range(actor) \
				and not LocalInputContext.is_gameplay_blocked() and not has_node("CageRoom"):
			var room := (load("res://world/cage/cage_room.tscn") as PackedScene).instantiate()
			add_child(room)
			room.tree_exited.connect(_refresh_cage, CONNECT_ONE_SHOT | CONNECT_DEFERRED)
			actor.tree_exiting.connect(room.queue_free, CONNECT_ONE_SHOT)
	)

func _create_environment() -> void:
	environment_presenter = EnvironmentPresenter.new()
	environment_presenter.name = "EnvironmentPresenter"
	add_child(environment_presenter)
	environment_presenter.configure_from_path(environment_path, false, environment_loading_color)

func _create_park_visuals(floor_body: StaticBody2D, ledge_body: StaticBody2D) -> void:
	var scene := load(PARK_VISUALS_SCENE) as PackedScene
	if scene == null:
		return
	var art := scene.instantiate() as Node2D
	add_child(art)
	_fit_platform_art(art.get_node("Ground") as NinePatchRect, floor_body, FLOOR_SIZE)
	_fit_platform_art(art.get_node("Ledge") as NinePatchRect, ledge_body, LEDGE_SIZE)
	var ground_y := floor_body.position.y - FLOOR_SIZE.y * 0.5
	var signs := {"sewer_gate": "SIGN_SEWER", "forest_gate": "SIGN_FOREST", "field_gate": "SIGN_FIELD_GATE"}
	for gate_name: String in signs:
		var portal := art.get_node(NodePath(gate_name)) as Sprite2D
		var gate := get_node_or_null(NodePath(gate_name)) as InteractionTarget
		if gate == null:
			portal.hide()
			continue
		portal.position = Vector2(gate.position.x, ground_y)
		var color := Color.WHITE if gate.enabled else Color("d2cabe")
		_center_label(WorldHelpers.add_label(gate, signs[gate_name], Vector2(0, -78), color))
		_hide_placeholder(gate)
	_update_trail_art()

func _update_trail_art() -> void:
	# Keep both travel routes usable, without the built gate and closed field sign.
	var settled := GameSession.camp_available(&"camp_neighbors")
	$ParkVisuals/sewer_gate.visible = settled
	$ParkVisuals/field_gate.visible = settled
	$field_gate.visible = settled
	$ParkVisuals/Ladybug.visible = settled

func _fit_platform_art(patch: NinePatchRect, body: StaticBody2D, dimensions: Vector2) -> void:
	patch.position = body.position - dimensions * 0.5
	patch.size = dimensions
	_hide_placeholder(body)


func _hide_placeholder(parent: Node2D) -> void:
	for visual: Polygon2D in parent.find_children("*", "Polygon2D", false, false):
		visual.hide()


func _remove_runtime_duplicate_services() -> void:
	for child_name in ["QuestReplicationService", "SettlementReplicationService", "PlayerItemReplicationService"]:
		var service := get_node_or_null(child_name)
		if service != null:
			remove_child(service)
			service.free()

func _create_npc(milo_position: Vector2) -> void:
	var target := WorldHelpers.add_interaction(self, &"milo", "PROMPT_TALK_TO", milo_position, Vector2(42, 62), Color("a8b37b"), 3)
	target.prompt_args = {"npc": &"milo"}
	if not server_runtime_mode:
		var milo_scene := load(MILO_VISUAL_SCENE) as PackedScene
		target.add_child(milo_scene.instantiate())
		_hide_placeholder(target)
		_center_label(WorldHelpers.add_label(target, "SIGN_MILO", Vector2(0, -70)))
		target.add_child(QuestGuidance.Badge.new(&"milo", -90))

	# A conversation is a request: the host approves TALK and then the one quest
	# step this player's view allows. Runtime actors take no local input, so the
	# server runtime copy of Milo is only the host's reach check.
	target.activated.connect(func(actor: Node) -> void:
		if server_runtime_mode:
			return
		var interface := get_tree().get_first_node_in_group(&"quest_interface") as QuestInterface
		if interface != null and actor is PlayerActor and interface.open_resident(target, actor):
			return
		var service := get_tree().get_first_node_in_group(&"quest_replication_service") as QuestReplicationService
		if service != null:
			service.request_npc_conversation(&"milo", &"sewer_supplies")
	)
	var resident := ResidentAgent.new()
	resident.position = to_local($PlacementMarkers/ResidentStart.global_position)
	var patrol_points: Array[Vector2] = []
	for point in $PlacementMarkers/ResidentPatrol.get_children():
		if point is Marker2D:
			patrol_points.append(point.global_position)
	resident.configure(patrol_points)
	var shape := CollisionShape2D.new()
	var rectangle := RectangleShape2D.new(); rectangle.size = Vector2(22,32); shape.shape = rectangle
	resident.add_child(shape)
	if not server_runtime_mode:
		var visual := load(RESIDENT_VISUAL_SCENE) as PackedScene
		resident.add_child(visual.instantiate())
	add_child(resident)
	# Some players may already be here when the residents arrive.
	for child in get_children():
		if child is PlayerActor:
			resident.add_collision_exception_with(child)
			child.add_collision_exception_with(resident)
	# Both bodies use the terrain layer. Exempt only the resident/player pair.
	child_entered_tree.connect(func(child: Node) -> void:
		if child is PlayerActor:
			resident.add_collision_exception_with(child)
			child.add_collision_exception_with(resident)
	)
	child_exiting_tree.connect(func(child: Node) -> void:
		if child is PlayerActor:
			resident.remove_collision_exception_with(child)
			child.remove_collision_exception_with(resident)
	)

func _create_facility(workbench_position: Vector2) -> void:
	var level: int = GameSession.settlement.facility_levels.get(&"workbench", 0)
	var definition := ContentRegistry.get_definition(&"workbench") as FacilityDefinition
	var data := definition.get_level_data(level)
	var color := data.appearance_color if data != null else Color("795548")
	var target := WorldHelpers.add_interaction(self, &"workbench", "PROMPT_USE_WORKBENCH", workbench_position, Vector2(90 + level * 24, 52 + level * 10), color, 2)
	if not server_runtime_mode:
		_create_workbench_visual(target)
	_bind_station(target, StatusMenu.Page.WORKBENCH)

func _create_storage(at: Vector2) -> void:
	var target := WorldHelpers.add_interaction(self, &"storage_chest", "PROMPT_USE_STORAGE", at, Vector2(88, 52), Color("905635"), 2)
	_bind_station(target, StatusMenu.Page.STORAGE)
	if server_runtime_mode:
		return
	_hide_placeholder(target)
	var sprite := Sprite2D.new()
	sprite.name = "StorageVisual"
	sprite.texture = load("res://assets/decorations/settlement/storage_chest.svg") as Texture2D
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	sprite.scale = Vector2.ONE * 0.30
	sprite.position.y = -20
	target.add_child(sprite)
	_center_label(WorldHelpers.add_label(target, "HUD_STORAGE", Vector2(0, -94)))

func _bind_station(target: InteractionTarget, page: int) -> void:
	target.activated.connect(func(actor: Node) -> void:
		if not actor is PlayerActor or not actor.is_local_player() or not target.is_in_range(actor):
			return
		var hud := get_tree().get_first_node_in_group(&"hud")
		if hud != null:
			hud.status_menu.open(page)
	)

func _create_workbench_visual(target: InteractionTarget) -> void:
	var sprite := Sprite2D.new()
	sprite.name = "WorkbenchVisual"
	sprite.texture = load(WORKBENCH_TEXTURE) as Texture2D
	sprite.hframes = 2
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	sprite.scale = Vector2(0.36, 0.31)
	# Both frames share a baseline 113 texture pixels below the frame center.
	sprite.position.y = 10.0 - 113.0 * sprite.scale.y
	target.add_child(sprite)
	_hide_placeholder(target)
	var label := _center_label(WorldHelpers.add_label(target, "SIGN_WORKBENCH", Vector2.ZERO))
	var refresh := _refresh_workbench.bind(sprite, label)
	GameSession.settlement_state_changed.connect(refresh.unbind(1))
	refresh.call()

## A caption centered over its parent at any length, so it stays centered when
## the language (and so the text width) changes.
static func _center_label(label: Label) -> Label:
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.size.x = CENTERED_LABEL_WIDTH
	label.position.x = -CENTERED_LABEL_WIDTH * 0.5
	return label

func _refresh_workbench(sprite: Sprite2D, label: Label) -> void:
	var level: int = GameSession.settlement.facility_levels.get(&"workbench", 0)
	sprite.frame = 1 if level > 0 else 0
	label.position.y = -85.0 if level > 0 else -60.0

func _create_exits() -> void:
	_create_region_exit(&"sewer_gate", &"sewer_region", Vector2(865, 510), Color("264653"))
	_create_region_exit(&"forest_gate", &"forest_region", Vector2(1010, 510), Color("3f6b3a"))
	var field := WorldHelpers.add_interaction(self, &"field_gate", "PROMPT_FIELD_GATE_LOCKED", Vector2(1160, 510), Vector2(100, 90), Color("4b4b4b"), 1)
	field.enabled = false

func _create_region_exit(exit_id: StringName, region_id: StringName, at: Vector2, color: Color) -> void:
	var data := ContentRegistry.get_definition(exit_id) as SettlementExitDefinition
	if data == null:
		push_error("Missing settlement exit: %s" % exit_id)
		return
	var target := WorldHelpers.add_interaction(self, data.id, "PROMPT_EXIT", at, Vector2(96, 90), color, 5)
	target.prompt_args = _exit_prompt_args(data)
	target.activated.connect(func(actor: Node) -> void:
		var result := NetworkManager._begin_player_world_transition(actor.peer_id, data.id, region_id) if server_runtime_mode and actor is PlayerActor else NetworkManager.request_enter_region(data.id, region_id)
		GameSession.last_message = result.message
	)

## "<action> - <exit name>", both from the exit's content text.
static func _exit_prompt_args(data: SettlementExitDefinition) -> Dictionary:
	return {"action": ContentText.key(data, &"prompt"), "exit": data.id}

func _create_save_post() -> void:
	var post := WorldHelpers.add_interaction(self, &"save_post", "PROMPT_SAVE_GAME", Vector2(85, 520), Vector2(60, 70), Color("486581"), 2)
	post.activated.connect(func(_actor: Node) -> void: SaveManager.save_game())
