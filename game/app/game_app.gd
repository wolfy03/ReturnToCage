class_name GameApp
extends Node
## Main scene of the game: title menu, session, pause and saving.

const AUTOSAVE := 60.0
## The scene supplies a MapLayout subclass. No gameplay code selects a map.
@export var map_script: GDScript
var layout: MapLayout
var save_path := ""
var capture_mouse := true       ## tests leave the real cursor alone
var world: GameWorld
var builder: BuildController
var hud: GameHud
var menu: CanvasLayer
var credits := CreditsPanel.new()
var settings: SettingsPanel
var _column: VBoxContainer
var _notice: Label
var _confirming := false
var _closing := false
var _since_save := 0.0
var net := CoopSession.new()
var _address := "127.0.0.1"

func _ready() -> void:
	if map_script != null and map_script.can_instantiate():
		layout = map_script.new() as MapLayout
	if layout == null or not layout.is_valid():
		push_error("Invalid map definition")
		get_tree().quit(1)
		return
	if save_path.is_empty():
		save_path = layout.save_path()
	process_mode = Node.PROCESS_MODE_ALWAYS
	LocalizationManager.initialize()
	settings = preload("res://ui/settings/settings_panel.tscn").instantiate()
	settings.layer = 30
	add_child(settings)
	settings.tabs.ui_scale_changed.connect(_apply_ui_scale)
	_apply_ui_scale()
	add_child(net)
	net.opened.connect(_enter_as_guest)
	net.closed.connect(_on_net_closed)
	_make_menu()
	show_menu()
	get_tree().auto_accept_quit = false

func _apply_ui_scale() -> void:
	get_window().content_scale_factor = LocalSettings.ui_scale / 100.0

func _exit_tree() -> void:
	get_tree().auto_accept_quit = true
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	GameArt.release()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and menu != null and not _closing:
		await shutdown()
		get_tree().quit()

## Let the audio mixer release looping tracks before the engine shuts down.
func shutdown() -> void:
	_closing = true
	save()
	net.close()
	if world != null:
		_drop_world()
		if DisplayServer.get_name() != "headless":
			await get_tree().create_timer(0.2, true, false, true).timeout

func _make_menu() -> void:
	menu = CanvasLayer.new()
	menu.layer = 20
	add_child(menu)
	var root := Control.new()
	root.theme = GameTheme.make_theme()
	menu.add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var shade := ColorRect.new()
	shade.name = "Shade"
	root.add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var art := TextureRect.new()
	art.name = "Art"
	art.texture = layout.title_image
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	root.add_child(art)
	art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var centre := CenterContainer.new()
	centre.name = "Centre"
	root.add_child(centre)
	centre.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", GameTheme.card(GameTheme.PAPER, 0.96, 34))
	centre.add_child(panel)
	_column = VBoxContainer.new()
	_column.custom_minimum_size.x = 400
	_column.add_theme_constant_override("separation", 11)
	panel.add_child(_column)
	root.add_child(credits)
	credits.visibility_changed.connect(func() -> void: centre.visible = not credits.visible)

func _button(key: String, action: Callable, enabled: bool = true) -> Button:
	var button := Button.new()
	button.text = key
	button.disabled = not enabled
	button.pressed.connect(action)
	_column.add_child(button)
	return button

## The title menu, or the pause menu while a world is open.
func show_menu(notice: String = "") -> void:
	for child in _column.get_children():
		_column.remove_child(child)
		child.queue_free()
	var title := Label.new()
	title.text = "GAME_TITLE" if world == null else "GAME_PAUSED"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 36)
	_column.add_child(title)
	_notice = Label.new()
	_notice.text = notice if not notice.is_empty() else (layout.subtitle_key if world == null else "GAME_CLIMB_HINT")
	_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_column.add_child(_notice)
	var first: Button
	if world == null:
		var saved := GameSave.exists(save_path)
		first = _button("GAME_CONTINUE", continue_game, saved)
		var fresh := _button("GAME_NEW_CONFIRM" if _confirming else "GAME_NEW", new_game)
		if not saved:
			first = fresh
		_button("GAME_TOGETHER", show_together)
		_button("MENU_SETTINGS", settings.open)
		_button("GAME_CREDITS", credits.open)
		_button("GAME_QUIT", func() -> void: get_tree().quit())
	else:
		first = _button("GAME_RESUME", resume)
		if net.role == CoopSession.Role.OFF:
			_button("GAME_INVITE", open_to_friends)
		elif net.role == CoopSession.Role.HOST:
			_notice.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
			_notice.text = LocalizationManager.text("GAME_NET_HOSTING", {"address": " · ".join(CoopSession.addresses()), "count": net.roster.size()})
		_button("MENU_SETTINGS", settings.open)
		_button("GAME_TO_TITLE" if not net.is_guest() else "GAME_NET_LEAVE", leave_world)
	_show_menu(first)

func _show_menu(first: Control) -> void:
	var root := menu.get_child(0)
	(root.get_node("Shade") as ColorRect).color = Color(0.12, 0.1, 0.05, 0.45)
	# The title keeps to the left so the picture's hamster stays in view.
	(root.get_node("Art") as TextureRect).visible = world == null
	(root.get_node("Centre") as Control).anchor_right = 0.46 if world == null else 1.0
	menu.visible = true
	# A shared world goes on while one of its players reads a menu.
	get_tree().paused = world != null and net.role == CoopSession.Role.OFF
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	first.grab_focus()

func new_game() -> void:
	# Starting over replaces the save, so the button asks a second time.
	if GameSave.exists(save_path) and not _confirming:
		_confirming = true
		show_menu("GAME_NEW_WARNING")
		return
	_confirming = false
	enter(GameState.new(layout))
	save()

func continue_game() -> void:
	var state := GameSave.load_state(layout, save_path)
	if state == null:
		show_menu("GAME_LOAD_FAILED")
		return
	enter(state)

## Title screen page for playing together.
func show_together(notice: String = "GAME_TOGETHER_HINT") -> void:
	for child in _column.get_children():
		_column.remove_child(child)
		child.queue_free()
	var title := Label.new()
	title.text = "GAME_TOGETHER"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 36)
	_column.add_child(title)
	_notice = Label.new()
	_notice.text = notice
	_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_column.add_child(_notice)
	var waiting := net.is_guest()
	var first := _button("GAME_NET_HOST", host_game, not waiting)
	var field := LineEdit.new()
	field.text = _address
	field.placeholder_text = "MULTIPLAYER_HOST_ADDRESS"
	field.max_length = 64
	field.editable = not waiting
	field.alignment = HORIZONTAL_ALIGNMENT_CENTER
	field.text_changed.connect(func(text: String) -> void: _address = text)
	field.text_submitted.connect(func(_text: String) -> void: join_game(_address))
	_column.add_child(field)
	_button("GAME_NET_JOIN", func() -> void: join_game(_address), not waiting)
	var back := _button("GAME_BACK", func() -> void:
		net.close()
		show_menu())
	_show_menu(back if waiting else first)

## Opens the saved world, or a new one, to friends.
func host_game() -> void:
	var state: GameState = null
	if GameSave.exists(save_path):
		state = GameSave.load_state(layout, save_path)
		if state == null:
			show_together("GAME_LOAD_FAILED")
			return
	else:
		state = GameState.new(layout)
	enter(state)
	open_to_friends()

func open_to_friends(port: int = CoopSession.PORT) -> bool:
	if not net.host(port):
		show_menu("GAME_NET_PORT_BUSY")
		return false
	net.attach(world)
	resume()
	hud.toast(LocalizationManager.text("GAME_NET_HOSTING", {"address": " · ".join(CoopSession.addresses()), "count": 1}))
	return true

func join_game(address: String) -> void:
	if net.join(address, layout):
		show_together("GAME_NET_JOINING")
	else:
		show_together("GAME_NET_BAD_ADDRESS")

func _enter_as_guest() -> void:
	enter(net.state, net.slot)
	net.attach(world)

func _on_net_closed(reason: String) -> void:
	if world != null:
		_drop_world()
	show_together(reason)

func enter(state: GameState, slot: int = 0) -> void:
	if state.layout.map_id != layout.map_id:
		push_error("State does not belong to the active map")
		return
	world = GameWorld.new()
	world.net = net
	world.hero.slot = slot
	world.deciding = not net.is_guest()
	world.name = "GameWorld"
	world.process_mode = Node.PROCESS_MODE_PAUSABLE
	world.setup(state)
	add_child(world)
	builder = BuildController.new()
	builder.setup(world)
	world.add_child(builder)
	hud = GameHud.new()
	hud.process_mode = Node.PROCESS_MODE_PAUSABLE
	hud.setup(world, builder)
	add_child(hud)
	settings.tabs.bindings_changed.connect(hud.refresh_controls)
	state.quests_changed.connect(func() -> void: _since_save = AUTOSAVE - 2.0)
	_since_save = 0.0
	resume()

func resume() -> void:
	menu.visible = false
	get_tree().paused = false

func leave_world() -> void:
	if not save():
		return
	net.close()
	_drop_world()
	show_menu()

func _drop_world() -> void:
	world.queue_free()
	hud.queue_free()
	world = null
	hud = null
	builder = null

func save() -> bool:
	# Only the host's own save file remembers a shared world.
	if world == null or net.is_guest():
		return true
	_since_save = 0.0
	if GameSave.store(world.state, save_path):
		return true
	push_error("Cannot write %s" % save_path)
	hud.toast(LocalizationManager.text("GAME_SAVE_FAILED"))
	if menu.visible:
		_notice.text = "GAME_SAVE_FAILED"
	return false

func _process(delta: float) -> void:
	if world == null:
		return
	world.hero.frozen = menu.visible or settings.is_open() or hud.is_open()
	if menu.visible and get_tree().paused:
		return
	_since_save += delta
	if _since_save > AUTOSAVE:
		save()
	var wants_cursor := hud.is_open() or settings.is_open() or menu.visible
	var mode := Input.MOUSE_MODE_VISIBLE if wants_cursor else Input.MOUSE_MODE_CAPTURED
	if capture_mouse and Input.mouse_mode != mode and DisplayServer.window_is_focused():
		Input.mouse_mode = mode

func _unhandled_input(event: InputEvent) -> void:
	if world == null or settings.is_open():
		return
	if event.is_action_pressed(&"pause"):
		if menu.visible:
			resume()
		elif hud.is_open():
			hud.close_all()
		elif builder.active:
			builder.toggle(false)
		else:
			show_menu()
	elif menu.visible:
		return
	elif event.is_action_pressed(&"interact"):
		if hud.is_open():
			hud.close_all()
		elif not builder.active:
			world.act()
	elif event.is_action_pressed(&"use_quick_item") and not hud.is_open():
		world.request(&"eat")
	elif event.is_action_pressed(&"open_inventory") or event.is_action_pressed(&"open_status"):
		hud.toggle_craft()
	elif event.is_action_pressed(&"game_build") and not hud.is_open():
		builder.toggle(not builder.active)
	else:
		return
	get_viewport().set_input_as_handled()
