class_name NPCQuestDialogue
extends ScrollContainer

signal batch_requested(buying: bool)
signal action_requested(action: QuestIntentCommand.Action, id: StringName, run: int)

var _body: VBoxContainer
var _signature: Array = []

func build() -> void:
	horizontal_scroll_mode = SCROLL_MODE_DISABLED
	_body = VBoxContainer.new()
	_body.size_flags_horizontal = SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 12)
	add_child(_body)

func discard() -> void:
	_signature = []
	QuestUIWidgets.clear(_body)

func display(npc: StringName, approved: bool, busy: bool, rows: Array[Dictionary], loot: Array[ItemStack] = []) -> void:
	var shop := approved and npc == VillageTradeService.MERCHANT
	var bag := GameSession.get_local_player().inventory if shop else null
	var signature := [npc, approved, busy, rows, loot, GameSession.get_local_player().item_state_revision if shop else -1]
	if signature == _signature:
		return
	_signature = signature
	QuestUIWidgets.clear(_body)
	if not approved:
		QuestUIWidgets.label(_body, "DIALOGUE_WAITING" if busy else "DIALOGUE_UNAVAILABLE")
		return
	if shop:
		_shop(bag, busy, loot)
		return
	var village := npc == VillageTradeService.KEEPER
	if not village:
		QuestUIWidgets.label(_body, "DIALOGUE_GREETING", true)
	var related := 0
	for row in _by_relevance(rows, npc):
		if (VillageTradeService.KEEPER in [row.offer_npc, row.report_npc]) != village:
			continue
		var offers_here := _offers_here(row, npc)
		var can_accept: bool = offers_here and row.can_accept
		# A quest names this resident, can be accepted or claimed here, or names no
		# resident at all. Bori handles the village errands exclusively.
		if not (can_accept or row.claim_available or npc in [row.offer_npc, row.report_npc] \
				or offers_here and row.report_npc == &""):
			continue
		related += 1
		var card := PanelContainer.new()
		_body.add_child(card)
		var content := VBoxContainer.new()
		card.add_child(content)
		QuestUIWidgets.label(content, row.title, true)
		QuestUIWidgets.label(content, QuestDisplay.status_text(row.status))
		QuestUIWidgets.label(content, row.description)
		if village:
			for goal in row.objectives:
				QuestUIWidgets.label(content, "%s   %s" % [QuestDisplay.goal(goal), QuestDisplay.progress(goal, goal.required)])
			if not row.rewards.is_empty():
				QuestUIWidgets.reward_rows(content, row.rewards)
			for unlock in row.unlock_rewards:
				QuestUIWidgets.label(content, LocalizationManager.text("QUEST_REWARDS") + " · " + unlock, true)
		if can_accept:
			_action(content, "DIALOGUE_ACCEPT_AGAIN" if row.run > 0 else "DIALOGUE_ACCEPT", QuestIntentCommand.Action.ACCEPT, row, busy)
		if row.report_available:
			_action(content, "DIALOGUE_REPORT", QuestIntentCommand.Action.REPORT, row, busy)
		if row.claim_available:
			_action(content, "DIALOGUE_CLAIM", QuestIntentCommand.Action.CLAIM, row, busy)
	if related == 0:
		QuestUIWidgets.label(_body, "DIALOGUE_NO_QUESTS")

func _shop(bag: InventoryModel, busy: bool, loot: Array[ItemStack]) -> void:
	var balance := bag.count(VillageTradeService.CURRENCY)
	var header := HBoxContainer.new()
	_body.add_child(header)
	var intro := QuestUIWidgets.label(header, "DIALOGUE_TRADE_HINT")
	intro.size_flags_horizontal = SIZE_EXPAND_FILL
	for buying: bool in [true, false]:
		var key := "DIALOGUE_BATCH_BUY" if buying else "DIALOGUE_BATCH_TITLE"
		var batch := QuestUIWidgets.button(header, key, batch_requested.emit.bind(buying))
		batch.name = "BatchBuy" if buying else "BatchSale"
		batch.disabled = busy
		batch.custom_minimum_size = Vector2(136, 40)
	var purse := QuestUIWidgets.label(header, LocalizationManager.text("DIALOGUE_TRADE_BALANCE", {"count": balance}), true)
	purse.autowrap_mode = TextServer.AUTOWRAP_OFF
	header.add_theme_constant_override("separation", 18)
	if not loot.is_empty():
		QuestUIWidgets.label(_body, "DIALOGUE_LOOT_TITLE", true)
		for stack in loot:
			var id := stack.item_id
			var row := _item_row(id, stack.quantity)
			var caption := "DIALOGUE_LOOT_BANK" if id == VillageTradeService.CURRENCY else "DIALOGUE_LOOT_SELL"
			var button := QuestUIWidgets.button(row, LocalizationManager.text(caption, {"price": VillageTradeService.loot_price(id)}),
				func() -> void: action_requested.emit(QuestIntentCommand.Action.SELL_LOOT, id, 0))
			button.name = "SellLoot_%s" % id
			button.custom_minimum_size = Vector2(262, 36)
			button.disabled = busy or stack.quantity == 0
		QuestUIWidgets.label(_body, "DIALOGUE_TRADE_BAG", true)
	for id in VillageTradeService.GOODS:
		var buy := VillageTradeService.price(id, true)
		if buy == 0:
			continue
		var sell := VillageTradeService.price(id, false)
		var count := bag.count(id)
		var row := _item_row(id, count)
		_trade_button(row, id, true, buy, busy or balance < buy)
		_trade_button(row, id, false, sell, busy or count < 1)

func _item_row(id: StringName, count: int) -> HBoxContainer:
	var panel := PanelContainer.new()
	_body.add_child(panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	panel.add_child(row)
	var item := ContentRegistry.get_item(id)
	var title := QuestUIWidgets.label(row, ContentText.display_name(item), true)
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	title.mouse_filter = Control.MOUSE_FILTER_PASS
	title.tooltip_text = ContentText.description(item)
	var owned := QuestUIWidgets.label(row, LocalizationManager.text("DIALOGUE_TRADE_OWNED", {"count": count}))
	owned.custom_minimum_size.x = 104
	return row

func _trade_button(row: Control, id: StringName, buying: bool, price: int, disabled: bool) -> void:
	var action := QuestIntentCommand.Action.BUY if buying else QuestIntentCommand.Action.SELL
	var key := "DIALOGUE_TRADE_BUY" if buying else "DIALOGUE_TRADE_SELL"
	var button := QuestUIWidgets.button(row, LocalizationManager.text(key, {"price": price}),
		func() -> void: action_requested.emit(action, id, 0))
	button.name = "%s_%s" % ["Buy" if buying else "Sell", id]
	button.custom_minimum_size = Vector2(124, 36)
	button.disabled = disabled

## What this conversation can finish first, then what it can start (main quests
## before side quests), then quests under way, then locked and finished ones.
static func _by_relevance(rows: Array[Dictionary], npc: StringName) -> Array[Dictionary]:
	var keys := {}
	for row in rows:
		var rank := 3
		if row.report_available or row.claim_available:
			rank = 0
		elif row.can_accept and _offers_here(row, npc):
			rank = 1
		elif row.status in [&"IN_PROGRESS", &"REPORT_REQUIRED"]:
			rank = 2
		keys[row.id] = "%d:%d:%s" % [rank, row.category, row.id]
	var ordered := rows.duplicate()
	ordered.sort_custom(func(left: Dictionary, right: Dictionary) -> bool: return keys[left.id] < keys[right.id])
	return ordered

## Where the start policy lets a resident offer this quest. row.can_accept is
## the eligibility answer; the authority decides both again.
static func _offers_here(row: Dictionary, npc: StringName) -> bool:
	match row.start_policy:
		QuestDefinition.StartPolicy.EXPLICIT:
			return true
		QuestDefinition.StartPolicy.NPC:
			return row.offer_npc == npc
	return false

func _action(parent: Control, caption: String, action: QuestIntentCommand.Action, row: Dictionary, busy: bool) -> void:
	var button := QuestUIWidgets.button(parent, caption, func() -> void: action_requested.emit(action, row.id, row.run))
	button.name = "%s_%s" % [caption, row.id]
	button.disabled = busy
