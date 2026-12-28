extends HBoxContainer
## The inventory models are read-only here. Only the item command service moves items.
const Direction := PlayerItemCommandService.TransferDirection

class Pane extends VBoxContainer:
	var title := Label.new()
	var items := ItemList.new()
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
		add_child(title)
		items.custom_minimum_size = Vector2(345, 280)
		items.fixed_icon_size = Vector2i(34, 34)
		items.add_theme_constant_override("v_separation", 8)
		items.add_theme_stylebox_override("panel", ItemUIStyle.box(Color("111d1d"), Color("526554")))
		items.add_theme_stylebox_override("selected", ItemUIStyle.box(Color("44543b"), ItemUIStyle.ACCENT))
		items.add_theme_stylebox_override("selected_focus", ItemUIStyle.box(Color("44543b"), ItemUIStyle.ACCENT))
		items.item_selected.connect(_select)
		add_child(items)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		add_child(row)
		less.text = "−"
		more.text = "+"
		maximum.text = "DIALOGUE_QUANTITY_MAX"
		transfer.text = "HUD_DEPOSIT" if kind == Direction.DEPOSIT else "HUD_WITHDRAW"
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
		var stacks := inventory.stacks()
		var heading := tr("INVENTORY_BAG_MAIN") if direction == Direction.DEPOSIT else tr("QUEST_REWARD_SHARED_STORAGE")
		title.text = "%s   %d / %d" % [heading, stacks.size(), inventory.capacity]
		var signature := [heading]
		for stack in stacks:
			signature.append(stack.to_dict())
		if signature == _signature:
			return
		_signature = signature
		var previous := _selected()
		var scroll := items.get_v_scroll_bar().value
		items.clear()
		limit = 0
		for stack in stacks:
			var definition := ContentRegistry.get_item(stack.item_id)
			var caption := ContentText.display_name(definition)
			if definition is EquipmentDefinition and stack.durability >= 0:
				caption += "   " + LocalizationManager.text("EQUIPMENT_DURABILITY", {"current": stack.durability, "max": definition.max_durability})
			else:
				caption += "   ×%d" % stack.quantity
			var index := items.add_item(caption, ItemSlotView.icon_for(definition))
			items.set_item_metadata(index, stack)
			if previous != null and previous.item_id == stack.item_id and previous.instance_id == stack.instance_id and limit == 0:
				items.select(index)
				limit = stack.quantity
		if stacks.is_empty():
			items.set_item_disabled(items.add_item(tr("HUD_INVENTORY_NONE")), true)
		items.get_v_scroll_bar().value = scroll
		_set_amount(amount)

	func _selected() -> ItemStack:
		var selected := items.get_selected_items()
		return null if selected.is_empty() else items.get_item_metadata(selected[0]) as ItemStack

	func _select(index: int) -> void:
		var stack := items.get_item_metadata(index) as ItemStack
		limit = stack.quantity
		_set_amount(1)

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
		var service := get_tree().get_first_node_in_group(&"player_item_replication_service") as PlayerItemReplicationService
		if service != null:
			service.request_transfer(direction, stack.item_id, amount, stack.instance_id)

var bag := Pane.new(Direction.DEPOSIT)
var storage := Pane.new(Direction.WITHDRAW)

func _ready() -> void:
	add_theme_constant_override("separation", 16)
	add_child(bag)
	add_child(VSeparator.new())
	add_child(storage)
	visibility_changed.connect(refresh)

func refresh() -> void:
	if is_visible_in_tree() and GameSession.player != null:
		bag.refresh(GameSession.player.inventory)
		storage.refresh(GameSession.settlement.storage)
	else:
		for pane in [bag, storage]:
			pane.items.deselect_all()
			pane.limit = 0
			pane._set_amount(0)
