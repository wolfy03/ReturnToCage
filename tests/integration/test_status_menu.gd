extends RefCounted

const InputProbe := preload("res://tests/integration/test_inventory_windows.gd")
const Page := StatusMenu.Page

var _shots := ""

func run(t: Node) -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--status-shots=") and DisplayServer.get_name() != "headless":
			_shots = argument.trim_prefix("--status-shots=")
			DirAccess.make_dir_recursive_absolute(_shots)
	NetworkManager.leave_game()
	GameSession.activate_offline_local_identity()
	var app := preload("res://core/boot.tscn").instantiate() as AppRoot
	t.add_child(app)
	LocalizationManager.set_language("ko", false)
	await InputProbe._frames(t)
	var hud := app.get_node("%GameHUD")
	var menu: StatusMenu = hud.status_menu
	var items: InventoryPresenter = hud.inventory_presenter
	var journal := app.get_node("%QuestInterface") as QuestInterface
	var perks := app.get_node("%ConstellationWindow") as ConstellationWindow
	await InputProbe.key(t, KEY_TAB)
	t.assert_true(not menu.visible, "Tab does not open a game page on the title screen")
	await InputProbe.click(t, app.new_game_button)
	for frame in 120:
		if is_instance_valid(hud.bound_player):
			break
		await t.get_tree().process_frame
	await InputProbe._frames(t)
	t.assert_true(is_instance_valid(hud.bound_player), "the local HUD has an actor")
	t.assert_true(not hud.save_button.is_visible_in_tree() and not app.multiplayer_panel.visible, "gameplay hides system actions")
	var viewport := t.get_viewport().get_visible_rect()
	t.assert_true(viewport.encloses(hud.detail_panel.get_global_rect()), "the bottom HUD fits the viewport")
	t.assert_true(hud.skill_bar.global_position.x > viewport.size.x * 0.5, "skills are on the right")
	await _shot(t, "hud")
	GameSession.player.stats.set_base(&"mana", 37)
	hud._update_vitals_label()
	t.assert_equal(hud.mana_gauge.bar.value, 37.0, "mana reads the local player's stats")
	GameSession.player.stats.set_base(&"mana", 100)
	hud._update_vitals_label()
	await InputProbe.key(t, KEY_TAB)
	t.assert_true(menu.visible and menu.current == Page.STATUS and LocalInputContext.is_gameplay_blocked(), "Tab opens status and holds gameplay input")
	await _shot(t, "status")
	await InputProbe.key(t, KEY_PAGEUP)
	t.assert_equal(menu.current, Page.SYSTEM, "Page Up wraps to System")
	await InputProbe.key(t, KEY_PAGEDOWN)
	t.assert_equal(menu.current, Page.STATUS, "Page Down wraps to Status")
	for page in [Page.GEAR, Page.BAG, Page.SKILLS, Page.PERKS, Page.JOURNAL, Page.QUESTS, Page.STORAGE, Page.CRAFT, Page.SYSTEM]:
		await InputProbe.click(t, menu.tabs[page])
		t.assert_true(menu.visible and menu.current == page and LocalInputContext.is_gameplay_blocked(), "select %s without releasing input" % page)
		t.assert_equal(items.equipment_window.visible, page == Page.GEAR, "equipment visibility on %s" % page)
		t.assert_equal(items.inventory_window.visible, page == Page.BAG, "inventory visibility on %s" % page)
		t.assert_equal(perks.is_open(), page == Page.PERKS, "constellation visibility on %s" % page)
		t.assert_equal(journal._page, {Page.JOURNAL: QuestInterface.Page.ACHIEVEMENTS, Page.QUESTS: QuestInterface.Page.QUESTS}.get(page, QuestInterface.Page.CLOSED), "journal mode on %s" % page)
		t.assert_equal(hud.save_button.is_visible_in_tree(), page == Page.SYSTEM, "save action visibility on %s" % page)
		if menu.pages.has(page):
			t.assert_true(menu.pages[page].is_visible_in_tree() and viewport.encloses(menu.pages[page].get_global_rect()), "page %s fits" % page)
		await _shot(t, StatusMenu.TITLES[page].to_lower())
		if page == Page.PERKS:
			perks.open_confirmation()
			await InputProbe.click(t, menu.tabs[Page.BAG])
			t.assert_true(perks.is_confirming() and menu.current == Page.PERKS and menu.tabs[page].button_pressed, "changing tabs cannot bypass confirmation")
			await InputProbe.key(t, KEY_ESCAPE)
			t.assert_true(not perks.is_confirming() and perks.is_open(), "Escape dismisses the confirmation first")
	await InputProbe.click(t, hud.settings_button)
	t.assert_true(app.settings_panel.is_open(), "settings opens from system")
	await InputProbe.key(t, KEY_I)
	t.assert_true(not items.inventory_window.visible, "settings blocks window shortcuts")
	await InputProbe.key(t, KEY_ESCAPE)
	t.assert_true(menu.visible and not app.settings_panel.is_open(), "Escape closes just the settings")
	await InputProbe.key(t, KEY_ESCAPE)
	t.assert_true(not menu.visible and not t.get_tree().paused and not LocalInputContext.is_gameplay_blocked(), "Escape closes status without pausing")
	LocalizationManager.set_language("en", false)
	await InputProbe.click(t, hud.status_button)
	await InputProbe.key(t, KEY_I)
	t.assert_equal(menu.current, Page.BAG, "I selects the inventory inside status")
	await InputProbe.click(t, items.inventory_window.close_button)
	t.assert_true(not menu.visible and not LocalInputContext.is_gameplay_blocked(), "native window close also releases the menu")
	await InputProbe.key(t, KEY_TAB)
	await InputProbe.key(t, KEY_K)
	t.assert_equal(menu.current, Page.QUESTS, "K selects quests inside status")
	await InputProbe.key(t, KEY_TAB)
	t.assert_true(not menu.visible and not LocalInputContext.is_gameplay_blocked(), "Tab closes a nested journal")
	await InputProbe.key(t, KEY_TAB)
	await InputProbe.click(t, menu.tabs[Page.CRAFT])
	await _shot(t, "craft_en")
	await InputProbe.key(t, KEY_TAB)
	app.queue_free()
	await InputProbe._frames(t)
	SceneRouter.register_world_layer(null)
	GameSession.start_new_game()

func _shot(t: Node, file: String) -> void:
	if _shots.is_empty():
		return
	await InputProbe._frames(t)
	await RenderingServer.frame_post_draw
	t.get_viewport().get_texture().get_image().save_png(_shots.path_join(file + ".png"))
