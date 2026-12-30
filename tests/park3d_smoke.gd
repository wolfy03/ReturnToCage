extends Node
## Rendered walk through the 3D park. Run with a window and an isolated user
## folder; pass `-- --shots=<folder>` to keep the pictures.
## Real actions drive the hero, so a pass means the park can be played.

var app: ParkApp
var world: ParkWorld
var hero: ParkHero
var failures := 0
var _folder := ""

func _ready() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--shots="):
			_folder = argument.trim_prefix("--shots=")
	_run.call_deferred()

func check(ok: bool, what: String) -> void:
	print("PARK SMOKE %s: %s" % ["ok" if ok else "FAIL", what])
	failures += int(not ok)

func frames(count: int) -> void:
	for i in count:
		await get_tree().physics_frame

func hold(actions: Array, count: int) -> void:
	for action: StringName in actions:
		Input.action_press(action)
	await frames(count)
	for action: StringName in actions:
		Input.action_release(action)

func press(action: StringName) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	Input.parse_input_event(event)
	await frames(2)
	event = event.duplicate()
	event.pressed = false
	Input.parse_input_event(event)
	await frames(1)

func put(at: Vector3, yaw: float = 0.0, pitch: float = -0.2) -> void:
	hero.global_position = at
	hero.velocity = Vector3.ZERO
	hero.mode = ParkHero.Mode.AIR
	hero.stamina = hero.max_stamina
	world.camera.look(yaw, pitch)
	world.camera.global_position = at + Vector3.UP * 1.15
	await frames(20)

func shot(label: String) -> void:
	if _folder.is_empty() or DisplayServer.get_name() == "headless":
		return
	for i in 3:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_folder.path_join("p_%s.png" % label))

func _run() -> void:
	LocalizationManager.set_language("ko", false)
	app = preload("res://park3d/park_app.tscn").instantiate()
	app.save_path = "user://park3d_smoke.json"
	app.capture_mouse = false
	get_window().unfocusable = true
	add_child(app)
	await frames(3)
	await shot("title")
	var started := Time.get_ticks_msec()
	app.enter(ParkState.new(ParkLayout.new()))
	print("PARK SMOKE load %d ms" % (Time.get_ticks_msec() - started))
	world = app.world
	hero = world.hero
	await frames(40)
	check(hero.is_on_floor(), "the hero lands at the start")
	await shot("start")
	await _places()
	await _walk()
	await _gather_and_talk()
	await _climb()
	await _glide()
	await _swim()
	await _build()
	await _views()
	check(app.save(), "the park saves")
	app.leave_park()
	await frames(3)
	app.continue_game()
	await frames(5)
	check(app.world != null and app.world.state.structures.size() == 5, "the saved house comes back")
	app.queue_free()
	await frames(3)
	print("PARK SMOKE %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	get_tree().quit(int(failures > 0))

## Every acorn must rest on something and every gather spot must be open.
func _places() -> void:
	var space := world.get_world_3d().direct_space_state
	var ball := SphereShape3D.new()
	ball.radius = 0.25
	var floating := []
	var buried := []
	for target in world._targets:
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = ball
		query.transform.origin = target.at + Vector3.UP * (0.4 if target.kind != &"acorn" else 0.0)
		query.collision_mask = 1
		if not space.intersect_shape(query, 1).is_empty():
			buried.append(target.id)
		if target.kind == &"acorn" and space.intersect_ray(PhysicsRayQueryParameters3D.create(target.at, target.at + Vector3.DOWN * 1.8, 1)).is_empty():
			floating.append(target.id)
	check(floating.is_empty(), "acorns rest on something %s" % [floating])
	check(buried.is_empty(), "nothing is buried %s" % [buried])

func _walk() -> void:
	await put(world.layout.on_ground(Vector2(14, 78), 0.3), 0.0)
	var from := hero.global_position
	await hold([&"move_up"], 40)
	var walked := from.distance_to(hero.global_position)
	check(from.z - hero.global_position.z > 2.5, "W walks away from the camera")
	from = hero.global_position
	await hold([&"move_up", &"dodge"], 40)
	check(from.distance_to(hero.global_position) > walked * 1.3, "running is faster than walking")
	check(hero.stamina < hero.max_stamina, "running costs stamina")
	await press(&"jump")
	await frames(8)
	check(hero.mode == ParkHero.Mode.AIR and hero.velocity.y > 0.0, "jump leaves the ground")
	await shot("jump")

func _gather_and_talk() -> void:
	var id := &"twig_0"
	await put(world.layout.nodes[id].at + Vector3(0.9, 0.4, 0.9), 0.7)
	check(not world.focus.is_empty(), "a twig pile can be reached")
	await shot("gather")
	for i in 2:
		await press(&"interact")
		await frames(24)
	check(world.state.items[ParkRules.WOOD] == 2, "two strikes gather bark")
	var npc := ParkRules.NPCS[&"hazel"].at as Vector2
	await put(world.layout.on_ground(npc + Vector2(0.4, 1.7), 0.3), 0.35)
	await press(&"interact")
	await frames(30)
	check(app.hud.is_open() and world.state.quests.has(&"wood"), "talking to Hazel starts the first task")
	await shot("talk")
	await press(&"interact")
	check(not app.hud.is_open(), "the same key closes the talk")
	for item in ParkRules.ITEMS:
		world.state.items[item] = 60
	world.state.items_changed.emit()
	await press(&"open_inventory")
	await frames(4)
	await shot("craft")
	await press(&"open_inventory")
	for tool: StringName in ParkRules.TOOLS:
		check(world.state.craft(tool).success, "%s is crafted" % tool)

func _climb() -> void:
	await put(world.layout.on_ground(Vector2(2.5, 8.5), 0.3), 0.15, -0.1)
	Input.action_press(&"move_up")
	var grabbed := false
	for i in 90:
		await frames(1)
		if hero.mode == ParkHero.Mode.CLIMB:
			grabbed = true
			break
	check(grabbed, "running into the trunk grabs it")
	var base := hero.global_position.y
	await frames(70)
	await shot("climb")
	var peak := hero.global_position.y
	for i in 900:
		await frames(1)
		hero.stamina = hero.max_stamina
		peak = maxf(peak, hero.global_position.y)
		if world.state.markers.has(&"summit"):
			break
	Input.action_release(&"move_up")
	check(peak - base > 10.0, "the trunk carries the hero up (%.1f)" % (peak - base))
	check(world.state.markers.has(&"summit"), "the summit counts (%.1f)" % peak)
	await frames(30)
	await shot("summit")

func _glide() -> void:
	await put(world.layout.on_ground(Vector2(0, 30), 32.0), 0.0, -0.3)
	Input.action_press(&"move_up")
	Input.action_press(&"jump")
	await frames(70)
	check(hero.mode == ParkHero.Mode.GLIDE, "holding jump in the air glides")
	check(hero.velocity.y > -3.0, "gliding slows the fall")
	await shot("glide")
	await frames(60)
	Input.action_release(&"jump")
	Input.action_release(&"move_up")
	await frames(3)
	check(world.state.best_glide > 10.0, "the glide distance is remembered (%.1f)" % world.state.best_glide)

func _swim() -> void:
	await put(Vector3(ParkLayout.POND.x, ParkLayout.WATER + 1.0, ParkLayout.POND.y), 2.4, -0.25)
	await frames(60)
	check(hero.mode == ParkHero.Mode.SWIM and absf(hero.global_position.y - ParkLayout.WATER) < 0.9, "the hero floats in the pond")
	await hold([&"move_up"], 30)
	await shot("pond")

func _build() -> void:
	var state := world.state
	var base := world.layout.on_ground(Vector2(16, 28), 0.5).snapped(Vector3(4, 0.25, 4))
	await put(base + Vector3(3.4, 0.6, 5.2), 0.55, -0.35)
	await press(&"park_build")
	check(app.builder.active, "B opens building")
	await frames(6)
	check(app.builder.valid, "the ghost finds the ground")
	await shot("ghost")
	await press(&"park_build")
	for plan: Array in [[&"floor", Vector3.ZERO, 0], [&"wall", Vector3(0, 0, -2), 0], [&"window", Vector3(-2, 0, 0), 1], [&"roof", Vector3(0, 3, 0), 0], [&"lantern", Vector3(1.4, 0, 1.4), 0]]:
		check(state.place(plan[0], base + plan[1], plan[2]).success, "%s is placed" % plan[0])
	await frames(10)
	check(not state.place(&"floor", base, 0).success, "one cell holds one floor")
	await put(base + Vector3(0.4, 0.8, 0.8), 0.5, -0.3)
	check(hero.is_on_floor() and hero.global_position.y > base.y - 0.1, "the floor carries the hero")
	await shot("house")

func _views() -> void:
	world.state.seconds = 0.12 * ParkWorld.DAY_SECONDS
	await put(world.layout.on_ground(Vector2(-40, 34), 0.5), 0.9, -0.12)
	await shot("picnic")
	await put(world.layout.on_ground(Vector2(12, -10), 14.0), -0.9, -0.35)
	await shot("pond_air")
	app.hud.visible = false
	world.camera.distance = 3.4
	await put(world.layout.on_ground(Vector2(20, -13), 0.3), -0.9, -0.16)
	hero.face(Vector3(-0.35, 0, 0.9))
	await frames(50)
	world.camera.distance = 6.4
	await shot("title_art")
	app.hud.visible = true
	world.state.seconds = 0.40 * ParkWorld.DAY_SECONDS
	await put(world.layout.on_ground(Vector2(14, 34), 0.5), 0.6, -0.1)
	await frames(10)
	await shot("dusk")
	world.state.seconds = 0.60 * ParkWorld.DAY_SECONDS
	var base := world.state.structures[0].at as Vector3
	await put(base + Vector3(2, 0.6, 5), 0.5, -0.2)
	await frames(10)
	await shot("night")
	world.state.seconds = 0.15 * ParkWorld.DAY_SECONDS
	await put(world.layout.on_ground(Vector2(20, 60), 0.5), 0.4, -0.15)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	await frames(30)
	var drawn := Engine.get_frames_drawn()
	var from := Time.get_ticks_usec()
	await get_tree().create_timer(3.0).timeout
	print("PARK SMOKE fps %.0f draw calls %d primitives %d" % [(Engine.get_frames_drawn() - drawn) * 1e6 / (Time.get_ticks_usec() - from),
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)])
