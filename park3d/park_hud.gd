class_name ParkHud
extends CanvasLayer
## Screen of the 3D park. Reads ParkState and forwards clicks as wishes.

const INK := Color("4a3222")
const PAPER := Color("fff6e0")
const LEAF := Color("6f9a3c")
const HONEY := Color("f0b445")

signal menu_requested

var world: ParkWorld
var builder: ParkBuilder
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
var marks := ParkMarks.new()
var _health: ProgressBar
var _weapons: HBoxContainer
var _shown_weapons := []
var _red: ColorRect
var _sounds: Dictionary[String, AudioStreamPlayer] = {}

func setup(p_world: ParkWorld, p_builder: ParkBuilder) -> void:
	world = p_world
	builder = p_builder

static func card(color: Color = PAPER, alpha: float = 0.93, pad: int = 12) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(color, alpha)
	style.set_corner_radius_all(14)
	style.set_content_margin_all(pad)
	style.shadow_color = Color(0.1, 0.06, 0.02, 0.28)
	style.shadow_size = 6
	style.shadow_offset = Vector2(0, 3)
	return style

static func make_theme() -> Theme:
	var theme := Theme.new()
	theme.default_font_size = 17
	theme.set_color("font_color", "Label", INK)
	theme.set_stylebox("panel", "PanelContainer", card())
	for state: String in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color"]:
		theme.set_color(state, "Button", PAPER)
	theme.set_color("font_disabled_color", "Button", Color(INK, 0.5))
	for entry: Array in [["normal", LEAF], ["hover", LEAF.lightened(0.14)], ["pressed", LEAF.darkened(0.15)], ["disabled", Color("d9cdb0")]]:
		var style := card(entry[1], 1.0, 9)
		style.shadow_size = 0
		style.content_margin_left = 18
		style.content_margin_right = 18
		theme.set_stylebox(entry[0], "Button", style)
	var focus := card(Color.WHITE, 0.0, 9)
	focus.shadow_size = 0
	focus.border_color = HONEY
	focus.set_border_width_all(3)
	theme.set_stylebox("focus", "Button", focus)
	return theme

func _label(parent: Control, size: int = 17, color: Color = INK) -> Label:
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
	root.theme = make_theme()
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
	_cross = _outlined(_label(root, 26, PAPER))
	_cross.text = "+"
	_pin(_cross, Control.PRESET_CENTER, BOTH, BOTH, Vector2.ZERO)
	var quest_panel := _panel(Control.PRESET_TOP_LEFT, DOWN, DOWN, Vector2(18, 18))
	_quests = VBoxContainer.new()
	_quests.custom_minimum_size.x = 270
	_quests.add_theme_constant_override("separation", 3)
	quest_panel.add_child(_quests)
	var bag_panel := _panel(Control.PRESET_TOP_RIGHT, UP, DOWN, Vector2(-18, 18))
	_bag = HBoxContainer.new()
	_bag.add_theme_constant_override("separation", 14)
	bag_panel.add_child(_bag)
	_stamina = _bar(Vector2(260, 12), HONEY, Vector2(0, -34))
	_stamina_fill = _stamina.get_theme_stylebox("fill")
	_health = _bar(Vector2(300, 18), Color("d9523c"), Vector2(0, -52))
	_health.max_value = ParkRules.HEALTH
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
	_build_keys = _label(column, 14, Color(INK, 0.75))
	_build_keys.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toasts = VBoxContainer.new()
	_toasts.alignment = BoxContainer.ALIGNMENT_END
	_toasts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_toasts)
	_pin(_toasts, Control.PRESET_CENTER_RIGHT, UP, BOTH, Vector2(-22, 0))
	_hint = _outlined(_label(root, 15, PAPER))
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
			toast(LocalizationManager.text("PARK_TOAST_FAINT")))
	world.wilds.looted.connect(func(kind: StringName) -> void: toast("%s  +%s" % [ParkRules.foe_name(kind), ParkRules.cost_text(ParkRules.FOES[kind].loot)]))
	world.wilds.threw.connect(func(_kind: StringName, _from: Vector3, _speed: Vector3) -> void: _play("rustle", 1.7))
	if world.net != null:
		world.net.roster_changed.connect(func() -> void: toast(LocalizationManager.text("PARK_NET_ROSTER", {"count": world.net.roster.size()})))
	if DisplayServer.get_name() != "headless":
		for sound: Array in [["slash", "res://assets/park3d/audio/slash.wav"], ["dive", "res://assets/park3d/audio/dive.wav"], ["rustle", "res://assets/park3d/audio/rustle.ogg"]]:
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
	for style: Array in [["background", card(Color("2c2116"), 0.6, 0)], ["fill", card(color, 1.0, 0)]]:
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
		_on_refused(StringName(answer.get("code", &"park_too_far")))
		return
	match command:
		&"strike":
			if answer.has("item"):
				toast("+%d  %s" % [answer.amount, ParkRules.item_name(answer.item)])
		&"craft":
			toast(LocalizationManager.text("PARK_TOAST_MADE", {"name": ParkRules.text("TOOL", args[0])}))
		&"eat":
			world.hero.fight.health = minf(ParkRules.HEALTH, world.hero.fight.health + (ParkRules.MEAL if not world.deciding else 0.0))
			marks.number(world.hero.chest(), "+%d" % ParkRules.MEAL, LEAF.lightened(0.3))
			if world.hero.rig != null:
				world.hero.rig.act("eat", 0.8)
		&"talk":
			open_talk(args[0], answer.line, answer.get("quest", &""))

func _on_foe_hit(index: int, amount: float, at: Vector3, fell: bool) -> void:
	marks.struck(index)
	marks.number(at + Vector3.UP * 0.6, str(int(amount)), HONEY if not fell else Color("ff8a4a"))
	_play("slash", 0.8 if fell else 1.15)

func _on_hero_hit(slot: int, amount: float, _push: Vector3, slow: float) -> void:
	var who: ParkHero = world.heroes.get(slot)
	if who != null:
		marks.number(who.chest() + Vector3.UP * 0.5, "-%d" % amount, Color("ff6b57"))
	if slot != world.hero.slot:
		return
	_play("dive", 1.3)
	if slow > 0.0:
		toast(LocalizationManager.text("PARK_TOAST_WEB"))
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
		var style := card(HONEY if i == hero.weapon else PAPER, 0.95, 8)
		style.shadow_size = 0
		chip.add_theme_stylebox_override("panel", style)
		_weapons.add_child(chip)
		_label(chip, 16).text = "%d %s" % [i + 1, ParkRules.text("WEAPON", ParkRules.WEAPONS.keys()[i])]

func _make_craft(both: Control.GrowDirection) -> void:
	_craft = _panel(Control.PRESET_CENTER, both, both, Vector2.ZERO)
	_craft.mouse_filter = Control.MOUSE_FILTER_STOP
	_craft.add_theme_stylebox_override("panel", card(PAPER, 0.98, 24))
	_craft_list = VBoxContainer.new()
	_craft_list.custom_minimum_size.x = 560
	_craft_list.add_theme_constant_override("separation", 10)
	_craft.add_child(_craft_list)
	_craft.visible = false

func _make_talk(both: Control.GrowDirection, up: Control.GrowDirection) -> void:
	_talk = _panel(Control.PRESET_CENTER_BOTTOM, both, up, Vector2(0, -54))
	_talk.mouse_filter = Control.MOUSE_FILTER_STOP
	_talk.add_theme_stylebox_override("panel", card(PAPER, 0.98, 22))
	var column := VBoxContainer.new()
	column.custom_minimum_size.x = 640
	column.add_theme_constant_override("separation", 8)
	_talk.add_child(column)
	_talk_name = _label(column, 21, LEAF.darkened(0.25))
	_talk_text = _label(column, 19)
	_talk_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_talk_text.custom_minimum_size = Vector2(640, 78)
	var close := Button.new()
	close.name = "Close"
	close.text = "PARK_TALK_CLOSE"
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
	for id in ParkRules.ITEMS:
		var cell := HBoxContainer.new()
		_bag.add_child(cell)
		_icon(cell, ParkRules.item_icon(id))
		_label(cell, 19).text = str(state.items[id])
	_acorns = _label(_bag, 19, Color("a8661c"))
	_acorns.text = "%s %d/%d" % [LocalizationManager.text("PARK_ACORNS"), state.acorns.size(), state.layout.acorn_ids.size()]
	_clear(_quests)
	_label(_quests, 19, LEAF.darkened(0.25)).text = LocalizationManager.text("PARK_QUESTS")
	var active := state.active_quests()
	for id in active:
		var met := state.is_goal_met(id)
		_label(_quests, 17).text = ParkRules.text("QUEST", id, "_TITLE")
		for row: Array in state.progress(id):
			_label(_quests, 15, LEAF.darkened(0.2) if row[1] >= row[2] else Color(INK, 0.85)).text = "   %s  %d/%d" % row
		if met:
			_label(_quests, 15, Color("b5641a")).text = "   " + LocalizationManager.text("PARK_QUEST_RETURN", {"name": ParkRules.text("NPC", ParkRules.QUESTS[id].npc)})
	if active.is_empty():
		var idle := _label(_quests, 15)
		idle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		idle.text = LocalizationManager.text("PARK_QUEST_NONE")
	refresh_controls()

func refresh_controls() -> void:
	_hint.text = LocalizationManager.text("PARK_CONTROLS", {
		"attack": KeyBindings.caption(&"primary_attack"), "roll": KeyBindings.caption(&"park_roll"), "eat": KeyBindings.caption(&"use_quick_item"),
		"sprint": KeyBindings.caption(&"dodge"), "jump": KeyBindings.caption(&"jump"), "interact": KeyBindings.caption(&"interact"),
		"craft": KeyBindings.caption(&"open_inventory"), "build": KeyBindings.caption(&"park_build")})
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
	for id: StringName in ParkRules.PIECES:
		index += 1
		var chip := PanelContainer.new()
		var chosen := id == builder.piece
		var style := card(HONEY if chosen else Color("eadcb8"), 1.0, 7)
		style.shadow_size = 0
		chip.add_theme_stylebox_override("panel", style)
		_build_row.add_child(chip)
		_label(chip, 15, INK if world.state.can_afford(ParkRules.PIECES[id].cost) else Color(INK, 0.45)).text = "%d %s" % [index, ParkRules.text("PIECE", id)]
	_build_info.text = ParkRules.cost_text(ParkRules.PIECES[builder.piece].cost)
	_build_keys.text = LocalizationManager.text("PARK_BUILD_KEYS", {"rotate": KeyBindings.caption(&"park_rotate"),
			"remove": KeyBindings.caption(&"park_remove"), "build": KeyBindings.caption(&"park_build")})

func _process(delta: float) -> void:
	var hero := world.hero
	_health.value = hero.fight.health
	_refresh_weapons()
	_stamina.max_value = hero.max_stamina
	_stamina.value = hero.stamina
	_stamina.modulate.a = move_toward(_stamina.modulate.a, 0.0 if hero.stamina >= hero.max_stamina else 1.0, delta * 3.0)
	_stamina_fill.bg_color = Color("d9593c") if hero.stamina < hero.max_stamina * 0.25 else HONEY
	_hint_left -= delta
	_hint.modulate.a = clampf(_hint_left, 0.0, 1.0)
	var focus := world.focus
	_prompt.visible = not focus.is_empty() and not is_open() and not builder.active
	if _prompt.visible:
		var key := KeyBindings.caption(&"interact")
		if focus.kind == &"talk":
			_prompt_text.text = LocalizationManager.text("PARK_PROMPT_TALK", {"key": key, "name": ParkRules.text("NPC", focus.id)})
		else:
			var rule: Dictionary = ParkRules.NODES[world.layout.nodes[focus.id].kind]
			_prompt_text.text = LocalizationManager.text("PARK_PROMPT_GATHER", {"key": key, "name": ParkRules.item_name(rule.item)})

func toast(text: String) -> void:
	if _toasts.get_child_count() > 5:
		_toasts.get_child(0).free()
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", card(PAPER, 0.95, 9))
	panel.size_flags_horizontal = Control.SIZE_SHRINK_END
	_toasts.add_child(panel)
	_label(panel, 17).text = text
	var tween := panel.create_tween()
	tween.tween_interval(2.4)
	tween.tween_property(panel, "modulate:a", 0.0, 0.4)
	tween.tween_callback(panel.queue_free)

func _on_acorn(total: int) -> void:
	toast(LocalizationManager.text("PARK_TOAST_ACORN", {"count": total}))
	if total % ParkRules.ACORNS_PER_UPGRADE == 0:
		toast(LocalizationManager.text("PARK_TOAST_STAMINA"))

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
	_label(_craft_list, 24, LEAF.darkened(0.25)).text = LocalizationManager.text("PARK_CRAFT")
	for id: StringName in ParkRules.TOOLS:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 16)
		_craft_list.add_child(row)
		var words := VBoxContainer.new()
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		words.add_theme_constant_override("separation", 1)
		row.add_child(words)
		_label(words, 19).text = ParkRules.text("TOOL", id)
		_label(words, 15, Color(INK, 0.8)).text = ParkRules.text("TOOL", id, "_DESC")
		_label(words, 15, Color("a8661c")).text = ParkRules.cost_text(ParkRules.TOOLS[id])
		var make := Button.new()
		make.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		var owned := world.state.tools.has(id)
		make.text = LocalizationManager.text("PARK_CRAFT_OWNED" if owned else "PARK_CRAFT_MAKE")
		make.disabled = owned or not world.state.can_afford(ParkRules.TOOLS[id])
		make.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		make.custom_minimum_size.x = 110
		make.pressed.connect(func() -> void: world.request(&"craft", [id]))
		row.add_child(make)
	var close := Button.new()
	close.text = "UI_CLOSE"
	close.size_flags_horizontal = Control.SIZE_SHRINK_END
	close.pressed.connect(toggle_craft)
	_craft_list.add_child(close)

## said: IDLE, OFFER, WAIT or DONE, as ParkWorld answered.
func open_talk(npc: StringName, said: String, quest: StringName) -> void:
	builder.toggle(false)
	_talk_npc = npc
	var line := ParkRules.text("NPC", npc, "_IDLE") if quest.is_empty() else ParkRules.text("QUEST", quest, "_" + said)
	if said == "DONE":
		toast(LocalizationManager.text("PARK_TOAST_REWARD", {"items": ParkRules.cost_text(ParkRules.QUESTS[quest].reward)}))
	_talk_name.text = ParkRules.text("NPC", npc)
	_talk_text.text = line
	_set_open(_talk, true)
	if world.rig_of(npc) != null:
		world.rig_of(npc).talking = true

func close_talk() -> void:
	if world.rig_of(_talk_npc) != null:
		world.rig_of(_talk_npc).talking = false
	_set_open(_talk, false)
