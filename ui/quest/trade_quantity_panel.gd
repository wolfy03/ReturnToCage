class_name TradeQuantityPanel
extends TradePopup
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
	var body := _build_body(440)
	var heading := _row(body)
	_title = _label(heading, true)
	_title.add_theme_font_size_override("font_size", 24)
	_source = _label(heading)
	_source.modulate = ItemUIStyle.MUTED
	_source.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_details = _label(body)
	var controls := _row(body)
	_minus = QuestUIWidgets.button(controls, "−", _step.bind(-1))
	_field = _number_field(controls)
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
	return _parse_amount(_field.text)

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
