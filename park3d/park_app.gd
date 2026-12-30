class_name ParkApp
extends Node
## Main scene of the 3D branch: title menu, session, pause and saving.
## The untouched 2.5D game stays reachable from the menu.

const CLASSIC := "res://core/boot.tscn"
const AUTOSAVE := 60.0
var save_path := ParkSave.PATH
var capture_mouse := true       ## tests leave the real cursor alone
var world: ParkWorld
var builder: ParkBuilder
var hud: ParkHud
var menu: CanvasLayer
var settings: SettingsPanel
var _column: VBoxContainer
var _notice: Label
var _confirming := false
var _since_save := 0.0
var net := ParkNet.new()
var _address := "127.0.0.1"

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Release validation of the original game still enters through its own root.
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--export-validation="):
			get_tree().change_scene_to_file.call_deferred(CLASSIC)
			return
	LocalizationManager.initialize()
	settings = preload("res://ui/settings/settings_panel.tscn").instantiate()
	settings.layer = 30
	add_child(settings)
	add_child(net)
	net.opened.connect(_enter_as_guest)
	net.closed.connect(_on_net_closed)
	_make_menu()
	show_menu()
	get_tree().auto_accept_quit = false

func _exit_tree() -> void:
	get_tree().auto_accept_quit = true
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	ParkArt.release()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and menu != null:
		save()
		get_tree().quit()

func _make_menu() -> void:
	menu = CanvasLayer.new()
	menu.layer = 20
	add_child(menu)
	var root := Control.new()
	root.theme = ParkHud.make_theme()
	menu.add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var shade := ColorRect.new()
	shade.name = "Shade"
	root.add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var art := TextureRect.new()
	art.name = "Art"
	art.texture = preload("res://assets/park3d/title.webp")
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	root.add_child(art)
	art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var centre := CenterContainer.new()
	centre.name = "Centre"
	root.add_child(centre)
	centre.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", ParkHud.card(ParkHud.PAPER, 0.96, 34))
	centre.add_child(panel)
	_column = VBoxContainer.new()
	_column.custom_minimum_size.x = 400
	_column.add_theme_constant_override("separation", 11)
	panel.add_child(_column)

func _button(key: String, action: Callable, enabled: bool = true) -> Button:
	var button := Button.new()
	button.text = key
	button.disabled = not enabled
	button.pressed.connect(action)
	_column.add_child(button)
	return button

## The title menu, or the pause menu while a park is open.
func show_menu(notice: String = "") -> void:
	for child in _column.get_children():
		_column.remove_child(child)
		child.queue_free()
	var title := Label.new()
	title.text = "PARK_TITLE" if world == null else "PARK_PAUSED"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 36)
	_column.add_child(title)
	_notice = Label.new()
	_notice.text = notice if not notice.is_empty() else ("PARK_SUBTITLE" if world == null else "PARK_CLIMB_HINT")
	_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_column.add_child(_notice)
	var first: Button
	if world == null:
		var saved := ParkSave.exists(save_path)
		first = _button("PARK_CONTINUE", continue_game, saved)
		var fresh := _button("PARK_NEW_CONFIRM" if _confirming else "PARK_NEW", new_game)
		if not saved:
			first = fresh
		_button("PARK_TOGETHER", show_together)
		_button("MENU_SETTINGS", settings.open)
		_button("PARK_CLASSIC", open_classic)
		_button("PARK_QUIT", func() -> void: get_tree().quit())
	else:
		first = _button("PARK_RESUME", resume)
		if net.role == ParkNet.Role.OFF:
			_button("PARK_INVITE", open_to_friends)
		elif net.role == ParkNet.Role.HOST:
			_notice.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
			_notice.text = LocalizationManager.text("PARK_NET_HOSTING", {"address": " · ".join(ParkNet.addresses()), "count": net.roster.size()})
		_button("MENU_SETTINGS", settings.open)
		_button("PARK_TO_TITLE" if not net.is_guest() else "PARK_NET_LEAVE", leave_park)
	_show_menu(first)

func _show_menu(first: Control) -> void:
	var root := menu.get_child(0)
	(root.get_node("Shade") as ColorRect).color = Color(0.12, 0.1, 0.05, 0.45)
	# The title keeps to the left so the picture's hamster stays in view.
	(root.get_node("Art") as TextureRect).visible = world == null
	(root.get_node("Centre") as Control).anchor_right = 0.46 if world == null else 1.0
	menu.visible = true
	# A shared park goes on while one of its players reads a menu.
	get_tree().paused = world != null and net.role == ParkNet.Role.OFF
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	first.grab_focus()

func new_game() -> void:
	# Starting over replaces the save, so the button asks a second time.
	if ParkSave.exists(save_path) and not _confirming:
		_confirming = true
		show_menu("PARK_NEW_WARNING")
		return
	_confirming = false
	enter(ParkState.new(ParkLayout.new()))
	save()

func continue_game() -> void:
	var state := ParkSave.load_state(ParkLayout.new(), save_path)
	if state == null:
		show_menu("PARK_LOAD_FAILED")
		return
	enter(state)

## Title screen page for playing together.
func show_together(notice: String = "PARK_TOGETHER_HINT") -> void:
	for child in _column.get_children():
		_column.remove_child(child)
		child.queue_free()
	var title := Label.new()
	title.text = "PARK_TOGETHER"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 36)
	_column.add_child(title)
	_notice = Label.new()
	_notice.text = notice
	_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_column.add_child(_notice)
	var waiting := net.is_guest()
	var first := _button("PARK_NET_HOST", host_game, not waiting)
	var field := LineEdit.new()
	field.text = _address
	field.placeholder_text = "MULTIPLAYER_HOST_ADDRESS"
	field.max_length = 64
	field.editable = not waiting
	field.alignment = HORIZONTAL_ALIGNMENT_CENTER
	field.text_changed.connect(func(text: String) -> void: _address = text)
	field.text_submitted.connect(func(_text: String) -> void: join_game(_address))
	_column.add_child(field)
	_button("PARK_NET_JOIN", func() -> void: join_game(_address), not waiting)
	var back := _button("PARK_BACK", func() -> void:
		net.close()
		show_menu())
	_show_menu(back if waiting else first)

## Opens the saved park, or a new one, to friends.
func host_game() -> void:
	var state: ParkState = null
	if ParkSave.exists(save_path):
		state = ParkSave.load_state(ParkLayout.new(), save_path)
		if state == null:
			show_together("PARK_LOAD_FAILED")
			return
	else:
		state = ParkState.new(ParkLayout.new())
	enter(state)
	open_to_friends()

func open_to_friends(port: int = ParkNet.PORT) -> bool:
	if not net.host(port):
		show_menu("PARK_NET_PORT_BUSY")
		return false
	net.attach(world)
	resume()
	hud.toast(LocalizationManager.text("PARK_NET_HOSTING", {"address": " · ".join(ParkNet.addresses()), "count": 1}))
	return true

func join_game(address: String) -> void:
	if net.join(address, ParkLayout.new()):
		show_together("PARK_NET_JOINING")
	else:
		show_together("PARK_NET_BAD_ADDRESS")

func _enter_as_guest() -> void:
	enter(net.state, net.slot)
	net.attach(world)

func _on_net_closed(reason: String) -> void:
	if world != null:
		_drop_world()
	show_together(reason)

func enter(state: ParkState, slot: int = 0) -> void:
	world = ParkWorld.new()
	world.net = net
	world.hero.slot = slot
	world.deciding = not net.is_guest()
	world.name = "ParkWorld"
	world.process_mode = Node.PROCESS_MODE_PAUSABLE
	world.setup(state)
	add_child(world)
	builder = ParkBuilder.new()
	builder.setup(world)
	world.add_child(builder)
	hud = ParkHud.new()
	hud.process_mode = Node.PROCESS_MODE_PAUSABLE
	hud.setup(world, builder)
	add_child(hud)
	state.quests_changed.connect(func() -> void: _since_save = AUTOSAVE - 2.0)
	_since_save = 0.0
	resume()

func resume() -> void:
	menu.visible = false
	get_tree().paused = false

func leave_park() -> void:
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

func open_classic() -> void:
	get_tree().change_scene_to_file(CLASSIC)

func save() -> bool:
	# Only the host's own save file remembers a shared park.
	if world == null or net.is_guest():
		return true
	_since_save = 0.0
	if ParkSave.store(world.state, save_path):
		return true
	push_error("Cannot write %s" % save_path)
	hud.toast(LocalizationManager.text("PARK_SAVE_FAILED"))
	if menu.visible:
		_notice.text = "PARK_SAVE_FAILED"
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
	elif event.is_action_pressed(&"park_build") and not hud.is_open():
		builder.toggle(not builder.active)
	else:
		return
	get_viewport().set_input_as_handled()
