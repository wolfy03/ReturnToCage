class_name QuestHUDFeed
extends Control
## One local tracker and one bounded, non-interactive toast queue. The queue
## belongs to the session: QuestInterface resets it when the session, transport
## or player changes, never for a world change. A long world load does not eat a
## toast's time either: the engine caps the delta of the frame after it.

## Waiting toasts beyond the shown one. A full queue drops the newest message on
## purpose; the journal still records what it announced.
const MAX_QUEUED := 8

var tracked: StringName
var _tracker: PanelContainer
var _tracker_text: Label
var _toast: PanelContainer
var _toast_text: Label
var _queue: Array[String] = []
var _animation: Tween

func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_tracker = _panel(1.0, 0.0, Rect2(-334, 168, 316, 0))
	_tracker_text = QuestUIWidgets.label(_tracker, "")
	# Below GameHUD's return bar and interaction prompt, which share this column.
	_toast = _panel(0.5, 0.0, Rect2(-180, 140, 360, 0))
	_toast_text = QuestUIWidgets.label(_toast, "")
	_toast_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

func _panel(anchor_x: float, anchor_y: float, rect: Rect2) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.mouse_filter = MOUSE_FILTER_IGNORE
	panel.anchor_left = anchor_x
	panel.anchor_right = anchor_x
	panel.anchor_top = anchor_y
	panel.anchor_bottom = anchor_y
	panel.offset_left = rect.position.x
	panel.offset_right = rect.end.x
	panel.offset_top = rect.position.y
	panel.offset_bottom = rect.end.y
	add_child(panel)
	panel.hide()
	return panel

func display(row: Dictionary) -> void:
	_tracker.visible = not row.is_empty()
	if row.is_empty():
		return
	var lines := PackedStringArray([row.title, QuestDisplay.SCOPE[row.scope] + " quest"])
	if row.status == &"REPORT_REQUIRED":
		lines.append("Goals met · Report to %s" % QuestDisplay.name_for(row.report_npc))
	elif row.status == &"REWARD_AVAILABLE":
		lines.append("Goals met · Reward ready")
	else:
		for objective in row.objectives:
			if objective.active:
				lines.append("%s %s   %s" % ["✓" if objective.completed else "○",
					QuestDisplay.goal(objective), QuestDisplay.progress(objective, objective.required)])
	_tracker_text.text = "\n".join(lines)

func notify(title: String, description: String) -> void:
	if _queue.size() >= MAX_QUEUED:
		return
	_queue.append(title + "\n" + description)
	if _animation == null:
		_show_next()

func _show_next() -> void:
	_animation = null
	if _queue.is_empty():
		_toast.hide()
		return
	_toast_text.text = _queue.pop_front()
	_toast.modulate.a = 0.0
	_toast.show()
	_animation = create_tween()
	_animation.tween_property(_toast, "modulate:a", 1.0, 0.24)
	_animation.tween_interval(3.0)
	_animation.tween_property(_toast, "modulate:a", 0.0, 0.24)
	_animation.tween_callback(_show_next)

func reset() -> void:
	_queue.clear()
	if _animation != null:
		_animation.kill()
		_animation = null
	_toast.hide()
