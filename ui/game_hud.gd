extends CanvasLayer

var vitals_label: Label
var prompt_label: Label
var inventory_label: Label
var status_label: Label
var return_bar: ProgressBar
var detail_panel: PanelContainer
var save_button: Button
var load_button: Button
var difficulty: OptionButton
var no_loss: CheckButton
var settlement_buttons: Array[Button] = []
var network_settlement_buttons: Array[Button] = []
var direct_player_buttons: Array[Button] = []
## Craft and upgrade buttons, keyed by their content id, with formatted captions
## that follow the language.
var craft_buttons: Dictionary[StringName, Button] = {}
var upgrade_buttons: Dictionary[StringName, Button] = {}
var settings_button: Button
var bound_player: PlayerActor
var _refresh_remaining: float = 0.0
var _binding_generation: int = 0
var inventory_presenter: InventoryPresenter
## The two fixed skill slots (S6), bound with the local player.
var skill_bar: SkillSlotBar

func _has_active_game() -> bool:
	return GameSession.phase != GameSession.Phase.MENU and not GameSession.session_id.is_empty()

# Autoload signal connections owned by this HUD; released in _exit_tree.
var autoload_signals := SignalBindings.new()

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = _has_active_game()
	add_to_group(&"hud")
	_build_ui()
	inventory_presenter = InventoryPresenter.new()
	add_child(inventory_presenter)
	autoload_signals.add(SceneRouter.transition_finished, _on_transition_finished)
	autoload_signals.add(GameSession.inventory_changed, refresh_all)
	autoload_signals.add(GameSession.session_reset, refresh_all)
	autoload_signals.add(NetworkManager.multiplayer_session_ended, _on_session_ended)
	autoload_signals.add(GameSession.storage_changed, refresh_all)
	autoload_signals.add(GameSession.settlement_state_changed, refresh_all.unbind(1))
	autoload_signals.add(GameSession.facility_changed, refresh_all.unbind(2))
	autoload_signals.add(GameSession.phase_changed, refresh_all)
	autoload_signals.add(GameSession.player_world_changed, refresh_all.unbind(2))
	autoload_signals.add(GameSession.difficulty_changed, refresh_all.unbind(1))
	autoload_signals.add(GameSession.adventure_finished, refresh_all.unbind(2))
	autoload_signals.add(GameSession.player_combat_runtime_changed, _on_player_combat_runtime_changed)
	autoload_signals.add(GameSession.notifications.remote_message_received, _on_remote_message_received)
	autoload_signals.add(SaveManager.save_finished, _on_persistence_result)
	autoload_signals.add(SaveManager.load_finished, _on_persistence_result)
	autoload_signals.connect_all()
	refresh_all()

func _build_ui() -> void:
	# Layout-only containers leave the exposed game view available to the mouse.
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 18)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_right", 18)
	margin.add_theme_constant_override("margin_bottom", 14)
	add_child(margin)
	var root := VBoxContainer.new()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(root)
	var top := HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(top)
	vitals_label = Label.new(); vitals_label.custom_minimum_size = Vector2(420, 0); top.add_child(vitals_label)
	status_label = Label.new(); status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL; status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT; status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; top.add_child(status_label)
	return_bar = ProgressBar.new(); return_bar.visible = false; return_bar.max_value = 1.0; return_bar.custom_minimum_size = Vector2(300, 18); return_bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER; root.add_child(return_bar)
	prompt_label = Label.new(); prompt_label.add_theme_font_size_override("font_size", 22); prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; root.add_child(prompt_label)
	var spacer := Control.new()
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(spacer)
	skill_bar = SkillSlotBar.new()
	skill_bar.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	root.add_child(skill_bar)
	detail_panel = PanelContainer.new(); detail_panel.visible = true; root.add_child(detail_panel)
	var details := HBoxContainer.new(); detail_panel.add_child(details)
	inventory_label = Label.new(); inventory_label.custom_minimum_size = Vector2(260, 115); inventory_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; details.add_child(inventory_label)
	var buttons := GridContainer.new(); buttons.columns = 2; details.add_child(buttons)
	save_button = Button.new(); save_button.text = "UI_SAVE"; save_button.pressed.connect(func() -> void: SaveManager.save_game()); buttons.add_child(save_button)
	load_button = Button.new(); load_button.text = "UI_LOAD"; load_button.pressed.connect(func() -> void:
		if SaveManager.load_game(): SceneRouter.go_to_settlement()
	); buttons.add_child(load_button)
	var eat_button := Button.new(); eat_button.text = "HUD_EAT_BERRY"; eat_button.pressed.connect(func() -> void:
		var player := get_tree().get_first_node_in_group(&"local_player") as PlayerActor
		if player != null: player.consume_item(&"berry"); refresh_all()
	); buttons.add_child(eat_button)
	direct_player_buttons.append(eat_button)
	var drink_button := Button.new(); drink_button.text = "HUD_DRINK_WATER"; drink_button.pressed.connect(func() -> void:
		var player := get_tree().get_first_node_in_group(&"local_player") as PlayerActor
		if player != null: player.consume_item(&"water_drop"); refresh_all()
	); buttons.add_child(drink_button)
	direct_player_buttons.append(drink_button)
	difficulty = OptionButton.new()
	for difficulty_id: StringName in [&"story", &"normal", &"survival"]:
		difficulty.add_item(String(difficulty_id))
		difficulty.set_item_metadata(difficulty.item_count - 1, difficulty_id)
	difficulty.selected = 1
	difficulty.item_selected.connect(func(index: int) -> void: GameSession.set_difficulty(difficulty.get_item_metadata(index)); refresh_all())
	buttons.add_child(difficulty)
	no_loss = CheckButton.new(); no_loss.text = "HUD_NO_LOSS_OVERRIDE"
	no_loss.toggled.connect(func(enabled: bool) -> void:
		if enabled: GameSession.set_difficulty_override(&"inventory_loss", DifficultyDefinition.InventoryLoss.NONE)
		else: GameSession.clear_difficulty_override(&"inventory_loss")
		refresh_all()
	); buttons.add_child(no_loss)
	var pending := Button.new()
	pending.text = "HUD_CLAIM_PENDING_LOOT"
	pending.pressed.connect(func() -> void: GameSession.claim_pending_loot(); refresh_all())
	buttons.add_child(pending)
	settlement_buttons.append(pending)
	for content in ContentRegistry.all_definitions():
		if content is RecipeDefinition:
			var craft_button := Button.new()
			craft_buttons[content.id] = craft_button
			craft_button.pressed.connect(func() -> void:
				var service := _settlement_replication_service()
				if service != null:
					service.request_craft(content.id)
				refresh_all()
			)
			buttons.add_child(craft_button)
			network_settlement_buttons.append(craft_button)
	for content in ContentRegistry.all_definitions():
		if content is FacilityDefinition:
			var upgrade_button := Button.new()
			upgrade_buttons[content.id] = upgrade_button
			upgrade_button.pressed.connect(func() -> void:
				var service := _settlement_replication_service()
				if service != null:
					service.request_upgrade_facility(content.id)
				refresh_all()
			)
			buttons.add_child(upgrade_button)
			network_settlement_buttons.append(upgrade_button)
	settings_button = Button.new()
	settings_button.text = "MENU_SETTINGS"
	settings_button.pressed.connect(_open_settings)
	buttons.add_child(settings_button)
	_refresh_captions()

## Captions built from content names; static captions are translation keys
## that Controls translate on their own.
func _refresh_captions() -> void:
	for index in difficulty.item_count:
		var definition := ContentRegistry.get_definition(difficulty.get_item_metadata(index))
		difficulty.set_item_text(index, ContentText.display_name(definition) if definition != null \
				else String(difficulty.get_item_metadata(index)).capitalize())
	for recipe_id in craft_buttons:
		craft_buttons[recipe_id].text = LocalizationManager.text("HUD_CRAFT", {"item": QuestDisplay.name_for(recipe_id)})
	for facility_id in upgrade_buttons:
		upgrade_buttons[facility_id].text = LocalizationManager.text("HUD_UPGRADE", {"facility": QuestDisplay.name_for(facility_id)})

func _open_settings() -> void:
	var panel := get_tree().get_first_node_in_group(&"settings_panel") as SettingsPanel
	if panel != null:
		panel.open()

func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready() and inventory_label != null:
		_refresh_captions()
		refresh_all()

func _settlement_replication_service() -> SettlementReplicationService:
	return get_tree().get_first_node_in_group(&"settlement_replication_service") as SettlementReplicationService

func _on_transition_finished(_destination: StringName) -> void:
	_binding_generation += 1
	var generation := _binding_generation
	var session_id := GameSession.session_id
	await get_tree().process_frame
	if generation != _binding_generation or session_id != GameSession.session_id or not _has_active_game():
		return
	_bind_player(get_tree().get_first_node_in_group(&"local_player") as PlayerActor)
	refresh_all()

func _bind_player(player: PlayerActor) -> void:
	_binding_generation += 1
	if is_instance_valid(bound_player):
		if bound_player.interaction_prompt_changed.is_connected(_on_interaction_prompt_changed):
			bound_player.interaction_prompt_changed.disconnect(_on_interaction_prompt_changed)
		if bound_player.return_channel_changed.is_connected(_on_return_channel_changed):
			bound_player.return_channel_changed.disconnect(_on_return_channel_changed)
		if bound_player.health.health_changed.is_connected(_on_health_changed):
			bound_player.health.health_changed.disconnect(_on_health_changed)
		if bound_player.survival.survival_changed.is_connected(_on_survival_changed):
			bound_player.survival.survival_changed.disconnect(_on_survival_changed)
	bound_player = player
	if skill_bar != null:
		skill_bar.bind(player)
	prompt_label.text = ""
	return_bar.visible = false
	return_bar.value = 0.0
	if player == null:
		return
	player.interaction_prompt_changed.connect(_on_interaction_prompt_changed)
	player.return_channel_changed.connect(_on_return_channel_changed)
	player.health.health_changed.connect(_on_health_changed)
	player.survival.survival_changed.connect(_on_survival_changed)
	_update_vitals_label()

func _on_interaction_prompt_changed(text: String) -> void:
	prompt_label.text = text

func _on_return_channel_changed(active: bool, progress: float) -> void:
	return_bar.visible = active
	return_bar.value = progress

func _on_session_ended(_reason: String) -> void:
	visible = false
	_bind_player(null)


func _enter_tree() -> void:
	# Re-entering after a detach restores the bindings released by _exit_tree.
	if is_node_ready():
		autoload_signals.connect_all()

func _exit_tree() -> void:
	autoload_signals.disconnect_all()
	_bind_player(null)

func _on_remote_message_received(_message: String) -> void:
	if is_inside_tree() and not is_queued_for_deletion():
		refresh_all()

## Stamina is read from the authoritative runtime mirror, never from the bound
## actor's CombatComponent: on a client that component does not simulate, so its
## values would drift away from the server.
func hud_stamina() -> float:
	return GameSession.get_player_stamina(bound_player.peer_id) if is_instance_valid(bound_player) else 0.0

func hud_max_stamina() -> float:
	return GameSession.get_player_max_stamina(bound_player.peer_id) if is_instance_valid(bound_player) else 0.0

func _update_vitals_label() -> void:
	if vitals_label == null:
		return
	var current := bound_player.health.current_health if is_instance_valid(bound_player) else 0.0
	var maximum := bound_player.health.max_health if is_instance_valid(bound_player) else 0.0
	var hunger := bound_player.survival.hunger if is_instance_valid(bound_player) else 0.0
	var thirst := bound_player.survival.thirst if is_instance_valid(bound_player) else 0.0
	vitals_label.text = LocalizationManager.text("HUD_VITALS", {
		"hp": "%.0f" % current, "max_hp": "%.0f" % maximum,
		"stamina": "%.0f" % hud_stamina(), "max_stamina": "%.0f" % hud_max_stamina(),
		"hunger": "%.0f" % hunger, "thirst": "%.0f" % thirst,
	})

func _on_health_changed(_current: float, _maximum: float) -> void:
	_update_vitals_label()

func _on_survival_changed(_hunger: float, _thirst: float, _hunger_stage: int, _thirst_stage: int) -> void:
	_update_vitals_label()

func _on_player_combat_runtime_changed(peer_id: int, _stamina: float, _max_stamina: float) -> void:
	if is_instance_valid(bound_player) and bound_player.peer_id == peer_id:
		_update_vitals_label()

func refresh_all() -> void:
	visible = _has_active_game()
	if inventory_label == null:
		return
	if not visible:
		_bind_player(null)
		difficulty.get_popup().hide()
		return
	# The authoritative host regenerates stamina continuously without emitting a
	# per-step signal, so the periodic refresh keeps its own bar current.
	_update_vitals_label()
	save_button.disabled = not SaveManager.can_save().success
	load_button.disabled = not SaveManager.can_load().success
	save_button.tooltip_text = LocalizationManager.display_message(SaveManager.can_save().message)
	load_button.tooltip_text = LocalizationManager.display_message(SaveManager.can_load().message)
	var read_only_client := NetworkManager.is_multiplayer_active() and not NetworkManager.is_server()
	var local_in_settlement := GameSession.is_local_player_in_settlement() \
			if NetworkManager.is_multiplayer_active() else GameSession.phase == GameSession.Phase.SETTLEMENT
	var local_in_adventure := GameSession.is_local_player_in_adventure() \
			if NetworkManager.is_multiplayer_active() else GameSession.phase == GameSession.Phase.ADVENTURE
	for button in direct_player_buttons:
		button.disabled = read_only_client
		button.tooltip_text = "HUD_TOOLTIP_NOT_SYNCED" if read_only_client else ""
	difficulty.disabled = read_only_client or local_in_adventure or GameSession.phase == GameSession.Phase.RESPAWNING
	no_loss.disabled = difficulty.disabled
	for button in settlement_buttons:
		button.disabled = read_only_client or not local_in_settlement
		button.tooltip_text = "HUD_TOOLTIP_SETTLEMENT_ONLY" if button.disabled else ""
	for button in network_settlement_buttons:
		button.disabled = not local_in_settlement
		button.tooltip_text = "HUD_TOOLTIP_SETTLEMENT_ONLY" if button.disabled else ""
	difficulty.tooltip_text = "HUD_TOOLTIP_DIFFICULTY_LOCKED" if difficulty.disabled else "HUD_TOOLTIP_DIFFICULTY"
	no_loss.tooltip_text = difficulty.tooltip_text
	for index in difficulty.item_count:
		if difficulty.get_item_metadata(index) == GameSession.difficulty.id:
			difficulty.select(index)
	no_loss.set_pressed_no_signal(GameSession.difficulty.overrides.get(&"inventory_loss", -1) == DifficultyDefinition.InventoryLoss.NONE)
	# NetworkSessionSnapshot applies by replacing the canonical registry. Shared
	# model signals can fire during the brief staging interval before the local
	# player is attached; the final session_reset refreshes the HUD afterward.
	var local_state := GameSession.player
	if local_state == null:
		return
	var storage := _format_inventory(GameSession.settlement.storage)
	var loot := _format_inventory(GameSession.adventure.active_session.unsecured_loot) if GameSession.adventure.active_session != null \
			else LocalizationManager.text("HUD_INVENTORY_NONE")
	inventory_label.text = LocalizationManager.text("HUD_INVENTORY_SUMMARY", {"storage": storage, "unsecured": loot})
	if not GameSession.settlement.pending_loot.is_empty():
		inventory_label.text += "\n" + LocalizationManager.text("HUD_PENDING_LOOT", {"items": _format_stacks(GameSession.settlement.pending_loot)})
	var buffs := ", ".join(local_state.effects.descriptions())
	var difficulty_definition := ContentRegistry.get_definition(GameSession.difficulty.id)
	status_label.text = LocalizationManager.text("HUD_STATUS_LINE", {
		"message": LocalizationManager.display_message(GameSession.last_message),
		"difficulty": ContentText.display_name(difficulty_definition) if difficulty_definition != null else String(GameSession.difficulty.id),
		"level": GameSession.settlement.facility_levels.get(&"workbench", 0),
		"buffs": buffs if not buffs.is_empty() else LocalizationManager.text("HUD_INVENTORY_NONE"),
	})

func _format_inventory(inventory: InventoryModel) -> String:
	if inventory == null or inventory.stacks().is_empty():
		return LocalizationManager.text("HUD_INVENTORY_NONE")
	return _format_stacks(inventory.stacks())

func _format_stacks(stacks: Array[ItemStack]) -> String:
	var parts: Array[String] = []
	for stack in stacks:
		var definition := ContentRegistry.get_item(stack.item_id)
		parts.append(LocalizationManager.text("HUD_ITEM_STACK", {
			"item": ContentText.display_name(definition) if definition != null else String(stack.item_id),
			"quantity": stack.quantity,
		}))
	return ", ".join(parts)

func _on_persistence_result(_success: bool, message: String) -> void:
	GameSession.last_message = message
	refresh_all()

func _unhandled_input(event: InputEvent) -> void:
	if not _has_active_game():
		return
	if event.is_action_pressed(&"pause") and not GameSession.session_id.is_empty():
		if NetworkManager.is_multiplayer_active():
			GameSession.last_message = "HUD_PAUSE_UNAVAILABLE"
			refresh_all()
			return
		get_tree().paused = not get_tree().paused
		GameSession.last_message = "HUD_PAUSED" if get_tree().paused else "HUD_RESUMED"
		refresh_all()

func _process(delta: float) -> void:
	_refresh_remaining -= delta
	if visible and _refresh_remaining <= 0.0:
		_refresh_remaining = 0.2
		refresh_all()
