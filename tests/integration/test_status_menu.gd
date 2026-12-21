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
		if page == Page.BAG:
			await _exercise_item_drag(t, hud, items.inventory_window)
		if page == Page.SKILLS:
			await _exercise_hotbar(t, hud)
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
	await _exercise_item_use(t, hud, items.inventory_window)
	await _check_hotbar_save(t, hud)
	app.queue_free()
	await InputProbe._frames(t)
	SceneRouter.register_world_layer(null)
	GameSession.start_new_game()

func _exercise_item_drag(t: Node, hud: CanvasLayer, bag: InventoryWindow) -> void:
	var bar: SkillSlotBar = hud.skill_bar
	var state := GameSession.player
	var layout := state.hotbar
	t.assert_true(bar.editing and not bag.get_global_rect().intersects(bar.get_global_rect()), "bag leaves all hotkeys accessible")
	var target := bar.cards[6].get_global_rect().get_center()
	var before := state.inventory.to_array()
	await InputProbe._drag(t, bag.slots[2], target)
	await InputProbe._drag(t, bag.slots[0], target, true)
	await InputProbe._drag(t, bag.slots[0], target, false, bag.invalidate_gesture)
	t.assert_true(layout.entry_at(6) == null, "return channel, split and stale drags cannot bind")
	await InputProbe._drag(t, bag.slots[0], target)
	await InputProbe._drag(t, bag.slots[1], bar.cards[7].get_global_rect().get_center())
	t.assert_true(layout.key_for(&"berry") == 6 and layout.key_for(&"water_drop") == 7, "inventory drag binds consumable types")
	t.assert_true(bar.slot_text(6).contains("×2") and bar.slot_text(7).contains("×1"), "shortcuts show the actual quantities")
	await InputProbe.key(t, KEY_6)
	t.assert_equal(state.inventory.to_array(), before, "dragging and hotkeys inside the bag never consume or drop items")
	await _shot(t, "consumables")
	await InputProbe._drag(t, bar.cards[6], bar.cards[1].get_global_rect().get_center())
	t.assert_true(layout.key_for(&"skill_sprint") == 6 and layout.key_for(&"berry") == 1, "item and skill shortcuts swap")
	await InputProbe._drag(t, bar.cards[1], target)

func _exercise_item_use(t: Node, hud: CanvasLayer, bag: InventoryWindow) -> void:
	var bar: SkillSlotBar = hud.skill_bar
	var state := GameSession.player
	await InputProbe.key(t, KEY_I)
	await InputProbe._drag(t, bag.slots[0], bar.cards[5].get_global_rect().get_center())
	t.assert_true(state.hotbar.key_for(&"berry") == 5 and state.hotbar.entry_at(6) == null, "standalone inventory can move a shortcut")
	await InputProbe.key(t, KEY_I)
	await InputProbe.key(t, KEY_5)
	t.assert_true(state.inventory.count(&"berry") == 1 and bar.cards[5]._status.text == "×1", "key consumes one and refreshes the visible quantity")
	await InputProbe.key(t, KEY_7)
	await InputProbe.key(t, KEY_7)
	t.assert_true(state.inventory.count(&"water_drop") == 0 and bar.slot_state(7) == SkillSlotBar.STATE_DEPLETED \
		and bar.cards[7]._status.text == "×0", "zero count stays assigned and cannot consume again")
	state.inventory.add_item(&"berry", 11)
	state.protected_inventory.add_item(&"berry", 2)
	await InputProbe._frames(t)
	t.assert_equal(bar.cards[5]._status.text, "×12", "sums multiple stacks in the main bag only")

func _exercise_hotbar(t: Node, hud: CanvasLayer) -> void:
	var bar: SkillSlotBar = hud.skill_bar
	var layout := GameSession.player.hotbar
	t.assert_true(bar.editing and bar.cards.size() == 8, "the Skills tab exposes all eight hotkeys")
	for key in SkillHotbar.KEYS:
		t.assert_true(t.get_viewport().get_visible_rect().encloses(bar.cards[key].get_global_rect()), "slot %d fits" % key)
		t.assert_equal(InputMap.action_get_events(LocalInputContext.SKILL_ACTIONS[key - 1])[0].physical_keycode, KEY_1 + key - 1, "physical key %d" % key)
	await InputProbe._drag(t, hud.skill_entries[1], bar.cards[8].get_global_rect().get_center())
	t.assert_equal(layout.key_for(&"skill_sprint"), 8, "dragging the skill list to 8 moves Sprint")
	t.assert_true(bar.slot_state(1) == SkillSlotBar.STATE_NONE and bar.slot_text(8).contains("질주"), "1 is empty and 8 shows Sprint")
	await _shot(t, "sprint_on_8")
	await InputProbe._drag(t, bar.cards[8], bar.cards[2].get_global_rect().get_center())
	t.assert_true(layout.key_for(&"skill_sprint") == 2 and layout.key_for(&"skill_guard") == 8, "two filled slots swap")
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_RIGHT
	event.position = bar.cards[2].get_global_rect().get_center()
	event.global_position = event.position
	for down in [true, false]:
		event.pressed = down
		t.get_viewport().push_input(event, true)
	await InputProbe._frames(t)
	t.assert_true(layout.skill_at(2) == null and hud.skill_titles[1].text.contains("미등록"), "right click clears the key but keeps its catalog entry")
	await InputProbe._drag(t, hud.skill_entries[1], bar.cards[8].get_global_rect().get_center())
	t.assert_true(layout.key_for(&"skill_sprint") == 8 and layout.key_for(&"skill_guard") == 0, "an unbound skill can replace an occupied key")
	await InputProbe._drag(t, hud.skill_entries[2], bar.cards[3].get_global_rect().get_center())
	t.assert_equal(bar.slot_state(3), SkillSlotBar.STATE_LOCKED, "reassignment does not grant Guard")
	await InputProbe._drag(t, bar.cards[3], Vector2(20, 200))
	t.assert_equal(layout.key_for(&"skill_guard"), 3, "dropping outside is a no-op")
	await InputProbe.key(t, KEY_8)
	t.assert_true(GameSession.player.skills.active_skill_ids().is_empty(), "the editor blocks gameplay hotkeys")

func _check_hotbar_save(t: Node, hud: CanvasLayer) -> void:
	var bar: SkillSlotBar = hud.skill_bar
	await InputProbe.key(t, KEY_1)
	t.assert_true(GameSession.player.skills.active_skill_ids().is_empty(), "an empty key triggers nothing")
	await InputProbe.key(t, KEY_3)
	t.assert_equal(bar.feedback_kind, &"refused", "the remapped Guard is still locked")
	await InputProbe.key(t, KEY_8)
	t.assert_equal(bar.slot_state(8), SkillSlotBar.STATE_ACTIVE, "the number row activates the mapped skill")
	var layout := GameSession.player.hotbar
	var expected := layout.to_array()
	var path := "user://test_hotbar_%d_%d.json" % [Time.get_ticks_usec(), randi()]
	t.assert_true(SaveManager.save_game(path), "can save a customized bar")
	layout.reset()
	t.assert_true(SaveManager.load_game(path), "can reload a customized bar")
	t.assert_equal(GameSession.player.hotbar.to_array(), expected, "save preserves all eight positions including holes")
	t.assert_true(SceneRouter.go_to_settlement(), "loaded world restarts")
	for frame in 120:
		if is_instance_valid(hud.bound_player) and hud.bound_player.player_state() == GameSession.player:
			break
		await t.get_tree().process_frame
	await InputProbe._frames(t)
	t.assert_true(bar.slot_seconds(8)[1] > 0 and bar.slot_state(3) == SkillSlotBar.STATE_LOCKED, "loaded cooldown and lock follow the assigned skills")
	t.assert_true(bar.cards[5]._status.text == "×12" and bar.slot_state(7) == SkillSlotBar.STATE_DEPLETED, "restored bar reads the loaded bag including empty types")
	await _shot(t, "restored")
	GameSession.player.inventory.add_item(&"water_drop", 2)
	await InputProbe._frames(t)
	t.assert_equal(bar.slot_state(7), SkillSlotBar.STATE_READY, "replenishment reactivates the saved shortcut")
	await InputProbe.key(t, KEY_7)
	t.assert_equal(GameSession.player.inventory.count(&"water_drop"), 1, "the restored shortcut still uses one item")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var legacy := GameSession.export_persistent_state()
	legacy.players[String(GameSession.get_local_player_id())].player_state.erase(SkillHotbar.FIELD)
	var old := GameSession.prepare_persistent_restore(legacy)
	t.assert_true(old.player != null and old.player.hotbar.key_for(&"skill_sprint") == 1 and old.player.hotbar.key_for(&"skill_guard") == 2, "old saves use default keys")
	var damaged := SkillHotbar.new()
	damaged.restore(["skill_guard", "skill_guard", "berry", 7, "return_seed", "twig_sword", "berry", "skill_sprint"])
	t.assert_equal(damaged.to_array(), ["skill_guard", "", "berry", "", "", "", "", "skill_sprint"], "invalid or duplicated saved IDs cannot alias a command")

func _shot(t: Node, file: String) -> void:
	if _shots.is_empty():
		return
	await InputProbe._frames(t)
	await RenderingServer.frame_post_draw
	t.get_viewport().get_texture().get_image().save_png(_shots.path_join(file + ".png"))
