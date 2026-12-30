extends RefCounted

const InputProbe := preload("res://tests/integration/test_inventory_windows.gd")
const Atlas := preload("res://ui/hud/world_map.gd")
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
	await _exercise_title_scale(t, app)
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
	var site := hud.bound_player.get_parent() as Node2D
	t.assert_true(site.has_node("cage_door") and site.has_node("forest_gate"), "the wreck and forest trail are accessible")
	t.assert_equal(journal._feed.tracked, &"lost_hamster", "new game tracks the lost hamster")
	await InputProbe.key(t, KEY_M)
	var quest_map := menu.pages[Page.MAP].get_node("WorldMap") as Atlas
	t.assert_true(quest_map._guidance.tracked_places == [&"mouse_village_region"] and quest_map._tooltip(&"mouse_village_region").contains("보리"), "tracked introduction leads to Bori")
	await _shot(t, "quest_map")
	await InputProbe.key(t, KEY_M)
	var targets := ["save_post", "storage_chest", "workbench", "milo"]
	var owner := GameSession.get_local_player_id()
	var bori := QuestInteractionContext.new(&"bori", owner)
	for i in QuestDefinition.INTRO_CHAIN.size():
		for j in targets.size():
			t.assert_equal(site.has_node(targets[j]), j < i, "only earned camp features exist")
		var id: StringName = QuestDefinition.INTRO_CHAIN[i]
		if i > 0:
			t.assert_true(GameSession.start_quest_command(id, owner, bori, 0).success, "Bori offers the next assignment")
		var objective := (ContentRegistry.get_definition(id) as QuestDefinition).objectives[0]
		if id == &"village_bench":
			await InputProbe._frames(t)
			t.assert_true(quest_map._guidance.places.has(&"forest_ridge"), "bark gathering points to the ridge")
		GameSession.report_quest_event(objective.type, objective.target_id)
		if id == &"village_bench":
			await InputProbe._frames(t)
			t.assert_true(not quest_map._guidance.places.has(&"forest_ridge") and quest_map._guidance.npcs.get(&"bori") == QuestGuidance.Kind.TURN_IN, "gathered bark redirects to Bori")
		t.assert_true(GameSession.report_quest_command(id, owner, bori, 1).success, "report at the village board")
		if i + 1 < targets.size():
			t.assert_true(not GameSession.start_quest_command(QuestDefinition.INTRO_CHAIN[i + 1], owner, bori, 0).success, "claim before accepting the next job")
		t.assert_true(GameSession.claim_quest_reward_command(id, owner, 1).success, "earn a shared feature")
		t.assert_true(site.has_node(targets[i]), "new feature is present immediately")
	await InputProbe._frames(t)
	t.assert_equal(site.get_node("milo/QuestBadge").kind, QuestGuidance.Kind.OFFER, "Milo offers quests when he arrives")
	await _shot(t, "restored_camp")
	await _exercise_storage(t, hud)
	await _exercise_map(t, app, menu)
	GameSession.player.stats.set_base(&"mana", 37)
	hud._update_vitals_label()
	t.assert_equal(hud.mana_gauge.bar.value, 37.0, "mana reads the local player's stats")
	GameSession.player.stats.set_base(&"mana", 19)
	t.assert_equal(hud.skill_bar.slot_state(3), SkillSlotBar.STATE_NO_MANA, "Fireball starts unaffordable")
	await t.get_tree().create_timer(0.6).timeout
	t.assert_true(hud.mana_gauge.bar.value >= 20 and hud.skill_bar.slot_state(3) == SkillSlotBar.STATE_READY,
		"the HUD and spell shortcut update when passive recovery covers a cast")
	GameSession.player.stats.set_base(&"mana", 100)
	hud._update_vitals_label()
	await InputProbe.key(t, KEY_TAB)
	t.assert_true(menu.visible and menu.current == Page.STATUS and LocalInputContext.is_gameplay_blocked(), "Tab opens status and holds gameplay input")
	await _shot(t, "status")
	await InputProbe.key(t, KEY_PAGEUP)
	t.assert_equal(menu.current, Page.SYSTEM, "Page Up wraps to System")
	await InputProbe.key(t, KEY_PAGEDOWN)
	t.assert_equal(menu.current, Page.STATUS, "Page Down wraps to Status")
	for page in [Page.GEAR, Page.BAG, Page.SKILLS, Page.PERKS, Page.JOURNAL, Page.QUESTS, Page.MAP, Page.SYSTEM]:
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
	await _exercise_settings(t, app, hud)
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
	t.assert_true(not StatusMenu.TITLES.has("HUD_CRAFTING"), "Tab has no crafting shortcut")
	await _open_workbench(t, hud)
	await _shot(t, "craft_en")
	var player: PlayerActor = hud.bound_player
	player.movement.depth = 95.0
	await InputProbe._frames(t)
	t.assert_true(not menu.visible and not LocalInputContext.is_gameplay_blocked(), "leaving workbench depth closes crafting")
	var service := t.get_tree().get_first_node_in_group(&"settlement_replication_service") as SettlementReplicationService
	service.request_craft(&"health_potion_recipe")
	t.assert_equal(GameSession.last_message, "Move closer to the workbench", "remote craft blocked before cost check")
	player.movement.depth = 0.0
	await _exercise_item_use(t, hud, items.inventory_window)
	await _check_hotbar_save(t, hud)
	await _exercise_potions(t, hud, items.inventory_window)
	LocalizationManager.set_language("en", false)
	app.queue_free()
	await InputProbe._frames(t)
	SceneRouter.register_world_layer(null)
	GameSession.start_new_game()
	if OS.get_cmdline_user_args().has("--status-menu-only"):
		# Let the mixer release the settlement loop before the standalone runner quits.
		for frame in 20:
			await t.get_tree().process_frame

func _exercise_storage(t: Node, hud: CanvasLayer) -> void:
	t.assert_true(not StatusMenu.TITLES.has("HUD_STORAGE"), "Tab has no storage tab")
	var actor: PlayerActor = hud.bound_player
	var origin := actor.global_position
	var chest := actor.get_parent().get_node("storage_chest") as InteractionTarget
	var service := t.get_tree().get_first_node_in_group(&"player_item_replication_service") as PlayerItemReplicationService
	var bag := GameSession.player.inventory
	var shared := GameSession.settlement.storage
	service.request_transfer(PlayerItemCommandService.TransferDirection.DEPOSIT, &"berry", 1)
	t.assert_true(GameSession.last_message == "HUD_STORAGE_RANGE" and bag.count(&"berry") == 2, "remote deposit cannot consume items")
	var action := PlayerItemCommandService.SlotAction.DEPOSIT
	var kind := PlayerItemCommandService.SlotInventory.MAIN
	var remote := service.make_slot_intent(action, kind, 0, 17, 2)
	t.assert_true(not GameSession.execute_slot_command(actor.peer_id, remote).success and bag.count(&"berry") == 2, "remote slot transfer denied")
	var auto := service.make_slot_intent(PlayerItemCommandService.SlotAction.AUTO_DEPOSIT, kind, -1, -1)
	t.assert_equal(GameSession.execute_slot_command(actor.peer_id, auto).message, "HUD_STORAGE_RANGE", "auto-deposit requires the chest")
	actor.global_position = chest.global_position + Vector2(-53, 0)
	actor.movement.depth = 0.0
	actor.velocity = Vector2.ZERO
	for frame in 5:
		await t.get_tree().physics_frame
	await _shot(t, "storage_chest")
	await InputProbe.key(t, KeyBindings.primary(&"interact"))
	t.assert_true(hud.status_menu.current == Page.STORAGE and not hud.status_menu._navigation.visible, "chest interaction opens only storage")
	var panel = hud.storage_panel
	await InputProbe.click(t, panel.bag.slots[0])
	await InputProbe.click(t, panel.bag.more)
	t.assert_equal(panel.bag.amount, 2, "increase amount up to stack quantity")
	await InputProbe.click(t, panel.bag.less)
	await InputProbe.click(t, panel.bag.transfer)
	t.assert_true(bag.count(&"berry") == 1 and shared.count(&"berry") == 1, "deposit one berry")
	await InputProbe.click(t, panel.storage.slots[0])
	await _shot(t, "storage")
	await InputProbe.click(t, panel.storage.maximum)
	await InputProbe.click(t, panel.storage.transfer)
	t.assert_true(bag.count(&"berry") == 2 and shared.count(&"berry") == 0, "withdraw one berry")
	await InputProbe.click(t, panel.bag.maximum)
	await InputProbe.click(t, panel.bag.transfer)
	t.assert_true(bag.count(&"berry") == 0 and shared.count(&"berry") == 2 and panel.bag.transfer.disabled, "deposit all and clear stale selection")
	await InputProbe.click(t, panel.storage.slots[0])
	await InputProbe.click(t, panel.storage.maximum)
	await InputProbe.click(t, panel.storage.transfer)
	t.assert_true(bag.count(&"berry") == 2 and shared.count(&"berry") == 0, "withdraw the entire stack")
	await InputProbe._drag(t, panel.bag.slots[0], panel.storage.slots[17].get_global_rect().get_center())
	t.assert_true(shared.get_slot(17) != null and shared.count(&"berry") == 2 and bag.count(&"berry") == 0, "drag deposits to exact chest slot")
	await InputProbe._drag(t, panel.storage.slots[17], panel.bag.slots[1].get_global_rect().get_center())
	t.assert_true(shared.count(&"berry") == 2 and bag.get_slot(1).item_id == &"water_drop", "a different item cannot be overwritten")
	await InputProbe._drag(t, panel.storage.slots[17], panel.storage.slots[47].get_global_rect().get_center())
	t.assert_true(shared.get_slot(17) == null and shared.get_slot(47) != null, "chest rearrangement reaches the last slot")
	await InputProbe._drag(t, panel.storage.slots[47], panel.bag.slots[7].get_global_rect().get_center())
	t.assert_true(bag.get_slot(7) != null and bag.count(&"berry") == 2 and shared.count(&"berry") == 0, "drag withdraws to exact bag slot")
	await InputProbe.double_click(t, panel.bag.slots[7])
	t.assert_true(shared.count(&"berry") == 2 and bag.count(&"berry") == 0, "double-click deposits without eating")
	await InputProbe.double_click(t, panel.storage.slots[0])
	t.assert_true(bag.count(&"berry") == 2 and shared.count(&"berry") == 0, "double-click withdraws full stack")
	await _storage_quantities(t, panel, bag, shared)
	await InputProbe.click(t, panel.storage.auto_deposit)
	t.assert_true(GameSession.last_message == "HUD_AUTO_NONE" and bag.count(&"berry") == 2, "empty chest accepts no new type")
	shared.add_item(&"berry", 1)
	await InputProbe._frames(t)
	await InputProbe.click(t, panel.storage.auto_deposit)
	t.assert_true(bag.count(&"berry") == 0 and shared.count(&"berry") == 3 and bag.count(&"water_drop") == 1, "auto-store only existing types")
	await _shot(t, "auto_store")
	await InputProbe.click(t, panel.storage.deposit_all)
	t.assert_true(bag.stacks().is_empty() and shared.count(&"water_drop") == 1 and shared.count(&"berry") == 3, "store all includes new types")
	await _shot(t, "store_all")
	await InputProbe.click(t, panel.storage.deposit_all)
	t.assert_equal(GameSession.last_message, "HUD_STORE_ALL_EMPTY", "empty bag feedback")
	for index in shared.stacks().size():
		await InputProbe.double_click(t, panel.storage.slots[index])
	bag.remove_item(&"berry", 1)
	actor.global_position = origin
	await InputProbe._frames(t)
	t.assert_true(not hud.status_menu.visible and not LocalInputContext.is_gameplay_blocked(), "moving away closes storage")
	GameSession.last_message = ""

func _storage_quantities(t: Node, panel, bag: InventoryModel, shared: InventoryModel) -> void:
	bag.add_item(&"berry", 4)
	await InputProbe._frames(t)
	var first: Control = panel.bag.slots[0]
	var last: Control = panel.storage.slots[47]
	await InputProbe._drag(t, first, last.get_global_rect().get_center(), true)
	t.assert_true(panel.dialog.visible and shared.count(&"berry") == 0, "no transfer until quantity is confirmed")
	if not panel.dialog.visible:
		return
	await InputProbe.click(t, panel.dialog.get_cancel_button())
	t.assert_true(bag.count(&"berry") == 6 and shared.count(&"berry") == 0, "cancel preserves both sides")
	await InputProbe._drag(t, first, last.get_global_rect().get_center(), true)
	shared.add_item(&"water_drop", 1)
	shared.move_slot(0, 47)
	await InputProbe.click(t, panel.dialog.get_ok_button())
	t.assert_true(bag.count(&"berry") == 6 and shared.count(&"berry") == 0, "changed target cancels pending quantity")
	shared.remove_item(&"water_drop", 1)
	await InputProbe._frames(t)
	await InputProbe._drag(t, first, last.get_global_rect().get_center(), true)
	panel.entry.text = "7"
	await InputProbe.click(t, panel.dialog.get_ok_button())
	t.assert_true(bag.count(&"berry") == 6 and shared.count(&"berry") == 0, "reject excess amount")
	await InputProbe._drag(t, first, last.get_global_rect().get_center(), true)
	panel.entry.text = "4"
	await _shot(t, "storage_amount")
	await InputProbe.click(t, panel.dialog.get_ok_button())
	t.assert_true(bag.count(&"berry") == 2 and shared.count(&"berry") == 4, "deposit just four")
	await InputProbe._drag(t, last, panel.storage.slots[10].get_global_rect().get_center(), true)
	if panel.dialog.visible:
		panel.entry.text = "2"
		await InputProbe.click(t, panel.dialog.get_ok_button())
	t.assert_true(shared.stacks().size() == 2 and shared.count(&"berry") == 4, "split inside chest")
	await InputProbe.click(t, panel.storage.sort_button)
	t.assert_true(shared.stacks().size() == 1 and shared.get_slot(0) != null and shared.count(&"berry") == 4, "sort compacts and merges storage")
	await InputProbe._drag(t, panel.storage.slots[0], first.get_global_rect().get_center(), true)
	if panel.dialog.visible:
		panel.entry.text = "3"
		await InputProbe.click(t, panel.dialog.get_ok_button())
	t.assert_true(bag.count(&"berry") == 5 and shared.count(&"berry") == 1, "withdraw three to a matching stack")
	await InputProbe.double_click(t, panel.storage.slots[0])
	bag.remove_item(&"berry", 4)

func _exercise_map(t: Node, app: AppRoot, menu: StatusMenu) -> void:
	await InputProbe.key(t, KEY_M)
	t.assert_true(menu.current == Page.MAP and LocalInputContext.is_gameplay_blocked(), "M opens the map")
	var atlas := menu.pages[Page.MAP].get_node("WorldMap") as Atlas
	t.assert_true(&"forest_path_1" in atlas.links[&"forest_orchard"] and &"sewer_region" not in atlas.links[&"settlement"], "no direct sewer shortcut")
	var route := [&"settlement", &"roadside_1", &"roadside_2", &"roadside_3", &"sewer_region"]
	for i in range(1, route.size() - 1):
		var neighbors: Array = atlas.links[route[i]]
		t.assert_true(neighbors.size() == 2 and route[i-1] in neighbors and route[i+1] in neighbors, "linear roadside on map")
	await _shot(t, "map")
	var extra := RegionDefinition.new()
	extra.id = &"map_probe"
	var gate := SettlementExitDefinition.new()
	gate.connected_region_ids = [extra.id]
	var definitions := ContentRegistry.all_definitions()
	definitions.append(extra)
	definitions.append(gate)
	atlas.rebuild(definitions)
	t.assert_true(extra.id in atlas.links[&"settlement"] and atlas.points.has(extra.id), "new content adds a gate without a map edit")
	await InputProbe.key(t, KEY_M)
	t.assert_true(not menu.visible, "second M closes the map")
	if not OS.is_debug_build():
		return
	var debug := app.get_node("DebugLayer/DebugPanel")
	await InputProbe.key(t, KEY_TAB)
	await InputProbe.click(t, menu.tabs[Page.MAP])
	await _map_click(t, atlas, &"forest_treetop")
	t.assert_true(menu.visible and GameSession.is_local_player_in_settlement(), "teleport off by default")
	await InputProbe.key(t, KEY_F10)
	await InputProbe.click(t, debug.map_warp)
	await InputProbe.key(t, KEY_F10)
	t.assert_true(GameSession.debug_map_warp, "F10 enables local debug travel")
	await _shot(t, "map_debug")
	for id: StringName in [&"forest_treetop", &"sewer_region", &"roadside_2", &"settlement"]:
		if not menu.visible:
			await InputProbe.key(t, KEY_M)
		await _map_click(t, atlas, id)
		var expected := id if id == &"settlement" else PlayerWorldState.adventure_world_id(id)
		t.assert_true(not menu.visible and SceneRouter.current_world_id() == expected and GameSession.get_local_player_world().world_id == expected, "map teleport to " + id)
	debug.map_warp.button_pressed = false
	menu.close()

func _map_click(t: Node, atlas: Atlas, id: StringName) -> void:
	# The sewer can be off-screen when the map centers on the far canopy.
	atlas._scroll.scroll_horizontal = maxi(0, roundi(atlas.points[id].x - atlas._scroll.size.x * 0.5))
	await InputProbe._frames(t)
	var point: Vector2 = atlas._board.get_global_transform_with_canvas() * atlas.points[id]
	await InputProbe._hover(t, point)
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = point
		event.global_position = point
		event.button_index = MOUSE_BUTTON_RIGHT
		event.pressed = pressed
		t.get_viewport().push_input(event, true)
		await InputProbe._frames(t)

func _exercise_title_scale(t: Node, app: AppRoot) -> void:
	var old_path := LocalizationManager.settings_path
	LocalizationManager.settings_path = "user://test_title_scale_%d.cfg" % Time.get_ticks_usec()
	var panel := app.settings_panel
	await InputProbe.click(t, app.get_node("%SettingsButton"))
	await InputProbe.click(t, panel.tabs.tabs[SettingsTabs.Page.DISPLAY])
	var picker := panel.tabs.ui_scale
	t.assert_true(picker.is_visible_in_tree(), "title display offers UI size")
	for percent: int in [120, 100]:
		picker.select(picker.get_item_index(percent))
		picker.item_selected.emit(picker.selected)
		await InputProbe._frames(t)
		t.assert_true(is_equal_approx(panel.overlay.scale.x, percent / 100.0), "title settings scale immediately")
		if percent == 120:
			await _shot(t, "scale_title")
	await InputProbe.click(t, panel.close_button)
	t.assert_true(not panel.is_open(), "title settings close after scaling")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(LocalizationManager.settings_path))
	LocalizationManager.settings_path = old_path

func _exercise_settings(t: Node, app: AppRoot, hud: CanvasLayer) -> void:
	var old_path := LocalizationManager.settings_path
	LocalizationManager.settings_path = "user://test_system_%d.cfg" % Time.get_ticks_usec()
	var settings: SettingsTabs = hud.settings
	var viewport := t.get_viewport().get_visible_rect()
	t.assert_equal(settings.tabs.size(), 5, "five inline settings tabs")
	await InputProbe.click(t, settings.prompts)
	await InputProbe.click(t, settings.amounts)
	hud._update_vitals_label()
	t.assert_true(not LocalSettings.show_prompts and not hud.health_gauge.amount.visible, "HUD preferences apply")
	for page in [SettingsTabs.Page.AUDIO, SettingsTabs.Page.DISPLAY, SettingsTabs.Page.KEYS, SettingsTabs.Page.LANGUAGE]:
		await InputProbe.click(t, settings.tabs[page])
		t.assert_true(settings.pages[page].is_visible_in_tree() and not hud.save_button.is_visible_in_tree(), "only the selected options are visible")
		t.assert_true(viewport.encloses(settings.get_global_rect()) and not settings.get_global_rect().intersects(app.multiplayer_panel._panel.get_global_rect()), "settings fit next to network panel")
		await _shot(t, "settings_%d" % page)
		match page:
			SettingsTabs.Page.AUDIO:
				await InputProbe.click(t, settings._preview_buttons[0])
				t.assert_true(settings._preview.playing and settings._preview.bus == &"Ambience", "preview routed to ambience")
				await InputProbe.click(t, settings.mute)
				settings.sliders[1].value = 35
				settings.sliders[LocalSettings.BUSES.find("Music")].value = 62
				t.assert_true(AudioServer.is_bus_mute(0), "master muted")
				var bus := AudioServer.get_bus_index("Ambience")
				t.assert_true(bus > 0 and is_equal_approx(AudioServer.get_bus_volume_linear(bus), 0.35), "independent ambience level")
				var music := AudioServer.get_bus_index("Music")
				t.assert_true(music > 0 and is_equal_approx(AudioServer.get_bus_volume_linear(music), 0.62), "independent music level")
			SettingsTabs.Page.DISPLAY:
				t.assert_true(not settings._preview.playing, "audio preview stops when leaving the tab")
				var original_angle := GroundSpace.camera_angle
				for degrees: int in [27, 40, original_angle]:
					var index := settings.camera_angle.get_item_index(degrees)
					settings.camera_angle.select(index)
					settings.camera_angle.item_selected.emit(index)
					var saved := ConfigFile.new()
					saved.load(LocalizationManager.settings_path)
					t.assert_equal(saved.get_value("display", "camera_angle"), degrees, "angle saved from display page")
					t.assert_equal(GroundSpace.camera_angle, degrees, "angle applies immediately")
				settings.limit.select(3)
				settings.limit.item_selected.emit(3)
				t.assert_equal(Engine.max_fps, 90, "frame limit applies")
				await _exercise_resolution(t, settings)
				await _exercise_ui_scale(t, app, hud)
			SettingsTabs.Page.KEYS:
				await InputProbe.click(t, settings.bindings[&"jump"])
				await InputProbe.key(t, KEY_I)
				t.assert_true(hud.status_menu.current == Page.SYSTEM and KeyBindings.primary(&"jump") == KEY_SPACE, "reject conflicts before shortcuts")
				await InputProbe.key(t, KEY_ESCAPE)
				t.assert_true(settings.pages[page].is_visible_in_tree(), "Escape cancels just the capture")
				await InputProbe.click(t, settings.bindings[&"move_left"])
				await InputProbe.key(t, KEY_Z)
				var events := InputMap.action_get_events(&"move_left")
				t.assert_true(events[0].physical_keycode == KEY_Z and events[1].physical_keycode == KEY_LEFT and events[2] is InputEventJoypadMotion, "remap keeps alternate inputs")
			SettingsTabs.Page.LANGUAGE:
				var option := settings.language_option
				option.item_selected.emit(1)
				await InputProbe._frames(t)
				t.assert_equal(TranslationServer.get_locale(), "en", "language applies in place")
				await _shot(t, "settings_en")
	var saved := ConfigFile.new()
	t.assert_equal(saved.load(LocalizationManager.settings_path), OK, "settings written to local file")
	LocalSettings.apply_config(ConfigFile.new())
	LocalSettings.apply_config(saved)
	t.assert_equal(LocalSettings.volumes["Music"], 62, "music volume survives restoring settings")
	t.assert_true(not LocalSettings.show_amounts and not LocalSettings.show_prompts and LocalSettings.muted and Engine.max_fps == 90, "restores local options")
	t.assert_true(KeyBindings.primary(&"move_left") == KEY_Z and LocalizationManager.load_preference() == "en", "bindings and language share the file")
	await InputProbe.click(t, settings.tabs[SettingsTabs.Page.KEYS])
	await InputProbe.click(t, settings.reset)
	t.assert_equal(KeyBindings.primary(&"move_left"), KEY_A, "reset project keys")
	LocalSettings.apply_config(ConfigFile.new())
	DirAccess.remove_absolute(ProjectSettings.globalize_path(LocalizationManager.settings_path))
	LocalizationManager.settings_path = old_path

func _exercise_ui_scale(t: Node, app: AppRoot, hud: CanvasLayer) -> void:
	var menu: StatusMenu = hud.status_menu
	var settings: SettingsTabs = hud.settings
	var picker := settings.ui_scale
	var bounds := t.get_viewport().get_visible_rect()
	var initial := settings.get_global_rect().size
	var window_size := t.get_window().size
	var zoom := (hud.bound_player.get_node("Camera2D") as Camera2D).zoom
	t.assert_equal(picker.get_selected_id(), 100, "UI scale defaults to 100%")
	for percent: int in [80, 120, 100]:
		var index := picker.get_item_index(percent)
		picker.select(index)
		picker.item_selected.emit(index)
		await InputProbe._frames(t)
		var rect := settings.get_global_rect()
		t.assert_equal(LocalSettings.ui_scale, percent, "UI scale applies immediately")
		t.assert_true(is_equal_approx(rect.size.x, initial.x * percent / 100.0), "settings scale %d" % percent)
		t.assert_true(bounds.encloses(rect) and not rect.intersects(app.multiplayer_panel._panel.get_global_rect()), "settings fit beside network panel at %d" % percent)
		t.assert_true(bounds.grow(1).encloses(hud.detail_panel.get_global_rect()), "HUD stays inside screen at %d" % percent)
		t.assert_equal(t.get_window().size, window_size, "UI scale leaves resolution alone")
		t.assert_equal((hud.bound_player.get_node("Camera2D") as Camera2D).zoom, zoom, "UI scale leaves camera alone")
		if percent == 100:
			break
		await _shot(t, "scale_%d" % percent)
		var saved := ConfigFile.new()
		t.assert_true(saved.load(LocalizationManager.settings_path) == OK and saved.get_value("display", "ui_scale") == percent, "UI scale saved")
		await InputProbe.click(t, menu.tabs[Page.BAG])
		var bag: InventoryWindow = hud.inventory_presenter.inventory_window
		t.assert_true(bag.visible and not bag.get_global_rect().intersects(hud.skill_bar.get_global_rect()), "scaled bag leaves shortcuts accessible")
		await _shot(t, "bag_%d" % percent)
		var before := bag.get_global_rect()
		await InputProbe._drag(t, bag.title_bar, bag.title_bar.get_global_rect().get_center() - Vector2(60, 0))
		t.assert_true(bag.position.x < before.position.x and bag.get_global_rect().size.is_equal_approx(before.size), "dragging a scaled bag preserves its size")
		await InputProbe.click(t, menu.tabs[Page.SKILLS])
		t.assert_true(not menu._panel.get_global_rect().intersects(hud.skill_bar.get_global_rect()), "scaled skill list leaves shortcuts accessible")
		await _shot(t, "skills_%d" % percent)
		var bar: SkillSlotBar = hud.skill_bar
		await InputProbe._drag(t, hud.skill_entries[3], bar.cards[2].get_global_rect().get_center())
		t.assert_equal(GameSession.player.hotbar.key_for(&"skill_fireball"), 2, "scaled skill drag reaches target")
		await InputProbe._drag(t, bar.cards[2], bar.cards[4].get_global_rect().get_center())
		t.assert_equal(GameSession.player.hotbar.key_for(&"skill_fireball"), 4, "scaled hotbar drag reaches target")
		t.assert_equal(GameSession.player.hotbar.key_for(&"skill_heal"), 2, "scaled swap restores Heal")
		if percent == 120:
			for page in [Page.PERKS, Page.QUESTS, Page.MAP]:
				await InputProbe.click(t, menu.tabs[page])
				t.assert_equal(menu.current, page, "scaled navigation selects page %d" % page)
				await _shot(t, "large_%d" % page)
			await InputProbe.key(t, KEY_ESCAPE)
			LocalSettings.show_amounts = true
			hud._update_vitals_label()
			await InputProbe._frames(t)
			t.assert_true(bounds.grow(1).encloses(hud.detail_panel.get_global_rect()), "large gauges and amounts fit")
			t.assert_true(bar.get_global_rect().size.x >= SkillSlotBar.BAR_SIZE.x * 1.15, "large gauges leave room for larger shortcuts")
			await _shot(t, "large_hud")
			LocalSettings.show_amounts = false
			hud._update_vitals_label()
			await InputProbe.click(t, hud.status_button)
		await InputProbe.click(t, menu.tabs[Page.SYSTEM])
		await InputProbe.click(t, settings.tabs[SettingsTabs.Page.DISPLAY])
		t.assert_true(picker.is_visible_in_tree(), "scaled menu remains clickable")

func _exercise_resolution(t: Node, settings: SettingsTabs) -> void:
	var bounds := Vector2i(1920, 1040)
	var sizes := LocalSettings.window_options(bounds)
	t.assert_true(Vector2i(1600, 900) in sizes and Vector2i(1920, 1080) not in sizes, "window sizes respect work area")
	var base := Vector2i(1280, 720)
	var widescreen := LocalSettings.fullscreen_options(Vector2i(1920, 1080), base)
	t.assert_equal(widescreen.values(), [Vector2i(1920, 1080), base], "no duplicate 16:9 resolutions")
	var ultra := LocalSettings.fullscreen_options(Vector2i(2560, 1080), base)
	t.assert_equal(ultra[LocalSettings.FullResolution.BASE], Vector2i(1706, 720), "base rendering expands for ultrawide")
	t.assert_equal(ultra[LocalSettings.FullResolution.NATIVE_16_9], Vector2i(1920, 1080), "16:9 fits the monitor")
	var picker := settings.resolution
	var previous := picker.get_item_metadata(picker.selected) as Vector2i
	var target := Vector2i(960, 540)
	var index := -1
	for i in picker.item_count:
		if picker.get_item_metadata(i) == target:
			index = i
	t.assert_true(index >= 0, "window resolution available")
	if index < 0:
		return
	picker.select(index)
	picker.item_selected.emit(index)
	await InputProbe._frames(t)
	t.assert_equal(LocalSettings.window_size, target, "selecting resolution applies immediately")
	t.assert_equal(picker.get_item_metadata(picker.selected), target, "selected size remains visible")
	var file := ConfigFile.new()
	t.assert_true(file.load(LocalizationManager.settings_path) == OK and file.get_value("display", "window_size") == target, "resolution saved")
	if DisplayServer.get_name() != "headless":
		t.assert_equal(t.get_window().size, target, "the actual game window resized")
		await _shot(t, "display_960")
	await _exercise_modes(t, settings, target)
	for i in picker.item_count:
		if picker.get_item_metadata(i) == previous:
			picker.select(i)
			picker.item_selected.emit(i)
			break
	await InputProbe._frames(t)

func _exercise_modes(t: Node, settings: SettingsTabs, window_size: Vector2i) -> void:
	var modes := settings.display_mode
	var sizes := settings.resolution
	var rendered := DisplayServer.get_name() != "headless"
	var window := t.get_window()
	t.assert_equal(modes.item_count, 3, "three display modes")
	t.assert_equal(modes.get_selected_id(), LocalSettings.DisplayMode.WINDOWED, "starts windowed")
	var borderless := Vector2i(1280, 720) if LocalSettings.monitor_size().x > 1280 else Vector2i(800, 450)
	for mode: int in [LocalSettings.DisplayMode.BORDERLESS, LocalSettings.DisplayMode.FULLSCREEN,
			LocalSettings.DisplayMode.BORDERLESS, LocalSettings.DisplayMode.WINDOWED]:
		var index := modes.get_item_index(mode)
		modes.select(index)
		modes.item_selected.emit(index)
		await InputProbe._frames(t)
		t.assert_equal(LocalSettings.display_mode, mode, "mode selection applies immediately")
		t.assert_equal(LocalSettings.window_size, window_size, "preserves windowed resolution")
		if rendered:
			var expected := Window.MODE_WINDOWED
			if mode == LocalSettings.DisplayMode.FULLSCREEN:
				expected = Window.MODE_EXCLUSIVE_FULLSCREEN
			elif mode == LocalSettings.DisplayMode.BORDERLESS and LocalSettings.borderless_size == Vector2i.ZERO:
				expected = Window.MODE_FULLSCREEN
			t.assert_equal(window.mode, expected, "native window mode matches selection %d" % mode)
			var frameless := mode == LocalSettings.DisplayMode.BORDERLESS and expected == Window.MODE_WINDOWED
			t.assert_equal(window.borderless, frameless, "window decoration matches selection")
		if mode == LocalSettings.DisplayMode.BORDERLESS:
			if LocalSettings.borderless_size == Vector2i.ZERO:
				if rendered:
					t.assert_equal(window.size, LocalSettings.monitor_size(), "first borderless selection covers monitor")
				for i in sizes.item_count:
					if sizes.get_item_metadata(i) == borderless:
						sizes.select(i)
						sizes.item_selected.emit(i)
						break
				await InputProbe._frames(t)
				await _shot(t, "borderless")
			t.assert_equal(sizes.get_item_metadata(sizes.selected), borderless, "borderless size survives fullscreen")
			if rendered:
				t.assert_true(window.mode == Window.MODE_WINDOWED and window.borderless and window.size == borderless,
					"borderless size applied to the actual window")
		elif mode == LocalSettings.DisplayMode.WINDOWED and rendered:
			t.assert_equal(window.size, window_size, "decorated window restored")
	if not rendered:
		var legacy := ConfigFile.new()
		legacy.set_value("display", "fullscreen", true)
		LocalSettings.apply_config(legacy)
		t.assert_equal(LocalSettings.display_mode, LocalSettings.DisplayMode.FULLSCREEN, "legacy fullscreen preference")
		legacy.set_value("display", "mode", 99)
		LocalSettings.apply_config(legacy)
		t.assert_equal(LocalSettings.display_mode, LocalSettings.DisplayMode.WINDOWED, "unknown modes fall back to a window")
		var saved := ConfigFile.new()
		saved.load(LocalizationManager.settings_path)
		LocalSettings.apply_config(saved)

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
	t.assert_true(layout.key_for(&"skill_fireball") == 3 and bar.slot_text(3).contains("마나 20"), "a new character sees Fireball on 3")
	t.assert_true(layout.key_for(&"skill_heal") == 4 and bar.slot_text(4).contains("마나 25"), "a new character sees Heal on 4")
	t.assert_true(not hud.skill_entries[4].get_global_rect().intersects(bar.get_global_rect()), "the Heal card clears the hotbar")
	await InputProbe._drag(t, hud.skill_entries[3], bar.cards[4].get_global_rect().get_center())
	t.assert_true(layout.key_for(&"skill_fireball") == 4 and layout.key_for(&"skill_heal") == 3, "swapping spells keeps both")
	await _shot(t, "fireball_slots")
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
	await InputProbe._drag(t, hud.skill_entries[4], bar.cards[2].get_global_rect().get_center())
	t.assert_true(layout.key_for(&"skill_heal") == 2 and layout.entry_at(3) == null, "drag Heal onto a free key")
	await _shot(t, "heal_slots")
	await InputProbe._drag(t, hud.skill_entries[2], bar.cards[3].get_global_rect().get_center())
	t.assert_equal(bar.slot_state(3), SkillSlotBar.STATE_LOCKED, "reassignment does not grant Guard")
	await InputProbe._drag(t, bar.cards[3], Vector2(20, 200))
	t.assert_equal(layout.key_for(&"skill_guard"), 3, "dropping outside is a no-op")
	await InputProbe.key(t, KEY_8)
	t.assert_true(GameSession.player.skills.active_skill_ids().is_empty(), "the editor blocks gameplay hotkeys")

func _exercise_fireball(t: Node, hud: CanvasLayer) -> void:
	LocalizationManager.set_language("ko", false)
	var actor: PlayerActor = hud.bound_player
	var bar: SkillSlotBar = hud.skill_bar
	var state := actor.player_state()
	var stamina := actor.combat.current_stamina()
	# Isolate exact spell costs and potion deltas from real frame time.
	state.stats.set_base(&"mana_regen", 0)
	state.stats.set_base(&"mana", 19)
	await InputProbe.key(t, KEY_4)
	t.assert_true(bar.slot_state(4) == SkillSlotBar.STATE_NO_MANA and bar.feedback_kind == &"refused" and state.mana == 19 \
		and state.skills.remaining(&"skill_fireball") == 0 and not t.get_tree().has_group(&"fireballs"), "insufficient mana spends nothing")
	GameSession.last_message = ""
	state.stats.set_base(&"mana", 100)
	actor.facing = 1.0
	var targets: Array[EnemyAgent] = []
	for distance in [320, 415]:
		var enemy := preload("res://gameplay/actors/enemies/sewer_beetle.tscn").instantiate() as EnemyAgent
		enemy.setup_enemy(ContentRegistry.get_definition(&"sewer_beetle"), distance, true, actor.world_id)
		actor.get_parent().add_child(enemy)
		enemy.global_position = actor.global_position + Vector2(distance, 5)
		enemy.set_physics_process(false)
		enemy.health.max_health = 60.0
		enemy.health.current_health = 60.0
		targets.append(enemy)
	await InputProbe._frames(t)
	await InputProbe.key(t, KEY_4)
	t.assert_true(state.mana == 80 and actor.combat.current_stamina() == stamina and bar.slot_state(4) == SkillSlotBar.STATE_COOLDOWN,
		"a remapped cast spends 20 mana, no stamina and starts cooldown")
	for frame in 20:
		await t.get_tree().physics_frame
	await _shot(t, "fireball_flight")
	await InputProbe.key(t, KEY_4)
	t.assert_true(state.mana == 80 and t.get_tree().get_nodes_in_group(&"fireballs").size() <= 1, "a second press during cooldown cannot spawn a second shot")
	for frame in 28:
		await t.get_tree().physics_frame
	t.assert_true(targets[0].health.current_health == 30 and targets[1].health.current_health == 60 \
		and targets[0].last_damage_player_id == GameSession.get_local_player_id(), "only the first enemy takes 30 fire damage attributed to the caster")
	for enemy in targets:
		enemy.queue_free()
	LocalizationManager.set_language("en", false)

func _check_hotbar_save(t: Node, hud: CanvasLayer) -> void:
	var bar: SkillSlotBar = hud.skill_bar
	await InputProbe.key(t, KEY_1)
	t.assert_true(GameSession.player.skills.active_skill_ids().is_empty(), "an empty key triggers nothing")
	await InputProbe.key(t, KEY_3)
	t.assert_equal(bar.feedback_kind, &"refused", "the remapped Guard is still locked")
	await _exercise_fireball(t, hud)
	GameSession.player.set_health(40)
	await InputProbe.key(t, KEY_2)
	t.assert_true(GameSession.player.health == 75 and GameSession.player.mana == 55 and bar.slot_state(2) == SkillSlotBar.STATE_COOLDOWN,
		"the remapped Heal key updates HP, MP and cooldown")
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
	t.assert_true(GameSession.player.mana == 55 and GameSession.player.hotbar.key_for(&"skill_fireball") == 4 \
		and GameSession.player.skills.remaining(&"skill_fireball") > 0, "save restores the mana payment, Fireball key and remaining cooldown")
	t.assert_true(GameSession.player.health == 75 and GameSession.player.hotbar.key_for(&"skill_heal") == 2 \
		and bar.slot_seconds(2)[1] > 0, "save restores the healed HP, custom Heal key and cooldown")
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
	var owner := String(GameSession.get_local_player_id())
	for broken: Variant in ["skill_sprint", null, [], ["skill_sprint"], ["skill_guard", "skill_guard", "", "", "", "", "", ""], ["", 7, "", "", "", "", "", ""]]:
		var save := GameSession.export_persistent_state()
		save["format_version"] = SaveManager.CURRENT_VERSION
		save.players[owner].player_state[SkillHotbar.FIELD] = broken
		t.assert_true(not GameSession.prepare_persistent_restore(save).fatal_error.is_empty(), "a damaged v8 hotbar record is refused: %s" % [broken])
	var retired := GameSession.export_persistent_state()
	retired["format_version"] = SaveManager.CURRENT_VERSION
	retired.players[owner].player_state[SkillHotbar.FIELD] = ["skill_retired", "", "", "", "", "", "", "skill_sprint"]
	var tolerated := GameSession.prepare_persistent_restore(retired)
	t.assert_true(tolerated.fatal_error.is_empty() and tolerated.player != null and tolerated.player.hotbar.entry_at(1) == null \
		and tolerated.player.hotbar.key_for(&"skill_sprint") == 8, "an ID the content no longer has only empties its key")

func _open_workbench(t: Node, hud: CanvasLayer) -> void:
	var actor: PlayerActor = hud.bound_player
	var bench := actor.get_parent().get_node("workbench") as InteractionTarget
	actor.global_position = bench.global_position
	actor.movement.depth = 0.0
	actor.velocity = Vector2.ZERO
	for frame in 4:
		await t.get_tree().physics_frame
	await InputProbe.key(t, KeyBindings.primary(&"interact"))
	t.assert_true(hud.status_menu.current == Page.WORKBENCH and not hud.status_menu._navigation.visible, "interaction opens standalone crafting")
	t.assert_true(LocalInputContext.is_gameplay_blocked(), "crafting captures input")

func _exercise_potions(t: Node, hud: CanvasLayer, bag: InventoryWindow) -> void:
	LocalizationManager.set_language("ko", false)
	var bar: SkillSlotBar = hud.skill_bar
	var state := GameSession.player
	var storage := GameSession.settlement.storage
	var combat := GameSession.get_player_runtime(GameSession.get_local_peer_id()).combat
	var potions: Array[StringName] = [&"health_potion", &"mana_potion", &"stamina_potion"]
	await _open_workbench(t, hud)
	await InputProbe.click(t, hud.craft_buttons[&"health_potion_recipe"])
	t.assert_equal(state.inventory.count(potions[0]), 0, "crafting requires storage materials")
	var original_capacity := state.inventory.capacity
	var contents := state.inventory.stacks()
	state.inventory.initialize(contents, contents.size())
	storage.add_item(&"berry", 2)
	await InputProbe.click(t, hud.craft_buttons[&"health_potion_recipe"])
	t.assert_true(storage.count(&"berry") == 2 and state.inventory.count(potions[0]) == 0, "full bag preserves ingredients")
	state.inventory.initialize(contents, original_capacity)
	storage.remove_item(&"berry", 2)
	for material in [&"berry", &"clean_pebble", &"moss_fiber", &"tree_bark"]:
		storage.add_item(material, 9 if material == &"berry" else 3)
	hud.refresh_all()
	var icons := []
	for id in potions:
		var button: Button = hud.craft_buttons[StringName("%s_recipe" % id)]
		t.assert_true(button.icon != null and not icons.has(button.icon), "each potion has a distinct crafting icon")
		icons.append(button.icon)
		for count in 3:
			await InputProbe.click(t, button)
			if count == 0 and id == potions[0]:
				await _shot(t, "potion_recipes")
		t.assert_equal(state.inventory.count(id), 3, "crafting delivers %s to the owner" % id)
	t.assert_true(storage.count(&"berry") == 0 and storage.count(&"moss_fiber") == 0 and storage.count(&"tree_bark") == 0 \
		and storage.count(&"clean_pebble") == 0, "all recipe costs paid exactly once")
	await InputProbe.key(t, KEY_I)
	for index in potions.size():
		var slot := _find_item_slot(bag, potions[index])
		t.assert_true(slot != null, "potion appears in the consumables tab")
		if slot == null:
			return
		await InputProbe._drag(t, slot, bar.cards[5 + index].get_global_rect().get_center())
		t.assert_true(bar.cards[5 + index]._icon.texture == icons[index] and slot.item_icon.texture == icons[index], "the icon follows the potion from craft to bag to shortcut")
	await _shot(t, "potion_inventory")
	await InputProbe.key(t, KEY_TAB)
	state.set_health(25)
	state.stats.set_base(&"mana", 35)
	state.stats.set_base(&"stamina_regen", 0)
	combat.stamina = 40
	await InputProbe.key(t, KEY_5)
	t.assert_true(state.health == 65 and state.mana == 35 and combat.stamina == 40, "red restores only health")
	await InputProbe.key(t, KEY_6)
	t.assert_true(state.health == 65 and state.mana == 75 and combat.stamina == 40, "blue restores only mana")
	await InputProbe.key(t, KEY_7)
	t.assert_true(state.health == 65 and state.mana == 75 and combat.stamina == 80, "gold restores only stamina")
	hud.refresh_all()
	t.assert_true(hud.health_gauge.bar.value == 65 and hud.mana_gauge.bar.value == 75 and hud.stamina_gauge.bar.value == 80, "recovery reaches all three gauges")
	await _shot(t, "potion_hud")
	await InputProbe.key(t, KEY_I)
	await InputProbe.double_click(t, _find_item_slot(bag, potions[0]))
	await InputProbe.key(t, KEY_I)
	await InputProbe.key(t, KEY_6)
	await InputProbe.key(t, KEY_7)
	t.assert_true(state.health == 100 and state.mana == 100 and combat.stamina == 100, "hotkeys and double click clamp to the resource maxima")
	for index in potions.size():
		await InputProbe.key(t, (KEY_5 + index) as Key)
		t.assert_equal(state.inventory.count(potions[index]), 1, "full resource preserves %s" % potions[index])
	var save_path := "user://test_potions_%d_%d.json" % [Time.get_ticks_usec(), randi()]
	state.stats.set_base(&"mana_regen", PlayerState.DEFAULT_MANA_REGEN)
	state.stats.set_base(&"stamina_regen", 18)
	t.assert_true(SaveManager.save_game(save_path) and SaveManager.load_game(save_path), "save with crafted potions reloads")
	for index in potions.size():
		t.assert_true(GameSession.player.hotbar.key_for(potions[index]) == 5 + index and GameSession.player.inventory.count(potions[index]) == 1, "saved potion binding and quantity")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))

func _find_item_slot(bag: InventoryWindow, id: StringName) -> ItemSlotView:
	for slot in bag.slots:
		if slot.stack != null and slot.stack.item_id == id:
			return slot
	return null

func _shot(t: Node, file: String) -> void:
	if _shots.is_empty():
		return
	await InputProbe._frames(t)
	await RenderingServer.frame_post_draw
	t.get_viewport().get_texture().get_image().save_png(_shots.path_join(file + ".png"))
