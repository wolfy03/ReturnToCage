class_name QuestUIWidgets
extends RefCounted

## value is shown as it is, or translated by the Label when it is a
## translation key.
static func label(parent: Control, value: String, heading := false) -> Label:
	var control := Label.new()
	control.text = value
	control.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if heading:
		control.add_theme_font_size_override("font_size", 20)
		control.add_theme_color_override("font_color", ItemUIStyle.ACCENT)
	parent.add_child(control)
	return control

static func button(parent: Control, value: String, callback: Callable) -> Button:
	var control := Button.new()
	control.text = value
	control.pressed.connect(callback)
	parent.add_child(control)
	return control

static func clear(container: Control) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()

static func reward_rows(parent: Control, rewards: Array) -> void:
	if rewards.is_empty():
		label(parent, "QUEST_NO_ITEM_REWARDS")
		return
	for reward in rewards:
		var row := HBoxContainer.new()
		parent.add_child(row)
		var icon := TextureRect.new()
		icon.texture = reward.icon if reward.icon != null else ItemSlotView.PLACEHOLDER
		icon.custom_minimum_size = Vector2(24, 24)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.tooltip_text = reward.description
		icon.mouse_filter = Control.MOUSE_FILTER_PASS
		row.add_child(icon)
		var text := label(row, LocalizationManager.text("QUEST_REWARD_ROW",
			{"item": reward.title, "quantity": reward.quantity, "destination": reward.destination}))
		text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
