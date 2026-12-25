extends "res://tests/visual_smoke.gd"
## Use an isolated user directory with --fixed-fps 60.
var actor: PlayerActor
var world: Node

func _ready() -> void:
	var boot: Node = load("res://core/boot.tscn").instantiate()
	add_child(boot)
	await frames(3)
	LocalizationManager.set_language("ko",false)
	var hosting := "--host" in OS.get_cmdline_user_args()
	if hosting:
		boot._host_game(randi_range(26000,30000))
	else:
		boot.get_node("%NewGameButton").pressed.emit()
	await frames(12)
	actor = get_tree().get_first_node_in_group(&"local_player")
	if actor==null or hosting!=NetworkManager.is_multiplayer_active():
		push_error("Test world did not start")
		get_tree().quit(1)
		return
	world = actor.get_parent()
	var path := "user://cage_%s.json" % NetworkManager.local_profile_player_id()
	if FileAccess.file_exists(path):
		push_error("An isolated user directory is required for this test")
		get_tree().quit(1)
		return
	await _exercise()
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	SceneRouter.clear_presented_world()
	if hosting:
		NetworkManager.leave_game()
	var until := Time.get_ticks_msec()+350
	while Time.get_ticks_msec()<until:
		await get_tree().process_frame
	print("CAGE SMOKE failures=",failures)
	get_tree().quit(0 if failures==0 else 1)

func _key(code: Key) -> void:
	for down in [true,false]:
		var event := InputEventKey.new()
		event.physical_keycode = code
		event.pressed = down
		Input.parse_input_event(event)
		await frames(2)

func _click(point: Vector2) -> void:
	for down in [true,false]:
		var event := InputEventMouseButton.new()
		event.position = point
		event.global_position = point
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		get_viewport().push_input(event,true)
		await frames(2)

func _shot(id: String) -> void:
	if DisplayServer.get_name() != "headless":
		await capture(id)

func _exercise() -> void:
	var door := world.get_node("cage_door") as InteractionTarget
	check(not door.can_interact(actor),"door does not steal interaction at spawn")
	Input.action_press(&"move_up")
	await frames(61)
	Input.action_release(&"move_up")
	await frames(9)
	check(actor.interaction.current_target==door,"at the cage steps")
	await _shot("cage")
	await _key(KEY_E)
	var room = world.get_node_or_null("CageRoom")
	check(room!=null and LocalInputContext.is_gameplay_blocked(),"E enters personal room")
	check(get_tree().paused!=NetworkManager.is_multiplayer_active(),"only offline room pauses the world")
	if room==null or not room.get_script() or room.get("layout")==null:
		return
	await frames(8)
	await _shot("interior")
	var origin := actor.global_position
	Input.action_press(&"move_down")
	await frames(23)
	Input.action_release(&"move_down")
	await frames(4)
	check(room.feet.y>2.4 and origin==actor.global_position,"interior movement stays inside")
	await _key(KEY_E)
	check(is_instance_valid(room),"cannot leave away from the door")
	await _key(KEY_B)
	await frames(5)
	await _shot("catalog")
	check(room.editing,"build mode")
	var screen: Transform2D = room.view.get_global_transform_with_canvas()
	var count: int = room.layout.items.size()
	await _click(room.toolbar._buttons.plant.get_global_rect().get_center())
	check(room.candidate.get("kind")=="plant","catalog selects plant")
	await _key(KEY_C)
	await _key(KEY_R)
	await _shot("preview")
	await _click(screen * room.camera.unproject_position(Vector3(8.5,0,0.5)))
	check(room._issue=="UI_CAGE_DOOR_CLEAR" and room.layout.items.size()==count,"reserved doorway")
	await _shot("blocked")
	await _click(screen * room.camera.unproject_position(Vector3(3.5,0,6.5)))
	check(room.layout.items.size()==count+1,"place a plant")
	if room.layout.items.size()!=count+1:
		return
	await _click(screen * room.camera.unproject_position(Vector3(3.5,0.45,6.5)))
	check(room.moving==count,"pick by clicking the model")
	await _click(screen * room.camera.unproject_position(Vector3(4.5,0,7.5)))
	await _shot("placed")
	var expected := CageLayout.piece("plant",4,7,1,1)
	check(room.layout.items.back()==expected,"move keeps color and rotation")
	await _click(screen * room.camera.unproject_position(Vector3(4.5,0.45,7.5)))
	await _key(KEY_DELETE)
	check(room.layout.items.size()==count,"remove")
	await _key(KEY_Z)
	check(room.layout.items.back()==expected,"undo")
	await _key(KEY_B)
	Input.action_press(&"move_up")
	await frames(24)
	Input.action_release(&"move_up")
	await frames(3)
	await _key(KEY_E)
	check(not world.has_node("CageRoom") and not LocalInputContext.is_gameplay_blocked(),"E returns to doorway")
	await _key(KEY_E)
	room = world.get_node_or_null("CageRoom")
	check(room!=null and room.layout.items.back()==expected,"layout survives re-entry")
	await _key(KEY_ESCAPE)
	check(not get_tree().paused,"resume settlement")
