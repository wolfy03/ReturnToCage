extends "res://tests/visual_smoke.gd"
## Run with a rendering display and an isolated user directory, like visual_smoke.

const Billboard := preload("res://presentation/diorama/billboard.gd")

func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Diorama smoke needs a rendering display")
		get_tree().quit(1)
		return
	var boot: Node = load("res://core/boot.tscn").instantiate()
	add_child(boot)
	await frames(3)
	QuestAchievementFixtures.established_start()
	boot.get_node("%NewGameButton").pressed.emit()
	await frames(12)
	var region := boot.get_node("%WorldLayer").get_child(0)
	await wait_for_environment(region)
	var player := get_tree().get_first_node_in_group(&"player") as PlayerActor
	var sprite := (player.player_visual() as PlayerVisual).presenter.sprite
	var stage := region.get_node("Diorama/Stage") as SubViewport
	var camera := stage.get_camera_3d()
	check(stage.has_node("Set/MeadowWind"), "crash site plants catch the wind")
	check(not stage.has_node("Set/Woodland"), "no oak scenery at the crash site")
	var textures := []
	for plant in stage.get_node("Set").get_children():
		if plant is Sprite3D:
			textures.append(plant.texture)
			if plant.texture in preload("res://presentation/diorama/scenery.gd").HERBS:
				var detail: Texture2D = plant.material_override.get_shader_parameter("foliage")
				check(detail.get_size() == plant.texture.get_size()*4, "meadow uses 4x detail at original size")
	check(preload("res://assets/decorations/forest/dandelion.png") in textures
			and preload("res://assets/decorations/forest/meadow_grass.png") in textures,
			"crash site has dandelions and tall grass")
	check(camera != null and stage.own_world_3d, "separate 3D camera and stage")
	check(stage.get_node("Set").find_children("*", "MeshInstance3D", false, false).size() >= 2, "solid terrain")
	var card: Sprite3D
	for item in stage.get_node("Set").find_children("*", "Sprite3D", false, false):
		if item is Billboard and item.source == sprite:
			card = item
	check(card != null and card.billboard == BaseMaterial3D.BILLBOARD_FIXED_Y, "player billboard")
	if card == null:
		get_tree().quit(1)
		return
	var footprint := card.get_node("ContactShadow") as MeshInstance3D
	check(footprint.is_visible_in_tree(), "player has a contact shadow")
	var floor_height := footprint.global_position.y
	var width := footprint.scale.x
	var npc_count := 0
	for item in stage.get_node("Set").get_children():
		if item is Billboard and (item.source.name == &"MiloVisual" or item.source.get_parent() is ResidentAgent):
			check(item.shadow != null and item.shadow.is_visible_in_tree(), "settlement NPC shadow")
			npc_count += 1
	check(npc_count >= 2, "Milo and walking resident projected")
	check(GroundSpace.camera_angle == 35, "default camera angle")
	for degrees: int in [27, 40, 35]:
		GroundSpace.camera_angle = degrees
		await frames(4)
		check(is_equal_approx(camera.rotation_degrees.x, -float(degrees)), "live camera angle")
		await _check_alignment(stage, card, sprite)
	await _check_free_walk(player, card)
	var start := player.global_position
	Input.action_press(&"move_right")
	await frames(95)
	Input.action_release(&"move_right")
	await frames(10)
	check(player.global_position.x > start.x + 130, "horizontal movement")
	await _check_alignment(stage, card, sprite)
	var facing := card.flip_h
	Input.action_press(&"move_left")
	await frames(12)
	Input.action_release(&"move_left")
	check(card.flip_h != facing, "facing follows presenter")
	for pressed in [true, false]:
		var jump := InputEventAction.new()
		jump.action = &"jump"
		jump.pressed = pressed
		Input.parse_input_event(jump)
		await frames(2)
	await frames(9)
	check(player.global_position.y < start.y - 20, "jump")
	check(is_equal_approx(footprint.global_position.y, floor_height) and footprint.scale.x < width,
			"jump shadow stays on ground and shrinks")
	check(footprint.material_override.get_shader_parameter("strength") > 0.84, "visible local jump shadow")
	await capture("jump_shadow")
	await _check_alignment(stage, card, sprite)
	await frames(48)
	check(player.is_on_floor(), "landing")
	check(is_equal_approx(footprint.scale.x, width), "shadow returns to full size on landing")
	player.position.x = 998
	await frames(80)
	await capture("gates")
	get_window().size = Vector2i(960, 600)
	await frames(10)
	await _check_alignment(stage, card, sprite)
	await capture("resized")
	var window := get_window()
	window.size = Vector2i(1920, 1080)
	await frames(6)
	await _check_alignment(stage, card, sprite)
	check(stage.size == Vector2i(1920, 1080), "native FHD renders once")
	window.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	await frames(6)
	await _check_alignment(stage, card, sprite)
	check(stage.size == window.content_scale_size, "base resolution stays at the selected size")
	window.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	window.size = Vector2i(960, 600)
	await frames(6)
	var context := GameSession.request_adventure_from_exit(&"forest_gate", &"forest_region")
	SceneRouter.go_to_adventure(context)
	await frames(16)
	check(not is_instance_valid(card), "old stage released on transition")
	region = boot.get_node("%WorldLayer").get_child(0)
	await wait_for_environment(region)
	stage = region.get_node("Diorama/Stage")
	var enemy_count := 0
	for item in stage.get_node("Set").find_children("*", "Sprite3D", false, false):
		if item is Billboard and item.source.get_parent() is EnemyAnimationPresenter:
			check(item.shadow != null and item.shadow.is_visible_in_tree(), "enemy contact shadow")
			enemy_count += 1
	check(enemy_count == region.get_node("SpawnPoints").get_child_count(), "all forest enemies projected")
	await capture("forest_hud")
	await _check_meadow(stage)
	await _check_ledge(get_tree().get_first_node_in_group(&"player"))
	SceneRouter.clear_presented_world()
	await frames(12)
	print("DIORAMA SMOKE %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)

func _check_meadow(stage: SubViewport) -> void:
	var wind := stage.get_node_or_null("Set/MeadowWind")
	check(wind != null, "forest has meadow wind")
	if wind == null:
		return
	var clock: Sprite3D
	for plant in stage.get_node("Set").get_children():
		if plant is Sprite3D and plant.texture == wind.CLOCK:
			clock = plant
			break
	check(clock != null, "meadow has a ripe dandelion")
	if clock == null:
		return
	var material := clock.material_override as ShaderMaterial
	var before: Vector2 = material.get_shader_parameter("meadow_sway")
	await frames(24)
	check(before != material.get_shader_parameter("meadow_sway"), "flower bend changes")
	for i in 36:
		if wind.get_child_count() > 0:
			break
		await frames(10)
	check(wind.get_child_count() in [2, 3, 4], "small seed burst at the forest entrance")
	if wind.get_child_count() == 0:
		return
	var seed := wind.get_child(0) as Sprite3D
	var start := seed.position
	await frames(82)
	check(seed.position.x > start.x and seed.modulate.a > 0.0, "tufts drift downwind")
	await capture("forest_breeze")
	await _check_brush(wind, clock)

func _check_brush(wind: Node, clock: Sprite3D) -> void:
	var actor := get_tree().get_first_node_in_group(&"local_player") as PlayerActor
	actor.health.god_mode = true
	var start := actor.global_position
	var depth := actor.movement.depth
	var center := clock.position.x / 0.01
	actor.global_position.x = center - 45
	actor.movement.depth = GroundSpace.BACK
	_key(KEY_D, true)
	await frames(19)
	check(wind._touch.get(clock, Vector2.ZERO).x > 0.35, "brush right at the back verge")
	await capture("brush_right")
	await frames(15)
	_key(KEY_D, false)
	await frames(10)
	_key(KEY_A, true)
	await frames(25)
	check(wind._touch.get(clock, Vector2.ZERO).x < -0.35, "brush left against the wind")
	await capture("brush_left")
	_key(KEY_A, false)
	await frames(66)
	check(not wind._touch.has(clock), "release restores the wind pose")
	actor.global_position.x = center
	_key(KEY_S, true)
	await frames(10)
	check(clock.material_override.get_shader_parameter("meadow_depth") > 0.02, "forward brush follows depth")
	await frames(40)
	_key(KEY_S, false)
	await frames(65)
	_key(KEY_D, true)
	await frames(9)
	check(not wind._touch.has(clock), "distant lane leaves plants alone")
	_key(KEY_D, false)
	await frames(10)
	actor.global_position = start
	actor.movement.depth = depth
	await frames(3)

func _check_alignment(stage: SubViewport, card: Sprite3D, sprite: AnimatedSprite2D) -> void:
	await RenderingServer.frame_post_draw
	check(stage.size == get_viewport().get_texture().get_image().get_size(), "stage matches output pixels")
	var projected := stage.get_camera_3d().unproject_position(card.global_position)
	var actual := (stage.get_parent() as Sprite2D).get_global_transform_with_canvas() * projected
	var expected := sprite.get_global_transform_with_canvas().origin
	check(actual.distance_to(expected) < 2.0, "camera alignment %s vs %s" % [actual, expected])
	check(card.texture == sprite.sprite_frames.get_frame_texture(sprite.animation, sprite.frame), "live animation frame")

func _key(code: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)

func _check_free_walk(player: PlayerActor, card: Sprite3D) -> void:
	var origin := player.global_position
	var motion := player.movement
	var start_z := card.position.z
	_key(KEY_W, true)
	await frames(25)
	check(motion.depth < -40 and card.position.z < start_z - 0.4, "W moves away from camera")
	check(player.is_on_floor() and player.global_position.distance_to(origin) < 1, "walking is independent of elevation")
	var presenter := (player.player_visual() as PlayerVisual).presenter
	check(presenter.sprite.animation == presenter.profile.run_animation, "depth-only running animation")
	await frames(32)
	_key(KEY_W, false)
	await frames(12)
	check(motion.depth > GroundSpace.HOUSE_Z and motion.depth < -90, "cage stops movement")
	check(player.interaction.current_target == player.get_parent().get_node("cage_door"), "cage door is reachable")
	await capture("walk_back")
	_key(KEY_S, true)
	await frames(110)
	_key(KEY_S, false)
	await frames(12)
	check(is_equal_approx(motion.depth, GroundSpace.FRONT), "S stops inside the foreground fence")
	await capture("walk_front")
	_key(KEY_W, true)
	_key(KEY_D, true)
	await frames(24)
	var speed := Vector2(player.velocity.x, motion.depth_speed).length()
	check(absf(speed - motion.speed) < 0.1 and absf(player.velocity.x + motion.depth_speed) < 0.1, "normalized diagonal")
	_key(KEY_W, false)
	_key(KEY_D, false)
	await frames(12)
	var previous_x := player.global_position.x
	_key(KEY_A, true)
	await frames(14)
	_key(KEY_A, false)
	await frames(12)
	check(player.global_position.x < previous_x and is_zero_approx(motion.depth_speed), "A and key release")
	var milo := player.get_parent().get_node("milo") as InteractionTarget
	player.global_position.x = milo.global_position.x
	await frames(3)
	check(not milo.can_interact(player) and not milo.is_in_range(player), "cannot talk across the yard")
	motion.depth = 0.0
	await frames(3)
	check(milo.can_interact(player) and milo.is_in_range(player), "approaching restores interaction")
	player.global_position = origin
	await frames(4)

func _check_ledge(player: PlayerActor) -> void:
	player.health.god_mode = true
	player.global_position.x = 466
	_key(KEY_D, true)
	await frames(24)
	_key(KEY_D, false)
	await frames(12)
	check(player.global_position.x < 520, "the WestLedge blocks the central route")
	_key(KEY_S, true)
	await frames(26)
	_key(KEY_S, false)
	_key(KEY_D, true)
	await frames(41)
	_key(KEY_D, false)
	await frames(12)
	check(player.global_position.x > 580 and player.is_on_floor(), "walk around the ledge")
	_key(KEY_W, true)
	await frames(50)
	_key(KEY_W, false)
	await frames(10)
	check(player.movement.depth > GroundSpace.LEDGE_FRONT and player.global_position.y > 510, "no entry through the side")
	player.global_position.x = 480
	_key(KEY_W, true)
	await frames(44)
	_key(KEY_W, false)
	_key(KEY_D, true)
	await frames(48)
	_key(KEY_D, false)
	await frames(12)
	check(player.movement.depth < GroundSpace.LEDGE_BACK and player.global_position.x > 560, "walk behind the ledge")
	await capture("behind_ledge")
	var sprite := (player.player_visual() as PlayerVisual).presenter.sprite
	var shadow: MeshInstance3D
	for card in player.get_parent().get_node("Diorama/Stage/Set").get_children():
		if card is Billboard and card.source == sprite:
			shadow = card.shadow
			break
	check(shadow != null, "local shadow in the forest")
	if shadow == null:
		return
	player.movement.depth = GroundSpace.LEDGE_FRONT
	player.position.y = 450
	player.velocity = Vector2.ZERO
	await frames(3)
	check(shadow.material_override.get_shader_parameter("ring") > 0.9, "ring projects at actual depth")
	await capture("ledge_ring")
	for degrees: int in [27, 40, 35]:
		GroundSpace.camera_angle = degrees
		await frames(2)
		check(is_equal_approx(shadow.global_position.y, -487.0 * 0.01 / cos(GroundSpace.PITCH) + 0.008),
				"shadow remains on the ledge after a pitch change")
	await frames(20)
	check(player.is_on_floor() and shadow.material_override.get_shader_parameter("ring") > 0.9,
			"ring stays visible after landing")
	var previous_time := GameSession.play_time_seconds
	GameSession.play_time_seconds = GameSession.DAY_SECONDS * (1.0 - GameSession.START_HOUR / 24.0)
	await frames(12)
	check(GameSession.is_night(), "night visibility fixture")
	await capture("night_standing")
	# Horizontal motion must not advance the ring ahead of the actor.
	player.position.x = 560
	_key(KEY_D, true)
	player.movement.request_jump()
	await frames(12)
	await RenderingServer.frame_post_draw
	check(absf(shadow.global_position.x / 0.01 - player.position.x) < 1, "ring follows current X during jump")
	check(absf(shadow.global_position.z / 0.01 - player.movement.depth) < 0.1, "ring follows actual Z at lip")
	await capture("night_jump")
	for tick in 60:
		if player.is_on_floor():
			break
		await get_tree().physics_frame
	_key(KEY_D, false)
	GameSession.play_time_seconds = previous_time
	await frames(16)
	# A narrow Z miss is corrected only on descent. Walking off stays possible.
	# Keep wandering enemies from becoming a second landing surface.
	for enemy in player.get_parent().find_children("*", "EnemyAgent", true, false):
		enemy.set_physics_process(false)
		enemy.collision_layer = 0
	var motion := player.movement
	for miss: float in [8, -8, 15]:
		var edge := GroundSpace.LEDGE_FRONT if miss > 0 else GroundSpace.LEDGE_BACK
		motion.depth = edge + miss
		motion.depth_speed = 0
		player.position = Vector2(640, 430)
		player.velocity = Vector2.ZERO
		await frames(4)
		var near := absf(miss) <= GroundSpace.LANDING_MARGIN
		var surface_y := 487.0 if near else 535.0
		check(is_equal_approx(shadow.global_position.y, -535.0 * 0.01 / cos(GroundSpace.PITCH) + 0.008),
				"ring stays on floor before Z correction for %s" % miss)
		await frames(32)
		check(player.is_on_floor() and absf(player.position.y + 17 - surface_y) < 1,
				"actual landing for Z offset %s at %s, depth %s" % [miss, player.position, motion.depth])
		if near:
			_key(KEY_S if miss > 0 else KEY_W, true)
			await frames(16)
			_key(KEY_S if miss > 0 else KEY_W, false)
			await frames(16)
			check(player.position.y > 510, "intentional step off isn't pulled back")
