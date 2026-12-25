extends "res://tests/visual_smoke.gd"
## Run with a rendering display and an isolated user directory.
const Billboard := preload("res://presentation/diorama/billboard.gd")
const CELL := Vector2i(144, 120)
var max_error := 0.0
var max_string_error := 0.0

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
			check(not (actor.player_visual() as PlayerVisual).reticle.visible, "no reticle before Precision Aim")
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
			presenter._refresh_weapon()
			await get_tree().process_frame
			await _sample(stage, presenter, body, bow, poses, row, index)
		row += 1
	check(poses.save_png("user://bow_motion.png") == OK, "save movement capture")
	contact.resize(contact.get_width() * 2, contact.get_height() * 2, Image.INTERPOLATE_NEAREST)
	check(contact.save_png("user://bow.png") == OK, "save capture")
	presenter.set_process(true)
	await _test_aim(actor, presenter, stage, body, bow)
	await _test_depth(actor, stage, body)
	print("BOW SMOKE failures=%d max_error=%.4fpx max_string_error=%.4fpx %s" % [failures, max_error, max_string_error, ProjectSettings.globalize_path("user://bow.png")])
	if failures > 0:
		get_tree().quit(1)
		return
	get_tree().root.close_requested.emit()

func _test_aim(actor: PlayerActor, presenter: PlayerAnimationPresenter, stage: SubViewport, body: Sprite3D, bow: Sprite3D) -> void:
	LocalizationManager.set_language("ko", false)
	var window := get_tree().get_first_node_in_group(&"constellation_window") as ConstellationWindow
	check(window.open(), "open perk window")
	window._tabs[&"constellation_archer"].pressed.emit()
	await frames(4)
	await capture("archer")
	check(window.view.selected == &"perk_bow_aim", "first archer star")
	window.open_confirmation()
	window.confirm_purchase()
	window.close()
	check(actor.player_state().perk_effects.bow_aim, "purchase precision aim")
	actor.player_state().inventory.add_item(&"arrow", 8)
	actor.combat.combat_runtime.reset(100.0)
	var sheet := Image.create_empty(CELL.x * 5, CELL.y * 8, false, Image.FORMAT_RGBA8)
	var row := 0
	for id: StringName in [&"wooden_bow", &"safety_pin_bow"]:
		var stack := ItemStack.new(id, 1)
		stack.durability = 80
		actor.player_state().equipment.equip(stack)
		for target: Vector2 in [Vector2(140,-100), Vector2(-140,80), Vector2(18,110), Vector2(-18,-130)]:
			var direction := signf(target.x)
			actor.movement.depth = 40.0 * direction
			await frames(3)
			# Project a synthetic pointer through the actual canvas without
			# moving the desktop cursor during the test.
			var canvas := actor.get_global_transform_with_canvas()
			var screen := canvas * (target + Vector2.DOWN * actor.movement.depth * sin(GroundSpace.PITCH))
			var cursor := actor.bow_cursor_target(get_viewport().get_canvas_transform().affine_inverse() * screen)
			check(cursor.distance_to(target) < 0.01, "projected cursor at depth %s" % cursor)
			presenter.set_process(false)
			presenter._update_aim_preview(0.5, cursor)
			presenter._refresh_weapon()
			await get_tree().process_frame
			await _sample(stage, presenter, body, bow, sheet, row, 0)
			var preview := presenter.bow.rotation
			presenter.set_process(true)
			actor.network_combat._server_execute_attack(actor.peer_id, row + 1, cursor)
			var step := actor.combat.current_attack_definition()
			if step == null:
				check(false, "begin aimed shot")
				return
			check(absf(angle_difference(preview, step.aim_angle(target))) < 0.01, "preview matches shot")
			for i in 8:
				var length := step.startup_seconds / 4 if i < 4 else (step.active_seconds if i < 6 else step.recovery_seconds) / 2
				actor.combat.physics_tick(length * 0.5)
				await get_tree().process_frame
				await _sample(stage, presenter, body, bow, sheet, row, [0,1,1,2,3,3,3,4][i])
				check(absf(angle_difference(preview, presenter.bow.rotation)) < 0.01, "angle locked during shot")
				actor.combat.physics_tick(length * 0.5)
			row += 1
	sheet.resize(sheet.get_width() * 2, sheet.get_height() * 2, Image.INTERPOLATE_NEAREST)
	check(sheet.save_png("user://bow_aim.png") == OK, "save aim capture")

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
	if clip == &"shoot" and index >= 1 and index <= 6:
		hand = Vector2(0,51) + (hand - Vector2(0,51)).rotated(presenter.bow.rotation)
	hand.x *= -1.0 if body.flip_h else 1.0
	var expected := center + hand * presenter.profile.visual_scale * body.pixel_size * stage.size.y / camera.size
	var axis := camera.unproject_position(bow.position + bow.basis.x) - camera.unproject_position(bow.position)
	var aim := Vector2.from_angle(presenter.bow.rotation)
	if bow.flip_h:
		aim.y *= -1
	check(axis.normalized().distance_to(aim) < 0.001, "projected bow axis")
	var error := expected.distance_to(camera.unproject_position(bow.position))
	max_error = maxf(max_error, error)
	check(error < 0.5, "grip alignment %s" % error)
	if clip == &"shoot" and index in [1, 2, 3]:
		var draw: Vector2 = Billboard.DRAW_PAW[index]
		var rear := cell.atlas.get_image().get_pixelv(Vector2i(cell.region.position + draw))
		check(rear.a > 0.9 and rear.r > rear.g and rear.g > rear.b, "rear paw pixel %d" % index)
		var offset: Vector2 = [Vector2.ZERO, Vector2(-22,3), Vector2(-60,10), Vector2(-71,-6)][index]
		var local := Vector3(-offset.x if bow.flip_h else offset.x, -offset.y, 0.0)
		var nock := camera.unproject_position(bow.position + bow.basis * local * bow.pixel_size)
		var palm := Vector2(0,51) + (draw - BowSprite.SHOULDER).rotated(presenter.bow.rotation)
		palm.x *= -1.0 if body.flip_h else 1.0
		var rear_error := nock.distance_to(center + palm * presenter.profile.visual_scale * body.pixel_size * stage.size.y / camera.size)
		max_string_error = maxf(max_string_error, rear_error)
		check(rear_error < 0.5, "draw paw alignment %s" % rear_error)
	var image := get_viewport().get_texture().get_image()
	image.convert(contact.get_format())
	var screen: Vector2 = (stage.get_parent() as Sprite2D).get_global_transform_with_canvas() * center
	contact.blit_rect(image, Rect2i(Vector2i(screen) + Vector2i(-72, -30), CELL), Vector2i(col, row) * CELL)

## Aim from the rendered viewport at two monsters sharing one physics XY.
## Only the marked target should lose health. Labels belong to this test.
func _test_depth(actor: PlayerActor, stage: SubViewport, body: Sprite3D) -> void:
	actor.movement.depth = 0.0
	actor.combat.combat_runtime.reset(100.0)
	actor.player_state().inventory.add_item(&"arrow", 4)
	var enemies: Array[EnemyAgent] = []
	var labels: Array[Label] = []
	var overlay := CanvasLayer.new()
	add_child(overlay)
	var definition := ContentRegistry.get_definition(&"sewer_rat") as EnemyDefinition
	for depth: float in [-115.0, 105.0]:
		var enemy := definition.actor_scene.instantiate() as EnemyAgent
		enemy.setup_enemy(definition, 100 + enemies.size(), true, actor.world_id)
		enemy.depth = depth
		actor.get_parent().add_child(enemy)
		enemy.set_physics_process(false)
		enemy.global_position = actor.global_position + Vector2(-137, 0)
		enemy.health.invulnerability_seconds = 0
		enemies.append(enemy)
		var label := Label.new()
		label.add_theme_font_size_override("font_size", 15)
		label.add_theme_constant_override("outline_size", 5)
		overlay.add_child(label)
		labels.append(label)
	await frames(5)
	var canvas := (stage.get_parent() as Sprite2D).get_global_transform_with_canvas()
	var center := canvas * stage.get_camera_3d().unproject_position(body.position)
	var cell := Vector2i(402, 302)
	var sheet := Image.create_empty(3 * cell.x, 4 * cell.y, false, Image.FORMAT_RGBA8)
	for row in 4:
		var stack := ItemStack.new(&"wooden_bow" if row < 2 else &"safety_pin_bow", 1)
		stack.durability = 80
		actor.player_state().equipment.equip(stack)
		var victim := enemies[row % 2]
		var other := enemies[1 - row % 2]
		for i in 2:
			var enemy := enemies[i]
			enemy.change_state(&"idle")
			enemy.health.heal(enemy.health.max_health)
			labels[i].modulate = Color("ffe272") if enemy == victim else Color.WHITE
		var hp := victim.health.current_health
		var other_hp := other.health.current_health
		var target := Vector2.ZERO
		for i in 2:
			var enemy := enemies[i]
			var point := Vector3(enemy.global_position.x, -enemy.global_position.y / cos(GroundSpace.PITCH), enemy.depth - 1) * body.pixel_size
			var screen := canvas * stage.get_camera_3d().unproject_position(point)
			labels[i].position = screen + Vector2(-91, -32)
			if enemy == victim:
				target = actor.bow_cursor_target(get_viewport().canvas_transform.affine_inverse() * screen)
		actor.network_combat._server_execute_attack(actor.peer_id, 20 + row, target)
		var step := actor.combat.current_attack_definition()
		if step == null:
			check(false, "begin depth shot")
			return
		actor.combat.physics_tick(step.startup_seconds * 0.9)
		var arrow: PlayerArrow
		for col in 3:
			if col == 1:
				actor.combat.physics_tick(step.startup_seconds * 0.1)
				for child in actor.get_parent().get_children():
					if child is PlayerArrow and not child.is_queued_for_deletion():
						arrow = child
				if arrow == null:
					check(false, "depth arrow missing")
					return
				arrow.set_physics_process(false)
				arrow._physics_process(0.15)
				var to_cursor := actor.global_position + target - arrow.projected_position()
				check(absf(to_cursor.cross(arrow.flight)) < 0.01, "projected flight toward the marked rat")
			if col == 2:
				arrow._physics_process(0.4)
				actor.combat.physics_tick(step.active_seconds)
			for i in 2:
				labels[i].text = "Z %+d\nHP %d" % [enemies[i].depth, enemies[i].health.current_health]
			await frames(2)
			await RenderingServer.frame_post_draw
			var image := get_viewport().get_texture().get_image()
			image.convert(sheet.get_format())
			sheet.blit_rect(image, Rect2i(Vector2i(center) - Vector2i(316, 94), cell), Vector2i(col, row) * cell)
		check(victim.health.current_health < hp and other.health.current_health == other_hp, "only selected rat takes damage")
		print("DEPTH %s z=%d HP %d -> %d other %d -> %d" % [stack.item_id, victim.depth, hp, victim.health.current_health, other_hp, other.health.current_health])
		actor.combat.physics_tick(step.total_seconds())
	check(sheet.save_png("user://bow_depth.png") == OK, "save depth capture")
	overlay.hide()
	await _test_reticle(actor, enemies, center)

func _test_reticle(actor: PlayerActor, enemies: Array[EnemyAgent], center: Vector2) -> void:
	var visual := actor.player_visual() as PlayerVisual
	var cursor := visual.reticle
	cursor.set_process(false)
	cursor.clear()
	visual.presenter.set_process(false)
	var canvas := get_viewport().canvas_transform
	var sheet := Image.create_empty(402 * 3, 302, false, Image.FORMAT_RGBA8)
	for i in 2:
		var enemy := enemies[i]
		enemy.depth = -20.0 if i == 0 else 20.0
		enemy.change_state(&"idle")
		enemy.health.heal(enemy.health.max_health)
	for col in 3:
		var screen := center - Vector2(135, 45)
		if col > 0:
			var victim := enemies[col - 1]
			screen = canvas * (victim.global_position + Vector2.DOWN * victim.depth * sin(GroundSpace.PITCH))
		cursor.refresh(screen)
		check(cursor.visible and Input.mouse_mode == Input.MOUSE_MODE_HIDDEN, "precision reticle replaces pointer")
		check(cursor.get_global_transform_with_canvas().origin.distance_to(screen) < 0.01, "crosshair center tracks pointer")
		for i in 2:
			check(enemies[i].animation_presenter.bow_targeted == (i == col - 1), "only hovered enemy highlighted")
		visual.presenter._update_aim_preview(0.5, actor.bow_cursor_target(canvas.affine_inverse() * screen))
		visual.presenter._refresh_weapon()
		await frames(3)
		await RenderingServer.frame_post_draw
		var image := get_viewport().get_texture().get_image()
		image.convert(sheet.get_format())
		sheet.blit_rect(image, Rect2i(Vector2i(center) - Vector2i(316, 94), Vector2i(402, 302)), Vector2i(402 * col, 0))
	check(sheet.save_png("user://bow_reticle.png") == OK, "save reticle and overlap capture")
	LocalInputContext.acquire(self)
	cursor.refresh(center)
	check(not cursor.visible and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE and not enemies[1].animation_presenter.bow_targeted, "opening UI restores pointer and removes outline")
	LocalInputContext.release(self)
	cursor.refresh(center)
	actor.player_state().equipment.unequip(EquipmentDefinition.EquipmentSlot.MAIN_HAND)
	cursor.refresh(center)
	check(not cursor.visible and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "unequipping restores pointer")
