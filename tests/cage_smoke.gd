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
	var authority := NetworkManager.authoritative_actor(actor.peer_id)
	var service := get_tree().get_first_node_in_group(&"settlement_replication_service") as SettlementReplicationService
	authority.player_state().set_health(50)
	service.request_cage_recovery(&"bed")
	check(authority.health.current_health==50,"cannot recover away from cage")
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
	check(room.avatar.get_node("ContactShadow").is_visible_in_tree(), "indoor contact shadow")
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
	if DisplayServer.get_name() != "headless":
		get_window().size = Vector2i(1920, 1080)
		await frames(6)
		check(room.stage.size == Vector2i(1920, 1080), "room follows native FHD")
		get_window().size = Vector2i(960, 600)
		await frames(6)
		check(room.stage.size == Vector2i(960, 540), "room excludes margins after resizing")
	var screen: Transform2D = room.view.get_global_transform_with_canvas()
	screen = screen.scaled_local(room.view.size / Vector2(room.stage.size))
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
			var personal := GameSession.progression.get_personal_progression(GameSession.get_local_player_id())
			var available: int = GameSession.perks().points(personal).available
			await _click(debug.perk_plus.get_global_rect().get_center())
			check(GameSession.perks().points(personal).available == available + 1, "debug adds one point")
			await _click(debug.perk_minus.get_global_rect().get_center())
			check(GameSession.perks().points(personal).available == available, "debug removes one point")
			check(not GameSession.can_upgrade_facility(&"workbench"), "workbench normally requires scrap")
			await _click(debug.ignore_materials.get_global_rect().get_center())
			await _shot("debug")
			check(GameSession.can_upgrade_facility(&"workbench"), "free workbench")
			await _click(debug.upgrade_workbench.get_global_rect().get_center())
			check(GameSession.settlement.facility_levels.get(&"workbench", 0) == 1, "debug upgrades workbench without scrap")
			check(not GameSession.upgrade_facility(&"workbench") and GameSession.progression.unlocked_flags.has(&"basic_crafting"), "level cap and unlocks preserved")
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
	await _click(buttons.waterer.get_global_rect().get_center())
	check(buttons.craft.disabled and buttons.deploy.disabled,"waterer requires materials")
	check(GameSession.settlement.secure_loot([ItemStack.new(&"rusty_scrap",2),ItemStack.new(&"water_drop",1)]).success,"secure waterer ingredients")
	await frames(3)
	await _shot("waterer_recipe")
	await _click(buttons.craft.get_global_rect().get_center())
	check(room.layout.available("waterer")==1 and storage.count(&"rusty_scrap")==0 and storage.count(&"water_drop")==0,"waterer recipe charges once")
	await _click(buttons.deploy.get_global_rect().get_center())
	await _key(KEY_R)
	await _key(KEY_C)
	await _click(screen * room.camera.unproject_position(Vector3(12.5,0,4.5)))
	var waterer := CageLayout.piece("waterer",12,4,1,1)
	check(room.layout.items==[expected,waterer] and room.layout.available("waterer")==0,"place rotated bottle")
	await _key(KEY_B)
	Input.action_press(&"move_up")
	await frames(24)
	Input.action_release(&"move_up")
	await frames(3)
	await _key(KEY_E)
	check(not world.has_node("CageRoom") and not LocalInputContext.is_gameplay_blocked(),"E returns to doorway")
	await _key(KEY_E)
	room = world.get_node_or_null("CageRoom")
	check(room!=null and room.layout.items==[expected,waterer],"layout survives re-entry")
	if room==null or room.layout.items.size()!=2: return
	room.feet = Vector2(12.5,6.45)
	room._find_targets()
	await frames(3)
	await _key(KEY_E)
	await frames(41)
	check(room._activity!=null and room._activity.kind=="waterer" and room.camera.basis.z.dot(room._models[1].basis.z)>0.8,"drink at rotated bottle")
	await _shot("waterer_rotated")
	await _key(KEY_E)
	room.feet = Vector2(8,1.5)
	room.layout.remove(1)
	if OS.is_debug_build():
		check(room.layout.available("dish")==1,"unplaced furniture survives re-entry")
	room = await _restoration(room)
	if room == null:
		return
	await _activities(room)
	await _key(KEY_ESCAPE)
	check(not get_tree().paused,"resume settlement")
	await frames(6)
	var models := world.get_node("Diorama/Stage/Set/HamsterCage/Contents/Furniture")
	check(models.get_child_count()==CageLayout.ITEMS.size(),"all placed furniture visible outdoors")
	check(models.get_child(8).get_node("Moving").visible and models.get_child(11).scale.y<0.1,"outdoor switch states")
	await _shot("furnished_exterior")
	check(GameSession.player.health==authority.health.max_health and GameSession.player.survival.hunger>99 and GameSession.player.survival.thirst>99,"vitals retained on return")

func _restoration(room: Node) -> Node:
	var storage := GameSession.settlement.storage
	room._command("restore")
	check(room.layout.cleared == 0, "insufficient materials leave the original floor")
	GameSession.settlement.secure_loot([ItemStack.new(&"rusty_scrap",6),ItemStack.new(&"tree_bark",2),ItemStack.new(&"moss_fiber",4)])
	await frames(4)
	await _key(KEY_F)
	check(room.layout.cleared == 1 and storage.count(&"rusty_scrap")==4 and storage.count(&"tree_bark")==0, "clear wheel for exact cost")
	await _shot("wheel_cleared")
	await _key(KEY_ESCAPE)
	await frames(6)
	var outside := world.get_node("Diorama/Stage/Set/HamsterCage/Contents/Furniture")
	check(outside.get_child_count()==1 and outside.get_child(0).position==Vector3(4.5,0,7.5), "exterior refreshes placed plant after removal")
	await _shot("tidy_exterior")
	var pen := world.get_node_or_null("lost_pen") as InteractionTarget
	check(pen != null, "pen appears beyond field gate")
	if pen == null:
		return null
	var authority := NetworkManager.authoritative_actor(actor.peer_id)
	authority.global_position = pen.global_position
	authority.movement.depth = pen.gather_depth
	await frames(45)
	await _shot("lost_pen")
	await _key(KEY_E)
	check(not world.has_node("lost_pen"), "take the quest pen")
	authority.global_position = Vector2(GroundSpace.HOUSE_X,517)
	authority.movement.depth = GroundSpace.HOUSE_Z + 29
	await frames(35)
	await _key(KEY_E)
	room = world.get_node_or_null("CageRoom")
	check(room != null and room.layout.has_pen, "carry pen home")
	if room == null:
		return null
	await _key(KEY_F)
	check(room.layout.cleared==2 and not room.layout.has_pen, "pry loose grille")
	await _key(KEY_F)
	check(room.layout.size == Vector2i(24,12) and room.layout.repaired==0 and storage.count(&"rusty_scrap")==0 and storage.count(&"moss_fiber")==0, "clear debris independently")
	await _key(KEY_G)
	check(room.layout.repaired == 0, "missing shell materials")
	GameSession.settlement.secure_loot([ItemStack.new(&"rusty_scrap",7), ItemStack.new(&"tree_bark",4), ItemStack.new(&"moss_fiber",5)])
	await frames(3)
	for rank in range(1,4):
		await _key(KEY_G)
		check(room.layout.repaired == rank and room.layout.cleared == 3, "repair only the shell")
		await _key(KEY_ESCAPE)
		await frames(6)
		await _shot("repair_%d" % rank)
		await _key(KEY_E)
		room = world.get_node_or_null("CageRoom")
		if room == null:
			check(false, "re-enter repaired cage")
			return null
	check(room.layout.size == Vector2i(32,15) and storage.count(&"rusty_scrap")==0 and storage.count(&"tree_bark")==0 and storage.count(&"moss_fiber")==0, "repair costs and final size")
	await _key(KEY_B)
	await _shot("restored")
	await _key(KEY_B)
	return room

func _activities(room: Node) -> void:
	var layout: CageLayout = room.layout
	var authority := NetworkManager.authoritative_actor(actor.peer_id)
	var survival := authority.survival
	survival.drain_paused = true
	survival.set_values(40,65)
	authority.player_state().set_health(50)
	layout.remove(0)
	var positions := [Vector2i(1,1), Vector2i(5,1), Vector2i(10,1), Vector2i(13,1),
		Vector2i(4,5), Vector2i(1,5), Vector2i(9,5), Vector2i(13,5),
		Vector2i(1,8), Vector2i(4,8), Vector2i(7,8), Vector2i(12,8), Vector2i(7,5)]
	for kind: String in CageLayout.ITEMS:
		var pos: Vector2i = positions[layout.items.size()]
		layout.grant(kind)
		check(layout.place(CageLayout.piece(kind,pos.x,pos.y,0,layout.items.size()%5),-1,room.feet),"fixture "+kind)
	room._refresh_models()
	for i in layout.items.size():
		var item := layout.items[i]
		var rect := Rect2(CageLayout.bounds(item))
		var stand := Vector2(rect.get_center().x,minf(9.55,rect.end.y+0.45))
		room.feet = stand
		room._find_targets()
		await frames(3)
		check(room._nearby.front()==i and room._marker.visible,"prompt "+item.kind)
		if item.kind=="bed": await _shot("use")
		if item.kind=="waterer":
			await _key(KEY_E)
			await frames(30)
			await _key(KEY_ESCAPE)
			check(survival.thirst==65,"no water before the first swallow")
		if item.kind in ["bed","dish"]:
			await _key(KEY_E)
			await frames(20)
			await _key(KEY_ESCAPE)
			check(GameSession.player.health==(50.0 if item.kind=="bed" else authority.health.max_health) and survival.hunger==40,"early cancel grants nothing "+item.kind)
		await _key(KEY_E)
		check(room._activity != null and room._activity.kind==item.kind,"interact "+item.kind)
		if room._activity==null: return
		var model: Node3D = room._models[i]
		if item.kind=="wheel": await _shot("wheel_start")
		await frames(145 if item.kind=="wheel" else (97 if item.kind=="bed" else 79))
		await _shot("use_"+item.kind)
		match item.kind:
			"waterer":
				check(survival.thirst==75 and survival.hunger==100,"one sip restores only thirst")
				await _key(KEY_E)
				await frames(62)
				check(survival.thirst==75,"interrupted drinking stops recovery")
				survival.set_values(100,40)
				await _key(KEY_E)
				await frames(43)
				await _shot("waterer_sip")
				await frames(6)
				await _shot("waterer_swallow")
				await frames(167)
				check(room._activity==null and survival.thirst==70,"three sips then stop")
				survival.set_values(100,98)
				await _key(KEY_E)
				await frames(60)
				check(survival.thirst==survival.config.max_thirst,"drinking caps at maximum")
			"bed":
				check(room.avatar.animation==&"save_sleep" and room.avatar.frame>=4,"sleep pose")
				check(GameSession.player.health==55 and survival.hunger==40,"sleep restores only health once per second")
				await frames(60)
				check(GameSession.player.health==60,"sleep continues healing")
				await _key(KEY_E)
				await frames(70)
				check(GameSession.player.health==60,"waking stops healing")
				authority.player_state().set_health(authority.health.max_health-2)
				await _key(KEY_E)
				await frames(65)
				check(GameSession.player.health==authority.health.max_health,"sleep caps at maximum")
			"dish":
				check(survival.hunger==50 and survival.thirst==65,"first bite restores hunger only")
				await _key(KEY_E)
				await frames(72)
				check(survival.hunger==50,"interrupted meal grants no extra bites")
				await _key(KEY_E)
				await frames(215)
				check(room._activity==null and GameSession.player.survival.hunger==80,"three bites then auto finish")
				survival.set_values(survival.config.max_hunger-2,65)
				await _key(KEY_E)
				await frames(64)
				check(survival.hunger==survival.config.max_hunger and survival.thirst==65,"dish caps at maximum")
			"wheel": check(room._activity.turns>1.0 and model.get_node("Moving").rotation.z!=0,"wheel revolves")
			"house": check(not room.avatar.visible,"hidden hamster")
			"lamp": check(model.get_node("Glow").visible,"lamp switched on")
			"fence":
				check(layout.can_walk(rect.get_center()),"lowered gate is passable")
				Input.action_press(&"move_up")
				await frames(12)
				Input.action_release(&"move_up")
				await frames(2)
				await _key(KEY_E)
				check(room._activity==null and layout.can_walk(room.feet),"can't close on hamster")
				stand = room.feet
		if room._activity!=null:
			await _key(KEY_E)
		check(room._activity==null and room.feet==stand and room.avatar.visible and room.avatar.animation==&"idle","stop "+item.kind)
		await frames(2)
	var restored := CageLayout.new()
	survival.drain_paused = false
	restored.open("user://cage_%s.json" % NetworkManager.local_profile_player_id())
	check(restored.items==layout.items and restored.items[7].active and restored.items[8].active and restored.items[11].active,"restore switches")
	room.feet = Vector2(7.45,1.4)
	room._find_targets()
	await frames(3)
	check(room._nearby.front()==-1,"exit has priority")
	await _key(KEY_TAB)
	await _key(KEY_E)
	check(room._activity!=null and room._activity.kind=="wheel","cycle from door to wheel")
	await _key(KEY_B)
	check(room.editing and room._activity==null,"editing stops activity")
	await _key(KEY_E)
	check(room._activity==null and room.editing,"E disabled in build mode")
	await _key(KEY_B)
	for turn in [1,2,3]:
		var rotated := CageLayout.piece("wheel",5,1,turn,1)
		check(layout.place(rotated,1,room.feet),"rotate wheel")
		room._refresh_models()
		room.feet = Vector2(4.6,1.45)
		room._find_targets()
		Input.action_press(&"move_right")
		await frames(3)
		Input.action_release(&"move_right")
		await frames(2)
		await _key(KEY_E)
		await frames(62)
		check(room._activity!=null and room._activity.kind=="wheel","rotated wheel reachable")
		if room._activity==null: return
		check(room.camera.basis.z.dot(room._models[1].basis.z)>0.8,"camera aligned with rotated wheel")
		if turn==2: await _shot("turned")
		if turn==1:
			Input.action_press(&"move_down")
			await frames(3)
			Input.action_release(&"move_down")
		else:
			await _key(KEY_ESCAPE)
		check(room._activity==null and not room.is_queued_for_deletion(),"movement or escape ends use without leaving")
