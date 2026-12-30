class_name GameTheme
extends RefCounted
## Shared styles for the menu and in-game controls.

const INK := Color("4a3222")
const PAPER := Color("fff6e0")
const LEAF := Color("6f9a3c")
const HONEY := Color("f0b445")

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
