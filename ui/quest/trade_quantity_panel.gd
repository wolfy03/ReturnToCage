class_name TradeQuantityPanel
extends ColorRect
## A local quote only. The merchant commits the full quantity on confirmation.

signal confirmed(action: QuestIntentCommand.Action, id: StringName, quantity: int)

const Action := QuestIntentCommand.Action
var _action: Action
var _item: StringName
var _loot_count: int
var _unit: int
var _maximum: int
var _title: Label
var _source: Label
var _details: Label
var _field: LineEdit
var _minus: Button
var _plus: Button
var _max_button: Button
var _total: Label
var _balance: Label
var _confirm: Button

func _ready() -> void:
	hide()
	color = Color("100f0bbb")
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var center := CenterContainer.new()
	center.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(center)
	center.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	panel.mouse_filter = MOUSE_FILTER_STOP
	panel.custom_minimum_size.x = 440
	var style := ItemUIStyle.box(Color("2d2a20"), ItemUIStyle.ACCENT, 2)
	style.set_content_margin_all(22)
	style.set_corner_radius_all(7)
	panel.add_theme_stylebox_override("panel", style)
	center.add_child(panel)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 14)
	panel.add_child(body)
	var heading := _row(body)
	_title = _label(heading, true)
	_title.add_theme_font_size_override("font_size", 24)
	_source = _label(heading)
	_source.modulate = ItemUIStyle.MUTED
	_source.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_details = _label(body)
	var controls := _row(body)
	_minus = QuestUIWidgets.button(controls, "−", _step.bind(-1))
	_field = LineEdit.new()
	_field.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_field.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	_field.size_flags_horizontal = SIZE_EXPAND_FILL
	_field.add_theme_font_size_override("font_size", 22)
	_field.add_theme_color_override("font_color", ItemUIStyle.TEXT)
	_field.add_theme_stylebox_override("normal", ItemUIStyle.box(Color("191a14"), ItemUIStyle.MUTED))
	_field.add_theme_stylebox_override("focus", ItemUIStyle.box(Color.TRANSPARENT, ItemUIStyle.ACCENT, 2))
	controls.add_child(_field)
	_field.text_changed.connect(_update_quote.unbind(1))
	_field.text_submitted.connect(_accept.unbind(1))
	_plus = QuestUIWidgets.button(controls, "+", _step.bind(1))
	_max_button = QuestUIWidgets.button(controls, "DIALOGUE_QUANTITY_MAX", _set_max)
	for button in [_minus, _plus, _max_button]:
		button.custom_minimum_size = Vector2(54, 44)
	_max_button.custom_minimum_size.x = 84
	body.add_child(HSeparator.new())
	_total = _label(body, true)
	_balance = _label(body)
	var actions := _row(body)
	var cancel := QuestUIWidgets.button(actions, "UI_CANCEL", hide)
	cancel.custom_minimum_size = Vector2(128, 44)
	_confirm = QuestUIWidgets.button(actions, "", _accept)
	_confirm.size_flags_horizontal = SIZE_EXPAND_FILL

func _row(body: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	body.add_child(row)
	return row

func _label(parent: Control, heading := false) -> Label:
	var label := QuestUIWidgets.label(parent, "", heading)
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	return label

func open(action: Action, item: StringName, loot_count: int) -> void:
	_action = action
	_item = item
	_loot_count = loot_count
	_field.text = "1"
	show()
	refresh()
	focus_quantity()

func focus_quantity() -> void:
	if visible:
		_field.grab_focus()
		_field.select_all()

func refresh() -> void:
	if not visible:
		return
	var buying := _action == Action.BUY
	var loot := _action == Action.SELL_LOOT
	var bag := GameSession.get_local_player().inventory
	_unit = VillageTradeService.loot_price(_item) if loot else VillageTradeService.price(_item, buying)
	_maximum = VillageTradeService.maximum(bag, _item, buying, _loot_count if loot else -1)
	_title.text = ContentText.name_of(_item)
	_source.text = "DIALOGUE_LOOT_TITLE" if loot else ("DIALOGUE_QUANTITY_SHOP" if buying else "QUEST_REWARD_PERSONAL_BAG")
	_details.text = LocalizationManager.text("DIALOGUE_QUANTITY_UNIT", {"price": _unit, "limit": _maximum})
	_confirm.text = "DIALOGUE_QUANTITY_BUY" if buying else "DIALOGUE_QUANTITY_SELL"
	if loot and _item == VillageTradeService.CURRENCY:
		_confirm.text = "DIALOGUE_QUANTITY_MOVE"
	_update_quote()

func _amount() -> int:
	var value := _field.text
	if value.length() > 7 or not value.is_valid_int() or value.begins_with("+"):
		return 0
	return maxi(0, value.to_int())

func _step(delta: int) -> void:
	_field.text = str(clampi(_amount() + delta, 1, maxi(1, _maximum)))
	_update_quote()

func _set_max() -> void:
	_field.text = str(_maximum)
	_update_quote()

func _update_quote() -> void:
	var amount := _amount()
	var bag := GameSession.get_local_player().inventory
	var buying := _action == Action.BUY
	var in_range := amount > 0 and amount <= _maximum
	_minus.disabled = amount <= 1 or _maximum == 0
	_plus.disabled = amount >= _maximum
	_max_button.disabled = amount == _maximum or _maximum == 0
	_confirm.disabled = not in_range or not VillageTradeService.fits(bag, _item, buying, _action == Action.SELL_LOOT, amount)
	if _confirm.disabled:
		_total.text = "DIALOGUE_QUANTITY_RANGE" if not in_range and _maximum > 0 else "DIALOGUE_TRADE_FULL"
		_balance.text = ""
		return
	var total := _unit * amount
	var before := bag.count(VillageTradeService.CURRENCY)
	_total.text = LocalizationManager.text("DIALOGUE_QUANTITY_COST" if buying else "DIALOGUE_QUANTITY_EARN",
		{"count": amount, "total": total})
	_balance.text = LocalizationManager.text("DIALOGUE_QUANTITY_BALANCE",
		{"before": before, "after": before - total if buying else before + total})

func _accept() -> void:
	if not visible or _confirm.disabled:
		return
	var quantity := _amount()
	hide()
	confirmed.emit(_action, _item, quantity)

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		accept_event()
		hide()
