extends "res://tests/visual_smoke.gd"
## Run with a rendering display and an isolated user directory.
const Billboard := preload("res://presentation/diorama/billboard.gd")
const CELL := Vector2i(144, 120)
var max_error := 0.0

func _ready() -> void:
	var boot: Node = load("res://core/boot.tscn").instantiate()
	add_child(boot)
	await frames(3)
	boot.get_node("%NewGameButton").pressed.emit()
	await frames(12)
	var region := boot.get_node("%WorldLayer").get_child(0)
	await wait_for_environment(region)
	var actor := get_tree().get_first_node_in_group(&"player") as PlayerActor
	var presenter := (actor.player_visual() as PlayerVisual).presenter
	var stage := region.get_node("Diorama/Stage") as SubViewport
	var body: Sprite3D
	var bow: Sprite3D
	for card in stage.get_node("Set").get_children():
		if card is Billboard and card.source == presenter.sprite:
			body = card
		if card is Billboard and card.source == presenter.bow:
			bow = card
	if body == null or bow == null:
		push_error("Missing player or bow billboard")
		get_tree().quit(1)
		return
	actor.set_physics_process(false)
	actor.movement.mode = MovementComponent.Mode.GROUND
	actor.velocity = Vector2.ZERO
	actor.player_state().inventory.add_item(&"arrow", 6)
	var contact := Image.create_empty(CELL.x * 9, CELL.y * 4, false, Image.FORMAT_RGBA8)
	var row := 0
	for id: StringName in [&"wooden_bow", &"safety_pin_bow"]:
		var stack := ItemStack.new(id, 1)
		stack.durability = 80
		actor.player_state().equipment.equip(stack)
		for direction: float in [1.0, -1.0]:
			actor.facing = direction
			actor.movement.depth = 40.0 * direction
			await frames(3)
			check(presenter.sprite.animation == &"idle", "ready pose")
			await _sample(stage, presenter, body, bow, contact, row, 0)
			check(actor.combat.attack(direction), "begin shot")
			var step := actor.combat.current_attack_definition()
			if step == null:
				get_tree().quit(1)
				return
			for i in 8:
				var length := step.startup_seconds / 4 if i < 4 else (step.active_seconds if i < 6 else step.recovery_seconds) / 2
				actor.combat.physics_tick(length * 0.5)
				await get_tree().process_frame
				await _sample(stage, presenter, body, bow, contact, row, i + 1)
				check(presenter.sprite.animation == &"shoot" and presenter.sprite.frame == i, "expected shot frame")
				actor.combat.physics_tick(length * 0.5)
			row += 1
	# Freeze the body clock and step through all carried poses, including
	# frames that might be skipped by a slower display.
	await frames(12)
	presenter.set_process(false)
	var poses := Image.create_empty(CELL.x * 8, CELL.y * 5, false, Image.FORMAT_RGBA8)
	row = 0
	for clip: StringName in [&"idle", &"run", &"jump", &"fall", &"land"]:
		presenter.sprite.animation = clip
		presenter.sprite.pause()
		presenter._apply_facing(1.0 if row % 2 == 0 else -1.0)
		for index in presenter.sprite.sprite_frames.get_frame_count(clip):
			presenter.sprite.frame = index
			presenter._refresh_bow()
			await get_tree().process_frame
			await _sample(stage, presenter, body, bow, poses, row, index)
		row += 1
	check(poses.save_png("user://bow_motion.png") == OK, "save movement capture")
	contact.resize(contact.get_width() * 2, contact.get_height() * 2, Image.INTERPOLATE_NEAREST)
	check(contact.save_png("user://bow.png") == OK, "save capture")
	print("BOW SMOKE failures=%d max_error=%.4fpx %s" % [failures, max_error, ProjectSettings.globalize_path("user://bow.png")])
	if failures > 0:
		get_tree().quit(1)
		return
	get_tree().root.close_requested.emit()

func _sample(stage: SubViewport, presenter: PlayerAnimationPresenter, body: Sprite3D, bow: Sprite3D, contact: Image, row: int, col: int) -> void:
	await RenderingServer.frame_post_draw
	var clip := presenter.sprite.animation
	var index := presenter.sprite.frame
	check(bow.visible and body.flip_h == bow.flip_h and body.flip_h == (row % 2 == 1), "visible matching orientation")
	check(bow.texture == presenter.bow.texture and bow.frame == presenter.bow.frame, "live equipment frame")
	var cell := presenter.sprite.sprite_frames.get_frame_texture(clip, index) as AtlasTexture
	var point: Vector2 = BowSprite.HAND[clip][index]
	var pixel := cell.atlas.get_image().get_pixelv(Vector2i(cell.region.position + point))
	check(pixel.a > 0.9 and pixel.r > pixel.g and pixel.g > pixel.b, "hand pixel %s/%s" % [clip, index])
	var camera := stage.get_camera_3d()
	var center := camera.unproject_position(body.position)
	var hand: Vector2 = BowSprite.HAND[clip][index] - Vector2(128, 128)
	hand.x *= -1.0 if body.flip_h else 1.0
	var expected := center + hand * presenter.profile.visual_scale * body.pixel_size * stage.size.y / camera.size
	var error := expected.distance_to(camera.unproject_position(bow.position))
	max_error = maxf(max_error, error)
	check(error < 0.5, "grip alignment %s" % error)
	var image := get_viewport().get_texture().get_image()
	image.convert(contact.get_format())
	var screen: Vector2 = (stage.get_parent() as Sprite2D).get_global_transform_with_canvas() * center
	contact.blit_rect(image, Rect2i(Vector2i(screen) + Vector2i(-72, -30), CELL), Vector2i(col, row) * CELL)
