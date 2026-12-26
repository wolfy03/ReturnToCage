class_name TradeBatchPanel
extends TradePopup

signal confirmed(selection: VillageTradeBatch)

class Entry:
	var id: StringName
	var from_loot: bool
	var limit: int
	var box: CheckBox
	var detail: Label
	var field: LineEdit
	var minus: Button
	var plus: Button
	var subtotal: Label
	var panel: PanelContainer

var _entries: Array[Entry] = []
var _scroll: ScrollContainer
var _list: VBoxContainer
var _all: Button
var _clear: Button
var _confirm: Button
var _total: Label
var _balance: Label
var _selection: VillageTradeBatch
var _buying: bool
var _title: Label

func _ready() -> void:
	var body := _build_body(724)
	var header := _row(body)
	_title = _label(header, true)
	_title.add_theme_font_size_override("font_size", 24)
	_all = QuestUIWidgets.button(header, "DIALOGUE_BATCH_ALL", _select_all.bind(true))
	_clear = QuestUIWidgets.button(header, "DIALOGUE_BATCH_CLEAR", _select_all.bind(false))
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	body.add_child(_scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 6)
	_scroll.add_child(_list)
	body.add_child(HSeparator.new())
	_total = _label(body, true)
	_balance = _label(body)
	var actions := _row(body)
	var cancel := QuestUIWidgets.button(actions, "UI_CANCEL", hide)
	cancel.custom_minimum_size = Vector2(180, 44)
	_confirm = QuestUIWidgets.button(actions, "DIALOGUE_BATCH_CONFIRM", _accept)
	_confirm.size_flags_horizontal = SIZE_EXPAND_FILL
	resized.connect(_fit_list)

func _fit_list() -> void:
	_scroll.custom_minimum_size.y = clampf(size.y - 280, 140, 350)

func open(buying: bool, loot: Array[ItemStack]) -> void:
	_buying = buying
	_title.text = "DIALOGUE_BATCH_BUY" if buying else "DIALOGUE_BATCH_TITLE"
	_confirm.text = "DIALOGUE_BATCH_BUY_CONFIRM" if buying else "DIALOGUE_BATCH_CONFIRM"
	_entries.clear()
	QuestUIWidgets.clear(_list)
	if not buying:
		for stack in loot:
			_add_entry(stack.item_id, stack.quantity, true)
	var bag := GameSession.get_local_player().inventory
	for id in VillageTradeService.GOODS:
		_add_entry(id, bag.count(id), false)
	if _entries.is_empty():
		QuestUIWidgets.label(_list, "DIALOGUE_BATCH_EMPTY")
	show()
	_fit_list()
	_scroll.scroll_vertical = 0
	refresh()
	focus_first()

func focus_first() -> void:
	if not _entries.is_empty():
		_entries[0].box.grab_focus()

func _add_entry(id: StringName, owned: int, from_loot: bool) -> void:
	if (not _buying and owned <= 0) or VillageTradeService.price(id, _buying) <= 0:
		return
	if not _buying and (_entries.is_empty() or _entries.back().from_loot != from_loot):
		_label(_list, true).text = "DIALOGUE_LOOT_TITLE" if from_loot else "QUEST_REWARD_PERSONAL_BAG"
	var entry := Entry.new()
	entry.id = id
	entry.limit = VillageTradeService.MAX_QUANTITY if _buying else owned
	entry.from_loot = from_loot
	_entries.append(entry)
	entry.panel = PanelContainer.new()
	_list.add_child(entry.panel)
	var row := _row(entry.panel)
	entry.box = CheckBox.new()
	entry.box.size_flags_horizontal = SIZE_EXPAND_FILL
	entry.box.add_theme_font_size_override("font_size", 18)
	entry.box.toggled.connect(refresh.unbind(1))
	row.add_child(entry.box)
	entry.detail = _label(row)
	entry.detail.size_flags_horizontal = SIZE_SHRINK_BEGIN
	entry.detail.custom_minimum_size.x = 148
	entry.detail.modulate = ItemUIStyle.MUTED
	entry.minus = QuestUIWidgets.button(row, "−", _step.bind(entry, -1))
	entry.field = _number_field(row)
	entry.field.size_flags_horizontal = SIZE_SHRINK_CENTER
	entry.field.custom_minimum_size.x = 86
	entry.field.text = "1" if _buying else str(owned)
	entry.field.text_changed.connect(_edited.bind(entry).unbind(1))
	entry.plus = QuestUIWidgets.button(row, "+", _step.bind(entry, 1))
	for button in [entry.minus, entry.plus]:
		button.custom_minimum_size = Vector2(40, 38)
	entry.subtotal = _label(row, true)
	entry.subtotal.size_flags_horizontal = SIZE_SHRINK_END
	entry.subtotal.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	entry.subtotal.custom_minimum_size.x = 84

func _select_all(selected: bool) -> void:
	for entry in _entries:
		entry.box.set_pressed_no_signal(selected)
	refresh()

func _step(entry: Entry, delta: int) -> void:
	entry.field.text = str(clampi(_parse_amount(entry.field.text) + delta, 1, entry.limit))
	_edited(entry)

func _edited(entry: Entry) -> void:
	entry.box.set_pressed_no_signal(true)
	refresh()

func refresh() -> void:
	if not visible:
		return
	_selection = VillageTradeBatch.new(_buying)
	var bag := GameSession.get_local_player().inventory
	var count := 0
	var selected := 0
	var valid := true
	for entry in _entries:
		var checked := entry.box.button_pressed
		var unit := VillageTradeService.price(entry.id, _buying)
		var quantity := _parse_amount(entry.field.text)
		var in_range := quantity > 0 and quantity <= entry.limit
		entry.box.text = ContentText.name_of(entry.id)
		var owned := bag.count(entry.id) if _buying else entry.limit
		entry.detail.text = LocalizationManager.text("DIALOGUE_BATCH_UNIT", {"limit": owned, "price": unit})
		entry.minus.disabled = quantity <= 1
		entry.plus.disabled = quantity >= entry.limit
		entry.subtotal.text = ("−%d" if _buying else "+%d") % (quantity * unit) if in_range else "—"
		entry.subtotal.modulate = Color.WHITE if checked else Color("ffffff70")
		entry.panel.add_theme_stylebox_override("panel", ItemUIStyle.box(
			Color("293a2e") if checked else Color("22221b"), ItemUIStyle.ACCENT if checked else Color("494638")))
		if checked:
			selected += 1
			if in_range and _selection.add(entry.id, quantity, entry.from_loot):
				count += quantity
			else:
				valid = false
	_all.disabled = selected == _entries.size()
	_clear.disabled = selected == 0
	_confirm.disabled = true
	_balance.text = ""
	if not valid:
		_total.text = "DIALOGUE_QUANTITY_RANGE"
		return
	var total := _selection.total()
	var key := "DIALOGUE_BATCH_COST" if _buying else "DIALOGUE_BATCH_TOTAL"
	_total.text = LocalizationManager.text(key, {"rows": selected, "count": count, "total": total})
	var before := bag.count(VillageTradeService.CURRENCY)
	_balance.text = LocalizationManager.text("DIALOGUE_QUANTITY_BALANCE",
		{"before": before, "after": before - total if _buying else before + total})
	if selected == 0:
		return
	if _buying:
		var preview := VillageTradeService.buy_batch(bag, _selection, true)
		if not preview.success:
			_balance.text = LocalizationManager.text("DIALOGUE_BATCH_SHORT", {"missing": total - before}) \
				if total > before else preview.message
			return
	elif total <= 0 or not bag.preview_exchange(_selection.items(false), [ItemStack.new(VillageTradeService.CURRENCY, total)]).success:
		_balance.text = "DIALOGUE_TRADE_FULL"
		return
	_confirm.disabled = false

func _accept() -> void:
	if not visible or _confirm.disabled:
		return
	hide()
	confirmed.emit(_selection)
