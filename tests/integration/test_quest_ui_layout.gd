extends RefCounted
## Real Windows windows only: places the game window on each attached screen at
## the supported sizes, then checks actual rectangles, scrolling and viewport
## input of the quest screens. Requested and actual sizes are both reported; a
## size Windows refused is NOT_RUN, never a pass. A window larger than its screen
## is checked at its actual size and marked OFFSCREEN: its layout ran, but no
## monitor showed all of it.

const InputProbe := preload("res://tests/integration/test_inventory_windows.gd")
const F := preload("res://tests/fixtures/quest_achievement_fixtures.gd")
const T := QuestObjectiveDefinition.ObjectiveType
const SIZES: Array[Vector2i] = [Vector2i(1280, 720), Vector2i(1366, 768), Vector2i(1920, 1080), Vector2i(1920, 1200),
	Vector2i(2560, 1440), Vector2i(2560, 1600), Vector2i(3840, 2160)]
const LONG := "The long and carefully annotated record of everything the settlement lost beneath the old sewer gate"

var _t: Node
var _boot: AppRoot
var _ui: QuestInterface
var _hud: Node
var _folder := ""

func run(t: Node) -> void:
	_t = t
	if DisplayServer.get_name() == "headless":
		t.assert_true(false, "the quest layout check needs a rendered window")
		return
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--layout-evidence="):
			_folder = argument.trim_prefix("--layout-evidence=")
	var ids := _register_content()
	_boot = preload("res://core/boot.tscn").instantiate() as AppRoot
	t.add_child(_boot)
	await _frames(1)
	QuestAchievementFixtures.established_start()
	_boot.new_game_button.pressed.emit()
	await _frames(2)
	_ui = _boot.get_node("UILayer/QuestInterface") as QuestInterface
	_hud = _boot.get_node("UILayer/GameHUD")
	for id in ids:
		if String(id).begins_with("layout_quest"):
			GameSession.start_quest(id)
	var window := t.get_window()
	print("QUEST UI LAYOUT renderer=", RenderingServer.get_current_rendering_method(), " device=", RenderingServer.get_video_adapter_name())
	for screen in DisplayServer.get_screen_count():
		for size in SIZES:
			# Each size runs once, on the first screen that can show all of it; the
			# last screen also takes the sizes no attached screen can.
			if _screen_for(size) != screen:
				continue
			window.mode = Window.MODE_WINDOWED
			window.borderless = size.x >= DisplayServer.screen_get_usable_rect(screen).size.x or size.y >= DisplayServer.screen_get_usable_rect(screen).size.y
			window.current_screen = screen
			window.size = size
			window.position = DisplayServer.screen_get_position(screen)
			await _frames(6)
			var fits := window.size == size and size.x <= DisplayServer.screen_get_size(screen).x and size.y <= DisplayServer.screen_get_size(screen).y
			await _check_size("%dx%d" % [size.x, size.y], screen, size, fits)
		# The same window size on every screen: the only difference is its real DPI.
		window.borderless = false
		window.current_screen = screen
		window.size = Vector2i(1280, 720)
		await _frames(6)
		await _check_size("dpi%d-1280x720" % DisplayServer.screen_get_dpi(screen), screen, Vector2i(1280, 720), window.size == Vector2i(1280, 720))
		await _ui_open(QuestInterface.Page.QUESTS)
		window.mode = Window.MODE_FULLSCREEN
		await _frames(20)
		t.assert_equal(window.size, DisplayServer.screen_get_size(screen), "full screen covers screen %d" % screen)
		t.assert_equal(_ui._page, QuestInterface.Page.QUESTS, "an open journal survives the switch to full screen")
		_check_page("fullscreen%d" % screen, _ui._quests)
		_ui.close()
		await _check_size("fullscreen%d" % screen, screen, DisplayServer.screen_get_size(screen), true)
		window.mode = Window.MODE_WINDOWED
		await _frames(20)
		await _check_size("windowed-again%d" % screen, screen, window.size, true)
	_boot.queue_free()
	await _frames(1)
	for id in ids:
		ContentRegistry._definitions.erase(id)
	SceneRouter.register_world_layer(null)
	GameSession.start_new_game()

func _screen_for(size: Vector2i) -> int:
	for screen in DisplayServer.get_screen_count():
		var bounds := DisplayServer.screen_get_size(screen)
		if size.x <= bounds.x and size.y <= bounds.y:
			return screen
	return DisplayServer.get_screen_count() - 1

func _frames(count: int) -> void:
	for index in count:
		await _t.get_tree().process_frame

func _register_content() -> Array[StringName]:
	var ids: Array[StringName] = []
	for index in 24:
		var quest := F.quest(StringName("layout_quest_%02d" % index), [
			F.objective(&"one", T.COLLECT_ITEM, &"berry", 5, 0), F.objective(&"two", T.TALK_TO_NPC, &"milo", 1, 1),
			F.objective(&"three", T.KILL_ENEMY, &"sewer_beetle", 3, 0), F.objective(&"four", T.UPGRADE_FACILITY, &"workbench", 1, 2)],
			QuestDefinition.Scope.PERSONAL)
		quest.title = "%02d %s" % [index, LONG]
		quest.description = (LONG + ". ").repeat(4)
		quest.reward_item_ids = [&"berry", &"mushroom_stew"]
		quest.reward_amounts = [2, 1]
		var achievement := F.achievement(StringName("layout_achievement_%02d" % index), [
			F.condition(&"berries", F.STAT, T.COLLECT_ITEM, &"berry", 50), F.condition(&"beetles", F.STAT, T.KILL_ENEMY, &"sewer_beetle", 9)],
			index % 7 as AchievementDefinition.Category)
		achievement.title = quest.title
		achievement.description = quest.description
		achievement.reward_item_ids = [&"berry"]
		achievement.reward_amounts = [1]
		for definition: ContentDefinition in [quest, achievement]:
			ContentRegistry._definitions[definition.id] = definition
			ids.append(definition.id)
	var offered := F.quest(&"layout_offer", [F.objective(&"one", T.COLLECT_ITEM, &"water_drop")], QuestDefinition.Scope.PERSONAL)
	offered.title = LONG
	offered.description = (LONG + ". ").repeat(4)
	offered.repeatable = true
	ContentRegistry._definitions[offered.id] = offered
	ids.append(offered.id)
	return ids

func _ui_open(page: QuestInterface.Page) -> void:
	_ui.close()
	_ui._toggle(page)
	await _frames(3)

func _check_size(label: String, screen: int, requested: Vector2i, fits: bool) -> void:
	var window := _t.get_window()
	print("QUEST UI LAYOUT ", JSON.stringify({"case": label, "screen": screen, "screen_size": str(DisplayServer.screen_get_size(screen)),
		"dpi": DisplayServer.screen_get_dpi(screen), "requested": str(requested), "actual": str(window.size), "viewport": str(_t.get_viewport().get_visible_rect().size),
		"result": "NOT_RUN" if window.size != requested else "CHECKED" if fits else "OFFSCREEN"}))
	if window.size != requested:
		return
	await _ui_open(QuestInterface.Page.QUESTS)
	_check_page(label, _ui._quests)
	await _check_journal_input(label, _ui._quests)
	await _shot(label + "-quests")
	await _ui_open(QuestInterface.Page.ACHIEVEMENTS)
	_check_page(label, _ui._achievements)
	await _check_journal_input(label, _ui._achievements)
	await _shot(label + "-achievements")
	_ui.close()
	var actor := NetworkManager.authoritative_actor(1)
	var milo := _boot.world_layer.get_child(0).get_node("milo") as InteractionTarget
	actor.global_position = milo.global_position
	for frame in 3:
		await _t.get_tree().physics_frame
	_ui.open_resident(milo, actor)
	await _frames(3)
	_check_page(label, _ui._dialogue)
	_t.assert_true(_ui._approved, label + ": dialogue is approved")
	var accepts := _ui._dialogue.find_children("*", "Button", true, false).filter(func(button: Button) -> bool: return button.text.begins_with("DIALOGUE_ACCEPT"))
	_t.assert_true(not accepts.is_empty(), label + ": the dialogue offers a quest")
	if not accepts.is_empty():
		_ui._dialogue.ensure_control_visible(accepts[-1])
		await _frames(2)
		_t.assert_true(_ui._dialogue.get_global_rect().encloses(accepts[-1].get_global_rect()), label + ": scrolling reveals the last choice")
	await _shot(label + "-dialogue")
	await InputProbe.key(_t, KEY_ESCAPE)
	await _check_hud(label)

## Nothing of the modal may lie outside the window unless a scroll container
## holds it, and no visible text may be cut horizontally.
func _check_page(label: String, page: Control) -> void:
	var view := _t.get_viewport().get_visible_rect()
	var lost: Array[String] = []
	for control: Control in page.find_children("*", "Control", true, false) + [page, _ui._heading, _ui._close_button]:
		if not control.is_visible_in_tree() or control.size.x <= 0 or control.size.y <= 0 or control is ScrollBar:
			continue
		var rect := control.get_global_rect()
		var holder := control.get_parent()
		while holder != null and not holder is ScrollContainer:
			holder = holder.get_parent()
		var bounds := view
		if holder is ScrollContainer and holder != control:
			bounds = Rect2((holder as Control).get_global_rect().position.x, -INF, (holder as Control).size.x, INF)
			if rect.position.x >= bounds.position.x - 1 and rect.end.x <= bounds.end.x + 1:
				continue
		elif view.grow(1).encloses(rect):
			continue
		lost.append("%s %s" % [control.get_class(), rect])
	_t.assert_true(lost.is_empty(), "%s: %s stays inside its window: %s" % [label, page.get_class(), lost.slice(0, 4)])

func _check_journal_input(label: String, journal: QuestJournalPanel) -> void:
	var tabs := journal.get_child(1).get_children()
	var rows := {}
	for left: Button in tabs:
		rows[left.get_global_rect()] = true
		for right: Button in tabs:
			if left != right:
				_t.assert_true(not left.get_global_rect().grow(-1).intersects(right.get_global_rect().grow(-1)), label + ": tabs do not overlap")
	await InputProbe.click(_t, tabs[1])
	_t.assert_equal(journal._filter, 1, label + ": a tab answers a click at its place")
	await InputProbe.click(_t, tabs[0])
	await _frames(2)
	var bar := journal._list.get_v_scroll_bar()
	if bar.max_value > bar.page:
		var before := bar.value
		for step in 3:
			_wheel(journal._list.get_global_rect().get_center())
		await _frames(10)
		_t.assert_true(bar.value > before, label + ": the wheel scrolls the list")
	_t.assert_true(journal._detail_scroll.size.y > 150 and journal._list.size.x >= 180, label + ": list and detail keep usable space")
	if journal._detail_scroll.get_v_scroll_bar().visible:
		journal._detail_scroll.scroll_vertical = 100000
		await _frames(2)
		var last := journal._details.get_child(-1) as Control
		_t.assert_true(journal._detail_scroll.get_global_rect().grow(1).encloses(last.get_global_rect()), label + ": the last detail is reachable")

func _wheel(at: Vector2) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_WHEEL_DOWN
	event.position = at
	event.global_position = at
	event.pressed = true
	_t.get_viewport().push_input(event, true)
	event = event.duplicate()
	event.pressed = false
	_t.get_viewport().push_input(event, true)

## The HUD with everything it can show at once.
func _check_hud(label: String) -> void:
	_ui._feed.reset()
	_ui._feed.tracked = &"layout_quest_00"
	_ui._refresh()
	_ui._feed.notify("Achievement unlocked", LONG + "\n" + LONG)
	_hud._on_return_channel_changed(true, 0.6)
	_hud._on_interaction_prompt_changed("E · Talk to Milo")
	await _frames(20)
	var view := _t.get_viewport().get_visible_rect()
	var parts := {"toast": _ui._feed._toast, "tracker": _ui._feed._tracker, "launcher": _hud.status_button,
		"return bar": _hud.return_bar, "prompt": _hud.prompt_label, "panel": _hud.detail_panel}
	for name: String in parts:
		var control: Control = parts[name]
		_t.assert_true(control.is_visible_in_tree() and view.grow(1).encloses(control.get_global_rect()), "%s: the %s is on screen %s" % [label, name, control.get_global_rect()])
	for pair in [["toast", "tracker"], ["toast", "launcher"], ["toast", "return bar"], ["toast", "prompt"], ["tracker", "launcher"],
			["tracker", "return bar"], ["tracker", "prompt"], ["tracker", "panel"], ["launcher", "return bar"], ["launcher", "prompt"]]:
		var left: Rect2 = _drawn(parts[pair[0]])
		var right: Rect2 = _drawn(parts[pair[1]])
		_t.assert_true(not left.grow(-1).intersects(right.grow(-1)), "%s: %s and %s do not overlap %s %s" % [label, pair[0], pair[1], left, right])
	await _shot(label + "-hud")
	_hud._on_return_channel_changed(false, 0.0)
	_hud._on_interaction_prompt_changed("")
	_ui._feed.reset()
	_ui._feed.tracked = &""

## A centred label is wider than its text.
func _drawn(control: Control) -> Rect2:
	var rect := control.get_global_rect()
	if control is Label:
		var width := (control as Label).get_theme_font("font").get_string_size(control.text, HORIZONTAL_ALIGNMENT_LEFT, -1, control.get_theme_font_size("font_size")).x
		return Rect2(rect.get_center().x - width / 2, rect.position.y, width, rect.size.y)
	return rect

func _shot(name: String) -> void:
	if _folder.is_empty():
		return
	await RenderingServer.frame_post_draw
	_t.get_viewport().get_texture().get_image().save_png(_folder.path_join(name + ".png"))
