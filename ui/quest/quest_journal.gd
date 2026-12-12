class_name QuestJournalPanel
extends VBoxContainer
## Both journals use the same selection and scrolling behavior.

signal track_requested(id: StringName)
signal claim_requested(id: StringName)

const QUEST_TABS := ["In progress", "Available", "Completed"]
const ACHIEVEMENT_TABS := ["All", "Exploration", "Combat", "Collection", "Survival", "Settlement", "Quest", "Special"]
const BADGE := preload("res://icon.svg")

var achievements := false
var _filter := 0
var _selection: StringName
var _data: Array[Dictionary] = []
var _visible_rows: Array[Dictionary] = []
var _row_signature: Array = []
var _detail_signature: Array = []
var _tracking: StringName
var _busy := false
var _supported := false
var _list: ItemList
var _summary: Label
var _details: VBoxContainer
var _detail_scroll: ScrollContainer

func build(is_achievement: bool) -> void:
	achievements = is_achievement
	add_theme_constant_override("separation", 10)
	_summary = QuestUIWidgets.label(self, "")
	var filters := HFlowContainer.new()
	add_child(filters)
	var group := ButtonGroup.new()
	var tabs := ACHIEVEMENT_TABS if achievements else QUEST_TABS
	for index in tabs.size():
		var tab := QuestUIWidgets.button(filters, tabs[index], _choose_filter.bind(index))
		tab.toggle_mode = true
		tab.button_group = group
		tab.set_pressed_no_signal(index == 0)
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 16)
	columns.size_flags_vertical = SIZE_EXPAND_FILL
	add_child(columns)
	_list = ItemList.new()
	_list.custom_minimum_size.x = 192
	_list.size_flags_horizontal = SIZE_EXPAND_FILL
	_list.size_flags_stretch_ratio = 0.7
	_list.fixed_icon_size = Vector2i(20, 20)
	_list.add_theme_constant_override("v_separation", 8)
	_list.add_theme_stylebox_override("panel", ItemUIStyle.box(Color("211f18"), Color("6c6249")))
	_list.add_theme_stylebox_override("selected", ItemUIStyle.box(Color("44543b"), ItemUIStyle.ACCENT))
	columns.add_child(_list)
	_list.item_selected.connect(_select)
	_detail_scroll = ScrollContainer.new()
	_detail_scroll.size_flags_horizontal = SIZE_EXPAND_FILL
	_detail_scroll.size_flags_stretch_ratio = 1.3
	_detail_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	columns.add_child(_detail_scroll)
	_details = VBoxContainer.new()
	_details.size_flags_horizontal = SIZE_EXPAND_FILL
	_details.add_theme_constant_override("separation", 9)
	_detail_scroll.add_child(_details)

func reset_selection() -> void:
	_selection = &""
	_data = []
	_visible_rows = []
	_row_signature = []
	_detail_signature = []
	_list.clear()
	QuestUIWidgets.clear(_details)

func display(rows: Array[Dictionary], tracked: StringName, can_send: bool, busy: bool) -> void:
	_data = rows
	_tracking = tracked
	_supported = can_send
	_busy = busy
	_refresh()

func _choose_filter(value: int) -> void:
	_filter = value
	_refresh()

func _select(index: int) -> void:
	_selection = _visible_rows[index].id
	_detail_scroll.scroll_vertical = 0
	_render_detail(_visible_rows[index])

static func quest_tab(row: Dictionary) -> int:
	match row.status:
		&"IN_PROGRESS", &"REPORT_REQUIRED", &"REWARD_AVAILABLE":
			return 0
		&"REWARD_CLAIMED", &"PROTECTED_HISTORY":
			return 2
		_:
			return 1

func _sort_key(row: Dictionary) -> String:
	if achievements:
		return "%d:%s" % [0 if row.reward_available else 1, row.id]
	return "%d:%d:%d:%s" % [0 if row.id == _tracking else 1,
		0 if row.status in [&"REWARD_AVAILABLE", &"REPORT_REQUIRED"] else 1, row.category, row.id]

func _refresh() -> void:
	_visible_rows = []
	var unlocked := 0
	var rewards := 0
	for row in _data:
		if achievements:
			unlocked += int(row.unlocked)
			rewards += int(row.reward_available)
			if _filter == 0 or (not row.concealed and row.category == _filter - 1):
				_visible_rows.append(row)
		elif quest_tab(row) == _filter:
			_visible_rows.append(row)
	_visible_rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return _sort_key(a) < _sort_key(b))
	_summary.text = ("%d / %d unlocked   ·   %d%%   ·   %d rewards ready" % [unlocked, _data.size(),
		roundi(100.0 * unlocked / maxi(1, _data.size())), rewards]) if achievements else (
		"%d %s" % [_visible_rows.size(), "quest" if _visible_rows.size() == 1 else "quests"])
	var signature: Array = []
	var selected_index := -1
	for index in _visible_rows.size():
		var row := _visible_rows[index]
		if row.id == _selection:
			selected_index = index
		var title: String = row.title if not row.get("concealed", false) else "???"
		var caption: String
		if achievements:
			caption = "Hidden" if row.concealed else ("Reward ready" if row.reward_available else (
				"Unlocked" if row.unlocked else "%d%%" % roundi(row.progress_ratio * 100.0)))
		else:
			caption = "%s · %s · %s%s" % ["Main" if row.category == QuestDefinition.Category.MAIN else "Side",
				QuestDisplay.SCOPE[row.scope], QuestDisplay.QUEST_STATUS[row.status], " · Repeatable" if row.repeatable else ""]
			if row.id == _tracking:
				title = "◆ " + title
		signature.append([row.id, "%s  ·  %s" % [title, caption]])
	if signature != _row_signature:
		var scroll := _list.get_v_scroll_bar().value
		_list.clear()
		for entry in signature:
			var index := _list.add_item(entry[1], BADGE if achievements else null)
			_list.set_item_tooltip(index, entry[1])
		_list.get_v_scroll_bar().set_deferred("value", scroll)
		_row_signature = signature
	if selected_index < 0 and not _visible_rows.is_empty():
		selected_index = 0
	if selected_index >= 0:
		_list.select(selected_index)
		_selection = _visible_rows[selected_index].id
	_render_detail(_visible_rows[selected_index] if selected_index >= 0 else {})

func _render_detail(row: Dictionary) -> void:
	var signature := [row, _tracking, _busy, _supported]
	if signature == _detail_signature:
		return
	_detail_signature = signature
	QuestUIWidgets.clear(_details)
	if row.is_empty():
		QuestUIWidgets.label(_details, "No entries in this section.")
	elif achievements:
		_achievement_detail(row)
	else:
		_quest_detail(row)

func _quest_detail(row: Dictionary) -> void:
	QuestUIWidgets.label(_details, row.title, true)
	QuestUIWidgets.label(_details, "%s · %s%s" % ["Main quest" if row.category == QuestDefinition.Category.MAIN else "Side quest",
		QuestDisplay.SCOPE[row.scope], " · Repeatable" if row.repeatable else ""])
	QuestUIWidgets.label(_details, row.description)
	if row.offer_npc != &"":
		QuestUIWidgets.label(_details, "Offered by %s" % QuestDisplay.name_for(row.offer_npc))
	if row.requires_report:
		QuestUIWidgets.label(_details, "Report to %s" % QuestDisplay.name_for(row.report_npc))
	QuestUIWidgets.label(_details, "%s · Run %d · Completed %d · Claimed %d" % [
		QuestDisplay.QUEST_STATUS[row.status], row.run, row.completion_count, row.claimed_count])
	if not row.prerequisites.is_empty():
		QuestUIWidgets.label(_details, "Prerequisites · " + ", ".join(row.prerequisites))
	if row.status == &"LOCKED" and not row.accept_reason.is_empty():
		QuestUIWidgets.label(_details, row.accept_reason)
	var previous := -1
	for objective in row.objectives:
		if previous != objective.stage:
			previous = objective.stage
			var stage_label := QuestUIWidgets.label(_details, "Stage %d / %d%s" % [previous + 1, row.stage_count, " · Current" if objective.active else ""], true)
			if not objective.active:
				stage_label.modulate = ItemUIStyle.MUTED
		QuestUIWidgets.label(_details, "%s %s   %s" % ["✓" if objective.completed else "○",
			QuestDisplay.goal(objective), QuestDisplay.progress(objective, objective.required)])
	QuestUIWidgets.label(_details, "Rewards", true)
	QuestUIWidgets.reward_rows(_details, row.rewards)
	for unlock in row.unlock_rewards:
		QuestUIWidgets.label(_details, unlock)
	if quest_tab(row) == 0:
		QuestUIWidgets.button(_details, "Stop tracking" if _tracking == row.id else "Track quest", func() -> void:
			track_requested.emit(row.id))

func _achievement_detail(row: Dictionary) -> void:
	if row.concealed:
		QuestUIWidgets.label(_details, "???", true)
		QuestUIWidgets.label(_details, "This hidden achievement will be revealed when unlocked.")
		return
	QuestUIWidgets.label(_details, row.title, true)
	QuestUIWidgets.label(_details, row.description)
	if row.unlocked:
		QuestUIWidgets.label(_details, "Unlocked · %s UTC" % Time.get_datetime_string_from_unix_time(row.unlocked_at_utc, true))
	for condition in row.conditions:
		var mark := "✓" if condition.progress >= condition.threshold else "○"
		var counts := "" if condition.kind == AchievementConditionDefinition.Kind.EVENT_OCCURRED else QuestDisplay.progress(condition, condition.threshold)
		QuestUIWidgets.label(_details, "%s %s   %s" % [mark, QuestDisplay.goal(condition), counts])
	QuestUIWidgets.label(_details, "Rewards", true)
	QuestUIWidgets.reward_rows(_details, row.rewards)
	var caption := "Locked"
	if row.reward_available:
		caption = "Processing…" if _busy else "Claim reward"
	elif row.reward_status == AchievementState.RewardStatus.CLAIMED:
		caption = "Reward claimed"
	elif row.rewards.is_empty():
		caption = "No reward"
	var claim := QuestUIWidgets.button(_details, caption, func() -> void: claim_requested.emit(row.id))
	claim.disabled = not row.reward_available or _busy or not _supported
