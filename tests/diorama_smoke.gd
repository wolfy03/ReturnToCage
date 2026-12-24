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
	boot.get_node("%NewGameButton").pressed.emit()
	await frames(12)
	var region := boot.get_node("%WorldLayer").get_child(0)
	await wait_for_environment(region)
	var player := get_tree().get_first_node_in_group(&"player") as PlayerActor
	var sprite := (player.player_visual() as PlayerVisual).presenter.sprite
	var stage := region.get_node("Diorama/Stage") as SubViewport
	var camera := stage.get_camera_3d()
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
	await _check_alignment(stage, card, sprite)
	await frames(48)
	check(player.is_on_floor(), "landing")
	player.position.x = 998
	await frames(80)
	await capture("gates")
	get_window().size = Vector2i(960, 600)
	await frames(10)
	await _check_alignment(stage, card, sprite)
	await capture("resized")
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
			enemy_count += 1
	check(enemy_count == 4, "all forest enemies projected")
	await capture("forest_hud")
	SceneRouter.clear_presented_world()
	await frames(12)
	print("DIORAMA SMOKE %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)

func _check_alignment(stage: SubViewport, card: Sprite3D, sprite: AnimatedSprite2D) -> void:
	await RenderingServer.frame_post_draw
	var projected := stage.get_camera_3d().unproject_position(card.position)
	var actual := (stage.get_parent() as Sprite2D).get_global_transform_with_canvas() * projected
	var expected := sprite.get_global_transform_with_canvas().origin
	check(actual.distance_to(expected) < 2.0, "camera alignment %s vs %s" % [actual, expected])
	check(card.texture == sprite.sprite_frames.get_frame_texture(sprite.animation, sprite.frame), "live animation frame")
