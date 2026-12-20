extends Node
## S6/S9 rendered check of the skill slots in the real app. It boots core/boot,
## starts a new game with the menu button, presses the number keys through the
## viewport and saves screenshots: ready/locked, a refused 2, a running sprint
## with its cooldown, the inventory and the quest journal open on top, and the
## same in Korean. It checks the bar against the model and the overlap of the
## bar with other HUD controls; a human looks at the pictures.
##
##   godot --path . --resolution 1920x1080 res://tests/integration/skill_hud_capture_probe.tscn -- --shots <dir>

const InputProbe := preload("res://tests/integration/test_inventory_windows.gd")

var _boot: AppRoot
var _shots := ""
var _failed := false

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var at := args.find("--shots")
	if at < 0 or at + 1 >= args.size() or DisplayServer.get_name() == "headless":
		print("SKILL HUD CAPTURE FAIL: needs a window and --shots <directory>")
		get_tree().quit(1)
		return
	_shots = args[at + 1]
	DirAccess.make_dir_recursive_absolute(_shots)
	LocalizationManager.set_language("en", false)
	_boot = preload("res://core/boot.tscn").instantiate() as AppRoot
	add_child(_boot)
	for attempt in 5:
		await _frames(15)
		if GameSession.phase == GameSession.Phase.MENU:
			await InputProbe.click(self, _boot.new_game_button)
	if not await _wait(func() -> bool: return SceneRouter.current_world_id() == &"settlement" and _actor() != null, 600):
		_finish("the settlement did not load")
		return
	await _frames(30)
	var hud := get_tree().get_first_node_in_group(&"hud")
	var bar: SkillSlotBar = hud.skill_bar if hud != null else null
	_check(bar != null and bar.bound_actor == _actor(), "the HUD bar is bound to the local actor")
	if _failed:
		_finish("no bar")
		return
	var size := get_viewport().get_visible_rect().size
	var tag := "%dx%d" % [size.x, size.y]
	_check([bar.slot_state(1), bar.slot_state(2)] == [SkillSlotBar.STATE_READY, SkillSlotBar.STATE_LOCKED], "new game: 1 ready, 2 locked")
	_check_inside(bar, size)
	await _shot("%s_01_new_game_en" % tag)
	await InputProbe.key(self, KEY_2, 50)
	_check(bar.feedback_kind == &"refused", "2 is refused with a reason")
	await _shot("%s_02_locked_refusal_en" % tag)
	await InputProbe.key(self, KEY_1, 49)
	_check(bar.slot_state(1) == SkillSlotBar.STATE_ACTIVE and bar.feedback_kind == &"used", "1 starts sprint")
	_check(_matches_model(bar), "the bar matches the model")
	await _shot("%s_03_sprint_en" % tag)
	await InputProbe.key(self, KEY_I, 105)
	await _frames(10)
	await _shot("%s_04_inventory_en" % tag)
	await InputProbe.key(self, KEY_I, 105)
	await _frames(10)
	LocalizationManager.set_language("ko", false)
	await _frames(10)
	_check(bar.slot_text(2).contains("잠김"), "Korean text after switching")
	await _shot("%s_05_sprint_ko" % tag)
	await _wait(func() -> bool: return bar.slot_state(1) == SkillSlotBar.STATE_COOLDOWN, 400)
	_check(_matches_model(bar), "the cooldown matches the model")
	await _shot("%s_06_cooldown_ko" % tag)
	LocalizationManager.set_language("en", false)
	await _frames(5)
	_check_inside(bar, size)
	# Expedition: the return channel bar and the quest journal on top of the slots.
	var actor := _actor()
	actor.global_position = Vector2(865, 510)
	actor.velocity = Vector2.ZERO
	if not NetworkManager.request_enter_region(&"sewer_gate", &"sewer_region").success \
			or not await _wait(func() -> bool: return SceneRouter.current_world_id() == &"adventure:sewer_region" and _actor() != null and _actor().is_on_floor(), 600):
		_finish("the Sewer did not load")
		return
	await _frames(20)
	_check(bar.bound_actor == _actor() and bar.slot_state(2) == SkillSlotBar.STATE_LOCKED, "the bar follows the Sewer actor")
	await InputProbe.key(self, KEY_Q, 113)
	await _frames(20)
	var return_bar: ProgressBar = hud.return_bar
	_check(return_bar.visible, "the return channel bar is shown")
	_check(not return_bar.get_global_rect().intersects(bar.get_global_rect()), "the return bar and the skill slots do not overlap")
	_check_inside(bar, size)
	await _shot("%s_07_sewer_return_channel_en" % tag)
	await _wait(func() -> bool: return SceneRouter.current_world_id() == &"settlement" and _actor() != null, 600)
	await _frames(20)
	await InputProbe.key(self, KEY_K, 107)
	await _frames(15)
	await _shot("%s_08_quest_journal_en" % tag)
	await InputProbe.key(self, KEY_K, 107)
	await _frames(5)
	_finish("")

func _actor() -> PlayerActor:
	return NetworkManager.authoritative_actor(GameSession.get_local_peer_id())

func _matches_model(bar: SkillSlotBar) -> bool:
	var state := GameSession.player
	var shown := bar.slot_seconds(1)
	return shown[1] == int(ceilf(state.skills.remaining(&"skill_sprint")))

## The bar lies on screen and covers no button of the HUD's control panel.
func _check_inside(bar: SkillSlotBar, size: Vector2) -> void:
	var rect := bar.get_global_rect()
	_check(Rect2(Vector2.ZERO, size).encloses(rect), "the bar is fully on screen (%s in %s)" % [rect, size])
	for node in get_tree().get_nodes_in_group(&"hud"):
		for button in (node as Node).find_children("*", "BaseButton", true, false):
			var control := button as Control
			if control.is_visible_in_tree():
				_check(not control.get_global_rect().intersects(rect), "the bar does not cover %s" % control.name)

func _shot(label: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_shots.path_join(label + ".png"))

func _frames(count: int) -> void:
	for frame in count:
		await get_tree().process_frame

func _wait(condition: Callable, limit: int) -> bool:
	for frame in limit:
		if condition.call():
			return true
		await get_tree().process_frame
	return condition.call()

func _check(value: bool, label: String) -> void:
	if not value:
		push_error("SKILL HUD CAPTURE: " + label)
		_failed = true

func _finish(reason: String) -> void:
	if not reason.is_empty():
		_check(false, reason)
	print("SKILL HUD CAPTURE %s" % ("FAIL" if _failed else "PASS"))
	get_tree().quit(1 if _failed else 0)
