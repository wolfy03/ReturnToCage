extends Node2D
## Screen-space cursor drawn above the world. Only the local player owns it.
const INK := Color("261921")
const IDLE := Color("fff6d9")
const TARGET := Color("ffda53")

var actor: PlayerActor
var selected: EnemyAgent
var _owns_cursor := false

func _ready() -> void:
	top_level = true
	z_index = RenderingServer.CANVAS_ITEM_Z_MAX
	process_priority = 90
	process_mode = Node.PROCESS_MODE_ALWAYS
	hide()

func _exit_tree() -> void:
	clear()

func _process(_delta: float) -> void:
	if not get_window().has_focus():
		clear()
		return
	refresh(get_viewport().get_mouse_position())

func refresh(screen: Vector2) -> void:
	if not is_instance_valid(actor) or not actor.is_visible_in_tree() or get_tree().paused \
			or not get_viewport_rect().has_point(screen) or not actor.can_aim_bow():
		clear()
		return
	if Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
		Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
		_owns_cursor = true
	elif not _owns_cursor or Input.mouse_mode != Input.MOUSE_MODE_HIDDEN:
		clear()
		return
	var inverse := get_canvas_transform().affine_inverse()
	global_transform = inverse.translated_local(screen)
	var cursor := actor.bow_cursor_target(inverse * screen)
	_select(PlayerArrow.target_under_cursor(actor, cursor))
	show()

func clear() -> void:
	if _owns_cursor and Input.mouse_mode == Input.MOUSE_MODE_HIDDEN:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_owns_cursor = false
	_select(null)
	hide()

func _select(enemy: EnemyAgent) -> void:
	if is_same(selected, enemy):
		return
	if is_instance_valid(selected) and is_instance_valid(selected.animation_presenter):
		selected.animation_presenter.bow_targeted = false
	selected = enemy
	if selected != null and is_instance_valid(selected.animation_presenter):
		selected.animation_presenter.bow_targeted = true
	queue_redraw()

func _draw() -> void:
	var active := is_instance_valid(selected)
	var tint := TARGET if active else IDLE
	var radius := 9.0 if active else 11.0
	for width: float in [4.0, 1.8]:
		var color := INK if width > 2.0 else tint
		draw_arc(Vector2.ZERO, radius, 0, TAU, 48, color, width, true)
		for axis: Vector2 in [Vector2.UP, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT]:
			draw_line(axis * (radius - 4), axis * (radius + 5), color, width, true)
	draw_circle(Vector2.ZERO, 2.7, INK, true, -1, true)
	draw_circle(Vector2.ZERO, 1.5, tint, true, -1, true)
