class_name NPCQuestDialogue
extends ScrollContainer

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

func display(npc: StringName, approved: bool, busy: bool, rows: Array[Dictionary]) -> void:
	var signature := [npc, approved, busy, rows]
	if signature == _signature:
		return
	_signature = signature
	QuestUIWidgets.clear(_body)
	if not approved:
		QuestUIWidgets.label(_body, "Waiting for a reply…" if busy else "This conversation could not start.")
		return
	QuestUIWidgets.label(_body, "What can I help you with?", true)
	var related := 0
	for row in _by_relevance(rows, npc):
		var offers_here := _offers_here(row, npc)
		var can_accept: bool = offers_here and row.can_accept
		# A quest names this resident, can be accepted or claimed here, or names no
		# resident at all. Claims have no resident of their own: the authority asks
		# only for a current conversation.
		if not (can_accept or row.claim_available or npc in [row.offer_npc, row.report_npc] \
				or offers_here and row.report_npc == &""):
			continue
		related += 1
		var card := PanelContainer.new()
		_body.add_child(card)
		var content := VBoxContainer.new()
		card.add_child(content)
		QuestUIWidgets.label(content, row.title, true)
		QuestUIWidgets.label(content, QuestDisplay.QUEST_STATUS[row.status])
		QuestUIWidgets.label(content, row.description)
		if can_accept:
			_action(content, "Accept again" if row.run > 0 else "Accept quest", QuestIntentCommand.Action.ACCEPT, row, busy)
		if row.report_available:
			_action(content, "Report completion", QuestIntentCommand.Action.REPORT, row, busy)
		if row.claim_available:
			_action(content, "Claim quest reward", QuestIntentCommand.Action.CLAIM, row, busy)
	if related == 0:
		QuestUIWidgets.label(_body, "No quests to discuss here.")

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
	button.disabled = busy
