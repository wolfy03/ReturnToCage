extends CanvasLayer

var panel: PanelContainer
var ignore_materials: CheckButton
var perk_points: Label
var perk_minus: Button
var perk_plus: Button
var upgrade_workbench: Button
var map_warp: CheckButton

# Autoload signal connections owned by this panel; released in _exit_tree.
var autoload_signals := SignalBindings.new()

func _ready() -> void:
	if not OS.is_debug_build():
		queue_free()
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	autoload_signals.add(NetworkManager.client_connecting, _close_for_client)
	autoload_signals.add(NetworkManager.connected_to_server, _close_for_client)
	autoload_signals.add(GameSession.perk_state_changed, _refresh_points.unbind(2))
	autoload_signals.add(GameSession.session_reset, _refresh_points)
	autoload_signals.connect_all()

func _build_ui() -> void:
	panel = PanelContainer.new()
	panel.visible = false
	panel.position = Vector2(18, 100)
	panel.custom_minimum_size = Vector2(300, 0)
	add_child(panel)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size.y = 570
	panel.add_child(scroll)
	var buttons := VBoxContainer.new()
	buttons.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(buttons)
	ignore_materials = CheckButton.new()
	ignore_materials.text = "UI_DEBUG_IGNORE_MATERIALS"
	ignore_materials.button_pressed = GameSession.debug_ignore_materials
	ignore_materials.toggled.connect(func(enabled: bool) -> void: GameSession.debug_ignore_materials = enabled)
	buttons.add_child(ignore_materials)
	var row := HBoxContainer.new()
	buttons.add_child(row)
	perk_points = Label.new()
	perk_points.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(perk_points)
	perk_minus = _add_button(row, "-1", GameSession.debug_adjust_perk_points.bind(-1))
	perk_plus = _add_button(row, "+1", GameSession.debug_adjust_perk_points.bind(1))
	perk_minus.custom_minimum_size.x = 48
	perk_plus.custom_minimum_size.x = 48
	var note := Label.new()
	note.text = "UI_DEBUG_PERK_TEMP"
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_font_size_override("font_size", 13)
	buttons.add_child(note)
	panel.visibility_changed.connect(_refresh_points)
	map_warp = CheckButton.new()
	map_warp.toggled.connect(func(enabled: bool) -> void: GameSession.debug_map_warp = enabled)
	map_warp.text = "UI_DEBUG_MAP_WARP"
	buttons.add_child(map_warp)
	_update_warp()
	_add_button(buttons, "Toggle invincible", func() -> void:
		var p := NetworkManager.authoritative_actor(NetworkManager.local_peer_id())
		if p != null: p.health.god_mode = not p.health.god_mode
	)
	_add_button(buttons, "Toggle survival drain", func() -> void:
		var p := NetworkManager.authoritative_actor(NetworkManager.local_peer_id())
		if p != null: p.survival.drain_paused = not p.survival.drain_paused
	)
	_add_button(buttons, "Set hunger/thirst 10", func() -> void:
		var p := NetworkManager.authoritative_actor(NetworkManager.local_peer_id())
		if p != null: p.survival.set_values(10, 10)
	)
	_add_button(buttons, "Give carried supplies", func() -> void:
		GameSession.player.inventory.add_item(&"berry", 3); GameSession.player.inventory.add_item(&"water_drop", 2)
	)
	_add_button(buttons, "Give storage scrap", func() -> void: GameSession.settlement.storage.add_item(&"rusty_scrap", 10))
	_add_button(buttons, "Spawn sewer beetle", func() -> void:
		if GameSession.adventure.active_session != null:
			var scene := load("res://gameplay/actors/enemies/sewer_beetle.tscn") as PackedScene
			var enemy := scene.instantiate() as EnemyAgent; enemy.position = Vector2(850, 500)
			get_tree().current_scene.get_node("WorldLayer").get_child(0).add_child(enemy)
	)
	_add_button(buttons, "Kill player", func() -> void:
		var p := NetworkManager.authoritative_actor(NetworkManager.local_peer_id())
		if p != null: p.health.receive_damage(DamageContext.new(9999, &"debug", self, &"debug"))
	)
	upgrade_workbench = _add_button(buttons, "UI_DEBUG_WORKBENCH", func() -> void: GameSession.upgrade_facility(&"workbench"))
	_add_button(buttons, "Loss policy: none", func() -> void: GameSession.set_difficulty_override(&"inventory_loss", DifficultyDefinition.InventoryLoss.NONE))
	_add_button(buttons, "Loss policy: half", func() -> void: GameSession.set_difficulty_override(&"inventory_loss", DifficultyDefinition.InventoryLoss.HALF))
	_add_button(buttons, "Loss policy: all", func() -> void: GameSession.set_difficulty_override(&"inventory_loss", DifficultyDefinition.InventoryLoss.ALL))
	_add_button(buttons, "Discover escape", func() -> void: GameSession.discover_escape(&"sewer_ladder"))
	_add_button(buttons, "Save", func() -> void: SaveManager.save_game())
	_add_button(buttons, "Load", func() -> void: if SaveManager.load_game(): SceneRouter.go_to_settlement())
	_add_button(buttons, "Validate content", func() -> void:
		var errors := ContentRegistry.validate_all(); GameSession.last_message = "Content valid" if errors.is_empty() else "; ".join(errors); get_tree().call_group(&"hud", "refresh_all")
	)
	_add_button(buttons, "Print session", func() -> void: print(JSON.stringify(GameSession.export_persistent_state(), "  ")))

func _refresh_points() -> void:
	if not panel.visible:
		return
	var id := GameSession.get_local_player_id()
	var personal := GameSession.progression.get_personal_progression(id)
	var available: int = GameSession.perks().points(personal).available if personal != null else 0
	perk_points.text = LocalizationManager.text("UI_DEBUG_PERK_POINTS", {"points": available})
	perk_plus.disabled = personal == null or GameSession.event_attachment_id(id) == 0
	perk_minus.disabled = perk_plus.disabled or available <= 0

func _add_button(parent: Container, text: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.pressed.connect(func() -> void:
		if GameSession.can_use_debug():
			callback.call()
	)
	parent.add_child(button)
	return button

func _update_warp() -> void:
	map_warp.disabled = not GameSession.can_use_debug()
	if map_warp.disabled:
		map_warp.button_pressed = false
	map_warp.tooltip_text = "UI_DEBUG_MAP_HOST" if map_warp.disabled else ""

func _unhandled_input(event: InputEvent) -> void:
	if not GameSession.can_use_debug():
		panel.visible = false
		return
	if event.is_action_pressed(&"debug_panel"):
		_update_warp()
		panel.visible = not panel.visible

func _enter_tree() -> void:
	# Re-entering after a detach restores the bindings released by _exit_tree.
	if is_node_ready():
		autoload_signals.connect_all()

func _exit_tree() -> void:
	GameSession.debug_map_warp = false
	autoload_signals.disconnect_all()

func _close_for_client() -> void:
	panel.visible = false
	ignore_materials.button_pressed = false
	_update_warp()
