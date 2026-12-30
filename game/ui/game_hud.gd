class_name GameHud
extends CanvasLayer
## Screen of the game. Reads GameState and forwards clicks as wishes.

signal menu_requested

var world: GameWorld
var builder: BuildController
var root: Control
var _stamina: ProgressBar
var _stamina_fill: StyleBoxFlat
var _bag: HBoxContainer
var _acorns: Label
var _quests: VBoxContainer
var _prompt: PanelContainer
var _prompt_text: Label
var _build: PanelContainer
var _build_row: HBoxContainer
var _build_info: Label
var _build_keys: Label
var _toasts: VBoxContainer
var _cross: Label
var _hint: Label
var _craft: PanelContainer
var _craft_list: VBoxContainer
var _talk: PanelContainer
var _talk_name: Label
var _talk_text: Label
var _talk_npc: StringName = &""
var _hint_left := 30.0
var marks := WorldLabels.new()
var _health: ProgressBar
var _weapons: HBoxContainer
var _shown_weapons := []
var _red: ColorRect
var _sounds: Dictionary[String, AudioStreamPlayer] = {}

func setup(p_world: GameWorld, p_builder: BuildController) -> void:
	world = p_world
	builder = p_builder

func _label(parent: Control, size: int = 17, color: Color = GameTheme.INK) -> Label:
	var label := Label.new()
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	parent.add_child(label)
	return label

func _outlined(label: Label) -> Label:
	label.add_theme_color_override("font_outline_color", Color(0.12, 0.08, 0.04, 0.85))
	label.add_theme_constant_override("outline_size", 6)
	return label

func _panel(anchor: Control.LayoutPreset, grow_h: Control.GrowDirection, grow_v: Control.GrowDirection, offset: Vector2) -> PanelContainer:
	var panel := PanelContainer.new()
	root.add_child(panel)
	_pin(panel, anchor, grow_h, grow_v, offset)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return panel

func _pin(control: Control, anchor: Control.LayoutPreset, grow_h: Control.GrowDirection, grow_v: Control.GrowDirection, offset: Vector2) -> void:
	control.set_anchors_preset(anchor)
	control.grow_horizontal = grow_h
	control.grow_vertical = grow_v
	control.offset_left = offset.x
	control.offset_right = offset.x
	control.offset_top = offset.y
	control.offset_bottom = offset.y

func _ready() -> void:
	const BOTH := Control.GROW_DIRECTION_BOTH
	const UP := Control.GROW_DIRECTION_BEGIN
	const DOWN := Control.GROW_DIRECTION_END
	root = Control.new()
	root.theme = GameTheme.make_theme()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	marks.world = world
	root.add_child(marks)
	marks.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_red = ColorRect.new()
	_red.color = Color(0.75, 0.1, 0.05, 0.0)
	_red.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_red)
	_red.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_cross = _outlined(_label(root, 26, GameTheme.PAPER))
	_cross.text = "+"
	_pin(_cross, Control.PRESET_CENTER, BOTH, BOTH, Vector2.ZERO)
	var quest_panel := _panel(Control.PRESET_TOP_LEFT, DOWN, DOWN, Vector2(18, 18))
	_quests = VBoxContainer.new()
	_quests.custom_minimum_size.x = 270
	_quests.add_theme_constant_override("separation", 3)
	quest_panel.visible = not world.layout.quest_defs.is_empty()
	quest_panel.add_child(_quests)
	var bag_panel := _panel(Control.PRESET_TOP_RIGHT, UP, DOWN, Vector2(-18, 18))
	_bag = HBoxContainer.new()
	_bag.add_theme_constant_override("separation", 14)
	bag_panel.add_child(_bag)
	_stamina = _bar(Vector2(260, 12), GameTheme.HONEY, Vector2(0, -34))
	_stamina_fill = _stamina.get_theme_stylebox("fill")
	_health = _bar(Vector2(300, 18), Color("d9523c"), Vector2(0, -52))
	_health.max_value = GameRules.HEALTH
	_weapons = HBoxContainer.new()
	_weapons.add_theme_constant_override("separation", 6)
	_weapons.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_weapons)
	_pin(_weapons, Control.PRESET_BOTTOM_RIGHT, UP, UP, Vector2(-18, -16))
	_prompt = _panel(Control.PRESET_CENTER_BOTTOM, BOTH, UP, Vector2(0, -190))
	_prompt_text = _label(_prompt, 19)
	_build = _panel(Control.PRESET_CENTER_BOTTOM, BOTH, UP, Vector2(0, -92))
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	_build.add_child(column)
	_build_row = HBoxContainer.new()
	_build_row.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_child(_build_row)
	_build_info = _label(column, 17)
	_build_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_build_keys = _label(column, 14, Color(GameTheme.INK, 0.75))
	_build_keys.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toasts = VBoxContainer.new()
	_toasts.alignment = BoxContainer.ALIGNMENT_END
	_toasts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_toasts)
	_pin(_toasts, Control.PRESET_CENTER_RIGHT, UP, BOTH, Vector2(-22, 0))
	_hint = _outlined(_label(root, 15, GameTheme.PAPER))
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.custom_minimum_size.x = 430
	_pin(_hint, Control.PRESET_BOTTOM_LEFT, DOWN, UP, Vector2(20, -14))
	_make_craft(BOTH)
	_make_talk(BOTH, UP)
	var state := world.state
	state.items_changed.connect(_refresh)
	state.tools_changed.connect(_refresh)
	state.quests_changed.connect(_refresh)
	state.acorns_changed.connect(_refresh)
	builder.changed.connect(_refresh_build)
	builder.refused.connect(_on_refused)
	world.answered.connect(_on_answer)
	world.wilds.foe_hit.connect(_on_foe_hit)
	world.wilds.hero_hit.connect(_on_hero_hit)
	world.wilds.hero_fell.connect(func(slot: int) -> void:
		if slot == world.hero.slot:
			toast(LocalizationManager.text("GAME_TOAST_FAINT")))
	world.wilds.looted.connect(func(kind: StringName) -> void: toast("%s  +%s" % [GameRules.foe_name(kind), GameRules.cost_text(GameRules.FOES[kind].loot)]))
	world.wilds.threw.connect(func(_kind: StringName, _from: Vector3, _speed: Vector3) -> void: _play("rustle", 1.7))
	if world.net != null:
		world.net.roster_changed.connect(func() -> void: toast(LocalizationManager.text("GAME_NET_ROSTER", {"count": world.net.roster.size()})))
	if DisplayServer.get_name() != "headless":
		for sound: Array in [["slash", "res://assets/game/audio/slash.wav"], ["dive", "res://assets/game/audio/dive.wav"], ["rustle", "res://assets/game/audio/rustle.ogg"]]:
			var player := AudioStreamPlayer.new()
			player.stream = load(sound[1])
			player.bus = &"Effects" if AudioServer.get_bus_index(&"Effects") >= 0 else &"Master"
			player.volume_db = -7.0
			player.max_polyphony = 3
			add_child(player)
			_sounds[sound[0]] = player
	world.acorn_taken.connect(_on_acorn)
	_refresh()

func _bar(size: Vector2, color: Color, at: Vector2) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.custom_minimum_size = size
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for style: Array in [["background", GameTheme.card(Color("2c2116"), 0.6, 0)], ["fill", GameTheme.card(color, 1.0, 0)]]:
		(style[1] as StyleBoxFlat).shadow_size = 0
		(style[1] as StyleBoxFlat).set_corner_radius_all(6)
		bar.add_theme_stylebox_override(style[0], style[1])
	root.add_child(bar)
	_pin(bar, Control.PRESET_CENTER_BOTTOM, Control.GROW_DIRECTION_BOTH, Control.GROW_DIRECTION_BEGIN, at)
	return bar

func _play(sound: String, pitch: float = 1.0) -> void:
	if _sounds.has(sound):
		_sounds[sound].pitch_scale = pitch * randf_range(0.93, 1.07)
		_sounds[sound].play()

func _on_refused(code: StringName) -> void:
	toast(LocalizationManager.result_text(CommandResult.make(false, code)))

func _on_answer(command: StringName, args: Array, answer: Dictionary) -> void:
	if not answer.ok:
		_on_refused(StringName(answer.get("code", &"game_too_far")))
		return
	match command:
		&"strike":
			if answer.has("item"):
				toast("+%d  %s" % [answer.amount, GameRules.item_name(answer.item)])
		&"craft":
			toast(LocalizationManager.text("GAME_TOAST_MADE", {"name": GameRules.text("TOOL", args[0])}))
		&"eat":
			world.hero.fight.health = minf(GameRules.HEALTH, world.hero.fight.health + (GameRules.MEAL if not world.deciding else 0.0))
			marks.number(world.hero.chest(), "+%d" % GameRules.MEAL, GameTheme.LEAF.lightened(0.3))
			if world.hero.rig != null:
				world.hero.rig.act("eat", 0.8)
		&"talk":
			open_talk(args[0], answer.line, answer.get("quest", &""))

func _on_foe_hit(index: int, amount: float, at: Vector3, fell: bool) -> void:
	marks.struck(index)
	marks.number(at + Vector3.UP * 0.6, str(int(amount)), GameTheme.HONEY if not fell else Color("ff8a4a"))
	_play("slash", 0.8 if fell else 1.15)

func _on_hero_hit(slot: int, amount: float, _push: Vector3, slow: float) -> void:
	var who: PlayerBody = world.heroes.get(slot)
	if who != null:
		marks.number(who.chest() + Vector3.UP * 0.5, "-%d" % amount, Color("ff6b57"))
	if slot != world.hero.slot:
		return
	_play("dive", 1.3)
	if slow > 0.0:
		toast(LocalizationManager.text("GAME_TOAST_WEB"))
	_red.color.a = 0.32
	create_tween().tween_property(_red, "color:a", 0.0, 0.45)

func _refresh_weapons() -> void:
	var hero := world.hero
	var now := [hero.weapon, hero.arsenal]
	if now == _shown_weapons:
		return
	_shown_weapons = now.duplicate(true)
	_clear(_weapons)
	for i in hero.arsenal.size():
		if not hero.arsenal[i]:
			continue
		var chip := PanelContainer.new()
		var style := GameTheme.card(GameTheme.HONEY if i == hero.weapon else GameTheme.PAPER, 0.95, 8)
		style.shadow_size = 0
		chip.add_theme_stylebox_override("panel", style)
		_weapons.add_child(chip)
		_label(chip, 16).text = "%d %s" % [i + 1, GameRules.text("WEAPON", GameRules.WEAPONS.keys()[i])]

func _make_craft(both: Control.GrowDirection) -> void:
	_craft = _panel(Control.PRESET_CENTER, both, both, Vector2.ZERO)
	_craft.mouse_filter = Control.MOUSE_FILTER_STOP
	_craft.add_theme_stylebox_override("panel", GameTheme.card(GameTheme.PAPER, 0.98, 24))
	_craft_list = VBoxContainer.new()
	_craft_list.custom_minimum_size.x = 560
	_craft_list.add_theme_constant_override("separation", 10)
	_craft.add_child(_craft_list)
	_craft.visible = false

func _make_talk(both: Control.GrowDirection, up: Control.GrowDirection) -> void:
	_talk = _panel(Control.PRESET_CENTER_BOTTOM, both, up, Vector2(0, -54))
	_talk.mouse_filter = Control.MOUSE_FILTER_STOP
	_talk.add_theme_stylebox_override("panel", GameTheme.card(GameTheme.PAPER, 0.98, 22))
	var column := VBoxContainer.new()
	column.custom_minimum_size.x = 640
	column.add_theme_constant_override("separation", 8)
	_talk.add_child(column)
	_talk_name = _label(column, 21, GameTheme.LEAF.darkened(0.25))
	_talk_text = _label(column, 19)
	_talk_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_talk_text.custom_minimum_size = Vector2(640, 78)
	var close := Button.new()
	close.name = "Close"
	close.text = "GAME_TALK_CLOSE"
	close.size_flags_horizontal = Control.SIZE_SHRINK_END
	close.pressed.connect(close_talk)
	column.add_child(close)
	_talk.visible = false

func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		_refresh()

# ---------------------------------------------------------------- refresh

static func _clear(box: Node) -> void:
	for child in box.get_children():
		box.remove_child(child)
		child.queue_free()

func _icon(parent: Control, texture: Texture2D, size: int = 30) -> void:
	var view := TextureRect.new()
	view.texture = texture
	view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	view.custom_minimum_size = Vector2(size, size)
	parent.add_child(view)

func _refresh() -> void:
	var state := world.state
	_clear(_bag)
	for id in GameRules.ITEMS:
		var cell := HBoxContainer.new()
		_bag.add_child(cell)
		_icon(cell, GameRules.item_icon(id))
		_label(cell, 19).text = str(state.items[id])
	_acorns = _label(_bag, 19, Color("a8661c"))
	_acorns.visible = not state.layout.acorn_ids.is_empty()
	_acorns.text = "%s %d/%d" % [LocalizationManager.text("GAME_ACORNS"), state.acorns.size(), state.layout.acorn_ids.size()]
	_clear(_quests)
	_label(_quests, 19, GameTheme.LEAF.darkened(0.25)).text = LocalizationManager.text("GAME_QUESTS")
	var active := state.active_quests()
	for id in active:
		var met := state.is_goal_met(id)
		_label(_quests, 17).text = world.layout.text("QUEST", id, "_TITLE")
		for row: Array in state.progress(id):
			_label(_quests, 15, GameTheme.LEAF.darkened(0.2) if row[1] >= row[2] else Color(GameTheme.INK, 0.85)).text = "   %s  %d/%d" % row
		if met:
			_label(_quests, 15, Color("b5641a")).text = "   " + LocalizationManager.text("GAME_QUEST_RETURN", {"name": world.layout.text("NPC", world.layout.quest_defs[id].npc)})
	if active.is_empty():
		var idle := _label(_quests, 15)
		idle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		idle.text = LocalizationManager.text("GAME_QUEST_NONE")
	refresh_controls()

func refresh_controls() -> void:
	_hint.text = LocalizationManager.text("GAME_CONTROLS", {
		"attack": KeyBindings.caption(&"primary_attack"), "roll": KeyBindings.caption(&"game_roll"), "eat": KeyBindings.caption(&"use_quick_item"),
		"sprint": KeyBindings.caption(&"dodge"), "jump": KeyBindings.caption(&"jump"), "interact": KeyBindings.caption(&"interact"),
		"craft": KeyBindings.caption(&"open_inventory"), "build": KeyBindings.caption(&"game_build")})
	_refresh_build()
	if _craft.visible:
		_fill_craft()

func _refresh_build() -> void:
	_build.visible = builder.active
	_cross.visible = builder.active
	if not builder.active:
		return
	_clear(_build_row)
	var index := 0
	for id: StringName in GameRules.PIECES:
		index += 1
		var chip := PanelContainer.new()
		var chosen := id == builder.piece
		var style := GameTheme.card(GameTheme.HONEY if chosen else Color("eadcb8"), 1.0, 7)
		style.shadow_size = 0
		chip.add_theme_stylebox_override("panel", style)
		_build_row.add_child(chip)
		_label(chip, 15, GameTheme.INK if world.state.can_afford(GameRules.PIECES[id].cost) else Color(GameTheme.INK, 0.45)).text = "%d %s" % [index, GameRules.text("PIECE", id)]
	_build_info.text = GameRules.cost_text(GameRules.PIECES[builder.piece].cost)
	_build_keys.text = LocalizationManager.text("GAME_BUILD_KEYS", {"rotate": KeyBindings.caption(&"game_rotate"),
			"remove": KeyBindings.caption(&"game_remove"), "build": KeyBindings.caption(&"game_build")})

func _process(delta: float) -> void:
	var hero := world.hero
	_health.value = hero.fight.health
	_refresh_weapons()
	_stamina.max_value = hero.max_stamina
	_stamina.value = hero.stamina
	_stamina.modulate.a = move_toward(_stamina.modulate.a, 0.0 if hero.stamina >= hero.max_stamina else 1.0, delta * 3.0)
	_stamina_fill.bg_color = Color("d9593c") if hero.stamina < hero.max_stamina * 0.25 else GameTheme.HONEY
	_hint_left -= delta
	_hint.modulate.a = clampf(_hint_left, 0.0, 1.0)
	var focus := world.focus
	_prompt.visible = not focus.is_empty() and not is_open() and not builder.active
	if _prompt.visible:
		var key := KeyBindings.caption(&"interact")
		if focus.kind == &"talk":
			_prompt_text.text = LocalizationManager.text("GAME_PROMPT_TALK", {"key": key, "name": world.layout.text("NPC", focus.id)})
		else:
			var rule: Dictionary = GameRules.NODES[world.layout.nodes[focus.id].kind]
			_prompt_text.text = LocalizationManager.text("GAME_PROMPT_GATHER", {"key": key, "name": GameRules.item_name(rule.item)})

func toast(text: String) -> void:
	if _toasts.get_child_count() > 5:
		_toasts.get_child(0).free()
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", GameTheme.card(GameTheme.PAPER, 0.95, 9))
	panel.size_flags_horizontal = Control.SIZE_SHRINK_END
	_toasts.add_child(panel)
	_label(panel, 17).text = text
	var tween := panel.create_tween()
	tween.tween_interval(2.4)
	tween.tween_property(panel, "modulate:a", 0.0, 0.4)
	tween.tween_callback(panel.queue_free)

func _on_acorn(total: int) -> void:
	toast(LocalizationManager.text("GAME_TOAST_ACORN", {"count": total}))
	if total % GameRules.ACORNS_PER_UPGRADE == 0:
		toast(LocalizationManager.text("GAME_TOAST_STAMINA"))

# ----------------------------------------------------------------- windows

func is_open() -> bool:
	return _craft.visible or _talk.visible

func close_all() -> void:
	close_talk()
	_set_open(_craft, false)

func _set_open(panel: Control, on: bool) -> void:
	panel.visible = on

func toggle_craft() -> void:
	if _talk.visible:
		return
	builder.toggle(false)
	_set_open(_craft, not _craft.visible)
	if _craft.visible:
		_fill_craft()

func _fill_craft() -> void:
	_clear(_craft_list)
	_label(_craft_list, 24, GameTheme.LEAF.darkened(0.25)).text = LocalizationManager.text("GAME_CRAFT")
	for id: StringName in GameRules.TOOLS:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 16)
		_craft_list.add_child(row)
		var words := VBoxContainer.new()
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		words.add_theme_constant_override("separation", 1)
		row.add_child(words)
		_label(words, 19).text = GameRules.text("TOOL", id)
		_label(words, 15, Color(GameTheme.INK, 0.8)).text = GameRules.text("TOOL", id, "_DESC")
		_label(words, 15, Color("a8661c")).text = GameRules.cost_text(GameRules.TOOLS[id])
		var make := Button.new()
		make.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		var owned := world.state.tools.has(id)
		make.text = LocalizationManager.text("GAME_CRAFT_OWNED" if owned else "GAME_CRAFT_MAKE")
		make.disabled = owned or not world.state.can_afford(GameRules.TOOLS[id])
		make.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		make.custom_minimum_size.x = 110
		make.pressed.connect(func() -> void: world.request(&"craft", [id]))
		row.add_child(make)
	var close := Button.new()
	close.text = "UI_CLOSE"
	close.size_flags_horizontal = Control.SIZE_SHRINK_END
	close.pressed.connect(toggle_craft)
	_craft_list.add_child(close)

## said: IDLE, OFFER, WAIT or DONE, as GameWorld answered.
func open_talk(npc: StringName, said: String, quest: StringName) -> void:
	builder.toggle(false)
	_talk_npc = npc
	var line := world.layout.text("NPC", npc, "_IDLE") if quest.is_empty() else world.layout.text("QUEST", quest, "_" + said)
	if said == "DONE":
		toast(LocalizationManager.text("GAME_TOAST_REWARD", {"items": GameRules.cost_text(world.layout.quest_defs[quest].reward)}))
	_talk_name.text = world.layout.text("NPC", npc)
	_talk_text.text = line
	_set_open(_talk, true)
	if world.rig_of(npc) != null:
		world.rig_of(npc).talking = true

func close_talk() -> void:
	if world.rig_of(_talk_npc) != null:
		world.rig_of(_talk_npc).talking = false
	_set_open(_talk, false)
