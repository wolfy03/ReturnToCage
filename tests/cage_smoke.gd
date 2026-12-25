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
	var buttons: Dictionary = room.toolbar._buttons
	await _click(buttons.plant.get_global_rect().get_center())
	check(buttons.craft.disabled and buttons.deploy.disabled and room.candidate.is_empty(),"empty storage blocks craft and placement")
	var storage := GameSession.settlement.storage
	check(GameSession.settlement.secure_loot([ItemStack.new(&"clean_pebble",2)]).success,"secure field loot")
	room._command("craft")
	await frames(2)
	check(storage.count(&"clean_pebble")==2 and room.layout.available("plant")==0,"insufficient cost rejected even if UI bypassed")
	await _shot("materials")
	check(GameSession.settlement.secure_loot([ItemStack.new(&"moss_fiber",2)]).success,"secure remaining material")
	await frames(3)
	check(not buttons.craft.disabled,"crafting unlocks when both ingredients are available")
	await _click(buttons.craft.get_global_rect().get_center())
	check(storage.count(&"clean_pebble")==1 and storage.count(&"moss_fiber")==0,"recipe spends the exact cost")
	check(not buttons.deploy.disabled and room.layout.available("plant")==1,"owned plant available")
	await _shot("crafted")
	await _click(buttons.deploy.get_global_rect().get_center())
	check(room.candidate.get("kind")=="plant","preview crafted plant")
	await _key(KEY_C)
	await _key(KEY_R)
	await _shot("preview")
	await _click(screen * room.camera.unproject_position(Vector3(8.5,0,0.5)))
	check(room._issue=="UI_CAGE_DOOR_CLEAR" and room.layout.items.size()==count,"reserved doorway")
	await _shot("blocked")
	await _click(screen * room.camera.unproject_position(Vector3(3.5,0,6.5)))
	check(room.layout.items.size()==count+1 and room.layout.available("plant")==0,"place a plant")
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
	check(room.layout.items.size()==count and room.layout.available("plant")==1,"remove")
	await _key(KEY_Z)
	check(room.layout.items.back()==expected and room.layout.available("plant")==0,"undo")
	if OS.is_debug_build():
		await _click(buttons.dish.get_global_rect().get_center())
		await _key(KEY_F10)
		var debug = find_child("DebugPanel",true,false)
		check(debug != null and debug.panel.visible,"debug panel opens inside cage")
		if debug != null and debug.panel.visible:
			await _click(debug.ignore_materials.get_global_rect().get_center())
			await _shot("debug")
			check(GameSession.debug_ignore_materials and not buttons.craft.disabled,"debug allows missing ingredients")
			await _click(buttons.craft.get_global_rect().get_center())
			check(room.layout.available("dish")==1 and storage.count(&"clean_pebble")==1,"debug leaves existing materials untouched")
			var before := GameSession.player.inventory.count(&"health_potion")
			check(GameSession.craft(&"health_potion_recipe").success and GameSession.player.inventory.count(&"health_potion")==before+1,"debug also crafts bag items")
			check(GameSession.craft(&"field_gear_recipe").success,"debug crafts equipment")
			await _click(debug.ignore_materials.get_global_rect().get_center())
			await _key(KEY_F10)
			check(buttons.craft.disabled and not GameSession.craft(&"health_potion_recipe").success,"normal rules restored")
			await _click(buttons.deploy.get_global_rect().get_center())
			check(room.candidate.get("kind")=="dish","debug item can be placed after returning to normal costs")
			await _key(KEY_ESCAPE)
			check(room.layout.available("dish")==1,"cancel retains crafted furniture")
	await _key(KEY_B)
	Input.action_press(&"move_up")
	await frames(24)
	Input.action_release(&"move_up")
	await frames(3)
	await _key(KEY_E)
	check(not world.has_node("CageRoom") and not LocalInputContext.is_gameplay_blocked(),"E returns to doorway")
	await _key(KEY_E)
	room = world.get_node_or_null("CageRoom")
	check(room!=null and room.layout.items==[expected],"layout survives re-entry")
	if OS.is_debug_build():
		check(room.layout.available("dish")==1,"unplaced furniture survives re-entry")
	await _key(KEY_ESCAPE)
	check(not get_tree().paused,"resume settlement")
