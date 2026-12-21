class_name SettingsPanel
extends CanvasLayer
## Title screen modal. The in-game System page embeds SettingsTabs directly.

signal closed

@onready var overlay: Control = %Overlay
@onready var tabs: SettingsTabs = %Tabs
@onready var language_option: LanguageOptionButton = tabs.language_option
@onready var close_button: Button = %CloseButton

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group(&"settings_panel")
	close_button.pressed.connect(close)
	overlay.visible = false
	overlay.theme = ItemUIStyle.make_theme()
	overlay.theme.default_font_size = 16
	var panel := $Overlay/Center/Panel as PanelContainer
	panel.add_theme_stylebox_override("panel", ItemUIStyle.box(Color("192725"), ItemUIStyle.ACCENT, 2))

func open() -> void:
	overlay.visible = true
	LocalInputContext.acquire(self)
	close_button.grab_focus()

func close() -> void:
	if not overlay.visible:
		return
	overlay.visible = false
	LocalInputContext.release(self)
	closed.emit()

func is_open() -> bool:
	return overlay.visible

func _unhandled_input(event: InputEvent) -> void:
	if overlay.visible and event.is_action_pressed(&"pause"):
		close()
		get_viewport().set_input_as_handled()

func _exit_tree() -> void:
	LocalInputContext.release(self)
