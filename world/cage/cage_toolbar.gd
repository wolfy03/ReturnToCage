extends Control
## The catalog uses the same models as the room, rendered once.
signal command(action: String)

const INK := Color("172a2d")
const PAPER := Color("fff0cf")
const GOLD := Color("ffcc71")
const TEAL := Color("225252")
const MINT := Color("85e3c2")
var _catalog := Control.new()
var _hint := Label.new()
var _message := Label.new()
var _buttons := {}
var _mode: Button
var _return: Button
var _notice_time := 0.0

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
	_return = _button(self,"exit","",Rect2(504,648,272,49))
	_hint.add_theme_stylebox_override("normal",_style(INK,Color("527774")))
	_label(self,_hint,Rect2(337,648,606,49),"",PAPER,17)
	_label(self,_message,Rect2(267,24,208,38),"",MINT,16)
	_message.add_theme_constant_override("outline_size",5)
	_message.add_theme_color_override("font_outline_color",INK)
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
	var pick := _button(tray,"pick",tr("UI_CAGE_PICK"),Rect2(13,13,86,106))
	pick.add_theme_font_size_override("font_size",16)
	var index := 0
	for kind: String in CageLayout.ITEMS:
		var model := CageModels.new().furniture(kind)
		model.position.x = index*cam.size
		model.rotation.y = -0.36
		atlas.add_child(model)
		var btn := _button(tray,kind,"",Rect2(106+index*93,13,86,106))
		var texture := AtlasTexture.new()
		texture.atlas = atlas.get_texture()
		texture.region = Rect2(index*96,0,96,96)
		var icon := TextureRect.new()
		icon.texture = texture
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.position = Vector2(4,1)
		icon.size = Vector2(78,78)
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.add_child(icon)
		_label(btn,Label.new(),Rect2(0,72,86,26),tr(CageLayout.ITEMS[kind][3]),PAPER,15)
		index += 1

func set_mode(editing: bool) -> void:
	_catalog.visible = editing
	_mode.text = "B   " + (tr("UI_CAGE_DONE") if editing else tr("UI_CAGE_EDIT"))
	_hint.position.y = 529 if editing else 648
	_hint.size.y = 44
	_hint.add_theme_color_override("font_color",PAPER)
	_return.hide()
	_hint.show()

func door(near: bool) -> void:
	_return.visible = near
	_return.text = "[" + KeyBindings.caption(&"interact") + "]  " + tr("UI_CAGE_RETURN")
	_hint.visible = not near
	_hint.text = tr("UI_CAGE_GUIDE")

func select(kind: String, moving: bool, issue: String) -> void:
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
	_message.text = tr(key)
	_message.add_theme_color_override("font_color", MINT if key=="UI_CAGE_SAVE" else Color("ffad8a"))
	_notice_time = 2.1
	_message.show()

func _process(delta: float) -> void:
	if _notice_time>0:
		_notice_time -= delta
		if _notice_time<=0:
			_message.hide()
