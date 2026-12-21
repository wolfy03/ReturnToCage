extends Node
## P8/P9 rendered check of the constellation screen. P8 mode opens the read-only
## preview scene and saves the map in English and Korean; it checks that the eight
## stars and eight lines are on the map and no detail text is clipped. A human
## looks at the pictures.
##
##   godot --path . --resolution 1920x1080 res://tests/integration/constellation_capture_probe.tscn -- --shots <dir>

const PREVIEW := preload("res://ui/perks/constellation_preview.tscn")
const InputProbe := preload("res://tests/integration/test_inventory_windows.gd")

var _shots := ""
var _failed := false

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var at := args.find("--shots")
	if at < 0 or at + 1 >= args.size() or DisplayServer.get_name() == "headless":
		print("CONSTELLATION CAPTURE FAIL: needs a window and --shots <directory>")
		get_tree().quit(1)
		return
	_shots = args[at + 1]
	DirAccess.make_dir_recursive_absolute(_shots)
	if args.has("--app"):
		await _run_app()
		return
	var preview := PREVIEW.instantiate()
	add_child(preview)
	await _frames(10)
	var view: ConstellationView = preview.view
	var size := get_viewport().get_visible_rect().size
	var tag := "%dx%d" % [size.x, size.y]
	for language in ["en", "ko"]:
		LocalizationManager.set_language(language, false)
		for perk_id in [&"perk_first_breath", &"perk_deep_breath", &"perk_light_step", &"perk_guard", &"perk_mana_pool", &"perk_mana_flow"]:
			view.select(perk_id)
			await _frames(4)
			_check_view(view, size, "%s %s" % [language, perk_id])
			await _shot("%s_%s_%s" % [tag, language, perk_id])
	LocalizationManager.set_language("en", false)
	print("CONSTELLATION CAPTURE %s" % ("FAIL" if _failed else "PASS"))
	get_tree().quit(1 if _failed else 0)

## P9: the real app. A new game from the menu, U opens the window, Invest asks,
## Cancel keeps the point, Confirm spends it, Escape and U close and reopen.
func _run_app() -> void:
	LocalizationManager.set_language("en", false)
	var boot := preload("res://core/boot.tscn").instantiate() as AppRoot
	add_child(boot)
	for attempt in 5:
		await _frames(15)
		if GameSession.phase == GameSession.Phase.MENU:
			await InputProbe.click(self, boot.new_game_button)
	var arrived := false
	for frame in 600:
		if SceneRouter.current_world_id() == &"settlement" and NetworkManager.authoritative_actor(GameSession.get_local_peer_id()) != null:
			arrived = true
			break
		await get_tree().process_frame
	_check(arrived, "the settlement loads")
	await _frames(30)
	var window := get_tree().get_first_node_in_group(&"constellation_window") as ConstellationWindow
	_check(window != null, "the boot scene has the constellation window")
	if window == null:
		_finish()
		return
	var size := get_viewport().get_visible_rect().size
	var tag := "%dx%d" % [size.x, size.y]
	await InputProbe.key(self, KEY_U, 117)
	await _frames(5)
	_check(window.is_open() and LocalInputContext.is_gameplay_blocked(), "U opens the window")
	_check_view(window.view, size, "app open")
	await _shot("%s_app_01_open" % tag)
	await InputProbe.click(self, window._invest_button)
	await _frames(5)
	_check(window.is_confirming(), "Invest asks for confirmation")
	await _shot("%s_app_02_confirm" % tag)
	await InputProbe.click(self, window._cancel_button)
	await _frames(5)
	var personal := GameSession.progression.get_personal_progression(GameSession.get_local_player_id())
	_check(not window.is_confirming() and GameSession.perks().points(personal).available == 1, "Cancel keeps the point")
	await InputProbe.click(self, window._invest_button)
	await _frames(5)
	await InputProbe.click(self, window._confirm_button)
	await _frames(5)
	_check(personal.perks.rank(&"perk_first_breath") == 1 and GameSession.perks().points(personal).available == 0, "Confirm buys A for the point")
	await _shot("%s_app_03_bought" % tag)
	LocalizationManager.set_language("ko", false)
	await _frames(5)
	_check_view(window.view, size, "app ko")
	await _shot("%s_app_04_bought_ko" % tag)
	LocalizationManager.set_language("en", false)
	await InputProbe.key(self, KEY_ESCAPE)
	await _frames(5)
	_check(not window.is_open() and not LocalInputContext.is_gameplay_blocked(), "Escape closes the window")
	_finish()

func _finish() -> void:
	print("CONSTELLATION CAPTURE %s" % ("FAIL" if _failed else "PASS"))
	get_tree().quit(1 if _failed else 0)

func _check_view(view: ConstellationView, size: Vector2, label: String) -> void:
	_check(view.map.stars.size() == 8 and view.map.edges.size() == 8, "eight stars and eight lines (%s)" % label)
	var map_rect := view.map.get_global_rect()
	_check(view.title_label.get_line_count() == 1 and view.points_label.get_line_count() == 1, "the header stays on one line (%s)" % label)
	_check(map_rect.size.y >= view.size.y * 0.6, "the map keeps most of the height (%s of %s, %s)" % [map_rect.size.y, view.size.y, label])
	for perk_id in view.map.stars:
		_check(map_rect.encloses(view.map.stars[perk_id].get_global_rect()), "%s is inside the map (%s)" % [perk_id, label])
	_check(Rect2(Vector2.ZERO, size).encloses(view.get_global_rect()), "the screen fits the window (%s)" % label)
	for text_label in [view.title_label, view.points_label, view.name_label, view.description_label, view.rank_label,
			view.now_label, view.next_label, view.cost_label, view.status_label]:
		if text_label.visible and not text_label.text.is_empty():
			_check(text_label.get_visible_line_count() >= text_label.get_line_count(), "%s is not clipped (%s)" % [text_label.text, label])
			_check(Rect2(Vector2.ZERO, size).encloses(text_label.get_global_rect()), "%s is on screen (%s)" % [text_label.text, label])

func _shot(label: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_shots.path_join(label + ".png"))

func _frames(count: int) -> void:
	for frame in count:
		await get_tree().process_frame

func _check(value: bool, label: String) -> void:
	if not value:
		push_error("CONSTELLATION CAPTURE: " + label)
		_failed = true
