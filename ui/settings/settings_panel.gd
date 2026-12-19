class_name SettingsPanel
extends CanvasLayer
## Local game settings, reachable from the main menu and in game. Settings are
## presentation preferences of this installation: changing one never touches the
## session, the Save or another player.

signal closed

@onready var overlay: Control = %Overlay
@onready var language_option: LanguageOptionButton = %LanguageOption
@onready var close_button: Button = %CloseButton

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group(&"settings_panel")
	close_button.pressed.connect(close)
	overlay.visible = false

func open() -> void:
	language_option.refresh()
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
