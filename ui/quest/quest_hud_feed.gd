class_name QuestHUDFeed
extends Control
## One local tracker and one bounded, non-interactive toast queue. The queue
## belongs to the session: QuestInterface resets it when the session, transport
## or player changes, never for a world change. A long world load does not eat a
## toast's time either: the engine caps the delta of the frame after it.
##
## While a journal or conversation covers the screen the feed is held: the
## current toast is hidden with the time it has left, new ones wait in the same
## bounded queue, and releasing it goes on from there.

## Waiting toasts beyond the shown one. A full queue drops the newest message on
## purpose; the journal still records what it announced.
const MAX_QUEUED := 8

var tracked: StringName
var _tracker: PanelContainer
var _tracker_text: Label
var _toast_area: Control
var _toast: PanelContainer
var _toast_text: Label
var _queue: Array[String] = []
var _animation: Tween
var _held := false

func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_tracker = _panel(self, 1.0, 0.0, Rect2(-334, 168, 316, 0))
	_tracker_text = QuestUIWidgets.label(_tracker, "")
	_toast_area = Control.new()
	_toast_area.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_toast_area)
	_toast_area.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	# Below GameHUD's return bar and interaction prompt, which share this column.
	_toast = _panel(_toast_area, 0.5, 0.0, Rect2(-180, 140, 360, 0))
	_toast_text = QuestUIWidgets.label(_toast, "")
	_toast_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

func _panel(parent: Control, anchor_x: float, anchor_y: float, rect: Rect2) -> PanelContainer:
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
	parent.add_child(panel)
	panel.hide()
	return panel

func display(row: Dictionary) -> void:
	_tracker.visible = not row.is_empty()
	if row.is_empty():
		return
	var lines := PackedStringArray([row.title, QuestDisplay.scope_quest_text(row.scope)])
	if row.status == &"REPORT_REQUIRED":
		lines.append(LocalizationManager.text("QUEST_TRACKER_REPORT", {"npc": QuestDisplay.name_for(row.report_npc)}))
	elif row.status == &"REWARD_AVAILABLE":
		lines.append(LocalizationManager.text("QUEST_TRACKER_REWARD_READY"))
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
	if _animation == null and not _held:
		_show_next()

func set_held(value: bool) -> void:
	if _held == value:
		return
	_held = value
	_toast_area.visible = not value
	if _animation == null:
		if not value and not _queue.is_empty() and is_inside_tree():
			_show_next()
	elif value:
		_animation.pause()
	else:
		_animation.play()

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
