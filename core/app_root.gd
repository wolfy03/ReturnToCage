class_name AppRoot
extends Node

enum IdentityGateState {
	CHECKING,
	READY,
	RECOVERY_REQUIRED,
	RECOVERY_DIALOG_OPEN,
	FAILED,
}

@onready var world_layer: Node = %WorldLayer
@onready var menu: Control = %MainMenu
@onready var error_label: Label = %ErrorLabel
@onready var multiplayer_panel: MultiplayerPanel = %MultiplayerPanel
@onready var new_game_button: Button = %NewGameButton
@onready var load_game_button: Button = %LoadGameButton
@onready var recover_identity_button: Button = %RecoverIdentityButton
@onready var identity_dialog: IdentityRecoveryDialog = %IdentityRecoveryDialog
var _menu_transition_pending: bool = false
var identity_gate_state: IdentityGateState = IdentityGateState.CHECKING
var _activation_pending: bool = false
var _host_restore_pending: bool = false
# Test harnesses may point the gate at an isolated Save; production retains the
# canonical primary path and never inspects the game-save backup.
var _identity_recovery_save_path: String = SaveManager.SAVE_PATH
var _host_saved_game_path: String = SaveManager.SAVE_PATH
# Inspection that produced the recovery dialog's candidates. Recovery stages
# exactly that file (same source and bytes) or refuses.
var _identity_inspection: Dictionary = {}

# Autoload signal connections owned by this root; released in _exit_tree so a
# detached or shutting-down AppRoot never reacts to session events.
var autoload_signals := SignalBindings.new()

func _ready() -> void:
	SceneRouter.register_world_layer(world_layer)
	%NewGameButton.pressed.connect(_start_new_game)
	%LoadGameButton.pressed.connect(_load_game)
	recover_identity_button.pressed.connect(_open_recovery_dialog)
	multiplayer_panel.host_requested.connect(_host_game)
	multiplayer_panel.host_saved_requested.connect(_host_saved_game)
	multiplayer_panel.join_requested.connect(_join_game)
	multiplayer_panel.disconnect_requested.connect(_leave_game)
	autoload_signals.add(NetworkManager.session_synchronized, _enter_network_session)
	autoload_signals.add(NetworkManager.local_world_assignment_received, _apply_local_world_assignment)
	autoload_signals.add(NetworkManager.world_transition_failed, _show_error)
	autoload_signals.add(NetworkManager.connection_failed, _on_network_failure)
	autoload_signals.add(NetworkManager.server_disconnected, _on_server_disconnected)
	autoload_signals.add(NetworkManager.multiplayer_session_ended, _on_multiplayer_session_ended)
	autoload_signals.connect_all()
	identity_dialog.recover_requested.connect(_recover_identity)
	identity_dialog.activation_retry_requested.connect(_retry_identity_activation)
	identity_dialog.create_new_requested.connect(_create_new_identity)
	identity_dialog.canceled.connect(_cancel_identity_recovery)
	var errors := ContentRegistry.validate_all()
	if not errors.is_empty():
		error_label.text = "Content validation failed:\n%s" % "\n".join(errors)
		error_label.visible = true
	refresh_identity_gate()
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--export-validation="):
			var probe := preload("res://core/validation/export_runtime_probe.gd").new()
			probe.configure(self)
			add_child(probe)
			break

func refresh_identity_gate(open_dialog: bool = true) -> void:
	identity_gate_state = IdentityGateState.CHECKING
	_activation_pending = false
	var status := NetworkManager.local_profile_load_status()
	match status:
		LocalPlayerProfile.LoadStatus.VALID_PRIMARY, \
		LocalPlayerProfile.LoadStatus.NEW_PROFILE_CREATED, \
		LocalPlayerProfile.LoadStatus.RECOVERED_FROM_BACKUP:
			if NetworkManager.is_local_identity_activated():
				_set_identity_ready()
			else:
				_set_identity_failed("Local profile is valid but its GameSession identity is not active")
		LocalPlayerProfile.LoadStatus.IDENTITY_RECOVERY_REQUIRED:
			identity_gate_state = IdentityGateState.RECOVERY_REQUIRED
			_set_session_actions_enabled(false)
			recover_identity_button.visible = true
			if open_dialog:
				_open_recovery_dialog()
		LocalPlayerProfile.LoadStatus.FAILED:
			_set_identity_failed("Local profile persistence failed: %s" % NetworkManager.last_error)
		_:
			_set_identity_failed("Local profile initialization did not complete")

func _open_recovery_dialog() -> void:
	if identity_gate_state not in [IdentityGateState.RECOVERY_REQUIRED, IdentityGateState.RECOVERY_DIALOG_OPEN]:
		return
	identity_gate_state = IdentityGateState.RECOVERY_DIALOG_OPEN
	_identity_inspection = SaveManager.inspect_identity_candidates(_identity_recovery_save_path)
	identity_dialog.present_inspection(_identity_inspection)

func _recover_identity(player_id: StringName) -> void:
	if identity_gate_state != IdentityGateState.RECOVERY_DIALOG_OPEN:
		return
	identity_dialog.set_busy(true)
	var result := SaveManager.recover_identity_from_save(player_id, _identity_recovery_save_path, _identity_inspection)
	identity_dialog.set_busy(false)
	if not result.success:
		# The Save may have changed or been found invalid since the dialog was
		# filled. Re-inspect so the list always reflects the file recovery uses.
		_identity_inspection = SaveManager.inspect_identity_candidates(_identity_recovery_save_path)
		identity_dialog.present_inspection(_identity_inspection)
		identity_dialog.show_error(result.message)
		return
	_activation_pending = true
	_complete_identity_activation()

func _retry_identity_activation() -> void:
	if identity_gate_state != IdentityGateState.RECOVERY_DIALOG_OPEN or not _activation_pending:
		return
	_complete_identity_activation()

func _create_new_identity() -> void:
	if identity_gate_state != IdentityGateState.RECOVERY_DIALOG_OPEN:
		return
	identity_dialog.set_busy(true)
	var result := NetworkManager.create_new_local_identity()
	identity_dialog.set_busy(false)
	if not result.success:
		identity_dialog.show_error(result.message)
		return
	_activation_pending = true
	_complete_identity_activation()

func _complete_identity_activation() -> void:
	if not GameSession.activate_offline_local_identity() \
			or not NetworkManager.is_local_identity_activated() \
			or GameSession.players.size() != 1:
		identity_dialog.set_activation_retry("Profile identity was saved, but local session activation failed: %s" % GameSession.last_message)
		return
	_activation_pending = false
	identity_dialog.close_dialog()
	_set_identity_ready()

func _cancel_identity_recovery() -> void:
	if identity_gate_state != IdentityGateState.RECOVERY_DIALOG_OPEN or _activation_pending:
		return
	identity_dialog.close_dialog()
	identity_gate_state = IdentityGateState.RECOVERY_REQUIRED
	_set_session_actions_enabled(false)
	recover_identity_button.visible = true

func _set_identity_ready() -> void:
	identity_gate_state = IdentityGateState.READY
	_set_session_actions_enabled(true)
	recover_identity_button.visible = false
	if error_label.text.begins_with("Identity recovery") or error_label.text.begins_with("Local profile") \
			or error_label.text.begins_with("Resolve the local player identity"):
		error_label.visible = false

func _set_identity_failed(message: String) -> void:
	identity_gate_state = IdentityGateState.FAILED
	_set_session_actions_enabled(false)
	recover_identity_button.visible = false
	_show_error(message)

func _set_session_actions_enabled(enabled: bool) -> void:
	new_game_button.disabled = not enabled
	load_game_button.disabled = not enabled
	multiplayer_panel.set_session_actions_enabled(enabled)

func _identity_actions_allowed() -> bool:
	if _menu_transition_pending:
		return false
	if identity_gate_state == IdentityGateState.READY and NetworkManager.is_local_identity_activated():
		return true
	_show_error("Resolve the local player identity before starting or loading a session")
	return false

func _start_new_game() -> void:
	if not _identity_actions_allowed():
		return
	if not GameSession.start_new_game():
		error_label.text = "Cannot start game: invalid start configuration"
		error_label.visible = true
		return
	menu.visible = false
	SceneRouter.go_to_settlement()

func _load_game() -> void:
	if not _identity_actions_allowed():
		return
	if SaveManager.load_game():
		menu.visible = false
		SceneRouter.go_to_settlement()
	else:
		var detail := String(SaveManager.last_load_result.get("message", ""))
		error_label.text = "No valid save found" if detail.is_empty() else "No valid save found: %s" % detail
		error_label.visible = true

func _host_game(port: int = NetworkManager.DEFAULT_PORT) -> void:
	if _host_restore_pending or not _identity_actions_allowed():
		return
	var result := NetworkManager.host_game(port)
	if result != OK:
		_show_error(NetworkManager.last_error)
		return
	if not GameSession.start_new_game():
		NetworkManager.leave_game()
		_show_error("Cannot create multiplayer session")
		return
	menu.visible = false
	error_label.visible = false
	if not _present_local_world_assignment():
		NetworkManager.leave_game()
		_return_to_menu()
		_show_error("Cannot enter the host world")

func _host_saved_game(
	path: String = "",
	port: int = NetworkManager.DEFAULT_PORT,
	max_players: int = NetworkManager.MAX_PLAYERS
) -> void:
	if _host_restore_pending or not _identity_actions_allowed():
		return
	var permission := SaveManager.can_load()
	if not permission.success:
		_show_error(permission.message)
		return
	_set_host_restore_busy(true)
	var target_path := path if not path.is_empty() else _host_saved_game_path
	var prepared := SaveManager.prepare_load(target_path, NetworkManager.local_profile_player_id())
	if not prepared.success:
		_finish_host_restore_failure(prepared.error)
		return
	# Checked on the fully staged save, before any transport opens.
	var compatibility_error := SaveManager.host_compatibility_error(prepared.snapshot)
	if not compatibility_error.is_empty():
		_finish_host_restore_failure(compatibility_error)
		return
	var transport_error := NetworkManager.begin_host_restore(port, max_players)
	if transport_error != OK:
		_finish_host_restore_failure(NetworkManager.last_error)
		return
	var snapshot: SessionSnapshot = prepared.snapshot
	if not GameSession.apply_persistent_snapshot(snapshot):
		_rollback_host_restore("Cannot apply the staged Save session")
		return
	var finalize_error := NetworkManager.finalize_host_restore()
	if finalize_error != OK:
		_rollback_host_restore(NetworkManager.last_error)
		return
	_set_host_restore_busy(false)
	if prepared.recovered_from_backup:
		GameSession.last_message = "%s Hosting the backup save." % SaveManager.BACKUP_RECOVERY_NOTICE
	menu.visible = false
	error_label.visible = false
	if not _present_local_world_assignment():
		NetworkManager.leave_game()
		_return_to_menu()
		_show_error("Cannot enter the restored host world")

func _rollback_host_restore(message: String) -> void:
	NetworkManager.abort_host_restore()
	var fallback_ok := GameSession.activate_offline_local_identity()
	var detail := message
	if not fallback_ok:
		detail += "; offline identity fallback failed: %s" % GameSession.last_message
	_finish_host_restore_failure(detail)

func _finish_host_restore_failure(message: String) -> void:
	_set_host_restore_busy(false)
	menu.visible = true
	_show_error(message)

func _set_host_restore_busy(busy: bool) -> void:
	_host_restore_pending = busy
	new_game_button.disabled = busy or identity_gate_state != IdentityGateState.READY
	load_game_button.disabled = busy or identity_gate_state != IdentityGateState.READY
	multiplayer_panel.set_host_restore_busy(busy)

func _join_game(address: String, port: int = NetworkManager.DEFAULT_PORT) -> void:
	if not _identity_actions_allowed():
		return
	var result := NetworkManager.join_game(address, port)
	if result != OK:
		_show_error(NetworkManager.last_error)
	else:
		error_label.visible = false

func _enter_network_session() -> void:
	menu.visible = false
	error_label.visible = false
	if not _present_local_world_assignment():
		_show_error("Cannot enter the assigned world")

func _present_local_world_assignment() -> bool:
	var assignment := NetworkManager.world_assignment_for_peer(NetworkManager.local_peer_id())
	return SceneRouter.apply_world_assignment(assignment)

func _apply_local_world_assignment(assignment: PlayerWorldAssignment) -> void:
	if not SceneRouter.apply_world_assignment(assignment):
		_show_error("Cannot enter the assigned world")

func _leave_game() -> void:
	NetworkManager.leave_game()
	_return_to_menu()

func _on_network_failure() -> void:
	var message := NetworkManager.last_error
	_return_to_menu()
	_show_error(message)

func _on_server_disconnected() -> void:
	_return_to_menu()
	_show_error("Host disconnected")

func _on_multiplayer_session_ended(reason: String) -> void:
	_return_to_menu()
	if reason == NetworkManager.END_REASON_SERVER_DISCONNECTED:
		_show_error("Host disconnected")
	elif reason == NetworkManager.END_REASON_CONNECTION_FAILED:
		_show_error(NetworkManager.last_error)
	else:
		error_label.visible = false

func _return_to_menu() -> void:
	if _menu_transition_pending:
		return
	_menu_transition_pending = true
	get_tree().paused = false
	_set_session_actions_enabled(false)
	SceneRouter.clear_presented_world()
	menu.visible = true
	multiplayer_panel.refresh()
	call_deferred("_finish_menu_transition")

func _finish_menu_transition() -> void:
	# queue_free() completes at the frame boundary. Until then every menu entry
	# point rejects reentrant starts, even if a signal bypasses disabled buttons.
	if not is_inside_tree():
		return
	await get_tree().process_frame
	if not is_inside_tree():
		return
	_menu_transition_pending = false
	_set_host_restore_busy(false)
	refresh_identity_gate(false)
	multiplayer_panel.refresh()

func _show_error(message: String) -> void:
	error_label.text = message
	error_label.visible = true

func _enter_tree() -> void:
	# Re-entering after a detach restores the bindings released by _exit_tree.
	if is_node_ready():
		autoload_signals.connect_all()

func _exit_tree() -> void:
	autoload_signals.disconnect_all()
