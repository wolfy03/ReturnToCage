extends "res://tests/visual_smoke.gd"
## Render both directions and measure the distance from grip to paw on screen.
const InputProbe := preload("res://tests/integration/test_inventory_windows.gd")
const Billboard := preload("res://presentation/diorama/billboard.gd")
const CELL := Vector2i(248, 176)

func _ready() -> void:
	var boot: Node = load("res://core/boot.tscn").instantiate()
	add_child(boot)
	await frames(3)
	QuestAchievementFixtures.established_start()
	boot.get_node("%NewGameButton").pressed.emit()
	await frames(12)
	var region := boot.get_node("%WorldLayer").get_child(0)
	await wait_for_environment(region)
	var actor := get_tree().get_first_node_in_group(&"player") as PlayerActor
	var presenter := (actor.player_visual() as PlayerVisual).presenter
	var stage := region.get_node("Diorama/Stage") as SubViewport
	var body: Billboard
	var spear: Sprite3D
	var twig: Sprite3D
	for card in stage.get_node("Set").get_children():
		if card is Billboard and card.source == presenter.sprite:
			body = card
		if card is Billboard and card.source == presenter.spear:
			spear = card
		if card is Billboard and card.source == presenter.twig:
			twig = card
	if body == null or spear == null or twig == null:
		push_error("Missing body or melee weapon")
		get_tree().quit(1)
		return
	LocalizationManager.set_language("ko", false)
	var window := get_tree().get_first_node_in_group(&"constellation_window") as ConstellationWindow
	check(window.open(), "open perks")
	window._tabs[&"constellation_lancer"].pressed.emit()
	await frames(4)
	await capture("lancer")
	window.open_confirmation()
	window.confirm_purchase()
	window.close()
	check(actor.player_state().perk_effects.spear_damage == 3, "purchase spear training")
	var hud := boot.get_node("%GameHUD")
	var storage := GameSession.settlement.storage
	storage.add_item(&"tree_bark", 2)
	storage.add_item(&"moss_fiber", 2)
	storage.add_item(&"rusty_scrap", 7)
	actor.global_position = (region.get_node("workbench") as InteractionTarget).global_position
	actor.movement.depth = 0.0
	await frames(5)
	await InputProbe.key(self, KeyBindings.primary(&"interact"))
	await capture("spear_crafting")
	await InputProbe.click(self, hud.craft_buttons[&"twig_spear_recipe"])
	await InputProbe.click(self, hud.upgrade_buttons[&"workbench"])
	await InputProbe.click(self, hud.craft_buttons[&"fork_spear_recipe"])
	await InputProbe.key(self, KEY_ESCAPE)
	actor.set_physics_process(false)
	actor.movement.mode = MovementComponent.Mode.GROUND
	actor.velocity = Vector2.ZERO
	await _test_twig(actor, presenter, stage, body, twig)
	var sheet := Image.create_empty(CELL.x * 9, CELL.y * 4, false, Image.FORMAT_RGBA8)
	var row := 0
	for id: StringName in [&"twig_spear", &"fork_spear"]:
		await InputProbe.key(self, KEY_I)
		var bag: InventoryWindow = hud.inventory_presenter.inventory_window
		await InputProbe.click(self, bag.tab_buttons[InventoryWindow.Tab.EQUIPMENT])
		if row == 0:
			await capture("spear_bag")
		else:
			await capture("twig_bag")
		for slot in bag.slots:
			if slot.stack != null and slot.stack.item_id == id:
				await InputProbe.double_click(self, slot)
				break
		await InputProbe.key(self, KEY_ESCAPE)
		if actor.combat.equipped_weapon() != ContentRegistry.get_definition(id):
			push_error("Failed to craft and equip %s" % id)
			get_tree().quit(1)
			return
		for facing: float in [1.0, -1.0]:
			actor.facing = facing
			actor.movement.depth = 40.0 * facing
			await frames(3)
			await _sample(stage, body, spear, sheet, row, 0)
			check(presenter.sprite.animation == &"idle" and spear.visible, "carried spear")
			await InputProbe.key(self, KEY_J)
			var step := actor.combat.current_attack_definition()
			if step == null:
				push_error("J failed to start thrust")
				get_tree().quit(1)
				return
			for i in 8:
				var duration := step.startup_seconds / 4 if i < 4 else (step.active_seconds if i == 4 else step.recovery_seconds / 3)
				actor.combat.physics_tick(duration * 0.5)
				await get_tree().process_frame
				await _sample(stage, body, spear, sheet, row, i + 1)
				check(presenter.sprite.animation == &"attack_3" and presenter.sprite.frame == i, "lunge pose %d" % i)
				check(spear.texture == SpearSprite.SPEARS[id] and not presenter.bow.visible and not twig.visible, "correct weapon")
				check(actor.combat.hitbox.active == (i == 4), "only full extension hits")
				actor.combat.physics_tick(duration * 0.5)
			row += 1
	check(sheet.save_png("user://spears.png") == OK, "save contact sheet")
	print("SPEAR SMOKE failures=%d %s" % [failures, ProjectSettings.globalize_path("user://spears.png")])
	if failures > 0:
		get_tree().quit(1)
	else:
		get_tree().root.close_requested.emit()

func _test_twig(actor: PlayerActor, presenter: PlayerAnimationPresenter, stage: SubViewport, body: Billboard, twig: Sprite3D) -> void:
	var sheet := Image.create_empty(CELL.x * 7, CELL.y * 2, false, Image.FORMAT_RGBA8)
	for row in 2:
		actor.facing = 1.0 if row == 0 else -1.0
		await frames(3)
		await _sample(stage, body, twig, sheet, row, 0)
		check(presenter.sprite.animation == &"idle" and twig.visible, "starting weapon")
		for step_index in 3:
			await InputProbe.key(self, KEY_J)
			var step := actor.combat.current_attack_definition()
			if step == null or actor.combat.combo_index() != step_index:
				check(false, "twig combo step %d" % step_index)
				return
			actor.combat.physics_tick(step.startup_seconds * 0.75)
			await get_tree().process_frame
			await _sample(stage, body, twig, sheet, row, 1 + step_index * 2)
			actor.combat.physics_tick(step.startup_seconds * 0.25 + step.active_seconds * 0.75)
			await get_tree().process_frame
			await _sample(stage, body, twig, sheet, row, 2 + step_index * 2)
			check(actor.combat.hitbox.active and presenter.sprite.animation == step.presentation_key, "twig contact")
			check(not presenter.spear.visible and not presenter.bow.visible, "no other weapon during combo")
			var until := step.total_seconds() if step_index == 2 else step.chain_window.start_seconds + 0.02
			actor.combat.physics_tick(until - actor.combat.attack_elapsed() + 0.001)
	check(sheet.save_png("user://twig_combo.png") == OK, "save twig swings")

func _sample(stage: SubViewport, body: Billboard, weapon: Sprite3D, sheet: Image, row: int, col: int) -> void:
	await RenderingServer.frame_post_draw
	check(weapon.visible and body.flip_h == weapon.flip_h and body.flip_h == (row % 2 == 1), "weapon facing")
	var pose := body.source as AnimatedSprite2D
	var anchors: Array = TwigSprite.GRIP.get(pose.animation, SpearSprite.CARRY.get(pose.animation, []))
	var hand: Vector2 = anchors[pose.frame]
	var art := weapon.texture.get_image()
	check(art.get_pixelv(art.get_size() / 2).a == 0.0, "grip reveals the animated paw")
	var cell := body.texture as AtlasTexture
	var pixel := cell.atlas.get_image().get_pixelv(Vector2i(cell.region.position + hand))
	check(pixel.a > 0.9 and pixel.r > pixel.g and pixel.g > pixel.b, "paw pixel %d" % pose.frame)
	var delta := pose.global_transform.basis_xform(hand - Vector2(128, 128))
	var camera := stage.get_camera_3d()
	var expected := camera.unproject_position(body.position) + delta * body.pixel_size * stage.size.y / camera.size
	check(expected.distance_to(camera.unproject_position(weapon.position)) < 0.5, "grip follows paw")
	var center := camera.unproject_position(body.position)
	var screen: Vector2 = (stage.get_parent() as Sprite2D).get_global_transform_with_canvas() * center
	var image := get_viewport().get_texture().get_image()
	image.convert(sheet.get_format())
	var offset := Vector2i(-88 if row % 2 == 0 else -160, -66)
	sheet.blit_rect(image, Rect2i(Vector2i(screen) + offset, CELL), Vector2i(col, row) * CELL)
