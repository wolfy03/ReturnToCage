class_name MultiplayerPanel
extends CanvasLayer

signal host_requested
signal host_saved_requested
signal join_requested(address: String)
signal disconnect_requested

var _root: Control
var _panel := PanelContainer.new()
var _full := true
var _playing := false
var address_edit: LineEdit
var host_button: Button
var host_saved_button: Button
var join_button: Button
var disconnect_button: Button
var status_label: Label
var _session_actions_enabled: bool = true
var _host_restore_busy: bool = false

# Autoload signal connections owned by this panel; released in _exit_tree.
var autoload_signals := SignalBindings.new()

## Connection state captions, indexed by NetworkManager.ConnectionState.
const STATE_KEYS := [
	"MULTIPLAYER_STATE_OFFLINE", "MULTIPLAYER_STATE_HOSTING_RESTORING", "MULTIPLAYER_STATE_HOSTING",
	"MULTIPLAYER_STATE_CONNECTING", "MULTIPLAYER_STATE_CONNECTED",
]

func _ready() -> void:
	layer = 40
	_root = UiScale.wrap(self)
	_root.add_child(_panel)
	_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_panel.offset_left = -310
	_panel.offset_right = -18
	_panel.custom_minimum_size = Vector2(292, 0)
	_panel.theme = ItemUIStyle.make_theme()
	var margin := MarginContainer.new()
	for side in ["margin_left", "margin_top", "margin_right", "margin_bottom"]:
		margin.add_theme_constant_override(side, 10)
	_panel.add_child(margin)
	var content := VBoxContainer.new()
	margin.add_child(content)
	var title := Label.new()
	title.text = "MULTIPLAYER_TITLE"
	content.add_child(title)
	address_edit = LineEdit.new()
	address_edit.placeholder_text = "MULTIPLAYER_HOST_ADDRESS"
	address_edit.text = "127.0.0.1"
	content.add_child(address_edit)
	# Buttons wrap to a second row when a language's captions do not fit, so
	# the panel never runs off the right edge or clips a caption.
	var buttons := HFlowContainer.new()
	content.add_child(buttons)
	host_button = _button(buttons, "MULTIPLAYER_HOST")
	host_saved_button = _button(buttons, "MULTIPLAYER_HOST_SAVE")
	join_button = _button(buttons, "MULTIPLAYER_JOIN")
	disconnect_button = _button(buttons, "MULTIPLAYER_DISCONNECT")
	status_label = Label.new()
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(status_label)
	host_button.pressed.connect(host_requested.emit)
	host_saved_button.pressed.connect(host_saved_requested.emit)
	join_button.pressed.connect(func() -> void: join_requested.emit(address_edit.text))
	disconnect_button.pressed.connect(disconnect_requested.emit)
	for source_signal: Signal in [
		NetworkManager.hosting_started, NetworkManager.connected_to_server, NetworkManager.connection_failed,
		NetworkManager.server_disconnected, NetworkManager.session_synchronized,
	]:
		autoload_signals.add(source_signal, refresh)
	autoload_signals.connect_all()
	refresh()

func apply_ui_scale() -> void:
	UiScale.fit(_root)

func left_edge() -> float:
	return _panel.get_global_rect().position.x

func set_display_mode(full: bool, playing: bool) -> void:
	_full = full
	_playing = playing
	refresh()

func refresh() -> void:
	var active := NetworkManager.is_multiplayer_active()
	visible = _full or (_playing and active)
	_panel.offset_top = 66 if _full and not _playing else 14
	_panel.offset_bottom = _panel.offset_top
	for control: Control in [address_edit, host_button, host_saved_button, join_button]:
		control.visible = _full
	host_button.disabled = active or not _session_actions_enabled or _host_restore_busy
	host_saved_button.disabled = active or not _session_actions_enabled or _host_restore_busy
	join_button.disabled = active or not _session_actions_enabled or _host_restore_busy
	address_edit.editable = not active and _session_actions_enabled and not _host_restore_busy
	disconnect_button.disabled = not active or _host_restore_busy
	if not NetworkManager.last_error.is_empty():
		status_label.text = LocalizationManager.display_message(NetworkManager.last_error)
	else:
		status_label.text = STATE_KEYS[NetworkManager.state]

func _button(parent: Control, caption: String) -> Button:
	var button := Button.new()
	button.text = caption
	parent.add_child(button)
	return button

func set_session_actions_enabled(enabled: bool) -> void:
	_session_actions_enabled = enabled
	refresh()

func set_host_restore_busy(busy: bool) -> void:
	_host_restore_busy = busy
	refresh()

func _enter_tree() -> void:
	# Re-entering after a detach restores the bindings released by _exit_tree.
	if is_node_ready():
		autoload_signals.connect_all()

func _exit_tree() -> void:
	autoload_signals.disconnect_all()
