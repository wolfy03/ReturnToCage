class_name QuestInterface
extends CanvasLayer

signal closed

var _status_open := false
var _has_status_menu := false

enum Page { CLOSED, QUESTS, ACHIEVEMENTS, DIALOGUE }

const NO_RUN := {"run": 0, "stage": -1, "completions": 0, "claims": 0, "closed": true}

var _page := Page.CLOSED
var _service: QuestReplicationService
var _commands := QuestUICommandController.new()
var _bindings := SignalBindings.new()
var _root: Control
var _launcher: HBoxContainer
var _modal: ColorRect
var _heading: Label
var _close_button: Button
var _status: Label
var guidance := QuestGuidance.new()
var _guidance_dirty := true
var _feed: QuestHUDFeed
var _quests: QuestJournalPanel
var _achievements: QuestJournalPanel
var _dialogue: NPCQuestDialogue
var _quantity: TradeQuantityPanel
var _batch: TradeBatchPanel
var _target: InteractionTarget
var _actor: PlayerActor
var _npc: StringName
var _approved := false
var _refresh_queued := false
var _notice := ""
var _shop_loot: Array[ItemStack] = []
var _quest_history: Dictionary[StringName, Dictionary] = {}
var _known_unlocks: Dictionary[StringName, bool] = {}
# Whose history this is: [session, transport, player, event generation]. A
# baseline for the same owner is compared with it, so changes a world change
# hid from the live feed still toast once; any other owner starts over.
var _history_owner: Array = []
var _generation := -1
var _range_elapsed := 0.0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)
	add_child(_commands)
	add_to_group(&"quest_interface")
	_service = get_tree().get_first_node_in_group(&"quest_replication_service") as QuestReplicationService
	if _service == null:
		return
	_build()
	_commands.bind(_service)
	_commands.changed.connect(_schedule_refresh)
	_commands.completed.connect(_command_completed)
	_bindings.add(GameSession.player_item_state_changed, _items_changed)
	_bindings.add(GameSession.quest_changed, _queue_guidance.unbind(1))
	_bindings.add(GameSession.shared_progression_changed, _queue_guidance.unbind(1))
	_bindings.add(GameSession.quest_state_changed, _authoritative_quest)
	_bindings.add(GameSession.achievement_state_changed, _achievement_changed)
	_bindings.add(GameSession.player_world_changed, _world_changed)
	_bindings.add(GameSession.player_life_changed, _life_changed)
	_bindings.add(GameSession.session_reset, _reset.bind(true))
	_bindings.add(GameSession.phase_changed, _phase_changed)
	_bindings.add(NetworkManager.multiplayer_session_ended, _session_ended)
	_bindings.add(ContentRegistry.registry_reloaded, _registry_changed)
	_bindings.add(_service.sync_state_changed, _sync_changed)
	_bindings.add(_service.intent_support_changed, _schedule_refresh.unbind(1))
	_bindings.add(_service.live_quest_applied, _live_quest)
	_bindings.add(_service.live_achievement_applied, _live_achievements)
	_bindings.connect_all()
	get_viewport().gui_focus_changed.connect(_focus_changed)
	_reset(true)

func _build() -> void:
	_root = Control.new()
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = ItemUIStyle.make_theme()
	_root.theme.default_font_size = 16
	add_child(_root)
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_feed = QuestHUDFeed.new()
	_root.add_child(_feed)
	_launcher = HBoxContainer.new()
	_root.add_child(_launcher)
	_launcher.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_launcher.offset_left = 18
	_launcher.offset_top = 55
	QuestUIWidgets.button(_launcher, "QUEST_JOURNAL", _toggle.bind(Page.QUESTS)).tooltip_text = _key_text(&"open_quest_journal")
	QuestUIWidgets.button(_launcher, "ACHIEVEMENT_JOURNAL", _toggle.bind(Page.ACHIEVEMENTS)).tooltip_text = _key_text(&"open_achievement_journal")

	_modal = ColorRect.new()
	_modal.color = Color(0.05, 0.05, 0.04, 0.73)
	_modal.mouse_filter = Control.MOUSE_FILTER_STOP
	_modal.hide()
	_root.add_child(_modal)
	_modal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_modal.gui_input.connect(_background_input)
	var outer := MarginContainer.new()
	outer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_modal.add_child(outer)
	outer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	outer.anchor_left = 0.09
	outer.anchor_right = 0.91
	outer.anchor_top = 0.07
	outer.anchor_bottom = 0.93
	for side in ["left", "right"]:
		outer.add_theme_constant_override("margin_" + side, 28)
	for side in ["top", "bottom"]:
		outer.add_theme_constant_override("margin_" + side, 24)
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(panel)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 12)
	panel.add_child(content)
	var header := HBoxContainer.new()
	content.add_child(header)
	_heading = QuestUIWidgets.label(header, "", true)
	_heading.add_theme_font_size_override("font_size", 26)
	_heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_close_button = QuestUIWidgets.button(header, "UI_CLOSE", close)
	_status = QuestUIWidgets.label(content, "")
	_status.add_theme_color_override("font_color", ItemUIStyle.ACCENT)
	_quests = QuestJournalPanel.new()
	_achievements = QuestJournalPanel.new()
	for journal in [_quests, _achievements]:
		journal.size_flags_vertical = Control.SIZE_EXPAND_FILL
		content.add_child(journal)
		journal.build(journal == _achievements)
	_quests.track_requested.connect(_track)
	_achievements.claim_requested.connect(_claim_achievement)
	_dialogue = NPCQuestDialogue.new()
	_dialogue.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(_dialogue)
	_dialogue.build()
	_dialogue.action_requested.connect(_submit)
	_quantity = TradeQuantityPanel.new()
	_modal.add_child(_quantity)
	_quantity.confirmed.connect(_confirm_trade)
	_batch = TradeBatchPanel.new()
	_modal.add_child(_batch)
	_dialogue.batch_requested.connect(_open_batch)
	_batch.confirmed.connect(_confirm_batch)

func apply_ui_scale() -> void:
	UiScale.fit(_root)

func _key_text(action: StringName) -> String:
	var events := InputMap.action_get_events(action)
	return "" if events.is_empty() else events[0].as_text()

func _active() -> bool:
	return GameSession.phase != GameSession.Phase.MENU and not GameSession.session_id.is_empty()

## The journal this key event asks for, or CLOSED when it asks for none.
static func _requested_journal(event: InputEvent) -> Page:
	if event.is_action_pressed(&"open_quest_journal"):
		return Page.QUESTS
	return Page.ACHIEVEMENTS if event.is_action_pressed(&"open_achievement_journal") else Page.CLOSED

func use_status_menu() -> void:
	_has_status_menu = true
	_launcher.hide()

func set_status_open(value: bool) -> void:
	_status_open = value
	_feed.visible = not value
	_feed.set_held(value or _page != Page.CLOSED)

func close_journal() -> void:
	if _page in [Page.QUESTS, Page.ACHIEVEMENTS]:
		close()

func open_journal(achievements: bool) -> bool:
	if _service == null:
		return false
	var page := Page.ACHIEVEMENTS if achievements else Page.QUESTS
	_toggle(page)
	return _page == page

func _input(event: InputEvent) -> void:
	if _status_open:
		return
	if _page == Page.CLOSED or event.is_echo():
		return
	# Run before item windows or the HUD's offline pause can consume Escape.
	if event.is_action_pressed(&"pause"):
		get_viewport().set_input_as_handled()
		if _batch.visible:
			_batch.hide()
		elif _quantity.visible:
			_quantity.hide()
		else:
			close()
	elif _text_focused():
		return
	elif _requested_journal(event) != Page.CLOSED:
		get_viewport().set_input_as_handled()
		_toggle(_requested_journal(event))
	elif event.is_action_pressed(&"open_inventory") or event.is_action_pressed(&"open_equipment"):
		get_viewport().set_input_as_handled()

func _unhandled_key_input(event: InputEvent) -> void:
	if _service == null or not _active() or event.is_echo() or _page != Page.CLOSED or get_tree().paused \
			or _text_focused():
		return
	if _requested_journal(event) != Page.CLOSED:
		get_viewport().set_input_as_handled()
		_toggle(_requested_journal(event))

func _background_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_modal.accept_event()
		close()

func _toggle(page: Page) -> void:
	var runtime := GameSession.get_player_runtime(GameSession.get_local_peer_id())
	if not _active() or _page == Page.DIALOGUE or get_tree().paused \
			or (runtime != null and runtime.life_phase != PlayerRuntimeState.LifePhase.ALIVE):
		return
	if _page == page:
		close()
	else:
		_leave_page()
		_show(page)

## Takes input before the replaced screen gives it up, so gameplay input never
## reopens between two screens.
func _show(page: Page, refresh := true) -> void:
	_page = page
	_modal.show()
	_feed.set_held(true)
	LocalInputContext.acquire(self)
	get_tree().call_group(&"item_windows", &"close_all")
	if get_viewport().gui_is_dragging():
		get_viewport().gui_cancel_drag()
	get_viewport().gui_release_focus()
	if refresh:
		_refresh()

func close() -> void:
	var was_open := _page != Page.CLOSED
	_leave_page()
	if is_instance_valid(_modal):
		_modal.hide()
		_feed.set_held(_status_open)
	LocalInputContext.release(self)
	if was_open:
		closed.emit()

func _leave_page() -> void:
	var was_dialogue := _page == Page.DIALOGUE
	_page = Page.CLOSED
	_npc = &""
	_shop_loot = []
	_target = null
	_actor = null
	_approved = false
	_notice = ""
	set_process(false)
	_commands.cancel()
	if was_dialogue:
		_batch.hide()
		_quantity.hide()
		if is_instance_valid(_service):
			_service.clear_conversation_view()
		_dialogue.discard()

## The modal covers the HUD, the item windows and this layer's own launcher.
## Keyboard focus that reaches a control below it (Tab past the modal's last
## control does) moves into the modal instead. A higher layer keeps its focus.
func _focus_changed(control: Control) -> void:
	if _page == Page.CLOSED:
		return
	var active := _batch if _batch.visible else (_quantity if _quantity.visible else _modal)
	if active.is_ancestor_of(control):
		return
	var below := control.get_canvas_layer_node()
	if below == null or below.layer < layer or below == self:
		get_viewport().gui_release_focus()
		_focus_modal.call_deferred(_page)

## Only for the screen that asked: the next one opens without a chosen button.
func _focus_modal(page: Page) -> void:
	if _page == page and _page != Page.CLOSED:
		if _batch.visible:
			_batch.focus_first()
		elif _quantity.visible:
			_quantity.focus_quantity()
		else:
			_close_button.grab_focus()

func _text_focused() -> bool:
	var focus := get_viewport().gui_get_focus_owner()
	return focus is LineEdit or focus is TextEdit

func open_resident(target: InteractionTarget, actor: PlayerActor) -> bool:
	if _service == null or not _service.supports_intent_results():
		return false  # Older v21 hosts use the original shortcut.
	if _page == Page.DIALOGUE and _target == target:
		return true
	_leave_page()
	_target = target
	_actor = actor
	_npc = target.interaction_id
	_show(Page.DIALOGUE, false)
	set_process(true)
	_submit(QuestIntentCommand.Action.TALK, _npc, 0)
	_refresh()
	return true

func _process(delta: float) -> void:
	_range_elapsed += delta
	if _range_elapsed < 0.12:
		return
	_range_elapsed = 0.0
	if not is_instance_valid(_target) or not is_instance_valid(_actor) or _target.is_queued_for_deletion() \
			or _actor.is_queued_for_deletion() or _actor.is_death_handled() \
			or not _target.can_interact(_actor) or not _target.is_in_range(_actor):
		close()

func _track(id: StringName) -> void:
	_feed.tracked = &"" if _feed.tracked == id else id
	_queue_guidance()

func _claim_achievement(id: StringName) -> void:
	_submit(QuestIntentCommand.Action.CLAIM_ACHIEVEMENT, id, 0)

func _open_batch(buying: bool) -> void:
	if _approved and _npc == VillageTradeService.MERCHANT and not _commands.busy and not _quantity.visible:
		_batch.open(buying, _shop_loot)

func _confirm_batch(batch: VillageTradeBatch) -> void:
	var action := QuestIntentCommand.Action.BUY_BATCH if batch.buying else QuestIntentCommand.Action.SELL_BATCH
	_submit(action, VillageTradeService.MERCHANT, 0, 0, batch)

func _confirm_trade(action: QuestIntentCommand.Action, id: StringName, quantity: int) -> void:
	_submit(action, id, 0, quantity)

func _submit(action: QuestIntentCommand.Action, id: StringName, run: int, quantity: int = 0,
		batch: VillageTradeBatch = null) -> void:
	if _commands.busy or _quantity.visible or _batch.visible:
		return
	if QuestIntentCommand.is_trade(action):
		if not _approved or _npc != VillageTradeService.MERCHANT:
			return
		if quantity == 0 and not QuestIntentCommand.is_batch(action):
			var loot_count := 0
			for stack in _shop_loot:
				if stack.item_id == id:
					loot_count = stack.quantity
			_quantity.open(action, id, loot_count)
			return
	_notice = ""
	if not _commands.submit(action, id, run, quantity, batch) and _page != Page.CLOSED and _notice.is_empty():
		_notice = "QUEST_NOTICE_UNAVAILABLE"
	_schedule_refresh()

func _items_changed(owner: StringName, _revision: int) -> void:
	if _npc == VillageTradeService.MERCHANT and owner == GameSession.get_local_player_id():
		_schedule_refresh()

func _command_completed(result: QuestIntentResult) -> void:
	if _page == Page.CLOSED:
		return
	if result.action == QuestIntentCommand.Action.TALK:
		_approved = result.success and result.target_id == _npc
		_shop_loot = result.loot_items() if _approved else []
	elif result.success and result.action in [QuestIntentCommand.Action.SELL_LOOT, QuestIntentCommand.Action.SELL_BATCH]:
		# Keep sold-out rows in place until closing so repeated clicks cannot
		# sell the next item or a matching item in the bag.
		var updated: Array[ItemStack] = []
		for stack in _shop_loot:
			updated.append(ItemStack.new(stack.item_id, result.loot_count(stack.item_id)))
		_shop_loot = updated
	match result.code:
		&"timed_out", &"cancelled":
			_notice = "QUEST_NOTICE_UNKNOWN_OUTCOME"
		&"stale_world", &"run_changed", &"stale_sequence":
			_notice = "QUEST_NOTICE_OUT_OF_DATE"
		&"reward_inventory_rejected":
			_notice = "QUEST_NOTICE_REWARD_NO_SPACE"
		&"reward_content_unavailable":
			_notice = "QUEST_NOTICE_REWARD_CONTENT_UNAVAILABLE"
		_:
			# The authority's own words (English diagnostics, or a key once
			# a service sends one) for anything without a local caption.
			_notice = result.message if not result.message.is_empty() else ("QUEST_NOTICE_COMPLETED" if result.success else "QUEST_NOTICE_REJECTED")
	_schedule_refresh()

func _rows(achievement: bool) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for id in _service.definition_ids(achievement):
		var row := _service.achievement_view(id) if achievement else _service.quest_view(id)
		if row.is_empty():
			continue
		if not achievement:
			if id in QuestDefinition.INTRO_CHAIN and (row.status == &"LOCKED" or not GameSession.progression.unlocked_flags.has(&"crash_landing")):
				continue
			if not GameSession.camp_available(&"camp_neighbors") and VillageTradeService.KEEPER not in [row.offer_npc, row.report_npc]:
				continue
		rows.append(row)
	return rows

func _queue_guidance() -> void:
	_guidance_dirty = true
	_schedule_refresh()

func _schedule_refresh() -> void:
	if not _refresh_queued and is_inside_tree():
		_refresh_queued = true
		_refresh.call_deferred()

func _refresh() -> void:
	_refresh_queued = false
	if not is_instance_valid(_service) or not is_instance_valid(_root):
		return
	_root.visible = _active()
	var ready := _service.sync_state() == QuestReplicationService.SyncState.READY
	var supported := _service.supports_intent_results()
	_launcher.visible = _page == Page.CLOSED and not _has_status_menu
	var tracked := _service.quest_view(_feed.tracked) if ready and _feed.tracked != &"" else {}
	if ready and (tracked.is_empty() or QuestJournalPanel.quest_tab(tracked) != 0):
		_feed.tracked = &""
		tracked = {}
	_feed.display(tracked)
	var quest_rows: Array[Dictionary] = []
	if ready and (_guidance_dirty or _page in [Page.QUESTS, Page.DIALOGUE]):
		quest_rows = _rows(false)
	if _guidance_dirty:
		_guidance_dirty = false
		guidance.update(quest_rows, _feed.tracked)
	if _page == Page.CLOSED:
		return
	_heading.text = ["", LocalizationManager.text("QUEST_JOURNAL"), LocalizationManager.text("ACHIEVEMENT_JOURNAL"),
		QuestDisplay.name_for(_npc)][_page]
	_status.text = LocalizationManager.display_message(_notice)
	if not ready:
		_status.text = LocalizationManager.text("QUEST_SYNCHRONIZING")
		if _service.sync_state() == QuestReplicationService.SyncState.FAILED:
			_status.text = LocalizationManager.text("QUEST_SYNC_FAILED", {"reason": LocalizationManager.display_message(_service.sync_failure_reason())})
	elif not supported:
		_status.text = LocalizationManager.text("QUEST_READ_ONLY")
	_status.visible = not _status.text.is_empty()
	_quests.visible = ready and _page == Page.QUESTS
	_achievements.visible = ready and _page == Page.ACHIEVEMENTS
	_dialogue.visible = ready and _page == Page.DIALOGUE
	if _quests.visible:
		_quests.display(quest_rows, _feed.tracked, supported, _commands.busy)
	if _achievements.visible:
		_achievements.display(_rows(true), &"", supported, _commands.busy)
	if _dialogue.visible:
		var related: Array[Dictionary] = []
		if _approved and _npc != VillageTradeService.MERCHANT:
			related = quest_rows
		_dialogue.display(_npc, _approved, _commands.busy, related, _shop_loot)
		_quantity.refresh()
		_batch.refresh()

func _world_changed(owner: StringName, _world: PlayerWorldState) -> void:
	if owner == GameSession.get_local_player_id():
		_reset(false)

func _life_changed(peer: int, _life_id: int, phase: int) -> void:
	if peer == GameSession.get_local_peer_id() and phase != PlayerRuntimeState.LifePhase.ALIVE:
		close()

func _session_ended(_reason: String) -> void:
	_reset(true)

func _phase_changed() -> void:
	if not _active():
		_reset(true)
	else:
		_schedule_refresh()

func _registry_changed(_errors: PackedStringArray) -> void:
	_seed_history()
	_queue_guidance()

func _sync_changed(state: int, _reason: String) -> void:
	if state == QuestReplicationService.SyncState.READY:
		_seed_history(true)
	else:
		_generation = -1
		if _page == Page.DIALOGUE:
			close()
	_queue_guidance()

func _reset(new_session: bool) -> void:
	close()
	_quests.reset_selection()
	_achievements.reset_selection()
	if new_session:
		_feed.reset()
		_feed.tracked = &""
	_seed_history(not new_session)
	_queue_guidance()

## Starts the toast history over from the current rows without toasts, or with
## carry compares a READY state of the same owner with the kept history and
## toasts only what changed. A client receives no live update between its world
## change and the next baseline (the host publishes a return's facts after the
## world change), so the baseline is the only place those transitions appear.
func _seed_history(carry := false) -> void:
	_generation = -1
	var ready := _service.sync_state() == QuestReplicationService.SyncState.READY
	if carry and not _history_owner.is_empty() and _history_owner == _current_history_owner():
		if ready:
			_generation = GameSession.gameplay_event_generation
			for id in _service.definition_ids(false):
				_live_quest(id)
			_live_achievements()
		return
	if not _history_owner.is_empty() and _history_owner != _current_history_owner():
		_feed.reset()  # Toasts outlive a world, never their session or player.
	_quest_history.clear()
	_known_unlocks.clear()
	_history_owner = []
	if not ready:
		return
	for id in _service.definition_ids(false):
		_quest_history[id] = _quest_stamp(id)
		if _feed.tracked == &"" and id in QuestDefinition.INTRO_CHAIN:
			var state := GameSession.get_shared_quest_states().get(id) as QuestState
			if state != null and not state.reward_claimed:
				_feed.tracked = id
	for id in _service.unlock_causes():
		_known_unlocks[id] = true
	_history_owner = _current_history_owner()
	_generation = GameSession.gameplay_event_generation

static func _current_history_owner() -> Array:
	return [GameSession.session_id, NetworkManager._transport_generation, GameSession.get_local_player_id(),
		GameSession.gameplay_event_generation]

## The run counters a toast is derived from, without building a journal row.
static func _quest_stamp(id: StringName) -> Dictionary:
	var definition := ContentRegistry.get_definition(id) as QuestDefinition
	var state := GameSession.progression.get_quest_state(id, GameSession.get_local_player_id(), ContentRegistry)
	if definition == null or state == null:
		return NO_RUN
	return {"run": state.run_id, "stage": state.active_stage(definition), "completions": state.completion_count,
		"claims": state.claimed_count, "closed": state.reward_claimed}

func _authoritative_quest(id: StringName, scope: int, owner: StringName, _revision: int) -> void:
	if scope != QuestDefinition.Scope.PERSONAL or owner == GameSession.get_local_player_id():
		_live_quest(id)

## Toasts what changed since the last known stamp. After a baseline several
## runs may lie between the two: the totals say how many were completed and
## claimed, and nothing finer is guessed.
func _live_quest(id: StringName) -> void:
	var definition := ContentRegistry.get_definition(id) as QuestDefinition
	if _generation != GameSession.gameplay_event_generation or definition == null:
		return
	var before: Dictionary = _quest_history.get(id, NO_RUN)
	var after := _quest_stamp(id)
	_quest_history[id] = after
	var accepted: bool = after.run > before.run
	if accepted and _feed.tracked == &"" and not after.closed:
		_feed.tracked = id
	# The accepted run comes first unless an earlier, still open run ended first.
	var title := ContentText.display_name(definition)
	if accepted and before.closed:
		_feed.notify(LocalizationManager.text("QUEST_TOAST_ACCEPTED"), title)
	_notify_count("QUEST_TOAST_GOALS_COMPLETED", after.completions - before.completions, title)
	if not accepted and after.completions == before.completions and after.stage > before.stage:
		_feed.notify(LocalizationManager.text("QUEST_TOAST_STAGE_COMPLETED"), title)
	_notify_count("QUEST_TOAST_REWARD_CLAIMED", after.claims - before.claims, title)
	if accepted and not before.closed:
		_feed.notify(LocalizationManager.text("QUEST_TOAST_ACCEPTED"), title)
	_queue_guidance()

func _notify_count(caption_key: String, count: int, title: String) -> void:
	if count > 0:
		var caption := LocalizationManager.text(caption_key)
		_feed.notify(caption if count == 1 else LocalizationManager.text("QUEST_TOAST_REPEATED", {"caption": caption, "count": count}), title)

func _achievement_changed(owner: StringName, _revision: int) -> void:
	if owner != GameSession.get_local_player_id():
		return
	if NetworkManager.is_authoritative_simulation():
		_live_achievements()
	_schedule_refresh()

## A re-evaluated unlock (new content met by stored statistics) is recorded as
## known without a toast, on every peer: no gameplay just earned it.
func _live_achievements() -> void:
	if _generation != GameSession.gameplay_event_generation:
		return
	var causes := _service.unlock_causes()
	for id in causes:
		if _known_unlocks.has(id):
			continue
		_known_unlocks[id] = true
		var definition := ContentRegistry.get_definition(id) as AchievementDefinition
		if causes[id] == AchievementState.Cause.LIVE_EVENT and definition != null:
			_feed.notify(LocalizationManager.text("ACHIEVEMENT_TOAST_UNLOCKED"),
				ContentText.display_name(definition) + "\n" + ContentText.description(definition))
	_schedule_refresh()

## Rows carry text built in the language of the moment, so a language change
## rebuilds what is on screen; the tracker and journals re-render from scratch.
func _notification(what: int) -> void:
	if what != NOTIFICATION_TRANSLATION_CHANGED or not is_instance_valid(_root):
		return
	for journal in [_quests, _achievements]:
		journal.invalidate()
	_dialogue.discard()
	_queue_guidance()

func _exit_tree() -> void:
	_bindings.disconnect_all()
	if get_viewport().gui_focus_changed.is_connected(_focus_changed):
		get_viewport().gui_focus_changed.disconnect(_focus_changed)
	close()
