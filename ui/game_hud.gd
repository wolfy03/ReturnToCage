extends CanvasLayer

var _hud_root: Control
var clock := preload("res://ui/hud/world_clock.gd").new()
var _hud_row := HBoxContainer.new()
var top := VBoxContainer.new()
var status_menu: StatusMenu
var status_button: Button
var health_gauge: VitalGauge
var mana_gauge: VitalGauge
var stamina_gauge: VitalGauge
var hunger_label: Label
var thirst_label: Label
var skill_entries: Dictionary[int, PanelContainer] = {}
var skill_titles: Dictionary[int, Label] = {}
var skill_info: Dictionary[int, Label] = {}
var message_label: Label
var _message_time := 0.0
var vitals_label: Label
var prompt_label: Label
var storage_panel := preload("res://ui/hud/storage_panel.gd").new()
var pending_label: Label
var inventory_label: Label
var status_label: Label
var stat_values: Dictionary[StringName, Label] = {}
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
var _potion_outputs: Dictionary[StringName, ItemDefinition] = {}
var upgrade_buttons: Dictionary[StringName, Button] = {}
var settings := SettingsTabs.new()
var bound_player: PlayerActor
var _refresh_remaining: float = 0.0
var _binding_generation: int = 0
var inventory_presenter: InventoryPresenter
## The local player's eight hotkeys.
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
	status_menu.bind_items(inventory_presenter)
	skill_bar.inventory_window = inventory_presenter.inventory_window
	skill_bar.inventory_window.visibility_changed.connect(_update_hotbar_editing)
	status_menu.pages[StatusMenu.Page.SKILLS].visibility_changed.connect(_update_hotbar_editing)
	autoload_signals.add(SceneRouter.transition_finished, _on_transition_finished)
	autoload_signals.add(GameSession.inventory_changed, refresh_all)
	autoload_signals.add(GameSession.session_reset, _on_reset)
	autoload_signals.add(NetworkManager.multiplayer_session_ended, _on_session_ended)
	autoload_signals.add(GameSession.storage_changed, refresh_all)
	autoload_signals.add(GameSession.crafting_rules_changed, _on_crafting_rules_changed)
	autoload_signals.add(GameSession.settlement_state_changed, refresh_all.unbind(1))
	autoload_signals.add(GameSession.facility_changed, refresh_all.unbind(2))
	autoload_signals.add(GameSession.phase_changed, refresh_all)
	autoload_signals.add(GameSession.player_world_changed, _on_world_changed)
	autoload_signals.add(GameSession.player_life_changed, _on_life_changed)
	autoload_signals.add(GameSession.difficulty_changed, refresh_all.unbind(1))
	autoload_signals.add(GameSession.adventure_finished, refresh_all.unbind(2))
	autoload_signals.add(GameSession.player_combat_runtime_changed, _on_player_combat_runtime_changed)
	autoload_signals.add(GameSession.notifications.remote_message_received, _on_remote_message_received)
	autoload_signals.add(SaveManager.save_finished, _on_persistence_result)
	autoload_signals.add(SaveManager.load_finished, _on_persistence_result)
	autoload_signals.connect_all()
	refresh_all()

func _update_hotbar_editing() -> void:
	# Expose the drop targets above the menu dimmer (18) and below the bag (20).
	var editing := status_menu.pages[StatusMenu.Page.SKILLS].is_visible_in_tree() \
		or skill_bar.inventory_window.is_visible_in_tree()
	layer = 19 if editing else 1
	top.visible = not editing
	skill_bar.set_editing(editing)
	if editing:
		status_menu.notice.hide()
		_refresh_skill_titles()

func apply_ui_scale() -> void:
	_fit_hud()
	status_menu.apply_ui_scale()
	inventory_presenter.apply_ui_scale()

func _fit_hud() -> void:
	if not is_inside_tree():
		return
	# Stack amounts below their captions before reducing the requested zoom.
	var compact := _hud_root.get_viewport_rect().size.x * 100.0 / LocalSettings.ui_scale < 1200.0
	var spacing := 7 if compact else 14
	if _hud_row.get_theme_constant("separation") != spacing:
		_hud_row.add_theme_constant_override("separation", spacing)
	for gauge in [health_gauge, mana_gauge, stamina_gauge]:
		gauge.set_compact(compact)
	UiScale.fit(_hud_root, detail_panel.get_combined_minimum_size() + Vector2(2, 0))

func _build_ui() -> void:
	_hud_root = UiScale.wrap(self)
	_hud_root.add_child(clock)
	clock.network = get_node_or_null("%MultiplayerPanel")
	_hud_root.add_child(top)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	top.grow_horizontal = Control.GROW_DIRECTION_BOTH
	top.custom_minimum_size.x = 550
	top.offset_top = 34
	message_label = _label(top, "", 16)
	message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	message_label.max_lines_visible = 2
	return_bar = ProgressBar.new()
	return_bar.hide()
	return_bar.max_value = 1.0
	return_bar.custom_minimum_size = Vector2(300, 18)
	return_bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	top.add_child(return_bar)
	prompt_label = _label(top, "", 21)
	prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	for label in [message_label, prompt_label]:
		label.add_theme_constant_override("outline_size", 5)
		label.add_theme_color_override("font_outline_color", Color("0a1114e6"))

	detail_panel = PanelContainer.new()
	_hud_root.add_child(detail_panel)
	detail_panel.minimum_size_changed.connect(_fit_hud, CONNECT_DEFERRED)
	detail_panel.theme = ItemUIStyle.make_theme()
	detail_panel.theme.default_font_size = 15
	detail_panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	detail_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var frame := ItemUIStyle.box(Color("1a2928fa"), Color("c7a76b"), 0)
	frame.border_width_top = 2
	frame.content_margin_top = 10
	frame.content_margin_bottom = 8
	frame.content_margin_left = 16
	frame.content_margin_right = 16
	frame.shadow_size = 8
	frame.shadow_color = Color("080b0d80")
	detail_panel.add_theme_stylebox_override("panel", frame)
	var row := _hud_row
	row.add_theme_constant_override("separation", 14)
	detail_panel.add_child(row)
	status_button = Button.new()
	status_button.text = "TAB"
	status_button.tooltip_text = "HUD_STATUS"
	status_button.icon = preload("res://ui/hud/book.svg")
	status_button.expand_icon = true
	status_button.custom_minimum_size = Vector2(96, 52)
	status_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	status_button.focus_mode = Control.FOCUS_NONE
	row.add_child(status_button)
	health_gauge = VitalGauge.new("HUD_HEALTH", VitalGauge.HEALTH, Color("e85061"))
	mana_gauge = VitalGauge.new("HUD_MANA", VitalGauge.MANA, Color("419bed"))
	stamina_gauge = VitalGauge.new("HUD_STAMINA", VitalGauge.STAMINA, Color("efb43e"))
	for gauge in [health_gauge, mana_gauge, stamina_gauge]:
		row.add_child(gauge)
	var survival := VBoxContainer.new()
	survival.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(survival)
	hunger_label = _label(survival, "", 14)
	thirst_label = _label(survival, "", 14)
	# Let the second row rise above the HUD without making the gauges taller.
	var dock := Control.new()
	dock.custom_minimum_size = Vector2(SkillSlotBar.BAR_SIZE.x, 62)
	row.add_child(dock)
	skill_bar = SkillSlotBar.new()
	dock.add_child(skill_bar)
	skill_bar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	skill_bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	skill_bar.offset_top = -SkillSlotBar.BAR_SIZE.y
	skill_bar.layout_changed.connect(_refresh_skill_titles)
	status_menu = StatusMenu.new()
	add_child(status_menu)
	status_button.pressed.connect(status_menu.open)
	_build_pages()

func _label(parent: Control, caption: String, font_size: int = 16) -> Label:
	var label := Label.new()
	label.text = caption
	label.add_theme_font_size_override("font_size", font_size)
	parent.add_child(label)
	return label

func _button(parent: Control, caption: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size.y = 40
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(action)
	parent.add_child(button)
	return button

func _build_pages() -> void:
	var summary := status_menu.pages[StatusMenu.Page.STATUS]
	var stats := HBoxContainer.new()
	stats.add_theme_constant_override("separation", 12)
	summary.add_child(stats)
	for id: StringName in [&"attack_power", &"defense", &"move_speed"]:
		var tile := PanelContainer.new()
		tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tile.add_theme_stylebox_override("panel", ItemUIStyle.box(Color("11201e"), Color("546357")))
		stats.add_child(tile)
		var values := VBoxContainer.new()
		tile.add_child(values)
		var caption := _label(values, ItemUIStyle.STAT_LABELS[id], 15)
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		caption.add_theme_color_override("font_color", ItemUIStyle.MUTED)
		stat_values[id] = _label(values, "", 23)
		stat_values[id].horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vitals_label = _label(summary, "")
	vitals_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_label = _label(summary, "")
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_label.max_lines_visible = 4
	status_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	status_label.add_theme_color_override("font_color", ItemUIStyle.MUTED)
	var supplies := HBoxContainer.new()
	supplies.add_theme_constant_override("separation", 10)
	summary.add_child(supplies)
	direct_player_buttons.append(_button(supplies, "HUD_EAT_BERRY", _consume.bind(&"berry")))
	direct_player_buttons.append(_button(supplies, "HUD_DRINK_WATER", _consume.bind(&"water_drop")))

	var skills := status_menu.pages[StatusMenu.Page.SKILLS]
	skills.add_theme_constant_override("separation", 10)
	var hint := _label(skills, "HUD_SKILL_DRAG", 15)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_color_override("font_color", ItemUIStyle.MUTED)
	for slot: int in SkillDefinition.SLOTS:
		var definition := ContentRegistry.get_skill_by_slot(slot)
		if definition == null:
			continue
		var card := PanelContainer.new()
		skill_entries[slot] = card
		var normal := ItemUIStyle.box(Color("11201e"), Color("546357"))
		var hover := ItemUIStyle.box(Color("263e35"), ItemUIStyle.ACCENT)
		card.add_theme_stylebox_override("panel", normal)
		card.mouse_default_cursor_shape = Control.CURSOR_DRAG
		card.mouse_entered.connect(card.add_theme_stylebox_override.bind("panel", hover))
		card.mouse_exited.connect(card.add_theme_stylebox_override.bind("panel", normal))
		card.set_drag_forwarding(skill_bar.drag_entry.bind(card, definition), Callable(), Callable())
		skills.add_child(card)
		var entry := HBoxContainer.new()
		entry.add_theme_constant_override("separation", 16)
		card.add_child(entry)
		var icon := TextureRect.new()
		icon.texture = SkillSlotBar.ICONS.get(definition.id)
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		entry.add_child(icon)
		var lines := VBoxContainer.new()
		lines.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		entry.add_child(lines)
		skill_titles[slot] = _label(lines, "", 18)
		skill_titles[slot].add_theme_color_override("font_color", ItemUIStyle.ACCENT)
		skill_info[slot] = _label(lines, "")
		skill_info[slot].autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		for child: Control in card.find_children("*", "Control", true, false):
			child.mouse_filter = Control.MOUSE_FILTER_IGNORE

	inventory_label = _label(summary, "")
	inventory_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var storage := status_menu.pages[StatusMenu.Page.STORAGE]
	_label(storage, "HUD_STORAGE_HELP", 16)
	storage.add_child(storage_panel)
	pending_label = _label(storage, "")
	pending_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	settlement_buttons.append(_button(storage, "HUD_CLAIM_PENDING_LOOT", _claim_pending))

	var crafting := status_menu.pages[StatusMenu.Page.WORKBENCH]
	crafting.visibility_changed.connect(func() -> void:
		if crafting.is_visible_in_tree():
			_refresh_potion_recipes()
	)
	var potions := HBoxContainer.new()
	potions.add_theme_constant_override("separation", 10)
	for content in ContentRegistry.all_definitions():
		if content is FacilityDefinition:
			var upgrade := _button(crafting, "", _upgrade.bind(content.id))
			upgrade_buttons[content.id] = upgrade
			network_settlement_buttons.append(upgrade)
		if content is RecipeDefinition:
			var output := ContentRegistry.get_item(content.output_item_ids[0]) if content.output_item_ids.size() == 1 else null
			var is_potion := output != null and output.recovery != ItemDefinition.Recovery.NONE
			var craft := _button(potions if is_potion else crafting, "", _craft.bind(content.id))
			if is_potion:
				_potion_outputs[content.id] = output
				craft.icon = output.icon
				craft.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
				craft.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
				craft.add_theme_font_size_override("font_size", 15)
				craft.custom_minimum_size.y = 134
			craft_buttons[content.id] = craft
			network_settlement_buttons.append(craft)

	if not _potion_outputs.is_empty():
		var heading := _label(crafting, "HUD_POTION_CRAFT", 16)
		heading.add_theme_color_override("font_color", ItemUIStyle.ACCENT)
		crafting.add_child(potions)
	else:
		potions.free()

	status_menu.pages[StatusMenu.Page.SYSTEM].add_child(settings)
	var system := settings.session_rules
	var files := HBoxContainer.new()
	files.add_theme_constant_override("separation", 10)
	system.add_child(files)
	save_button = _button(files, "UI_SAVE", func() -> void: SaveManager.save_game())
	load_button = _button(files, "UI_LOAD", _load_game)
	var rules := HBoxContainer.new()
	system.add_child(rules)
	_label(rules, "HUD_RULES").size_flags_horizontal = Control.SIZE_EXPAND_FILL
	difficulty = OptionButton.new()
	for difficulty_id: StringName in [&"story", &"normal", &"survival"]:
		difficulty.add_item(String(difficulty_id))
		difficulty.set_item_metadata(difficulty.item_count - 1, difficulty_id)
	difficulty.selected = 1
	difficulty.item_selected.connect(func(index: int) -> void:
		GameSession.set_difficulty(difficulty.get_item_metadata(index))
		refresh_all()
	)
	difficulty.custom_minimum_size = Vector2(274, 38)
	rules.add_child(difficulty)
	no_loss = CheckButton.new()
	no_loss.text = "HUD_NO_LOSS_OVERRIDE"
	no_loss.toggled.connect(func(enabled: bool) -> void:
		if enabled:
			GameSession.set_difficulty_override(&"inventory_loss", DifficultyDefinition.InventoryLoss.NONE)
		else:
			GameSession.clear_difficulty_override(&"inventory_loss")
		refresh_all()
	)
	system.add_child(no_loss)
	system.add_child(HSeparator.new())
	_refresh_captions()

func _consume(item: StringName) -> void:
	if is_instance_valid(bound_player):
		bound_player.consume_item(item)
		refresh_all()

func _claim_pending() -> void:
	GameSession.claim_pending_loot()
	refresh_all()

func _load_game() -> void:
	if SaveManager.load_game():
		status_menu.close()
		SceneRouter.go_to_settlement()

func _on_crafting_rules_changed() -> void:
	_refresh_captions()
	refresh_all()

func _craft(id: StringName) -> void:
	var service := _settlement_replication_service()
	if service != null:
		service.request_craft(id)
	refresh_all()

func _upgrade(id: StringName) -> void:
	var service := _settlement_replication_service()
	if service != null:
		service.request_upgrade_facility(id)
	refresh_all()

## Captions built from content names; static captions are translation keys
## that Controls translate on their own.
func _refresh_captions() -> void:
	for index in difficulty.item_count:
		var definition := ContentRegistry.get_definition(difficulty.get_item_metadata(index))
		difficulty.set_item_text(index, ContentText.display_name(definition) if definition != null \
				else String(difficulty.get_item_metadata(index)).capitalize())
	for slot in skill_entries:
		var skill := ContentRegistry.get_skill_by_slot(slot)
		if skill != null:
			skill_info[slot].text = ContentText.description(skill) + "  ·  " + LocalizationManager.text(
				"HUD_SKILL_DETAILS", {"seconds": String.num(skill.cooldown_seconds, 1).trim_suffix(".0")})
	for recipe_id in craft_buttons:
		if _potion_outputs.has(recipe_id):
			continue
		var recipe := ContentRegistry.get_definition(recipe_id) as RecipeDefinition
		if recipe == null:
			continue
		var outputs := PackedStringArray()
		for i in recipe.output_item_ids.size():
			var amount := recipe.output_amounts[i]
			outputs.append(QuestDisplay.name_for(recipe.output_item_ids[i]) + (" ×%d" % amount if amount > 1 else ""))
		var materials := PackedStringArray()
		for i in recipe.input_item_ids.size():
			materials.append("%s ×%d" % [QuestDisplay.name_for(recipe.input_item_ids[i]), recipe.input_amounts[i]])
		var cost := tr("UI_DEBUG_IGNORE_MATERIALS") if GameSession.debug_ignore_materials else LocalizationManager.text("HUD_MATERIALS", {"items": ", ".join(materials)})
		craft_buttons[recipe_id].text = LocalizationManager.text("HUD_CRAFT", {"item": ", ".join(outputs)}) \
				+ "\n" + cost \
				+ "  ·  " + LocalizationManager.text("HUD_BENCH_LEVEL", {
					"bench": QuestDisplay.name_for(recipe.required_facility_id), "level": recipe.required_facility_level})
	for facility_id in upgrade_buttons:
		if facility_id == &"workbench" and not GameSession.debug_ignore_materials:
			upgrade_buttons[facility_id].text = "PROMPT_UPGRADE_WORKBENCH"
			continue
		upgrade_buttons[facility_id].text = LocalizationManager.text("HUD_UPGRADE", {"facility": QuestDisplay.name_for(facility_id)})

func refresh_bindings() -> void:
	status_menu.refresh_shortcuts()
	skill_bar.refresh_keys()
	if is_instance_valid(bound_player):
		bound_player.refresh_interaction_prompt()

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

func _on_reset() -> void:
	status_menu.close()
	refresh_all()

func _on_world_changed(player_id: StringName, _world: PlayerWorldState) -> void:
	if player_id == GameSession.get_local_player_id():
		status_menu.close()
	refresh_all()

func _on_life_changed(peer_id: int, _life_id: int, phase: int) -> void:
	if peer_id == GameSession.get_local_peer_id() and phase != PlayerRuntimeState.LifePhase.ALIVE:
		status_menu.close()

func _on_session_ended(_reason: String) -> void:
	status_menu.close()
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
	var state := bound_player.player_state() if is_instance_valid(bound_player) else null
	health_gauge.display(current, maximum)
	mana_gauge.display(state.mana if state != null else 0.0, state.max_mana if state != null else 0.0)
	stamina_gauge.display(hud_stamina(), hud_max_stamina())
	hunger_label.text = "%s  %.0f" % [LocalizationManager.text("HUD_HUNGER"), hunger]
	thirst_label.text = "%s  %.0f" % [LocalizationManager.text("HUD_THIRST"), thirst]
	vitals_label.text = LocalizationManager.text("HUD_VITALS", {
		"hp": "%.0f" % current, "max_hp": "%.0f" % maximum,
		"mana": "%.0f" % mana_gauge.bar.value, "max_mana": "%.0f" % mana_gauge.bar.max_value,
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
		status_menu.close()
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
		button.visible = not GameSession.settlement.pending_loot.is_empty()
		button.disabled = read_only_client or not local_in_settlement
		button.tooltip_text = "HUD_TOOLTIP_SETTLEMENT_ONLY" if button.disabled else ""
	for button in network_settlement_buttons:
		button.disabled = not local_in_settlement
		button.tooltip_text = "HUD_TOOLTIP_SETTLEMENT_ONLY" if button.disabled else ""
	for id in upgrade_buttons:
		var facility := ContentRegistry.get_definition(id) as FacilityDefinition
		upgrade_buttons[id].visible = GameSession.settlement.facility_levels.get(id, 0) < facility.max_level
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
	for id in stat_values:
		stat_values[id].text = String.num(local_state.stats.value(id))
	if skill_bar.editing:
		_refresh_skill_titles()
	if status_menu.pages[StatusMenu.Page.WORKBENCH].is_visible_in_tree():
		_refresh_potion_recipes()
	storage_panel.refresh()
	pending_label.visible = not GameSession.settlement.pending_loot.is_empty()
	if pending_label.visible:
		pending_label.text = LocalizationManager.text("HUD_PENDING_LOOT", {"items": _format_stacks(GameSession.settlement.pending_loot)})
	inventory_label.visible = local_in_adventure and GameSession.adventure.active_session != null
	if inventory_label.visible:
		inventory_label.text = LocalizationManager.text("HUD_UNSECURED", {"unsecured": _format_inventory(GameSession.adventure.active_session.unsecured_loot)})
	var buffs := ", ".join(local_state.effects.descriptions())
	var difficulty_definition := ContentRegistry.get_definition(GameSession.difficulty.id)
	var message := _display_notice(GameSession.last_message)
	if message_label.text != message:
		message_label.text = message
		_message_time = 4.0
	status_menu.notice.text = message
	# Keep the chest slots still while status feedback appears or clears during a drag.
	status_menu.notice.visible = status_menu.current == StatusMenu.Page.STORAGE \
		or (not skill_bar.editing and not message.is_empty() and GameSession.last_message != "New journey started")
	status_label.text = LocalizationManager.text("HUD_STATUS_LINE", {
		"difficulty": ContentText.display_name(difficulty_definition) if difficulty_definition != null else String(GameSession.difficulty.id),
		"level": GameSession.settlement.facility_levels.get(&"workbench", 0),
		"buffs": buffs if not buffs.is_empty() else LocalizationManager.text("HUD_INVENTORY_NONE"),
	})
	status_label.tooltip_text = status_label.text

func _refresh_potion_recipes() -> void:
	var storage := GameSession.settlement.storage
	for recipe_id in _potion_outputs:
		var recipe := ContentRegistry.get_definition(recipe_id) as RecipeDefinition
		if recipe == null:
			continue
		var potion := _potion_outputs[recipe_id]
		var button := craft_buttons[recipe_id]
		var lines := PackedStringArray([LocalizationManager.text("HUD_POTION_RECIPE", {
			"name": ContentText.display_name(potion), "amount": String.num(potion.recovery_amount, 0),
		})])
		if GameSession.debug_ignore_materials:
			lines.append(tr("UI_DEBUG_IGNORE_MATERIALS"))
		else:
			for index in recipe.input_item_ids.size():
				var material := recipe.input_item_ids[index]
				lines.append("%s  %d/%d" % [ContentText.name_of(material), storage.count(material), recipe.input_amounts[index]])
		if lines.size() == 2:
			lines.append("")
		button.text = "\n".join(lines)
		if not button.disabled:
			button.tooltip_text = ContentText.description(potion)

func _refresh_skill_titles() -> void:
	for slot in skill_entries:
		skill_titles[slot].text = skill_bar.catalog_text(ContentRegistry.get_skill_by_slot(slot))

func _display_notice(message: String) -> String:
	if message.begins_with("Crafted "):
		var recipe := ContentRegistry.get_definition(message.trim_prefix("Crafted ")) as RecipeDefinition
		if recipe != null:
			var outputs := PackedStringArray()
			for id in recipe.output_item_ids:
				outputs.append(ContentText.name_of(id))
			return LocalizationManager.text("HUD_CRAFTED_ITEM", {"item": ", ".join(outputs)})
	if message.begins_with("Used "):
		var item := ContentRegistry.get_item(message.trim_prefix("Used "))
		if item != null:
			return LocalizationManager.text("HUD_HOTBAR_USED", {"name": ContentText.display_name(item)})
	match message:
		"Deposited item": return LocalizationManager.text("HUD_DEPOSITED")
		"Withdrew item": return LocalizationManager.text("HUD_WITHDRAWN")
		"inventory full": return LocalizationManager.text("HUD_TRANSFER_FULL")
		"Transfer instance is unavailable", "Transfer item is unavailable": return LocalizationManager.text("HUD_TRANSFER_MISSING")
		"Move closer to the workbench": return LocalizationManager.text("HUD_WORKBENCH_RANGE")
		"Not enough resources": return LocalizationManager.text("HUD_CRAFT_MISSING")
		"Required crafting facility level missing": return LocalizationManager.text("HUD_CRAFT_FACILITY")
		"New journey started":
			if GameSession.camp_available(&"camp_archive") or not GameSession.is_peer_in_settlement(GameSession.get_local_peer_id()):
				return ""
			return LocalizationManager.text("HUD_JOURNEY_STARTED")
		"Game saved": return LocalizationManager.text("HUD_SAVED")
		"Game loaded": return LocalizationManager.text("HUD_LOADED")
		"Pending loot claimed": return LocalizationManager.text("HUD_LOOT_CLAIMED")
	return LocalizationManager.display_message(message)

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
	if status_menu.current in StatusMenu.STATIONS:
		var station: InteractionTarget
		if is_instance_valid(bound_player) and bound_player.is_inside_tree():
			station = bound_player.get_parent().get_node_or_null(NodePath(StatusMenu.STATIONS[status_menu.current])) as InteractionTarget
		if station == null or not station.enabled or not station.is_in_range(bound_player):
			status_menu.close()
	_message_time = maxf(0.0, _message_time - delta)
	clock.visible = not status_menu.visible and top.visible
	prompt_label.visible = LocalSettings.show_prompts and not status_menu.visible
	message_label.visible = not status_menu.visible and (_message_time > 0.0 or get_tree().paused)
	_refresh_remaining -= delta
	if visible and _refresh_remaining <= 0.0:
		_refresh_remaining = 0.2
		refresh_all()
