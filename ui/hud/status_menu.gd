class_name StatusMenu
extends CanvasLayer
## Common navigation above the existing item, constellation and journal layers.
## The menu keeps input captured while one page hands off to another.

enum Page { STATUS, GEAR, BAG, SKILLS, PERKS, JOURNAL, QUESTS, MAP, SYSTEM, WORKBENCH, STORAGE }
const STATIONS := {Page.WORKBENCH: &"workbench", Page.STORAGE: &"storage_chest"}
const STATION_TITLES := {Page.WORKBENCH: "HUD_CRAFTING", Page.STORAGE: "HUD_STORAGE"}
const TITLES := [
	"HUD_STATUS", "HUD_EQUIPMENT", "HUD_INVENTORY", "HUD_SKILLS", "HUD_PERKS",
	"HUD_JOURNAL", "HUD_QUESTS", "HUD_MAP", "HUD_SYSTEM",
]
const SHORTCUTS := {
	&"open_map": Page.MAP,
	&"open_inventory": Page.BAG, &"open_equipment": Page.GEAR, &"open_perks": Page.PERKS,
	&"open_quest_journal": Page.QUESTS, &"open_achievement_journal": Page.JOURNAL,
}

var current := -1
var tabs: Array[Button] = []
var pages: Dictionary[int, VBoxContainer] = {}
var notice := Label.new()
var _items: InventoryPresenter
var _quests: QuestInterface
var _perks: ConstellationWindow
var _network: MultiplayerPanel
var _main_menu: Control
var _navigation: Control
var _strip := HBoxContainer.new()
var _backdrop := ColorRect.new()
var _panel := PanelContainer.new()
var _center := CenterContainer.new()
var _changing := false
var _frame: ItemWindowFrame
var _original_position: Vector2

func _ready() -> void:
	layer = 47
	hide()
	# Keep the dimmer below the interactive windows (layers 20, 45, 46).
	var underlay := CanvasLayer.new()
	underlay.layer = 18
	add_child(underlay)
	underlay.add_child(_backdrop)
	_backdrop.hide()
	_backdrop.color = Color("080f15bc")
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_backdrop.theme = ItemUIStyle.make_theme()
	_backdrop.theme.default_font_size = 16
	_backdrop.add_child(_center)
	_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_center.offset_top = 60
	_center.add_child(_panel)
	_panel.custom_minimum_size.x = 640
	var surface := ItemUIStyle.box(Color("192725"), ItemUIStyle.ACCENT, 2)
	surface.content_margin_left = 26
	surface.content_margin_right = 26
	surface.content_margin_top = 16
	surface.content_margin_bottom = 16
	surface.shadow_size = 10
	surface.shadow_color = Color("00000060")
	_panel.add_theme_stylebox_override("panel", surface)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 16)
	_panel.add_child(column)
	for page in [Page.STATUS, Page.SKILLS, Page.STORAGE, Page.WORKBENCH, Page.MAP, Page.SYSTEM]:
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 14)
		column.add_child(box)
		pages[page] = box
		var heading := Label.new()
		heading.text = STATION_TITLES[page] if page in STATIONS else TITLES[page]
		heading.add_theme_font_size_override("font_size", 24)
		heading.add_theme_color_override("font_color", ItemUIStyle.ACCENT)
		if page in STATIONS:
			var header := HBoxContainer.new()
			box.add_child(header)
			heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			header.add_child(heading)
			var dismiss := Button.new()
			dismiss.text = "UI_CLOSE"
			dismiss.custom_minimum_size.x = 90
			dismiss.pressed.connect(close)
			header.add_child(dismiss)
		else:
			box.add_child(heading)
		box.add_child(HSeparator.new())
	var atlas := preload("res://ui/hud/world_map.gd").new()
	pages[Page.MAP].add_child(atlas)
	atlas.travelled.connect(close)
	notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	notice.max_lines_visible = 3
	notice.add_theme_color_override("font_color", Color("a7dfbe"))
	column.add_child(notice)
	_build_tabs()
	_panel.minimum_size_changed.connect(apply_ui_scale, CONNECT_DEFERRED)
	get_viewport().size_changed.connect(_center_item, CONNECT_DEFERRED)

func apply_ui_scale() -> void:
	if not is_inside_tree():
		return
	UiScale.fit(_navigation, _strip.get_combined_minimum_size() + Vector2(12, 0))
	var minimum := _panel.get_combined_minimum_size()
	var top := 0.0 if current in STATIONS else 60.0 * _navigation.scale.y
	var bottom := _hotbar_height() if current == Page.SKILLS else 0.0
	UiScale.fit(_backdrop, minimum, top + bottom + 8.0)
	_center.offset_top = top / _backdrop.scale.y
	_center.offset_bottom = -bottom / _backdrop.scale.y
	_center.offset_right = 0
	if current == Page.SYSTEM and is_instance_valid(_network):
		# Shift only enough to clear the connection panel at the right edge.
		var right := (_network.left_edge() - 10.0) / _backdrop.scale.x
		_center.offset_right = minf(0.0, 2.0 * right - minimum.x - _backdrop.size.x)

func _build_tabs() -> void:
	_navigation = UiScale.wrap(self)
	var strip := _strip
	_navigation.add_child(strip)
	strip.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	strip.grow_horizontal = Control.GROW_DIRECTION_BOTH
	strip.offset_top = 10
	strip.theme = ItemUIStyle.make_theme()
	strip.theme.default_font_size = 16
	var group := ButtonGroup.new()
	for page in TITLES.size():
		var tab := Button.new()
		tab.text = TITLES[page]
		tab.custom_minimum_size = Vector2(94, 42)
		tab.toggle_mode = true
		tab.button_group = group
		tab.add_theme_stylebox_override("normal", ItemUIStyle.box(Color("192624"), Color("8b805c")))
		tab.add_theme_stylebox_override("pressed", ItemUIStyle.box(Color("edd398"), Color("fff1c9"), 2))
		tab.add_theme_color_override("font_pressed_color", Color("20281f"))
		tab.add_theme_color_override("font_hover_pressed_color", Color("20281f"))
		tab.add_theme_color_override("font_focus_color", Color("ffffff"))
		tab.pressed.connect(select.bind(page))
		strip.add_child(tab)
		tabs.append(tab)
	var exit := Button.new()
	exit.text = "UI_CLOSE"
	exit.custom_minimum_size.x = 82
	exit.pressed.connect(close)
	strip.add_child(exit)
	refresh_shortcuts()

func refresh_shortcuts() -> void:
	for action: StringName in SHORTCUTS:
		tabs[SHORTCUTS[action]].tooltip_text = KeyBindings.caption(action)

func configure(quests: QuestInterface, perks: ConstellationWindow, network: MultiplayerPanel, menu: Control) -> void:
	_quests = quests
	_perks = perks
	_network = network
	_main_menu = menu
	_main_menu.visibility_changed.connect(_update_network)
	_quests.use_status_menu()
	_quests.closed.connect(_page_closed.bind([Page.QUESTS, Page.JOURNAL]))
	_perks.closed.connect(_page_closed.bind([Page.PERKS]))
	_update_network()

func bind_items(items: InventoryPresenter) -> void:
	_items = items
	items.inventory_window.closed.connect(_page_closed.bind([Page.BAG]))
	items.equipment_window.closed.connect(_page_closed.bind([Page.GEAR]))

func _update_network() -> void:
	if is_instance_valid(_network):
		_network.set_display_mode(_main_menu.visible or current == Page.SYSTEM, current < 0)

func _input(event: InputEvent) -> void:
	if event.is_echo() or not event.is_pressed() or (current < 0 and not event.is_action_pressed(&"open_status") and not event.is_action_pressed(&"open_map")):
		return
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit:
		return
	var settings := get_tree().get_first_node_in_group(&"settings_panel") as SettingsPanel
	if settings != null and settings.is_open():
		# Do not let a window shortcut open a second screen behind Settings.
		for action: StringName in SHORTCUTS:
			if event.is_action_pressed(action):
				get_viewport().set_input_as_handled()
				break
		return
	if current == Page.PERKS and _perks.is_confirming():
		return
	if event.is_action_pressed(&"open_map"):
		if current == Page.MAP:
			close()
		elif current >= 0:
			select(Page.MAP)
		elif not open(Page.MAP):
			return
	elif event.is_action_pressed(&"open_status"):
		if current >= 0:
			close()
		elif not open():
			return
	elif current < 0:
		return
	elif event.is_action_pressed(&"pause"):
		close()
	elif event is InputEventKey and event.physical_keycode in [KEY_PAGEUP, KEY_PAGEDOWN]:
		var direction := 1 if event.physical_keycode == KEY_PAGEDOWN else -1
		select(posmod(current + direction, tabs.size()))
	else:
		for action: StringName in SHORTCUTS:
			if event.is_action_pressed(action):
				select(SHORTCUTS[action])
				get_viewport().set_input_as_handled()
				return
		return
	get_viewport().set_input_as_handled()

func open(page: int = Page.STATUS) -> bool:
	if page < 0 or page >= Page.size() or current >= 0 or get_tree().paused or GameSession.phase == GameSession.Phase.MENU \
			or GameSession.session_id.is_empty() or LocalInputContext.is_gameplay_blocked():
		return false
	var runtime := GameSession.get_player_runtime(GameSession.get_local_peer_id())
	if runtime != null and runtime.life_phase != PlayerRuntimeState.LifePhase.ALIVE:
		return false
	LocalInputContext.acquire(self)
	show()
	select(page)
	return true

func select(page: int) -> void:
	if not visible or _changing or current == page or page < 0 or page >= Page.size():
		return
	if current == Page.PERKS and _perks.is_confirming():
		tabs[current].button_pressed = true
		return
	_changing = true
	_leave_page()
	current = page
	_update_network()
	# Settlement interactions reuse the panel without adding navigation tabs.
	_navigation.visible = page not in STATIONS
	if _navigation.visible:
		tabs[page].button_pressed = true
		tabs[page].grab_focus()
	for id in pages:
		pages[id].visible = id == page
	_panel.visible = pages.has(page)
	apply_ui_scale()
	_backdrop.visible = _panel.visible or page in [Page.GEAR, Page.BAG]
	if _quests != null:
		_quests.set_status_open(true)
	match page:
		Page.GEAR, Page.BAG:
			_frame = _items.equipment_window if page == Page.GEAR else _items.inventory_window
			_original_position = _frame.position
			_items.refresh()
			_frame.show_window()
			_center_item()
			_center_item.call_deferred()
		Page.PERKS:
			if _perks == null:
				_changing = false
				close()
				return
			_perks.in_status_menu = true
			if not _perks.open():
				close.call_deferred()
		Page.JOURNAL, Page.QUESTS:
			if _quests == null or not _quests.open_journal(page == Page.JOURNAL):
				close.call_deferred()
	_changing = false

func _hotbar_height() -> float:
	# Allow for the HUD's bottom padding and a gap above the drop targets.
	return (SkillSlotBar.BAR_SIZE.y + 14.0) * LocalSettings.ui_scale / 100.0

func _center_item() -> void:
	if _frame != null:
		_frame.fit_to_viewport()
		var bounds := get_viewport().get_visible_rect().size
		var top := 60.0 * _navigation.scale.y
		var bottom := bounds.y
		if current == Page.BAG:
			bottom -= _hotbar_height()
		var factor := minf(_frame.scale.y, (bottom - top) / _frame.size.y)
		_frame.scale = Vector2.ONE * factor
		_frame.position = ((Vector2(bounds.x, bottom + top) - _frame.size * factor) * 0.5).round()

func _page_closed(owners: Array) -> void:
	if not _changing and current in owners:
		close()

func _leave_page() -> void:
	if _frame != null:
		if _frame.visible:
			_frame.hide_window()
		_frame.position = _original_position
		_frame = null
	if current in [Page.JOURNAL, Page.QUESTS] and is_instance_valid(_quests):
		_quests.close_journal()
	if current == Page.PERKS and is_instance_valid(_perks):
		_perks.in_status_menu = false
		if _perks.is_open():
			_perks.close()

func close() -> void:
	if current < 0:
		return
	_changing = true
	_leave_page()
	current = -1
	_changing = false
	if is_instance_valid(_quests):
		_quests.set_status_open(false)
	_backdrop.hide()
	hide()
	_update_network()
	LocalInputContext.release(self)

func _exit_tree() -> void:
	LocalInputContext.release(self)
