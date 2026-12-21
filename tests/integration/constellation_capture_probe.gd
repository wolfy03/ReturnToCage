extends Node
## P8/P9 rendered check of the constellation screen. P8 mode opens the read-only
## preview scene and saves the map in English and Korean; it checks that the six
## stars and six lines are on the map and no detail text is clipped. A human
## looks at the pictures.
##
##   godot --path . --resolution 1920x1080 res://tests/integration/constellation_capture_probe.tscn -- --shots <dir>

const PREVIEW := preload("res://ui/perks/constellation_preview.tscn")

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
	var preview := PREVIEW.instantiate()
	add_child(preview)
	await _frames(10)
	var view: ConstellationView = preview.view
	var size := get_viewport().get_visible_rect().size
	var tag := "%dx%d" % [size.x, size.y]
	for language in ["en", "ko"]:
		LocalizationManager.set_language(language, false)
		for perk_id in [&"perk_first_breath", &"perk_deep_breath", &"perk_light_step", &"perk_guard"]:
			view.select(perk_id)
			await _frames(4)
			_check_view(view, size, "%s %s" % [language, perk_id])
			await _shot("%s_%s_%s" % [tag, language, perk_id])
	LocalizationManager.set_language("en", false)
	print("CONSTELLATION CAPTURE %s" % ("FAIL" if _failed else "PASS"))
	get_tree().quit(1 if _failed else 0)

func _check_view(view: ConstellationView, size: Vector2, label: String) -> void:
	_check(view.map.stars.size() == 6 and view.map.edges.size() == 6, "six stars and six lines (%s)" % label)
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
