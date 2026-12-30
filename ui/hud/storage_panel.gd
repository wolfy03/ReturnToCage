extends HBoxContainer
## The inventory models are read-only here. Only the item command service moves items.
const Action := PlayerItemCommandService.SlotAction
const SLOT := preload("res://ui/inventory/item_slot_view.tscn")

class SlotDrag extends RefCounted:
	var pane: Pane
	var index: int
	var stack: Dictionary
	var split := false

class Pane extends VBoxContainer:
	signal choose_amount(drag: SlotDrag, destination: Pane, index: int)
	var sort_button := Button.new()
	var auto_deposit: Button
	var deposit_all: Button
	var title := Label.new()
	var grid := GridContainer.new()
	var slots: Array[ItemSlotView] = []
	var caption := Label.new()
	var selected := -1
	var pending := -1
	var quantity := Label.new()
	var less := Button.new()
	var more := Button.new()
	var maximum := Button.new()
	var transfer := Button.new()
	var direction: int
	var amount := 1
	var limit := 0
	var _signature: Array = []

	func _init(kind: int) -> void:
		direction = kind
		size_flags_horizontal = SIZE_EXPAND_FILL
		add_theme_constant_override("separation", 10)
		title.add_theme_color_override("font_color", ItemUIStyle.ACCENT)
		title.add_theme_font_size_override("font_size", 19)
		var header := HBoxContainer.new()
		add_child(header)
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		header.add_child(title)
		sort_button.text = "INVENTORY_SORT" if kind == Action.DEPOSIT else "HUD_STORAGE_SORT"
		sort_button.custom_minimum_size = Vector2(105, 34)
		if kind == Action.WITHDRAW:
			auto_deposit = _deposit_button("HUD_AUTO_DEPOSIT", "HUD_AUTO_TOOLTIP", Action.AUTO_DEPOSIT)
			deposit_all = _deposit_button("HUD_STORE_ALL", "HUD_STORE_ALL_TOOLTIP", Action.DEPOSIT_ALL)
			header.add_child(auto_deposit)
			header.add_child(deposit_all)
			sort_button.custom_minimum_size.x = 90
		header.add_child(sort_button)
		sort_button.pressed.connect(_send.bind(Action.SORT if kind == Action.DEPOSIT else Action.SORT_STORAGE, -1, -1, 0))
		grid.columns = 6 if kind == Action.DEPOSIT else 8
		grid.add_theme_constant_override("h_separation", 6)
		grid.add_theme_constant_override("v_separation", 6)
		var scroll := ScrollContainer.new()
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.custom_minimum_size = Vector2(grid.columns * 56 + 14, 330)
		scroll.add_child(grid)
		add_child(scroll)
		caption.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		caption.add_theme_color_override("font_color", ItemUIStyle.ACCENT)
		add_child(caption)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		add_child(row)
		less.text = "−"
		more.text = "+"
		maximum.text = "DIALOGUE_QUANTITY_MAX"
		transfer.text = "HUD_DEPOSIT" if kind == Action.DEPOSIT else "HUD_WITHDRAW"
		transfer.size_flags_horizontal = SIZE_EXPAND_FILL
		quantity.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		quantity.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		for control: Control in [less, quantity, more, maximum, transfer]:
			control.custom_minimum_size = Vector2(44, 38)
			row.add_child(control)
		less.pressed.connect(func() -> void: _set_amount(amount - 1))
		more.pressed.connect(func() -> void: _set_amount(amount + 1))
		maximum.pressed.connect(func() -> void: _set_amount(limit))
		transfer.pressed.connect(_transfer)
		_set_amount(0)

	func refresh(inventory: InventoryModel) -> void:
		var heading := tr("INVENTORY_BAG_MAIN") if direction == Action.DEPOSIT else tr("QUEST_REWARD_SHARED_STORAGE")
		var layout := inventory.slots()
		var used := layout.size() - layout.count(null)
		title.text = "%s   %d / %d" % [heading, used, inventory.capacity]
		sort_button.disabled = used == 0
		var signature := [heading]
		for stack in layout:
			signature.append(PlayerItemCommandService.slot_fingerprint(stack))
		if signature == _signature:
			return
		_signature = signature
		var previous := _selected()
		while slots.size() > layout.size():
			var old: ItemSlotView = slots.pop_back()
			grid.remove_child(old)
			old.queue_free()
		while slots.size() < layout.size():
			var view := SLOT.instantiate() as ItemSlotView
			var index := slots.size()
			grid.add_child(view)
			slots.append(view)
			view.pressed.connect(_select.bind(index))
			view.item_activated.connect(_activate.bind(index))
			view.set_drag_forwarding(_drag.bind(index), _can_drop.bind(index), _drop.bind(index))
		for index in layout.size():
			var stack := layout[index]
			var definition := ContentRegistry.get_item(stack.item_id) if stack != null else null
			var view := slots[index]
			view.display_item(stack, definition)
			view.tooltip_text = ""
			if stack != null:
				view.tooltip_text = ContentText.display_name(definition)
				if definition is EquipmentDefinition and stack.durability >= 0:
					view.tooltip_text += "   " + LocalizationManager.text("EQUIPMENT_DURABILITY", {"current": stack.durability, "max": definition.max_durability})
		var current := _selected()
		if previous == null or current == null or previous.item_id != current.item_id or previous.instance_id != current.instance_id:
			_select(-1)
		else:
			_select(selected, amount)

	func _selected() -> ItemStack:
		return slots[selected].stack if selected >= 0 and selected < slots.size() else null

	func _select(index: int, count: int = 1) -> void:
		if selected >= 0 and selected < slots.size():
			slots[selected].set_selected(false)
		selected = index if index >= 0 and slots[index].stack != null else -1
		if selected >= 0:
			slots[selected].set_selected(true)
		caption.text = slots[selected].tooltip_text if selected >= 0 else ""
		limit = _selected().quantity if selected >= 0 else 0
		_set_amount(count)

	func _activate(view: ItemSlotView, index: int) -> void:
		if view.stack != null:
			_send(direction, index, -1, view.stack.quantity)

	func _drag(_position: Vector2, index: int) -> Variant:
		var view := slots[index]
		if view.stack == null:
			return null
		var data := SlotDrag.new()
		data.pane = self
		data.index = index
		data.stack = view.stack.to_dict()
		data.split = view.shift_drag or Input.is_key_pressed(KEY_SHIFT)
		view.preview_item_drag()
		return data

	func _can_drop(_position: Vector2, data: Variant, index: int) -> bool:
		return data is SlotDrag and is_instance_valid(data.pane) and data.pane.get_parent() == get_parent() \
			and (data.pane != self or data.index != index) and data.index < data.pane.slots.size() \
			and data.stack == PlayerItemCommandService.slot_fingerprint(data.pane.slots[data.index].stack)

	func _drop(position_in_slot: Vector2, data: Variant, index: int) -> void:
		if not _can_drop(position_in_slot, data, index):
			return
		if data.split or Input.is_key_pressed(KEY_SHIFT):
			choose_amount.emit(data, self, index)
		elif data.pane == self:
			_send(Action.MOVE if direction == Action.DEPOSIT else Action.MOVE_STORAGE, data.index, index, 0)
		else:
			data.pane._send(data.pane.direction, data.index, index, data.stack.quantity)

	func _set_amount(value: int) -> void:
		amount = clampi(value, 1, limit) if limit > 0 else 0
		quantity.text = str(amount)
		less.disabled = amount <= 1
		more.disabled = amount >= limit
		maximum.disabled = more.disabled
		transfer.disabled = amount == 0

	func _transfer() -> void:
		var stack := _selected()
		if stack == null or amount < 1:
			return
		_send(direction, selected, -1, amount)

	func _deposit_button(label: String, hint: String, action: int) -> Button:
		var button := Button.new()
		button.text = label
		button.tooltip_text = hint
		button.custom_minimum_size = Vector2(90, 34)
		button.pressed.connect(_send.bind(action, -1, -1, 0))
		return button

	func _set_pending(sequence: int) -> void:
		pending = sequence
		if auto_deposit != null:
			auto_deposit.disabled = pending >= 0
			deposit_all.disabled = pending >= 0

	func _send(action: int, from: int, to: int, count: int) -> void:
		var service := get_tree().get_first_node_in_group(&"player_item_replication_service") as PlayerItemReplicationService
		if service == null or pending >= 0 or not is_visible_in_tree():
			return
		if not service.slot_result.is_connected(_on_result):
			service.slot_result.connect(_on_result, CONNECT_DEFERRED)
		_set_pending(service.request_slot_command(action, PlayerItemCommandService.SlotInventory.MAIN, from, to, count))

	func _on_result(sequence: int, success: bool, message: String) -> void:
		if sequence != pending:
			return
		_set_pending(-1)
		if is_visible_in_tree():
			GameSession.last_message = "INVENTORY_WORLD_CHANGED_RETRY" if not success and (message.begins_with("Stale") or message.contains("contents changed")) else message

var bag := Pane.new(Action.DEPOSIT)
var storage := Pane.new(Action.WITHDRAW)
var dialog := ConfirmationDialog.new()
var entry := LineEdit.new()
var _range_label := Label.new()
var _dragged: SlotDrag
var _destination: Pane
var _target_index := -1
var _target_snapshot: Dictionary
var _maximum := 0

func _ready() -> void:
	add_theme_constant_override("separation", 16)
	add_child(bag)
	add_child(VSeparator.new())
	add_child(storage)
	for pane in [bag, storage]:
		pane.choose_amount.connect(_choose_amount)
	dialog.title = "HUD_STORAGE_QUANTITY"
	dialog.ok_button_text = "HUD_STORAGE_MOVE"
	dialog.cancel_button_text = "UI_CANCEL"
	dialog.exclusive = true
	dialog.unresizable = true
	add_child(dialog)
	var content := VBoxContainer.new()
	dialog.add_child(content)
	content.add_child(_range_label)
	content.add_child(entry)
	entry.max_length = 10
	dialog.register_text_enter(entry)
	dialog.confirmed.connect(_confirm)
	dialog.canceled.connect(_cancel)
	visibility_changed.connect(refresh)

func _choose_amount(drag: SlotDrag, destination: Pane, index: int) -> void:
	var view := drag.pane.slots[drag.index]
	var target := destination.slots[index].stack
	var internal := drag.pane == destination
	if internal and target != null:
		GameSession.last_message = "INVENTORY_SPLIT_EMPTY_SLOT"
		return
	if internal and (view.stack.quantity < 2 or not view.stack.instance_id.is_empty() or view.definition is EquipmentDefinition):
		GameSession.last_message = "INVENTORY_SPLIT_NOT_ALLOWED"
		return
	_maximum = view.stack.quantity - 1 if internal else view.stack.quantity
	if target != null:
		if view.definition is EquipmentDefinition or not InventoryModel.stacks_match_for_merge(view.stack, target):
			GameSession.last_message = "HUD_STORAGE_OCCUPIED"
			return
		_maximum = mini(_maximum, view.definition.max_stack - target.quantity)
		if _maximum < 1:
			GameSession.last_message = "INVENTORY_DROP_STACK_FULL"
			return
	_dragged = drag
	_destination = destination
	_target_index = index
	_target_snapshot = PlayerItemCommandService.slot_fingerprint(target)
	_range_label.text = view.tooltip_text + "   ·   " + LocalizationManager.text("INVENTORY_SPLIT_RANGE", {"max": _maximum})
	entry.text = "1"
	dialog.popup_centered(Vector2i(340, 120))
	entry.grab_focus()
	entry.select_all()

func _cancel() -> void:
	_dragged = null
	_destination = null
	dialog.hide()

func _confirm() -> void:
	if _dragged == null:
		return
	var drag := _dragged
	var destination := _destination
	var value := entry.text.strip_edges()
	_cancel()
	if not value.is_valid_int() or value.to_int() < 1 or value.to_int() > _maximum:
		GameSession.last_message = LocalizationManager.text("INVENTORY_SPLIT_AMOUNT_RANGE", {"max": _maximum})
		return
	# Another player may have changed the shared slots while the dialog was open.
	var source_model := GameSession.player.inventory if drag.pane == bag else GameSession.settlement.storage
	var target_model := GameSession.player.inventory if destination == bag else GameSession.settlement.storage
	if drag.stack != PlayerItemCommandService.slot_fingerprint(source_model.get_slot(drag.index)) \
			or _target_snapshot != PlayerItemCommandService.slot_fingerprint(target_model.get_slot(_target_index)):
		GameSession.last_message = "INVENTORY_WORLD_CHANGED_RETRY"
		return
	var action := drag.pane.direction
	if destination == drag.pane:
		action = Action.SPLIT if destination == bag else Action.SPLIT_STORAGE
	drag.pane._send(action, drag.index, _target_index, value.to_int())

func refresh() -> void:
	if is_visible_in_tree() and GameSession.player != null:
		bag.refresh(GameSession.player.inventory)
		storage.refresh(GameSession.settlement.storage)
	else:
		if _dragged != null:
			_cancel()
		for pane in [bag, storage]:
			pane._set_pending(-1)
			pane._select(-1)
