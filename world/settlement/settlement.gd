extends Node2D

const PARK_VISUALS_SCENE := "res://world/settlement/settlement_park_visuals.tscn"
const FLOOR_SIZE := Vector2(1500, 70)
const LEDGE_SIZE := Vector2(240, 24)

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
	WorldHelpers.add_label(self, "SIGN_MILO", Vector2(255, 455))
	WorldHelpers.add_label(self, "SIGN_WORKBENCH", Vector2(500, 465))
	WorldHelpers.add_label(self, "SIGN_SEWER", Vector2(800, 455))
	WorldHelpers.add_label(self, "SIGN_FOREST", Vector2(976, 455))
	WorldHelpers.add_label(self, "SIGN_FIELD_GATE", Vector2(1110, 455), Color("a7a7a7"))
	_create_npc()
	_create_facility()
	_create_exits()
	_create_save_post()
	if not server_runtime_mode:
		_create_park_visuals(floor_body, ledge_body)
	(get_node("PlayerSpawnManager") as PlayerSpawnManager).initialize_spawns()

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
	for gate_name: String in ["sewer_gate", "forest_gate", "field_gate"]:
		var portal := art.get_node(NodePath(gate_name)) as Sprite2D
		var gate := get_node_or_null(NodePath(gate_name)) as InteractionTarget
		if gate == null:
			portal.hide()
			continue
		portal.position = Vector2(gate.position.x, ground_y)
		_hide_placeholder(gate)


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

func _create_npc() -> void:
	var target := WorldHelpers.add_interaction(self, &"milo", "PROMPT_TALK_TO", Vector2(300, 525), Vector2(42, 62), Color("a8b37b"), 3)
	target.prompt_args = {"npc": &"milo"}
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
	resident.position = Vector2(340, 530)
	resident.configure([Vector2(340,530), Vector2(520,530), Vector2(620,395)])
	var shape := CollisionShape2D.new()
	var rectangle := RectangleShape2D.new(); rectangle.size = Vector2(22,32); shape.shape = rectangle
	resident.add_child(shape)
	var visual := Polygon2D.new(); visual.polygon = PackedVector2Array([-12,-14,12,-14,12,14,-12,14]); visual.color = Color("b2a17f"); resident.add_child(visual)
	add_child(resident)

func _create_facility() -> void:
	var level: int = GameSession.settlement.facility_levels.get(&"workbench", 0)
	var data := (ContentRegistry.get_definition(&"workbench") as FacilityDefinition).get_level_data(level)
	var color := data.appearance_color if data != null else Color("795548")
	var target := WorldHelpers.add_interaction(self, &"workbench", "PROMPT_UPGRADE_WORKBENCH", Vector2(540, 525), Vector2(90 + level * 24, 52 + level * 10), color, 2)
	target.activated.connect(func(_actor: Node) -> void:
		var service := get_tree().get_first_node_in_group(&"settlement_replication_service") as SettlementReplicationService
		if service != null:
			service.request_upgrade_facility(&"workbench")
	)

func _create_exits() -> void:
	var sewer_data := ContentRegistry.get_definition(&"sewer_gate") as SettlementExitDefinition
	var sewer := WorldHelpers.add_interaction(self, sewer_data.id, "PROMPT_EXIT", Vector2(865, 510), Vector2(96, 90), Color("264653"), 5)
	sewer.prompt_args = _exit_prompt_args(sewer_data)
	sewer.activated.connect(func(actor: Node) -> void:
		var result := NetworkManager._begin_player_world_transition(actor.peer_id, sewer_data.id, &"sewer_region") if server_runtime_mode and actor is PlayerActor else NetworkManager.request_enter_region(sewer_data.id, &"sewer_region")
		GameSession.last_message = result.message
	)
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
	WorldHelpers.add_label(self, "SIGN_ARCHIVE_POST", Vector2(30, 455))
	var post := WorldHelpers.add_interaction(self, &"save_post", "PROMPT_SAVE_GAME", Vector2(85, 520), Vector2(60, 70), Color("486581"), 2)
	post.activated.connect(func(_actor: Node) -> void: SaveManager.save_game())
