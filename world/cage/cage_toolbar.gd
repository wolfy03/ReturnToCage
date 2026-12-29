extends Control
## The catalog uses the same models as the room, rendered once.
signal command(action: String)

const INK := Color("172a2d")
const PAPER := Color("fff0cf")
const GOLD := Color("ffcc71")
const TEAL := Color("225252")
const MINT := Color("85e3c2")
var _quest := Control.new()
var _goals := {}
var _details := {}
var _catalog := Control.new()
var _hint := Label.new()
var _message := Label.new()
var _buttons := {}
var _mode: Button
var _return: Button
var _notice_time := 0.0
var _recipe := Panel.new()
var _name := Label.new()
var _stock := Label.new()
var _cost := Label.new()
var _ingredients: Array[Label] = [Label.new(), Label.new()]
var _badges := {}
var _icon := TextureRect.new()

func _style(bg: Color, line: Color, radius := 10) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = line
	style.set_border_width_all(2)
	style.set_corner_radius_all(radius)
	style.shadow_size = 4
	style.shadow_offset = Vector2(0, 3)
	style.shadow_color = Color(0.03, 0.06, 0.08, 0.34)
	return style

func _label(parent: Control, label: Label, rect: Rect2, text: String, color: Color, size_px: int) -> void:
	label.text = text
	label.position = rect.position
	label.size = rect.size
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size",size_px)
	label.add_theme_color_override("font_color",color)
	parent.add_child(label)

func _button(parent: Control, action: String, caption: String, rect: Rect2) -> Button:
	var button := Button.new()
	button.name = action
	button.position = rect.position
	button.size = rect.size
	button.text = caption
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_size_override("font_size",16)
	button.add_theme_stylebox_override("normal",_style(TEAL,Color("487679")))
	button.add_theme_stylebox_override("hover",_style(Color("356768"),GOLD))
	button.add_theme_stylebox_override("pressed",_style(INK,MINT))
	button.add_theme_stylebox_override("disabled",_style(Color("293b3c"),Color("354b4b")))
	button.add_theme_color_override("font_disabled_color",Color("a0b2af"))
	for tone in ["font_color","font_hover_color","font_pressed_color"]:
		button.add_theme_color_override(tone,PAPER)
	button.pressed.connect(command.emit.bind(action))
	parent.add_child(button)
	_buttons[action] = button
	return button

func _ready() -> void:
	var title := Label.new()
	title.add_theme_stylebox_override("normal",_style(INK,Color("c1844b")))
	_label(self,title,Rect2(28,20,230,48),tr("UI_CAGE_TITLE"),GOLD,21)
	_mode = _button(self,"mode","",Rect2(1078,20,174,48))
	_return = _button(self,"interact","",Rect2(452,648,376,49))
	_button(self,"next",tr("UI_CAGE_NEXT"),Rect2(840,648,157,49))
	_hint.add_theme_stylebox_override("normal",_style(INK,Color("527774")))
	_label(self,_hint,Rect2(337,648,606,49),"",PAPER,17)
	_label(self,_message,Rect2(405,588,470,38),"",MINT,16)
	_message.add_theme_constant_override("outline_size",5)
	_message.add_theme_color_override("font_outline_color",INK)
	_quest.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_quest)
	for action in ["restore","repair"]:
		var panel := Panel.new()
		panel.position = Vector2(268 if action=="restore" else 672,10)
		panel.size = Vector2(396,68)
		panel.add_theme_stylebox_override("panel",_style(INK,Color("52847a")))
		_quest.add_child(panel)
		_goals[action] = Label.new()
		_details[action] = Label.new()
		_label(panel,_goals[action],Rect2(5,4,270,26),"",GOLD,16)
		_label(panel,_details[action],Rect2(5,32,270,26),"",PAPER,14)
		_button(panel,action,"",Rect2(278,12,110,44))
	add_child(_catalog)
	_button(_catalog,"rotate","R  "+tr("UI_CAGE_ROTATE"),Rect2(543,22,122,43))
	_button(_catalog,"color","C  "+tr("UI_CAGE_COLOR"),Rect2(674,22,120,43))
	_button(_catalog,"remove","Del  "+tr("UI_CAGE_REMOVE"),Rect2(803,22,140,43))
	_button(_catalog,"undo","Z  "+tr("UI_CAGE_UNDO"),Rect2(952,22,116,43))
	var tray := Panel.new()
	tray.position = Vector2(26,576)
	tray.size = Vector2(1228,132)
	tray.add_theme_stylebox_override("panel",_style(INK,Color("b98047"),15))
	_catalog.add_child(tray)
	_make_icons(tray)
	_build_recipe()
	set_mode(false)

func _make_icons(tray: Panel) -> void:
	var atlas := SubViewport.new()
	atlas.size = Vector2i(96*CageLayout.ITEMS.size(),96)
	atlas.own_world_3d = true
	atlas.transparent_bg = true
	atlas.gui_disable_input = true
	atlas.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(atlas)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 3.65
	cam.rotation_degrees.x = -28
	cam.position = Vector3((CageLayout.ITEMS.size()-1)*cam.size*0.5,0.73,0)+cam.basis.z*10
	atlas.add_child(cam)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38,-30,0)
	sun.light_energy = 1.85
	atlas.add_child(sun)
	var step := (tray.size.x-26+7)/(CageLayout.ITEMS.size()+1)
	var width := step-7
	var pick := _button(tray,"pick",tr("UI_CAGE_PICK"),Rect2(13,13,width,106))
	pick.add_theme_font_size_override("font_size",16)
	var index := 0
	for kind: String in CageLayout.ITEMS:
		var model := CageModels.new().furniture(kind)
		model.position.x = index*cam.size
		model.rotation.y = -0.36
		atlas.add_child(model)
		var btn := _button(tray,kind,"",Rect2(roundf(13+(index+1)*step),13,width,106))
		var texture := AtlasTexture.new()
		texture.atlas = atlas.get_texture()
		texture.region = Rect2(index*96,0,96,96)
		var icon := TextureRect.new()
		icon.texture = texture
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.position = Vector2((width-78)*0.5,1)
		icon.size = Vector2(78,78)
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.add_child(icon)
		_label(btn,Label.new(),Rect2(0,72,width,26),tr(CageLayout.ITEMS[kind][3]),PAPER,15)
		var badge := Label.new()
		badge.add_theme_stylebox_override("normal",_style(INK,MINT,7))
		_label(btn,badge,Rect2(width-35,4,31,23),"",MINT,14)
		_badges[kind] = badge
		index += 1

func _build_recipe() -> void:
	_recipe.position = Vector2(390,177)
	_recipe.size = Vector2(500,262)
	_recipe.add_theme_stylebox_override("panel",_style(INK,Color("c1844b"),16))
	_catalog.add_child(_recipe)
	_recipe.hide()
	_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon.position = Vector2(18,21)
	_icon.size = Vector2(142,142)
	_recipe.add_child(_icon)
	_label(_recipe,_name,Rect2(12,150,154,38),"",GOLD,21)
	_label(_recipe,_cost,Rect2(165,24,312,32),"",GOLD,17)
	for i in _ingredients.size():
		_label(_recipe,_ingredients[i],Rect2(165,62+i*35,312,32),"",PAPER,18)
	_label(_recipe,_stock,Rect2(165,150,312,38),"",MINT,18)
	_button(_recipe,"close",tr("UI_CLOSE"),Rect2(20,201,110,42))
	_button(_recipe,"craft",tr("UI_CAGE_CRAFT"),Rect2(141,201,164,42))
	_button(_recipe,"deploy",tr("UI_CAGE_DEPLOY"),Rect2(316,201,164,42))

func refresh_stock(layout: CageLayout) -> void:
	for kind: String in _badges:
		var count := layout.available(kind)
		var badge: Label = _badges[kind]
		badge.visible = count > 0
		badge.text = str(count) if count < 100 else "99+"

func recipe(kind: String, layout: CageLayout, pending: bool) -> void:
	_recipe.show()
	_buttons.pick.add_theme_stylebox_override("normal",_style(TEAL,Color("487679")))
	_buttons[kind].add_theme_stylebox_override("normal",_style(Color("915e33"),GOLD))
	_icon.texture = _buttons[kind].get_child(0).texture
	_name.text = tr(CageLayout.ITEMS[kind][3])
	var available := layout.available(kind)
	_stock.text = tr("UI_CAGE_AVAILABLE").format({"count": available})
	var free := GameSession.debug_ignore_materials
	_cost.text = tr("UI_DEBUG_IGNORE_MATERIALS" if free else "UI_CAGE_COST")
	var costs: Dictionary = CraftingService.FURNITURE[kind]
	var enough := true
	for i in _ingredients.size():
		var line := _ingredients[i]
		line.visible = i < costs.size()
		if not line.visible:
			continue
		var id: StringName = costs.keys()[i]
		var count := GameSession.settlement.storage.count(id)
		line.text = "%s    %d / %d" % [ContentText.name_of(id), count, costs[id]]
		line.add_theme_color_override("font_color",PAPER if free or count >= costs[id] else Color("ffac8d"))
		enough = enough and count >= costs[id]
	_buttons.craft.disabled = pending or not layout.writable or not (free or enough)
	_buttons.craft.text = tr("UI_CAGE_WAIT" if pending else "UI_CAGE_CRAFT")
	_buttons.deploy.disabled = pending or available <= 0
	_hint.text = tr("UI_CAGE_ERROR" if not layout.writable else "HUD_CRAFT_MISSING")
	_hint.visible = not layout.writable or (not free and not enough and available == 0)

func can_restore(action: String) -> bool:
	return _buttons[action].is_visible_in_tree() and not _buttons[action].disabled

func restoration(layout: CageLayout, pending: bool) -> void:
	_progress(layout, pending, false)
	_progress(layout, pending, true)

func _progress(layout: CageLayout, pending: bool, repairing: bool) -> void:
	var action := "repair" if repairing else "restore"
	var level := layout.repaired if repairing else layout.cleared
	var orders := CageLayout.REPAIRS if repairing else CageLayout.ORDERS
	var titles := ["UI_CAGE_TRAY","UI_CAGE_WIRE","UI_CAGE_ROOF"] if repairing else ["UI_CAGE_WRECK_WHEEL","UI_CAGE_WRECK_PEN","UI_CAGE_WRECK_HOUSE"]
	var button: Button = _buttons[action]
	var goal: Label = _goals[action]
	var details: Label = _details[action]
	button.visible = level < orders.size()
	for line: Label in [goal,details]:
		line.size.x = 270 if button.visible else 386
	if not button.visible:
		button.disabled = true
		goal.text = tr("UI_CAGE_RESTORED" if repairing else "UI_CAGE_TIDY")
		details.text = tr("UI_CAGE_AREA").format({"w":layout.size.x,"h":layout.size.y,"tiles":layout.size.x*layout.size.y})
		details.add_theme_color_override("font_color",MINT)
		return
	var next := CageLayout.dimensions(layout.cleared+int(not repairing),layout.repaired+int(repairing))
	goal.text = "%s  ·  %d×%d → %d×%d" % [tr(titles[level]),layout.size.x,layout.size.y,next.x,next.y]
	var ready := true
	if not repairing and level == 1:
		ready = layout.has_pen
		details.text = tr("UI_CAGE_PEN_READY" if ready else "UI_CAGE_FIND_PEN")
	else:
		var costs: Dictionary = CraftingService.CLEARANCE[orders[level]]
		var lines: PackedStringArray = [tr("UI_CAGE_STORE")]
		for id: StringName in costs:
			var count := GameSession.settlement.storage.count(id)
			lines.append("%s %d/%d" % [ContentText.name_of(id),mini(count,99),costs[id]])
			ready = ready and count >= costs[id]
		details.text = " · ".join(lines)
		ready = ready or GameSession.debug_ignore_materials
	button.text = tr("UI_CAGE_WAIT") if pending else ("G  "+tr("UI_CAGE_REPAIR") if repairing else "F  "+tr("UI_CAGE_CLEAR"))
	button.disabled = pending or not layout.writable or not ready
	details.add_theme_color_override("font_color",MINT if ready else PAPER)

func set_mode(editing: bool) -> void:
	_quest.visible = not editing
	_catalog.visible = editing
	_mode.text = "B   " + (tr("UI_CAGE_DONE") if editing else tr("UI_CAGE_EDIT"))
	_hint.position.y = 529 if editing else 648
	_hint.size.y = 44
	_hint.add_theme_color_override("font_color",PAPER)
	_return.hide()
	_buttons.next.hide()
	_hint.show()

func prompt(action: String, multiple: bool) -> void:
	_quest.show()
	_return.visible = not action.is_empty()
	_return.position.x = 368 if multiple else 452
	_buttons.next.position.x = 755
	_buttons.next.visible = multiple
	_return.text = "[" + KeyBindings.caption(&"interact") + "]  " + tr(action)
	_hint.position.y = 648
	_hint.visible = action.is_empty()
	_hint.text = tr("UI_CAGE_GUIDE")

func activity(use: CageActivity) -> void:
	_quest.hide()
	var text := tr(CageLayout.ITEMS[use.kind][3]) + "   ·   " + tr(CageActivity.ACTION[use.kind])
	match use.kind:
		"bed":
			text += "     %s  %.0f / %.0f" % [tr("HUD_HEALTH"), GameSession.player.health, GameSession.player.stats.value(&"max_health")]
		"dish":
			text += "     %s  %.0f / %.0f" % [tr("HUD_HUNGER"), GameSession.player.survival.hunger, GameSession.get_start_definition().survival_config.max_hunger]
		"waterer":
			text += "     %s  %.0f / %.0f" % [tr("HUD_THIRST"), GameSession.player.survival.thirst, GameSession.get_start_definition().survival_config.max_thirst]
		"wheel": text = tr("UI_CAGE_LAPS").format({"count":int(use.turns)})
		"rug": text = tr("UI_CAGE_JUMPS").format({"count":int(use.elapsed*1.28)})
		"shelf": text = tr(CageActivity.TIPS[int(use.elapsed/3.0)%CageActivity.TIPS.size()])
		"lamp","fence": text = tr(CageLayout.ITEMS[use.kind][3])
	_hint.visible = true
	_hint.position.y = 590
	_hint.text = text

func select(kind: String, moving: bool, issue: String) -> void:
	_recipe.hide()
	_hint.show()
	for id: String in CageLayout.ITEMS.keys()+["pick"]:
		var active: bool = id == ("pick" if kind.is_empty() or moving else kind)
		_buttons[id].add_theme_stylebox_override("normal",_style(Color("915e33") if active else TEAL,GOLD if active else Color("487679")))
	_buttons.rotate.visible = not kind.is_empty()
	_buttons.color.visible = not kind.is_empty()
	_buttons.remove.visible = moving
	hint(kind,issue)

func hint(kind: String, issue: String) -> void:
	_hint.text = tr(issue) if not issue.is_empty() else tr("UI_CAGE_CHOOSE" if kind.is_empty() else "UI_CAGE_PLACE")
	_hint.add_theme_color_override("font_color",Color("ffac8d") if not issue.is_empty() else PAPER)

func notice(key: String) -> void:
	_message.position.y = 484 if _catalog.visible else 588
	_message.text = tr(key)
	_message.add_theme_color_override("font_color", MINT if key in ["UI_CAGE_SAVE","UI_CAGE_CRAFTED","UI_CAGE_CLEARED"] else Color("ffad8a"))
	_notice_time = 2.1
	_message.show()

func _process(delta: float) -> void:
	if _notice_time>0:
		_notice_time -= delta
		if _notice_time<=0:
			_message.hide()
