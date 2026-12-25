class_name ConstellationWindow
extends CanvasLayer
## The constellation window (P9), opened with U (open_perks). It follows the
## quest journal's modal rules: it takes gameplay input while open (keys held
## when it closes stay ignored until released), Escape closes the confirmation
## first and then the window, and focus that wanders below returns to it.
##
## Selecting a star is free. "Invest" opens a confirmation with the cost, the
## points left afterwards, the effect change and that it cannot be undone. Only
## a confirmation sends exactly one request: the host's own command offline and
## for the host, the perk service's request for a client. Nothing is spent or
## celebrated before the result; a closed window still lets a late result reach
## the model and HUD, and never reopens itself. Session end, death and world
## changes close it and drop what was pending.

signal closed
signal purchase_finished(code: StringName)

const TIMEOUT_SECONDS := 5.0

var view: ConstellationView
var _tabs: Dictionary[StringName, Button] = {}
var _modal: ColorRect
var _invest_button: Button
var _close_button: Button
var _reason: Label
var _confirm: PanelContainer
var _confirm_title: Label
var _confirm_body: Label
var _confirm_button: Button
var _cancel_button: Button
var _open := false
var in_status_menu := false
var _pending_perk: StringName = &""
var _pending_elapsed := 0.0
var _bindings := SignalBindings.new()
## The last result to show, kept as a code so a language change re-translates it.
var _notice_code: StringName = &""

func _ready() -> void:
	layer = 46
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group(&"constellation_window")
	set_process(false)
	_build()
	_bindings.add(GameSession.perk_state_changed, _on_model_changed.unbind(2))
	_bindings.add(GameSession.achievement_state_changed, _on_model_changed.unbind(2))
	_bindings.add(GameSession.session_reset, close)
	_bindings.add(GameSession.player_life_changed, _on_life_changed)
	_bindings.add(GameSession.player_world_changed, _on_world_changed)
	_bindings.add(NetworkManager.multiplayer_session_ended, close.unbind(1))
	_bindings.connect_all()
	get_viewport().gui_focus_changed.connect(_focus_changed)
	var service := _perk_service()
	if service != null:
		service.local_purchase_resolved.connect(_on_remote_result)
		service.mirror_changed.connect(_on_model_changed.unbind(1))

func _exit_tree() -> void:
	_bindings.disconnect_all()
	if get_viewport() != null and get_viewport().gui_focus_changed.is_connected(_focus_changed):
		get_viewport().gui_focus_changed.disconnect(_focus_changed)
	var service := _perk_service()
	if service != null:
		if service.local_purchase_resolved.is_connected(_on_remote_result):
			service.local_purchase_resolved.disconnect(_on_remote_result)
	LocalInputContext.release(self)

func _build() -> void:
	_modal = ColorRect.new()
	_modal.color = Color(0.03, 0.03, 0.05, 0.8)
	_modal.mouse_filter = Control.MOUSE_FILTER_STOP
	_modal.hide()
	add_child(_modal)
	_modal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	view = ConstellationView.new()
	_modal.add_child(view)
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	view.anchor_left = 0.06
	view.anchor_right = 0.94
	view.anchor_top = 0.095
	view.anchor_bottom = 0.94
	view.selection_changed.connect(_on_selection_changed)
	view.title_label.hide()
	view.tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	view.tabs.add_theme_constant_override("separation", 12)
	var group := ButtonGroup.new()
	for id: StringName in [&"constellation_homebird", &"constellation_archer", &"constellation_lancer"]:
		var tab := Button.new()
		tab.text = ContentText.key(ContentRegistry.get_definition(id), &"display_name")
		tab.toggle_mode = true
		tab.button_group = group
		tab.custom_minimum_size = Vector2(152, 40)
		tab.add_theme_font_size_override("font_size", 20)
		tab.add_theme_color_override("font_pressed_color", ConstellationStar.GOLD)
		tab.pressed.connect(_switch_map.bind(id))
		view.tabs.add_child(tab)
		_tabs[id] = tab
	_reason = Label.new()
	_reason.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_reason.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_reason.add_theme_color_override("font_color", ItemUIStyle.ACCENT)
	view.actions.get_parent().add_child(_reason)
	view.actions.get_parent().move_child(_reason, view.actions.get_index())
	_invest_button = Button.new()
	_invest_button.text = "UI_PERK_RANK_UP"
	_invest_button.pressed.connect(open_confirmation)
	view.actions.add_child(_invest_button)
	_close_button = Button.new()
	_close_button.text = "UI_CLOSE"
	_close_button.pressed.connect(close)
	view.actions.add_child(_close_button)

	_confirm = PanelContainer.new()
	_confirm.theme = ItemUIStyle.make_theme()
	_confirm.hide()
	_modal.add_child(_confirm)
	_confirm.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_confirm.custom_minimum_size = Vector2(460, 0)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	_confirm.add_child(box)
	_confirm_title = _text(box, 22)
	_confirm_body = _text(box, 16)
	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_END
	box.add_child(buttons)
	_cancel_button = Button.new()
	_cancel_button.text = "UI_CANCEL"
	_cancel_button.pressed.connect(close_confirmation)
	buttons.add_child(_cancel_button)
	_confirm_button = Button.new()
	_confirm_button.text = "UI_PERK_CONFIRM"
	_confirm_button.pressed.connect(confirm_purchase)
	buttons.add_child(_confirm_button)

func _text(parent: Control, font_size: int) -> Label:
	var label := Label.new()
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	label.add_theme_font_size_override("font_size", font_size)
	label.custom_minimum_size = Vector2(420, 0)
	parent.add_child(label)
	return label

func apply_ui_scale() -> void:
	UiScale.fit(_modal)

func is_open() -> bool:
	return _open

func is_confirming() -> bool:
	return _confirm.visible

func is_pending() -> bool:
	return not _pending_perk.is_empty()

func _active() -> bool:
	return GameSession.phase != GameSession.Phase.MENU and not GameSession.session_id.is_empty()

func _perk_service() -> PerkReplicationService:
	return get_tree().get_first_node_in_group(&"perk_replication_service") as PerkReplicationService if is_inside_tree() else null

func _input(event: InputEvent) -> void:
	if not _open or event.is_echo() or (not is_confirming() and in_status_menu):
		return
	if event.is_action_pressed(&"pause"):
		get_viewport().set_input_as_handled()
		if _confirm.visible:
			close_confirmation()
		else:
			close()
	elif _text_focused():
		return
	elif event.is_action_pressed(&"open_perks"):
		get_viewport().set_input_as_handled()
		if not _confirm.visible:
			close()
	elif event.is_action_pressed(&"open_inventory") or event.is_action_pressed(&"open_equipment") \
			or event.is_action_pressed(&"open_quest_journal") or event.is_action_pressed(&"open_achievement_journal"):
		get_viewport().set_input_as_handled()

func _unhandled_key_input(event: InputEvent) -> void:
	if _open or event.is_echo() or not event.is_action_pressed(&"open_perks") or _text_focused() or get_tree().paused:
		return
	get_viewport().set_input_as_handled()
	open()

func _text_focused() -> bool:
	var focus := get_viewport().gui_get_focus_owner()
	return focus is LineEdit or focus is TextEdit

func _switch_map(id: StringName) -> void:
	if is_confirming() or is_pending():
		return
	var definition := ContentRegistry.get_definition(id) as ConstellationDefinition
	_tabs[id].button_pressed = true
	view.configure(definition, _quote, _points, GameSession.get_local_player_id())
	_notice_code = &""
	_refresh_actions()
	view.focus_selected.call_deferred()

func open() -> bool:
	var runtime := GameSession.get_player_runtime(GameSession.get_local_peer_id())
	if _open or not _active() or (runtime != null and runtime.life_phase != PlayerRuntimeState.LifePhase.ALIVE):
		return false
	_open = true
	_notice_code = &""
	LocalInputContext.acquire(self)
	get_tree().call_group(&"item_windows", &"close_all")
	_switch_map(view.constellation.id if view.constellation != null else &"constellation_homebird")
	_modal.show()
	_confirm.hide()
	_refresh_actions()
	view.focus_selected.call_deferred()
	return true

func close() -> void:
	var was_open := _open
	_confirm.hide()
	_modal.hide()
	_open = false
	LocalInputContext.release(self)
	if was_open:
		closed.emit()

func open_confirmation() -> void:
	if not _open or not _can_invest():
		return
	var perk := ContentRegistry.get_definition(view.selected) as PerkDefinition
	var q := _quote(view.selected)
	_confirm_title.text = LocalizationManager.text("UI_PERK_CONFIRM_TITLE", {"name": ContentText.display_name(perk), "rank": q.next_rank})
	_confirm_body.text = "\n".join([
		LocalizationManager.text("UI_PERK_CONFIRM_COST", {"cost": q.next_cost, "after": q.available_points - q.next_cost}),
		LocalizationManager.text("UI_PERK_NOW", {"effect": ConstellationView.effect_text(perk, q.current_rank)}),
		LocalizationManager.text("UI_PERK_NEXT", {"effect": ConstellationView.effect_text(perk, q.next_rank)}),
		LocalizationManager.text("UI_PERK_IRREVERSIBLE"),
	])
	_confirm.show()
	_refresh_actions()
	_confirm_button.grab_focus.call_deferred()

func close_confirmation() -> void:
	_confirm.hide()
	_refresh_actions()
	view.focus_selected.call_deferred()

## Sends exactly one request for the selected star's next rank.
func confirm_purchase() -> void:
	if not _confirm.visible or is_pending() or not _can_invest():
		close_confirmation()
		return
	var perk_id := view.selected
	var q := _quote(perk_id)
	_confirm.hide()
	if NetworkManager.is_multiplayer_active():
		var service := _perk_service()
		if service == null or service.request_rank_up(perk_id) <= 0:
			_finish(&"busy")
			return
		_pending_perk = perk_id
		_pending_elapsed = 0.0
		set_process(true)
		_refresh_actions()
	else:
		var personal := GameSession.progression.get_personal_progression(GameSession.get_local_player_id())
		var result := GameSession.rank_up_perk_command(GameSession.get_local_peer_id(), perk_id, q.current_rank,
			personal.perks.revision if personal != null else 0, GameSession.session_id)
		_finish(result.code)

func _process(delta: float) -> void:
	if not is_pending():
		set_process(false)
		return
	_pending_elapsed += delta
	if _pending_elapsed >= TIMEOUT_SECONDS:
		# No automatic retry: drop the request, show the latest mirrored state.
		var service := _perk_service()
		if service != null:
			service.abandon_pending()
		_pending_perk = &""
		set_process(false)
		_notice_code = &"timeout"
		_refresh_actions()

func _on_remote_result(result: PerkPurchaseResult) -> void:
	if result == null or result.perk_id != _pending_perk:
		return
	_pending_perk = &""
	set_process(false)
	_finish(result.code)

func _finish(code: StringName) -> void:
	_notice_code = code
	if _open:
		view.refresh()
		_refresh_actions()
	purchase_finished.emit(code)

static func _notice_text(code: StringName) -> String:
	match code:
		&"":
			return ""
		&"ok":
			return LocalizationManager.text("UI_PERK_BOUGHT")
		&"timeout":
			return LocalizationManager.text("UI_PERK_TIMEOUT")
		&"no_points":
			return LocalizationManager.text("UI_PERK_NO_POINTS")
		&"expedition":
			return LocalizationManager.text("UI_PERK_REASON_EXPEDITION")
		&"stale":
			return LocalizationManager.text("UI_PERK_REASON_STALE")
	return LocalizationManager.text("UI_PERK_REASON_UNAVAILABLE")

## Why the selected star cannot be invested now, or "".
func reason() -> String:
	if is_pending():
		return LocalizationManager.text("UI_PERK_REASON_PENDING")
	if not GameSession.is_local_player_in_settlement():
		return LocalizationManager.text("UI_PERK_REASON_EXPEDITION")
	var service := _perk_service()
	if NetworkManager.is_multiplayer_active() and (service == null or not service.is_synchronised()):
		return LocalizationManager.text("UI_PERK_REASON_SYNC")
	var q := _quote(view.selected)
	if q.code == PerkQuote.Code.OK:
		return ""
	var status := ConstellationView.status_text(q)
	return status if not status.is_empty() else LocalizationManager.text("UI_PERK_MAX")

func _can_invest() -> bool:
	return reason().is_empty()

func _refresh_actions() -> void:
	for tab in _tabs.values():
		tab.disabled = is_confirming() or is_pending()
	var why := reason()
	_invest_button.disabled = not why.is_empty()
	var notice := _notice_text(_notice_code)
	_reason.text = notice if not notice.is_empty() else why
	_reason.visible = not _reason.text.is_empty()

func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and _open and is_node_ready():
		_refresh_actions()

func _on_selection_changed(_perk_id: StringName) -> void:
	if is_confirming():
		close_confirmation()
	_notice_code = &""
	if _open:
		_refresh_actions()

func _on_model_changed() -> void:
	if _open:
		view.refresh()
		_refresh_actions()

func _on_life_changed(peer_id: int, _life_id: int, life_phase: int) -> void:
	if peer_id == GameSession.get_local_peer_id() and life_phase != PlayerRuntimeState.LifePhase.ALIVE:
		_drop_pending()
		close()

func _on_world_changed(player_id: StringName, _world: PlayerWorldState) -> void:
	if player_id == GameSession.get_local_player_id():
		_drop_pending()
		if _open:
			_refresh_actions()

func _drop_pending() -> void:
	_pending_perk = &""
	set_process(false)

## Points and quotes for the local player: the host's mirror on a client.
func _points() -> Dictionary:
	var service := _perk_service()
	if NetworkManager.is_multiplayer_active() and not NetworkManager.is_server() and service != null and service.mirror != null:
		return service.mirrored_points()
	return GameSession.perks().points(GameSession.progression.get_personal_progression(GameSession.get_local_player_id()))

func _quote(perk_id: StringName) -> PerkQuote:
	var personal := GameSession.progression.get_personal_progression(GameSession.get_local_player_id())
	var service := _perk_service()
	if NetworkManager.is_multiplayer_active() and not NetworkManager.is_server() and service != null and service.mirror != null:
		return GameSession.perks().quote(personal, perk_id, service.mirror.total_points)
	return GameSession.perks().quote(personal, perk_id)

func _focus_changed(control: Control) -> void:
	if not _open or _modal.is_ancestor_of(control) or (not is_confirming() and control.get_canvas_layer_node() is StatusMenu):
		return
	get_viewport().gui_release_focus()
	view.focus_selected.call_deferred()
