extends Node
## Opt-in shared Editor/Export validation. Normal gameplay never instantiates it.

var app: AppRoot
## Every notification this process received from the host (STEP 5-5 privacy).
var _remote_messages: Array[String] = []
var role: String
var port: int
var command_path: String
var result_path: String
var _sequence := 0
var _busy := false
var _failed := false
## Command and idle limits; see CommandWatchdog. Driven from _process only,
## never from the command coroutine.
const COMMAND_TIMEOUT_MSEC := 60000
const IDLE_TIMEOUT_MSEC := 300000
var _watchdog: CommandWatchdog
var _player_id: StringName
var _watched_id: StringName
var _watch_origin: Vector2
var _watch_direction := 1.0
var _saw_motion := false
var _saw_run := false
## What the watched player's presenter and movement showed during the watch, in
## first-seen order. Reported when the run assertion fails.
var _watch_trace: Array[String] = []
var _input_sample: Dictionary = {}
# Diagnostics only: which check of a multi-part fixture said no, and how the observer's own frames ran
# while it watched another actor. Neither changes what is asserted.
var _slot_stage := ""
var _click_note := ""
var _watch_frames := 0
var _watch_max_gap_msec := 0
var _watch_last_msec := 0
var _watch_applied_at_start := 0
var _watch_moving_at_start := 0
var _watch_moving_frames := 0
var _watch_max_speed := 0.0
var _input_edges: Dictionary[int, Array] = {}
# Diagnostics only (docs/runtime_stabilization.md section 7): what the connection did around a held item
# reply, and what this process's own keyboard, window and move axis did. Neither changes what is asserted.
const TRACE_LIMIT := 48
# Where a step's time went: when the controller published the command, when this process read it, when the
# action finished, and how the previous result's publication went.
var _timing: Dictionary = {}
var _last_publication: Dictionary = {}
const ENET_TIMEOUT_NOTE := "engine default (limit 32, minimum 5000 ms, maximum 30000 ms); NetworkManager sets none"
var _net_events: Array[Dictionary] = []
var _hold: Dictionary = {}
var _hold_open := false
var _hold_last_msec := 0
var _departed: Dictionary[int, bool] = {}
var _input_events: Array[Dictionary] = []
var _action_seen: Dictionary[StringName, bool] = {}
var _axis_seen: Dictionary[int, float] = {}
var _key_trace := ""
var _key_trace_frame := -10
var _held_berries := -1
var _os_target: Dictionary = {}
var _net_stats: Dictionary = {}
var _click_interrupt := ""
## The probe's pointer is synthetic (Viewport.push_input). The desktop's real cursor is not part of the test:
## when it rests over a game window the OS keeps telling that window about it (enter, exit, motion), and one
## of those between a synthetic press and release cancels the click. Unless --real-mouse is given, the window
## lets the real mouse through to whatever is behind it; the synthetic events take the same GUI path as before.
var _real_mouse := false
const INPUT_KEYS := {
	"left": KEY_A, "right": KEY_D, "up": KEY_W, "jump": KEY_SPACE,
	"attack": KEY_J, "dodge": KEY_SHIFT, "interact": KEY_E, "quick": KEY_Q,
}
var _remembered: Dictionary[StringName, int] = {}
var _gui_mode := false
var _context: Dictionary = {}
var _profile_hash: String
var _save_hash := ""
var _save_session_id := ""
var _saved_slot_layout: Dictionary = {}
var _saved_stats: Dictionary = {}
var _saved_storage: Dictionary = {}
var _remembered_slot_layout: Dictionary = {}
# When and where the layout was remembered, so a slot_check failure can say
# which item revision and world each side came from.
var _remembered_slot_context: Dictionary = {}
var _previous_slot_intent: Dictionary = {}
var _prepared_slot_intent: Dictionary = {}
var _item_presenter_id := 0
var _expect_item_windows := false
const FIELD_GEAR_SAVE := "user://field_gear_boundary.json"
var _field_gear_sequence := -1
var _field_gear_won := false
var _field_gear_session := ""

func configure(p_app: AppRoot, context: Dictionary) -> void:
	app = p_app
	_gui_mode = true
	_context = context.duplicate(true)

func _ready() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--role="):
			role = argument.trim_prefix("--role=")
		elif argument.begins_with("--port="):
			port = int(argument.trim_prefix("--port="))
		elif argument.begins_with("--command="):
			command_path = argument.trim_prefix("--command=")
		elif argument.begins_with("--result="):
			result_path = argument.trim_prefix("--result=")
		elif argument == "--real-mouse":
			_real_mouse = true
	_watchdog = CommandWatchdog.new(COMMAND_TIMEOUT_MSEC, IDLE_TIMEOUT_MSEC, Time.get_ticks_msec())
	GameSession.notifications.remote_message_received.connect(_on_probe_remote_message)
	if app == null:
		app = (load("res://core/boot.tscn") as PackedScene).instantiate() as AppRoot
		add_child(app)
	if _gui_mode:
		var isolated := OS.get_environment("RTC_TEST_USER_ROOT").replace("\\", "/").simplify_path()
		var user_path := OS.get_user_data_dir().replace("\\", "/").simplify_path()
		if isolated.is_empty() or not user_path.begins_with(isolated + "/"):
			_fail("lifecycle validation requires an isolated native user directory")
			return
		app.multiplayer_panel.host_requested.disconnect(app._host_game)
		app.multiplayer_panel.host_requested.connect(func() -> void: app._host_game(port))
		app.multiplayer_panel.host_saved_requested.disconnect(app._host_saved_game)
		app.multiplayer_panel.host_saved_requested.connect(func() -> void: app._host_saved_game("", port, 4))
		app.multiplayer_panel.join_requested.disconnect(app._join_game)
		app.multiplayer_panel.join_requested.connect(func(address: String) -> void: app._join_game(address, port))
	NetworkManager.peer_left.connect(_on_probe_peer_left)
	NetworkManager.peer_joined.connect(_on_probe_peer_joined)
	NetworkManager.multiplayer_session_ended.connect(_on_probe_session_ended)
	NetworkManager.server_disconnected.connect(_on_probe_server_disconnected)
	if _gui_mode and not _real_mouse and DisplayServer.get_name() != "headless":
		get_window().mouse_passthrough = true
	await get_tree().process_frame
	await get_tree().process_frame
	_player_id = GameSession.get_local_player_id()
	_profile_hash = FileAccess.get_file_as_string("user://local_player_profile.json").sha256_text()
	# Exercise publication while a Windows reader holds the previous result.
	# The real Python controller can hold the same short-lived sharing lock.
	if OS.get_name() == "Windows":
		await _write("initializing")
		var reader := FileAccess.open(_published_path(0, "initializing"), FileAccess.READ)
		if reader != null:
			get_tree().create_timer(0.05).timeout.connect(func() -> void: reader.close(), CONNECT_ONE_SHOT)
	await _write("ready")

func _exit_tree() -> void:
	for binding: Array in [
		[NetworkManager.peer_left, _on_probe_peer_left], [NetworkManager.peer_joined, _on_probe_peer_joined],
		[NetworkManager.multiplayer_session_ended, _on_probe_session_ended],
		[NetworkManager.server_disconnected, _on_probe_server_disconnected],
		[GameSession.notifications.remote_message_received, _on_probe_remote_message],
	]:
		var source: Signal = binding[0]
		if source.is_connected(binding[1]):
			source.disconnect(binding[1])

func _on_probe_remote_message(message: String) -> void:
	_remote_messages.append(message)

func _notification(what: int) -> void:
	# The engine releases every pressed key and action when the application loses focus.
	match what:
		NOTIFICATION_APPLICATION_FOCUS_OUT: _trace(_input_events, "application_focus_out")
		NOTIFICATION_APPLICATION_FOCUS_IN: _trace(_input_events, "application_focus_in")
		NOTIFICATION_WM_WINDOW_FOCUS_OUT: _trace(_input_events, "window_focus_out")
		NOTIFICATION_WM_WINDOW_FOCUS_IN: _trace(_input_events, "window_focus_in")
		NOTIFICATION_WM_MOUSE_EXIT: _trace(_input_events, "window_mouse_exit")
		NOTIFICATION_WM_MOUSE_ENTER: _trace(_input_events, "window_mouse_enter")

func _stamp() -> Dictionary:
	return {"unix": Time.get_unix_time_from_system(), "msec": Time.get_ticks_msec(),
		"physics_tick": Engine.get_physics_frames(), "frame": Engine.get_process_frames(), "drawn": Engine.get_frames_drawn()}

func _trace(log: Array[Dictionary], kind: String, detail: Dictionary = {}) -> void:
	var entry := _stamp()
	entry["kind"] = kind
	entry["during_sequence"] = _sequence
	entry.merge(detail)
	log.append(entry)
	if log.size() > TRACE_LIMIT:
		log.pop_front()

func _connection_note() -> Dictionary:
	var note := {"state": int(NetworkManager.state), "local_peer": NetworkManager.local_peer_id(),
		"status": int(multiplayer.multiplayer_peer.get_connection_status()) if multiplayer.multiplayer_peer != null else -1}
	var transport := NetworkManager._peer
	if transport != null and not NetworkManager.is_server() and NetworkManager.is_session_connected():
		var server := transport.get_peer(1)
		if server != null:
			note["enet_state"] = int(server.get_state())
			note["round_trip_msec"] = server.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME)
			note["last_round_trip_msec"] = server.get_statistic(ENetPacketPeer.PEER_LAST_ROUND_TRIP_TIME)
	return note

func _on_probe_peer_left(peer: int) -> void:
	_trace(_net_events, "peer_left", {"peer": peer, "player_id": String(GameSession.get_player_id(peer)),
		"authoritative_actor_present": NetworkManager.is_server() and NetworkManager.authoritative_actor(peer) != null})
	_departed[peer] = true

func _on_probe_peer_joined(peer: int) -> void:
	_trace(_net_events, "peer_joined", {"peer": peer})

func _on_probe_session_ended(reason: String) -> void:
	_trace(_net_events, "session_ended", {"reason": reason, "hold_open": _hold_open, "last_error": NetworkManager.last_error})

func _on_probe_server_disconnected() -> void:
	_trace(_net_events, "server_disconnected", {"hold_open": _hold_open})

## A held item reply starts here. `mechanism` names how it is held.
func _collect_net_stats() -> Dictionary:
	var stats := {"clock": _stamp(), "peers": {}, "actors": {}}
	var transport := NetworkManager._peer
	if transport != null and NetworkManager.is_session_connected():
		var remotes: Array = multiplayer.get_peers() if NetworkManager.is_server() else [1]
		for remote: int in remotes:
			var link := transport.get_peer(remote)
			if link == null:
				continue
			stats.peers[str(remote)] = {
				"throttle": link.get_statistic(ENetPacketPeer.PEER_PACKET_THROTTLE),
				"throttle_limit": link.get_statistic(ENetPacketPeer.PEER_PACKET_THROTTLE_LIMIT),
				"throttle_acceleration": link.get_statistic(ENetPacketPeer.PEER_PACKET_THROTTLE_ACCELERATION),
				"throttle_deceleration": link.get_statistic(ENetPacketPeer.PEER_PACKET_THROTTLE_DECELERATION),
				"throttle_interval": link.get_statistic(ENetPacketPeer.PEER_PACKET_THROTTLE_INTERVAL),
				"round_trip_msec": link.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME),
				"round_trip_variance": link.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME_VARIANCE),
				"last_round_trip_msec": link.get_statistic(ENetPacketPeer.PEER_LAST_ROUND_TRIP_TIME),
				"packet_loss": link.get_statistic(ENetPacketPeer.PEER_PACKET_LOSS)}
	# Presentation actors: transform snapshots this process applied. Authoritative actors (Host): snapshots
	# it produced for each player and move commands it accepted from them.
	var manager := _manager()
	if manager != null:
		for peer: int in manager._actors:
			var shown := manager.get_actor(peer)
			if shown != null:
				stats.actors[str(peer)] = {"snapshots_applied": shown.network.snapshots_applied,
					"snapshots_moving_applied": shown.network.snapshots_moving,
					"snapshots_stale": shown.network.snapshots_stale, "local_move_sequence": shown.network._local_sequence}
	if NetworkManager.is_server():
		for peer: int in NetworkManager.players:
			var authority := NetworkManager.authoritative_actor(peer)
			if authority != null:
				var entry: Dictionary = stats.actors.get(str(peer), {})
				entry.merge({"snapshots_produced": authority.network._snapshot_sequence,
					"snapshots_moving_produced": authority.network.snapshots_moving_produced,
					"move_commands_received": authority.network.move_commands_received,
					"last_received_sequence": authority.network._last_received_sequence})
				stats.actors[str(peer)] = entry
	return stats

func _release_hold(why: String) -> void:
	if _hold_open:
		_hold["release"] = _item_service().release_inbound_for_validation()
	_end_hold(why)

func _begin_hold(mechanism: String) -> void:
	var world := GameSession.get_peer_world(NetworkManager.local_peer_id())
	_hold = {"mechanism": mechanism, "started": _stamp(), "peer": NetworkManager.local_peer_id(),
		"player_id": String(_player_id), "world": String(world.world_id) if world != null else "",
		"world_revision": world.revision if world != null else -1,
		"item_request_sequence": PlayerItemReplicationService._next_local_sequence + 1,
		"transport_generation": NetworkManager._transport_generation, "session_id": GameSession.session_id,
		"connection": _connection_note(), "enet_timeout": ENET_TIMEOUT_NOTE, "frames": 0, "max_frame_gap_msec": 0}
	_hold_open = true
	_hold_last_msec = Time.get_ticks_msec()
	_trace(_net_events, "hold_begin", {"mechanism": mechanism})

func _end_hold(why: String) -> void:
	if not _hold_open:
		return
	_hold_open = false
	var ended := _stamp()
	var started: Dictionary = _hold.started
	_hold.merge({"ended": ended, "ended_by": why, "held_msec": ended.msec - started.msec,
		"held_game_seconds": (ended.physics_tick - started.physics_tick) / float(Engine.physics_ticks_per_second),
		"held_drawn_frames": ended.drawn - started.drawn, "connection_at_end": _connection_note(),
		"session_at_end": GameSession.session_id, "generation_at_end": NetworkManager._transport_generation,
		"item_sequence_at_end": PlayerItemReplicationService._next_local_sequence}, true)
	_trace(_net_events, "hold_end", {"why": why, "held_msec": _hold.held_msec})

func _observe_diagnostics() -> void:
	var now := Time.get_ticks_msec()
	if _hold_open:
		_hold.frames += 1
		_hold.max_frame_gap_msec = maxi(_hold.max_frame_gap_msec, now - _hold_last_msec)
		_hold_last_msec = now
	for peer: int in _departed.keys():
		if not NetworkManager.is_server() or NetworkManager.authoritative_actor(peer) == null:
			_trace(_net_events, "actor_removed", {"peer": peer})
			_departed.erase(peer)
	var by_probe := Engine.get_process_frames() - _key_trace_frame <= 1
	for action: StringName in [&"move_left", &"move_right"]:
		var pressed := Input.is_action_pressed(action)
		if pressed != _action_seen.get(action, false):
			_action_seen[action] = pressed
			_trace(_input_events, "action_pressed" if pressed else "action_released", {"action": String(action),
				"by": _key_trace if by_probe else "not the probe", "window_focused": get_window().has_focus(),
				"gameplay_blocked": LocalInputContext.is_gameplay_blocked()})
	# The axis this process is sending (its own actor) and, on the Host, the axis each authoritative actor
	# last received: the move sequence is the identifier the two sides share.
	var local := _actor(_player_id)
	if local != null and not local.is_simulation_authority():
		_observe_axis(local, "sent_axis", local.network._local_sequence)
	if NetworkManager.is_server():
		for peer: int in NetworkManager.players:
			var authority := NetworkManager.authoritative_actor(peer)
			if authority != null:
				_observe_axis(authority, "received_axis", authority.network._last_received_sequence)

func _observe_axis(actor: PlayerActor, kind: String, move_sequence: int) -> void:
	var id := actor.get_instance_id() * (1 if kind == "sent_axis" else -1)
	var axis := actor.input.move_axis
	if not _axis_seen.has(id) or _axis_seen[id] != axis:
		_axis_seen[id] = axis
		_trace(_input_events, kind, {"peer": actor.peer_id, "axis": axis, "move_sequence": move_sequence,
			"actor_instance": actor.get_instance_id(), "x": actor.position.x,
			"controls_locked": actor.movement.controls_locked})

func _process(_delta: float) -> void:
	_observe_diagnostics()
	if _failed:
		return
	var watched := _actor(_watched_id)
	if watched != null:
		var frame_msec := Time.get_ticks_msec()
		if _watch_last_msec > 0:
			_watch_max_gap_msec = maxi(_watch_max_gap_msec, frame_msec - _watch_last_msec)
		_watch_last_msec = frame_msec
		_watch_frames += 1
		# In how many of this observer's own frames the watched actor had a horizontal speed at all.
		_watch_max_speed = maxf(_watch_max_speed, absf(watched.velocity.x))
		if absf(watched.velocity.x) > 5.0:
			_watch_moving_frames += 1
		_saw_motion = _saw_motion or (watched.position.x - _watch_origin.x) * _watch_direction > 12.0
		var visual := watched.player_visual().get_node("PlayerAnimationPresenter") as PlayerAnimationPresenter
		_saw_run = _saw_run or visual != null and visual.current_animation() == &"run" and watched.facing == _watch_direction
		var seen := "%s/%s/facing=%d" % [visual.current_animation() if visual != null else &"-",
			MovementComponent.Mode.keys()[watched.movement.mode], int(watched.facing)]
		if not _watch_trace.has(seen) and _watch_trace.size() < 24:
			_watch_trace.append(seen)
	if _watchdog.observe(Time.get_ticks_msec(), _busy):
		_fail("command timeout while running sequence %d" % _sequence if _busy
			else "idle timeout: no command for %d s after sequence %d" % [IDLE_TIMEOUT_MSEC / 1000, _sequence])
		return
	if _busy or not FileAccess.file_exists(command_path):
		return
	var parser := JSON.new()
	var text := FileAccess.get_file_as_string(command_path)
	if text.is_empty() or parser.parse(text) != OK or not parser.data is Dictionary:
		return
	var command: Dictionary = parser.data
	if int(command.get("sequence", 0)) <= _sequence:
		return
	_sequence = int(command.sequence)
	_timing = {"sent_unix": float(command.get("sent_unix", 0.0)), "seen_unix": Time.get_unix_time_from_system(),
		"seen_frame": Engine.get_process_frames()}
	_watchdog.command_started(Time.get_ticks_msec())
	_busy = true
	if _gui_mode:
		print("SESSION STEP %d %s %s" % [_sequence, command.get("action", ""), JSON.stringify(_state_dump())])
	_execute(command)

func _execute(command: Dictionary) -> void:
	var action := String(command.action)
	var target := StringName(command.get("player", ""))
	match action:
		"host", "host_saved":
			_expect_item_windows = false # Starting a new session deliberately closes item windows.
			if _gui_mode:
				var button := app.multiplayer_panel.host_button if action == "host" else app.multiplayer_panel.host_saved_button
				if not await _click(button):
					_fail("Host/Host Save did not receive GUI input")
					return
			else:
				app._host_game(port)
			if not await _wait(_ready_world):
				_fail("host world not ready")
				return
			if action == "host_saved" and (GameSession.session_id != _save_session_id or GameSession.player.inventory.count(&"rusty_scrap") != 3 or _slot_layout(GameSession.player) != _saved_slot_layout):
				_fail("Host Save did not restore the original Save v5")
				return
		"join":
			var address := String(command.get("address", "127.0.0.1"))
			if _gui_mode:
				app.multiplayer_panel.address_edit.text = address
				if not await _click(app.multiplayer_panel.join_button):
					_fail("Join did not receive GUI input")
					return
			else:
				app._join_game(address, port)
			if not await _wait(_ready_world):
				_fail("join failed: %s" % NetworkManager.last_error)
				return
			if not NetworkManager._received_session_snapshot or not NetworkManager._received_private_player_state \
					or not NetworkManager._received_world_assignment or not NetworkManager._received_spawn_assignment:
				_fail("Join skipped an authoritative synchronization stage")
				return
			# Items are not part of the owner-private snapshot: a joining client's
			# bag, protected bag and equipment arrive in the item snapshot the Host
			# sends once this peer is world-ready, one round trip after the local
			# world is. Until then the new local mirror is empty (revision -1), and
			# a step that reads it (slot_check, slot_rpc) would compare an empty bag.
			if not await _wait(func() -> bool:
				var local := GameSession.get_local_player()
				return local != null and local.item_state_revision >= 0
			):
				_fail("Join did not receive the owner item state")
				return
		"new_game", "load_game":
			var button := app.new_game_button if action == "new_game" else app.load_game_button
			if not await _click(button) or not await _wait(_offline_ready):
				_fail("offline New/Load did not receive GUI input or restore simulation")
				return
			if action == "load_game" and (GameSession.session_id != _save_session_id or GameSession.player.inventory.count(&"rusty_scrap") != 3 or _slot_layout(GameSession.player) != _saved_slot_layout):
				_fail("Load Game did not restore the original Save v5")
				return
			if action == "load_game" and (_gear_stats(GameSession.player) != _saved_stats \
					or GameSession.settlement.storage.to_slot_dict() != _saved_storage or not _unique_item_instances(GameSession.player)):
				_fail("Load Game did not restore equipment stats or storage")
				return
		"save_fixture":
			if command.get("require_input_block", false) and not LocalInputContext.is_gameplay_blocked():
				_fail("Save fixture requires an open input-blocking window")
				return
			var inventory := GameSession.player.inventory
			if not inventory.add_item(&"rusty_scrap", 3).success or not inventory.expand_capacity(6).success:
				_fail("could not add Save fixture resources")
				return
			var scrap_slot := -1
			for index in inventory.capacity:
				var stack := inventory.get_slot(index)
				if stack != null and stack.item_id == &"rusty_scrap":
					scrap_slot = index
					break
			if not inventory.move_slot(scrap_slot, 17).success:
				_fail("could not create a sparse Save fixture")
				return
			_saved_slot_layout = _slot_layout(GameSession.player)
			_saved_stats = _gear_stats(GameSession.player)
			_saved_storage = GameSession.settlement.storage.to_slot_dict()
			if not _unique_item_instances(GameSession.player):
				_fail("Save fixture contains duplicate item instances")
				return
			if not await _click_hud(app.get_node("UILayer/GameHUD").save_button) or not FileAccess.file_exists(SaveManager.SAVE_PATH):
				_fail("Save button did not write the isolated Save v5")
				return
			_save_session_id = GameSession.session_id
			_save_hash = FileAccess.get_file_as_string(SaveManager.SAVE_PATH).sha256_text()
		"to_menu", "check_menu":
			var previous := GameSession.get_local_player() if action == "to_menu" else null
			if action == "to_menu":
				app._leave_game() # Offline fixture uses the production menu cleanup path.
			if not await _wait(_menu_clean):
				_fail("menu/session cleanup did not complete")
				return
			var presenter: InventoryPresenter = app.get_node("UILayer/GameHUD").inventory_presenter
			if previous != null and previous.item_state_changed.is_connected(presenter._on_item_state_changed):
				_fail("retired PlayerState still has the inventory presenter signal")
				return
			_expect_item_windows = false
		"inspect":
			if not await _wait(func() -> bool: return _roster_issue(command).is_empty()):
				_fail("%s: %s" % [command.get("label", "inspect"), _roster_issue(command)])
				return
			if _expect_item_windows and not _item_windows_visible():
				_fail("item windows did not survive world presentation change")
				return
		"slot_seed":
			var player := GameSession.get_player_state_by_player_id(target)
			if not NetworkManager.is_server() or player == null:
				_fail("slot fixture requires authoritative owner")
				return
			var cells: Array[ItemStack] = []
			cells.resize(18)
			cells[0] = ItemStack.new(&"berry", 6)
			cells[2] = ItemStack.new(&"water_drop", 2)
			var vest := ItemStack.new(&"leaf_vest", 1)
			vest.instance_id = "slot-vest-" + String(target)
			vest.durability = 31
			cells[5] = vest
			if not player.inventory.initialize_slots(cells, 18).success:
				_fail("cannot seed sparse inventory")
				return
		"slot_ready":
			if not await _wait(func() -> bool:
				return GameSession.player.inventory.capacity == 18 and GameSession.player.inventory.get_slot(5) != null
			):
				_fail("owner did not receive sparse slot fixture")
				return
		"slot_rpc":
			if not await _slot_rpc(command):
				_fail("slot RPC result/layout mismatch: %s" % command)
				return
		"slot_ui":
			if not await _slot_ui(command):
				_fail("slot GUI did not reconcile the owner snapshot and result: %s stage=%s click=%s" % [command, _slot_stage, _click_note])
				return
		"slot_drop_observe":
			var peer := NetworkManager.peer_id_for_player(target)
			var player := GameSession.get_player(peer)
			var runtime := NetworkManager.server_world_runtime(SceneRouter.current_world_id())
			var presentation := _visible_loot_manager()
			if player == null or player.inventory.get_slot(0) != null or runtime == null or presentation == null:
				_fail("client drag did not clear the authoritative slot")
				return
			var ids := runtime.loot_manager().entity_ids()
			if ids.size() != 1:
				_fail("client drag did not create exactly one field item")
				return
			var server_loot := runtime.loot_manager().get_loot(ids[0])
			var visible := presentation.get_loot(ids[0])
			if visible == null or visible.stack.item_id != &"berry" or visible.stack.quantity != 6 \
					or not visible.global_position.is_equal_approx(server_loot.global_position):
				_fail("Host did not see the exact field item at the server position")
				return
		"slot_transition_fixture":
			var peer := NetworkManager.peer_id_for_player(target)
			if not NetworkManager.is_server() or not NetworkManager.is_peer_world_ready(peer):
				_fail("pending-transition fixture requires an attached ready player")
				return
			if command.block:
				NetworkManager._pending_world_transitions[peer] = NetworkManager.world_assignment_for_peer(peer)
			else:
				NetworkManager._pending_world_transitions.erase(peer)
		"item_seed":
			var player := GameSession.get_player_state_by_player_id(target)
			var gear := ItemStack.new(&"leaf_vest", 1)
			gear.instance_id = String(command.get("instance", ""))
			gear.durability = 37
			if not NetworkManager.is_authoritative_simulation() or player == null or not player.inventory.add_stack(gear).success:
				_fail("cannot seed equipment action fixture")
				return
		"field_gear_materials":
			var storage := GameSession.settlement.storage
			if not NetworkManager.is_authoritative_simulation() or not storage.add_item(&"moss_fiber", 2).success or not storage.add_item(&"rusty_scrap", 1).success:
				_fail("cannot seed field gear recipe materials")
				return
		"field_gear_ready":
			if not await _wait(func() -> bool:
				return GameSession.settlement.storage.count(&"moss_fiber") >= 2 and GameSession.settlement.storage.count(&"rusty_scrap") >= 1
			):
				_fail("field gear inputs did not synchronize")
				return
		"field_gear_craft", "field_gear_race", "field_gear_replay":
			if not await _craft_field_gear(action, int(command.get("sequence_offset", 0))):
				_fail("field gear RPC did not conserve inputs and owner-private outputs: " + action)
				return
		"field_gear_save":
			if not NetworkManager.is_server() or not SaveManager.save_game(FIELD_GEAR_SAVE):
				_fail("host could not save immediately after field gear craft")
				return
			_field_gear_session = GameSession.session_id
		"field_gear_rehost":
			app._host_saved_game(FIELD_GEAR_SAVE, port, 4)
			if not await _wait(_ready_world) or GameSession.session_id != _field_gear_session:
				_fail("Host Save did not restore the crafted field gear session")
				return
		"item_foreign":
			if not await _reject_foreign_equip(String(command.instance)):
				_fail("client could equip another owner's instance")
				return
		"item_ui":
			if not await _item_ui(command):
				_fail("equipment/consumption GUI did not reconcile: %s" % command)
				return
		"item_resume":
			if not _hold_open or not await _resume_pending_item():
				_fail("pending item command did not settle after resuming ENet")
				return
		"item_display":
			if not await _check_equipped_display():
				_fail("equipment window did not reflect the current owner's restored gear")
				return
		"slot_prepare":
			var service := _item_service()
			_prepared_slot_intent = service.make_slot_intent(PlayerItemCommandService.SlotAction.MOVE, PlayerItemCommandService.SlotInventory.MAIN, 0, 17)
			if _prepared_slot_intent.is_empty():
				_fail("could not capture pre-transition slot intent")
				return
		"slot_remember":
			_remembered_slot_layout = _slot_layout(GameSession.player)
			_remembered_slot_context = _slot_context()
		"slot_check":
			if _remembered_slot_layout.is_empty() or _slot_layout(GameSession.player) != _remembered_slot_layout:
				_fail("slot layout changed across world transition or reconnect: %s" % JSON.stringify({
					"differences": _slot_differences(_remembered_slot_layout, _slot_layout(GameSession.player)),
					"remembered": _remembered_slot_context, "now": _slot_context(), "last_hold": _hold}))
				return
		"slot_canonical":
			var player := GameSession.get_player_state_by_player_id(target)
			var stack := player.inventory.get_slot(15) if player != null else null
			if not NetworkManager.is_server() or stack == null or stack.instance_id != "slot-vest-" + String(target) or stack.durability != 31:
				_fail("canonical inventory did not commit the moved equipment instance")
				return
		"quest_talk":
			# STEP 5-5: a real client conversation with Milo, seen in its own window.
			if NetworkManager.is_server():
				_fail("quest talk fixture needs a requesting client")
				return
			var service := get_tree().get_first_node_in_group(&"quest_replication_service") as QuestReplicationService
			var own := GameSession.progression.get_personal_progression(_player_id)
			var talks_before := own.achievements.stat(_talk_key()) if own != null and own.achievements != null else 0
			var start := _remote_messages.size()
			service.request_npc_conversation(&"milo", &"sewer_supplies")
			var hud := app.get_node("UILayer/GameHUD")
			if not await _wait(func() -> bool:
				var record := GameSession.progression.get_personal_progression(_player_id)
				return record != null and record.achievements != null and record.achievements.stat(_talk_key()) == talks_before + 1 					and GameSession.progression.shared_quest_states.has(&"sewer_supplies") 					and _remote_messages.slice(start).any(func(m: String) -> bool: return m.contains("Talking to milo"))
			):
				_fail("the conversation did not reach this player's own record and status line: %s" % [_remote_messages.slice(start)])
				return
			await get_tree().process_frame
			if not (hud.status_label.text as String).contains(GameSession.last_message):
				_fail("the HUD status line does not show this player's own quest result")
				return
		"quest_privacy":
			# Nobody else's conversation result or private record reaches this window.
			if not await _wait(func() -> bool: return GameSession.progression.shared_quest_states.has(&"sewer_supplies")):
				_fail("the shared quest never reached this window")
				return
			await get_tree().process_frame
			var hud := app.get_node("UILayer/GameHUD")
			var leaked := _remote_messages.filter(func(m: String) -> bool: return m.contains("Talking to milo") or m.contains("Quest started"))
			var status := hud.status_label.text as String
			if not leaked.is_empty() or status.contains("Talking to milo") or status.contains("Quest started"):
				_fail("another player's quest result reached this window: %s | %s" % [leaked, status])
				return
			if not NetworkManager.is_server():
				var own := GameSession.progression.get_personal_progression(_player_id)
				if own != null and own.achievements != null and own.achievements.stat(_talk_key()) != 0:
					_fail("another player's conversation was counted for this player")
					return
				for player_id in GameSession.progression.personal_progression:
					var other: PersonalProgressionState = GameSession.progression.personal_progression[player_id]
					if player_id != _player_id and (other.achievements != null or not other.quest_states.is_empty()):
						_fail("another player's private quest or achievement record reached this client")
						return
		"slot_privacy":
			if NetworkManager.is_server():
				_fail("privacy check needs an observing client")
				return
			for peer_id in GameSession.players:
				if peer_id == NetworkManager.local_peer_id():
					continue
				var remote := GameSession.get_player(peer_id)
				if not remote.inventory.stacks().is_empty() or not remote.protected_inventory.stacks().is_empty() or not remote.equipment.all_equipped().is_empty():
					_fail("other owner's private slot state reached this client")
					return
		"item_windows":
			if not await _check_item_windows():
				_fail("inventory/equipment GUI validation failed")
				return
		"input_windows":
			if not await _set_input_windows(command):
				_fail("visible item windows and local input block disagree")
				return
		"input_key":
			var physical: Key = INPUT_KEYS.get(String(command.key), KEY_NONE)
			if physical == KEY_NONE:
				_fail("unknown physical input fixture key")
				return
			if command.get("expect_interact", false):
				var actor := _actor(_player_id)
				if actor == null:
					_fail("interaction fixture requires a local actor")
					return
				var delivered := [false]
				var observe := func() -> void: delivered[0] = true
				actor.input.interact_requested.connect(observe)
				await _tap_probe_key(physical)
				actor.input.interact_requested.disconnect(observe)
				if not delivered[0]:
					_fail("other player's interaction was not dispatched")
					return
			elif command.has("pressed"):
				_probe_key(physical, bool(command.pressed))
				await get_tree().process_frame
			else:
				await _tap_probe_key(physical)
		"input_storage":
			if not await _check_blocked_storage():
				_fail("blocked owner did not reconcile a Settlement storage round trip")
				return
		"input_blocked_edges":
			if not await _check_blocked_edges():
				_fail("a gameplay action leaked from the blocked local keyboard")
				return
		"input_authority":
			if not await _check_authoritative_input(target, command):
				_fail("authoritative input mismatch: %s sample=%s" % [command, _input_sample])
				return
		"input_place":
			var actor := NetworkManager.authoritative_actor(NetworkManager.peer_id_for_player(target))
			if not NetworkManager.is_server() or actor == null:
				_fail("input fixture needs a real authoritative actor")
				return
			actor.position = Vector2(float(command.x), 520.0)
			actor.velocity = Vector2.ZERO
			if command.get("effect", false):
				var effect := ContentRegistry.get_definition(&"quick_paws") as EffectDefinition
				actor.player_state().effects.apply_effect(effect, ItemDefinition.FoodSlot.SNACK)
			await get_tree().physics_frame
			await get_tree().physics_frame
		"input_effect":
			# Start the buff's clock at a known moment, so a later sample can tell "it ran out" from "it stopped".
			var actor := NetworkManager.authoritative_actor(NetworkManager.peer_id_for_player(target))
			if not NetworkManager.is_server() or actor == null:
				_fail("effect fixture needs a real authoritative actor")
				return
			var effect := ContentRegistry.get_definition(&"quick_paws") as EffectDefinition
			var state := actor.player_state()
			state.effects.remove_effect(&"quick_paws")
			state.effects.apply_effect(effect, ItemDefinition.FoodSlot.SNACK)
			await get_tree().physics_frame
		"noop":
			pass # Answers with the usual result; used to exercise publication itself.
		"app_focus_out":
			# Reproduction aid: exactly what the engine is told when another application takes the
			# foreground. SceneTree answers it by releasing every pressed key and action.
			get_tree().notification(MainLoop.NOTIFICATION_APPLICATION_FOCUS_OUT)
			await get_tree().process_frame
		"grab_focus":
			# Reproduction aid: this process takes the foreground, so the others really lose it.
			DisplayServer.window_move_to_foreground()
			get_window().grab_focus()
			await get_tree().create_timer(0.3).timeout
		"net_stats":
			# What the transport itself reports, and how much unreliable traffic went out and came in.
			_net_stats = _collect_net_stats()
		"click_interrupt":
			# Reproduction aid: the next synthetic click is interrupted between press and release.
			_click_interrupt = String(command.get("by", "window_focus_out"))
		"os_target", "os_expect_tab":
			# For tools/test_os_input.py: where on the screen a bag tab button is, and which tab is open.
			var items: InventoryPresenter = app.get_node("UILayer/GameHUD").inventory_presenter
			var bag := items.inventory_window
			if not bag.visible:
				await _item_key(KEY_I)
			var tab: int = {"equipment": InventoryWindow.Tab.EQUIPMENT, "consumable": InventoryWindow.Tab.CONSUMABLE,
				"other": InventoryWindow.Tab.OTHER, "quest": InventoryWindow.Tab.QUEST}[String(command.tab)]
			var tab_button: Button = bag.tab_buttons[tab]
			if action == "os_expect_tab" and not await _wait(func() -> bool: return bag.current_tab == tab):
				var under := get_viewport().gui_get_hovered_control()
				_fail("the real mouse click did not switch the bag tab: current=%d expected=%d mouse=%s hovered=%s button_rect=%s bag_visible=%s focused=%s" % [
					bag.current_tab, tab, get_viewport().get_mouse_position(), under.get_path() if under != null else NodePath(),
					tab_button.get_global_rect(), bag.visible, get_window().has_focus()])
				return
			# Measured after the layout has settled; the bag may have opened two frames ago.
			for _frame in 4:
				await get_tree().process_frame
			var center: Vector2 = Vector2(get_window().position) + get_viewport().get_final_transform() * tab_button.get_global_rect().get_center()
			_os_target = {"screen_x": center.x, "screen_y": center.y, "current_tab": bag.current_tab, "tab": tab,
				"mouse_passthrough": get_window().mouse_passthrough}
		"stall":
			# Reproduction aid: this process renders and polls nothing for the given time, as a starved
			# CI runner does. The command is acknowledged first so the controller can move on meanwhile.
			await _write("pass")
			OS.delay_msec(clampi(int(command.get("msec", 0)), 0, 5000))
			_busy = false
			return
		"input_world_tick":
			if not await _check_blocked_enemy_tick(target):
				_fail("blocked Host did not observe Sewer enemy physics and replication progress")
				return
		"watch":
			var actor := _actor(target)
			if actor == null:
				_fail("missing actor to watch")
				return
			_watched_id = target
			_watch_origin = actor.position
			_watch_direction = -1.0 if command.get("left", false) else 1.0
			_saw_motion = false
			_saw_run = false
			_watch_trace.clear()
			_watch_frames = 0
			_watch_max_gap_msec = 0
			_watch_last_msec = 0
			_watch_applied_at_start = actor.network.snapshots_applied
			_watch_moving_at_start = actor.network.snapshots_moving
			_watch_moving_frames = 0
			_watch_max_speed = 0.0
		"move":
			# Exercise real movement with the item windows closed, then restore
			# the existing lifecycle fixture's window state for later checks.
			var items: InventoryPresenter = app.get_node("UILayer/GameHUD").inventory_presenter
			var restore_inventory := items.inventory_window.visible
			var restore_equipment := items.equipment_window.visible
			if restore_inventory:
				await _item_key(KEY_I)
			if restore_equipment:
				await _item_key(KEY_P)
			# The move is a run on the ground. An actor that has just entered a world is still falling to its
			# floor; a key held for 0.6 s of that fall moves it sideways with the fall animation, and the
			# observers never see a run. How long the steps before this one took decided which it was.
			var mover := _actor(_player_id)
			if mover == null or not await _wait(func() -> bool:
				return is_instance_valid(mover) and mover.movement.mode == MovementComponent.Mode.GROUND
			):
				_fail("the mover was not standing on the ground within 10 s, so its move cannot be a run")
				return
			var input_action: StringName = &"move_left" if command.get("left", false) else &"move_right"
			_key_trace = "%s:%d:%s:action" % [role, _sequence, input_action]
			_key_trace_frame = Engine.get_process_frames()
			Input.action_press(input_action)
			await get_tree().create_timer(0.6).timeout
			# Keep the original run assertion even on a slow rendered runner.
			# Give the local presentation time to observe its replicated run.
			var run_deadline := Time.get_ticks_msec() + 500
			while _watched_id == _player_id and not _saw_run and Time.get_ticks_msec() < run_deadline:
				await get_tree().process_frame
			_key_trace = "%s:%d:%s:action-release" % [role, _sequence, input_action]
			_key_trace_frame = Engine.get_process_frames()
			Input.action_release(input_action)
			await get_tree().create_timer(0.15).timeout
			if restore_inventory:
				await _item_key(KEY_I)
			if restore_equipment:
				await _item_key(KEY_P)
		"assert_motion":
			if not await _wait(func() -> bool: return _saw_motion and _saw_run):
				var actor := _actor(_watched_id)
				var authority := NetworkManager.authoritative_actor(NetworkManager.peer_id_for_player(_watched_id)) if NetworkManager.is_server() else null
				_fail("transform/run animation missing for %s motion=%s run=%s pos=%s direction=%s transform_sequence=%s observed=%s frames=%s max_frame_gap_msec=%s moving_frames=%s max_speed_seen=%s moving_snapshots_applied=%s applied_during_watch=%s snapshots=%s authority=%s" % [
					_watched_id, _saw_motion, _saw_run, actor.position if actor != null else Vector2.INF,
					_watch_direction, actor.network._snapshot_sequence if actor != null else -1, _watch_trace,
					_watch_frames, _watch_max_gap_msec, _watch_moving_frames, _watch_max_speed,
					(actor.network.snapshots_moving - _watch_moving_at_start) if actor != null else -1,
					(actor.network.snapshots_applied - _watch_applied_at_start) if actor != null else -1,
					{"applied": actor.network.snapshots_applied, "stale": actor.network.snapshots_stale, "has": actor.network._has_snapshot,
					"world_ready": NetworkManager.is_local_world_ready(), "local_authority": actor.is_simulation_authority()} if actor != null else {},
					{"position": authority.position, "velocity": authority.velocity, "input": authority.input.move_axis,
					"received": authority.network._last_received_sequence, "snapshot": authority.network._snapshot_sequence,
					"locked": authority.movement.controls_locked} if authority != null else {},
				])
				return
		"place":
			var actor := NetworkManager.authoritative_actor(NetworkManager.peer_id_for_player(target))
			if actor == null:
				_fail("missing authoritative transition actor")
				return
			actor.position = Vector2(865, 510) if command.destination == "enter" else Vector2(70, 510)
			actor.velocity = Vector2.ZERO
			await get_tree().physics_frame
			await get_tree().physics_frame
		"enter", "return":
			var result := NetworkManager.request_enter_region(&"sewer_gate", &"sewer_region") if action == "enter" \
				else NetworkManager.request_escape_at_point(&"sewer_entrance")
			var destination: StringName = &"adventure:sewer_region" if action == "enter" else &"settlement"
			# late_item_reply: the held reply is released only after the world (and its revision) changed.
			var late := bool(command.get("late_item_reply", false))
			if late and not _hold_open:
				_fail("late_item_reply needs a held item reply")
				return
			if _hold_open and not late and not await _resume_pending_item():
				_fail("item request did not settle during world transition")
				return
			if not result.success or not await _wait(func() -> bool: return _ready_world() and SceneRouter.current_world_id() == destination):
				_fail("world transition failed: %s" % result.message)
				return
			if late:
				var player := GameSession.get_local_player()
				if not await _resume_pending_item() or player.inventory.count(&"berry") != _held_berries - 1:
					_fail("a reply released after the world changed did not settle exactly once: berries %d, had %d, release=%s" % [
						player.inventory.count(&"berry"), _held_berries, _hold.get("release", {})])
					return
		"remember":
			var actor := _actor(target)
			_remembered[target] = actor.get_instance_id() if actor != null else 0
		"kill":
			var peer := NetworkManager.peer_id_for_player(target)
			var actor := NetworkManager.authoritative_actor(peer)
			var old_id := actor.get_instance_id() if actor != null else 0
			if actor == null:
				_fail("missing lethal damage target")
				return
			actor.health.invulnerable_remaining = 0.0
			var damage := DamageContext.new(10000.0, &"roster_probe", null, &"environment")
			damage.can_be_evaded = false
			actor.health.receive_damage(damage)
			if not await _wait(func() -> bool:
				var current := NetworkManager.authoritative_actor(peer)
				return current != null and current.get_instance_id() != old_id
			):
				_fail("production death did not respawn an authoritative actor")
				return
		"assert_replaced":
			if not await _wait(func() -> bool: return _actor(target) != null and _actor(target).get_instance_id() != _remembered.get(target, 0)):
				_fail("death did not replace presentation actor")
				return
		"repeat_arrival":
			for peer in NetworkManager.players:
				NetworkManager._broadcast_world_arrival(peer)
				NetworkManager._broadcast_world_arrival(peer)
		"invalid_roster":
			var manager := _manager()
			var peer := NetworkManager.local_peer_id()
			var old := manager.get_actor(peer)
			var assignment := NetworkManager.world_assignment_for_peer(peer)
			var wrong := PlayerWorldAssignment.from_payload(assignment.to_payload())
			wrong.session_id = "retired-session"
			manager._on_world_roster_player_received(peer, wrong, Vector2(999, 999))
			wrong = PlayerWorldAssignment.from_payload(assignment.to_payload())
			wrong.player_id = &"player_00000000000000000000000000000000"
			manager._on_world_roster_player_received(peer, wrong, Vector2(999, 999))
			manager._on_world_roster_player_received(peer, assignment, Vector2.INF)
			if manager.get_actor(peer) != old or old.position == Vector2(999, 999):
				_fail("invalid roster changed the actor")
				return
		"disconnect", "quit":
			if _gui_mode and NetworkManager.is_multiplayer_active():
				if not await _click(app.multiplayer_panel.disconnect_button):
					_fail("Disconnect did not receive GUI input")
					return
			else:
				app._leave_game()
			if _hold_open:
				# Ending the session must close the hold and drop the reply: it belongs to that session.
				var service := _item_service()
				var closed := await _wait(func() -> bool:
					return not service.inbound_hold_open() and service.held_inbound_kinds().is_empty())
				_hold["discarded_at_session_end"] = service.inbound_discarded_count()
				_hold["open_after_session_end"] = service.inbound_hold_open()
				_hold["held_after_session_end"] = service.held_inbound_kinds()
				_end_hold("disconnect")
				if not closed:
					_fail("a held item reply survived the end of its session")
					return
			if not await _wait(_menu_clean):
				_fail("scene cleanup failed")
				return
			_expect_item_windows = false
			if action == "quit":
				var retiring := app
				app = null
				SceneRouter.register_world_layer(null)
				retiring.queue_free()
				await get_tree().process_frame
				await get_tree().process_frame
				var coordinator := get_tree().root.get_node_or_null(NodePath(String(EnvironmentLoadCoordinator.NODE_NAME))) as EnvironmentLoadCoordinator
				if coordinator != null and not await _wait(func() -> bool: return coordinator.pending_path_count() == 0):
					_fail("resource loads did not drain")
					return
				await _write("pass")
				print("PLAYER ROSTER PROBE PASS %s" % role)
				if _gui_mode:
					print("SESSION LIFECYCLE PROBE PASS %s" % role)
				_failed = true
				# Let this command coroutine release its captures before tree teardown.
				get_tree().call_deferred("quit", 0)
				return
		_:
			_fail("unknown action %s" % action)
			return
	if GameSession.get_local_player_id() != _player_id:
		_fail("persistent local identity changed")
		return
	if _gui_mode and FileAccess.get_file_as_string("user://local_player_profile.json").sha256_text() != _profile_hash:
		_fail("lifecycle actions changed the persisted local Profile v1")
		return
	if not _save_hash.is_empty() and FileAccess.get_file_as_string(SaveManager.SAVE_PATH).sha256_text() != _save_hash:
		_fail("lifecycle actions changed the original Save file")
		return
	await _write("pass")
	_busy = false

func _roster_issue(command: Dictionary) -> String:
	var manager := _manager()
	if not _ready_world() or manager == null or SceneRouter.current_world_id() != StringName(command.world):
		return "presentation world not ready"
	var actual: Array[String] = []
	for peer in manager._actors:
		var actor := manager.get_actor(peer)
		if actor == null or not actor.is_visible_in_tree() or actor.process_mode == Node.PROCESS_MODE_DISABLED:
			return "hidden/stopped actor %d" % peer
		if actor.is_simulation_authority() or actor.simulation_enabled or not actor.presentation_enabled \
				or actor.world_id != manager.world_id or actor.player_state() != GameSession.get_player(peer) \
				or actor.input.local_input_enabled != (peer == NetworkManager.local_peer_id()):
			return "presentation authority/identity/world mismatch"
		var visual := actor.player_visual().get_node("PlayerAnimationPresenter") as PlayerAnimationPresenter
		var hurtbox := actor.get_node("Hurtbox") as HurtboxComponent
		if visual == null or not visual.sprite.visible or hurtbox.monitoring or hurtbox.monitorable:
			return "visual missing or presentation damage enabled"
		actual.append(String(GameSession.get_player_id(peer)))
	var expected: Array = command.expected.duplicate()
	actual.sort()
	expected.sort()
	if actual != expected:
		return "presentation roster actual=%s expected=%s" % [actual, expected]
	var count := 0
	for child in manager.get_parent().get_children():
		if child is PlayerActor:
			count += 1
	if count != expected.size():
		return "duplicate/unregistered presentation actor"
	if NetworkManager.is_server():
		var root := app.get_node("ServerWorldRoot") as ServerWorldRoot
		for id in root.world_ids():
			var runtime := root.runtime(id)
			var peers := GameSession.peer_ids_in_world(id)
			if runtime.player_manager()._actors.size() != peers.size():
				return "authoritative runtime roster differs from canonical world"
			for peer in peers:
				var actor := runtime.player_manager().get_actor(peer)
				if actor == null or not actor.is_simulation_authority() or actor.presentation_enabled or actor == manager.get_actor(peer):
					return "authoritative/presentation actor separation failed"
	return ""

func _manager() -> PlayerSpawnManager:
	return app.world_layer.get_child(0).get_node("PlayerSpawnManager") as PlayerSpawnManager if app != null and app.world_layer.get_child_count() == 1 else null

func _talk_key() -> StringName:
	return AchievementConditionDefinition.make_key(QuestObjectiveDefinition.ObjectiveType.TALK_TO_NPC, &"")

func _actor(id: StringName) -> PlayerActor:
	var manager := _manager()
	var peer := NetworkManager.peer_id_for_player(id)
	if peer <= 0 and id == GameSession.get_local_player_id():
		peer = GameSession.get_local_peer_id()
	return manager.get_actor(peer) if manager != null and not id.is_empty() else null

func _ready_world() -> bool:
	return not app.menu.visible and NetworkManager.is_local_world_ready() and _manager() != null

func _offline_ready() -> bool:
	return not NetworkManager.is_multiplayer_active() and NetworkManager.is_authoritative_simulation() \
		and GameSession.phase == GameSession.Phase.SETTLEMENT and not app.menu.visible \
		and SceneRouter.current_world_id() == &"settlement" and _manager() != null \
		and _actor(_player_id) != null and _actor(_player_id).is_simulation_authority() \
		and app.get_node("UILayer/GameHUD").visible

func _menu_clean() -> bool:
	var hud := app.get_node("UILayer/GameHUD")
	var items: InventoryPresenter = hud.inventory_presenter
	return NetworkManager.state == NetworkManager.ConnectionState.OFFLINE \
		and NetworkManager.players.is_empty() and NetworkManager.world_ready_peers.is_empty() \
		and NetworkManager.peer_to_player.is_empty() and NetworkManager.player_to_peer.is_empty() \
		and NetworkManager._pending_world_transitions.is_empty() and NetworkManager._spawn_assignments.is_empty() \
		and NetworkManager._replication_ready_after_msec.is_empty() and NetworkManager._returning_peers.is_empty() \
		and not NetworkManager._received_session_snapshot and not NetworkManager._received_private_player_state \
		and not NetworkManager._received_world_assignment and not NetworkManager._received_spawn_assignment \
		and GameSession.phase == GameSession.Phase.MENU and GameSession.session_id.is_empty() \
		and GameSession.players.size() == 1 and GameSession.get_local_player_id() == _player_id \
		and GameSession.adventure.active_session == null and GameSession._adventure_sessions_by_world.is_empty() \
		and SceneRouter.current_world_id().is_empty() and SceneRouter._assignment_session_id.is_empty() \
		and SceneRouter._assignment_revision == 0 and not app._menu_transition_pending \
		and app.get_node("ServerWorldRoot").runtime_count() == 0 \
		and app.menu.visible and app.world_layer.get_child_count() == 0 and not hud.visible \
		and hud.bound_player == null and not get_tree().paused \
		and not items.inventory_window.visible and not items.equipment_window.visible and not items.tooltip.visible \
		and items._state == null and items._pending_item_type == -1 and items._pending_sequence == -1 \
		and not items.inventory_window._pending and _item_service()._pending_item_types.is_empty() \
		and not _item_service().inbound_hold_open() and _item_service().held_inbound_kinds().is_empty() \
		and not app.new_game_button.disabled and not app.load_game_button.disabled \
		and not app.multiplayer_panel.host_button.disabled and not app.multiplayer_panel.host_saved_button.disabled \
		and not app.multiplayer_panel.join_button.disabled and app.multiplayer_panel.disconnect_button.disabled

func _item_service() -> PlayerItemReplicationService:
	return get_tree().get_first_node_in_group(&"player_item_replication_service") as PlayerItemReplicationService

func _slot_context() -> Dictionary:
	var player := GameSession.player
	var world := GameSession.get_peer_world(NetworkManager.local_peer_id())
	return {"stamp": _stamp(), "item_state_revision": player.item_state_revision if player != null else -1,
		"world": String(world.world_id) if world != null else "", "world_revision": world.revision if world != null else -1,
		"berries": player.inventory.count(&"berry") if player != null else -1,
		"pending": app.get_node("UILayer/GameHUD").inventory_presenter.inventory_window._pending,
		"hold_open": _hold_open, "session_id": GameSession.session_id}

## Every inventory, protected or equipment slot whose content differs, with both sides.
static func _slot_differences(before: Dictionary, after: Dictionary) -> Array:
	var result: Array = []
	for section in ["inventory", "protected", "equipment"]:
		var old: Variant = before.get(section, {})
		var new: Variant = after.get(section, {})
		if section != "equipment":
			if old.get("capacity") != new.get("capacity"):
				result.append({"section": section, "capacity": [old.get("capacity"), new.get("capacity")]})
			old = _slots_by_index(old)
			new = _slots_by_index(new)
		var keys: Array = (old as Dictionary).keys()
		for key in (new as Dictionary).keys():
			if not keys.has(key):
				keys.append(key)
		for key in keys:
			if old.get(key) != new.get(key):
				result.append({"section": section, "slot": key, "remembered": old.get(key), "now": new.get(key)})
	return result

static func _slots_by_index(layout: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	for cell in layout.get("slots", []):
		result[str(cell.get("index"))] = cell.get("stack")
	return result

func _slot_layout(player: PlayerState) -> Dictionary:
	return {"inventory": player.inventory.to_slot_dict(), "protected": player.protected_inventory.to_slot_dict(), "equipment": player.equipment.to_dict()}

func _gear_stats(player: PlayerState) -> Dictionary:
	var gear: EquipmentWindow = app.get_node("UILayer/GameHUD").inventory_presenter.equipment_window
	var values := {}
	for stat_id in gear._stat_values:
		values[stat_id] = player.stats.value(stat_id)
	return values

func _unique_item_instances(player: PlayerState) -> bool:
	var seen := {}
	for stack in player.inventory.stacks() + player.protected_inventory.stacks() + player.equipment.all_equipped():
		if stack.instance_id.is_empty():
			continue
		if seen.has(stack.instance_id):
			return false
		seen[stack.instance_id] = true
	return true

func _slot_rpc(command: Dictionary) -> bool:
	var service := _item_service()
	if service == null or NetworkManager.is_server():
		return false
	var player := GameSession.get_local_player()
	var before := _slot_layout(player)
	var revision := player.item_state_revision
	var action := int(command.get("slot_action", PlayerItemCommandService.SlotAction.MOVE))
	var from := int(command.get("from", 0))
	var to := int(command.get("to", 17))
	var amount := int(command.get("amount", 0))
	var failure := String(command.get("reject", ""))
	var intent := service.make_slot_intent(action, PlayerItemCommandService.SlotInventory.MAIN, from, to, amount)
	if intent.is_empty():
		return false
	match failure:
		"owner": intent.owner_player_id = String(command.player)
		"session": intent.session_id = "retired-session"
		"revision": intent.revision -= 1
		"instance": intent.source.instance_id = "forged-instance"
		"replay": intent = _previous_slot_intent.duplicate(true)
		"world": intent = _prepared_slot_intent.duplicate(true)
	var sequence: int = intent.sequence
	var replies: Array[Dictionary] = []
	var receive := func(received_sequence: int, success: bool, message: String) -> void:
		if received_sequence == sequence:
			replies.append({"success": success, "message": message})
	service.slot_result.connect(receive)
	# Deliberately exercise the real ENet authority boundary, including forged intents.
	service._request_slot_command.rpc_id(1, intent)
	var replied := await _wait(func() -> bool: return not replies.is_empty())
	service.slot_result.disconnect(receive)
	if not replied:
		return false
	if not failure.is_empty():
		return not replies[0].success and player.item_state_revision == revision and _slot_layout(player) == before \
			and (failure != "replay" or String(replies[0].message).contains("sequence")) \
			and (failure != "world" or String(replies[0].message).contains("world"))
	_previous_slot_intent = intent.duplicate(true)
	if not replies[0].success or player.item_state_revision != revision + 1 or _slot_layout(player) == before:
		return false
	var expected := InventoryModel.new(before.inventory.capacity, Callable(ContentRegistry, "get_item"))
	var instances: Dictionary[String, String] = {}
	var layout := SaveData.inventory_layout(before.inventory, expected.definition_resolver, instances, "slot test")
	if not layout.success or not expected.initialize_slots(layout.slots).success:
		return false
	var result: CommandResult
	match action:
		PlayerItemCommandService.SlotAction.MOVE: result = expected.move_slot(from, to)
		PlayerItemCommandService.SlotAction.SWAP: result = expected.swap_slots(from, to)
		PlayerItemCommandService.SlotAction.MERGE: result = expected.merge_slots(from, to)
		PlayerItemCommandService.SlotAction.SPLIT: result = expected.split_stack(from, to, amount)
		PlayerItemCommandService.SlotAction.SORT: result = expected.sort_slots()
	return result != null and result.success and player.inventory.to_slot_dict() == expected.to_slot_dict()

func _visible_loot_manager() -> LootSpawnManager:
	if app.world_layer.get_child_count() != 1:
		return null
	return app.world_layer.get_child(0).get_node_or_null("LootSpawnManager") as LootSpawnManager

func _slot_ui(command: Dictionary) -> bool:
	var offline := not NetworkManager.is_multiplayer_active()
	_slot_stage = "fixture runs on a client or offline, not on the Host"
	if NetworkManager.is_server():
		return false
	var presenter: InventoryPresenter = app.get_node("UILayer/GameHUD").inventory_presenter
	var bag := presenter.inventory_window
	if not bag.visible:
		await _item_key(KEY_I)
	_slot_stage = "bag window open (visible=%s) and its consumable tab clickable" % bag.visible
	if not bag.visible or not await _click(bag.tab_buttons[InventoryWindow.Tab.CONSUMABLE]):
		return false
	var player := GameSession.get_local_player()
	var from := int(command.get("from", 0))
	var to := int(command.get("to", 4))
	var world_drop: bool = command.get("world_drop", false)
	var source := player.inventory.get_slot(from)
	_slot_stage = "precondition: model slot %d filled=%s, its view filled=%s, model slot %d empty=%s, revision=%d" % [
		from, source != null, bag.slots[from].stack != null, to, player.inventory.get_slot(to) == null, player.item_state_revision]
	if source == null or bag.slots[from].stack == null or (not world_drop and player.inventory.get_slot(to) != null):
		return false
	var before := _slot_layout(player)
	var revision := player.item_state_revision
	var origin := bag.slots[from].get_global_rect().get_center()
	var destination := Vector2(5, 5) if world_drop else bag.slots[to].get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = origin
	motion.global_position = origin
	get_viewport().push_input(motion, true)
	var button := InputEventMouseButton.new()
	button.position = origin
	button.global_position = origin
	button.button_index = MOUSE_BUTTON_LEFT
	button.button_mask = MOUSE_BUTTON_MASK_LEFT
	button.pressed = true
	get_viewport().push_input(button, true)
	var previous := origin
	for position: Vector2 in [origin + Vector2(15, 0), destination]:
		motion = InputEventMouseMotion.new()
		motion.position = position
		motion.global_position = position
		motion.relative = position - previous
		motion.button_mask = MOUSE_BUTTON_MASK_LEFT
		get_viewport().push_input(motion, true)
		await get_tree().process_frame
		previous = position
	button = button.duplicate() as InputEventMouseButton
	button.position = destination
	button.global_position = destination
	button.button_mask = 0
	button.pressed = false
	get_viewport().push_input(button, true)
	var sequence := presenter._pending_sequence
	_slot_stage = "drag gesture became a pending request: sequence=%d pending=%s sort_disabled=%s status='%s' origin=%s destination=%s" % [
		sequence, bag._pending, bag._sort.disabled, bag._status.text, origin, destination]
	if sequence <= 0 or not bag._pending or not bag._sort.disabled:
		return false
	_slot_stage = "no local prediction while the request is pending"
	if not offline and (_slot_layout(player) != before or bag.slots[from].stack == null \
			or (not world_drop and bag.slots[to].stack != null)):
		return false
	# A second gesture and an older result must not replace the pending action.
	bag._request_sort()
	presenter._on_slot_result(sequence - 1, false, "old response")
	_slot_stage = "a second gesture and an older result leave the pending request alone: pending=%d expected=%d status='%s' next_local=%d selected=%d" % [
		presenter._pending_sequence, sequence, bag._status.text, PlayerItemReplicationService._next_local_sequence, bag.selected_slot]
	if presenter._pending_sequence != sequence or bag._status.text != "INVENTORY_WAITING_UPDATE" \
			or PlayerItemReplicationService._next_local_sequence != sequence or bag.selected_slot != from:
		return false
	_slot_stage = "the Host's result for sequence %d arrives within 10 s (revision still %d, was %d)" % [
		sequence, player.item_state_revision, revision]
	var asked_msec := Time.get_ticks_msec()
	if not await _wait(func() -> bool: return presenter._pending_sequence == -1):
		_slot_stage += "; still pending, revision now %d" % player.item_state_revision
		return false
	_slot_stage = "state when the result arrived (%d ms): pending=%s status='%s' revision=%d (was %d, a success adds 1) from_filled=%s to_filled=%s" % [
		Time.get_ticks_msec() - asked_msec, bag._pending, bag._status.text, player.item_state_revision, revision,
		player.inventory.get_slot(from) != null, player.inventory.get_slot(to) != null]
	if command.get("reject", false):
		return not bag._pending and player.item_state_revision == revision and _slot_layout(player) == before \
			and bag.slots[from].stack != null and bag.slots[to].stack == null and bag.selected_slot == from \
			and bag._status.text == "INVENTORY_WAIT_WORLD"
	if world_drop:
		var manager := _visible_loot_manager()
		if manager == null or not await _wait(func() -> bool: return manager.entity_ids().size() == 1):
			return false
		var loot := manager.get_loot(manager.entity_ids()[0])
		return not bag._pending and bag._status.text.is_empty() and player.item_state_revision == revision + 1 \
			and player.inventory.get_slot(from) == null and bag.slots[from].stack == null \
			and loot != null and loot.stack.to_dict() == source.to_dict()
	var moved := player.inventory.get_slot(to)
	return not bag._pending and bag._status.text.is_empty() and player.item_state_revision == revision + 1 \
		and player.inventory.get_slot(from) == null and moved != null and moved.to_dict() == source.to_dict() \
		and bag.slots[from].stack == null and bag.slots[to].stack != null \
		and bag.slots[to].stack.to_dict() == source.to_dict()

func _reject_foreign_equip(instance_id: String) -> bool:
	if NetworkManager.is_server():
		return false
	var service := _item_service()
	var player := GameSession.get_local_player()
	var before := _slot_layout(player)
	var replies: Array[bool] = []
	var receive := func(success: bool, _message: String) -> void: replies.append(success)
	service.equip_result.connect(receive)
	var sent := service.request_equip(instance_id)
	var rejected := sent and await _wait(func() -> bool: return not replies.is_empty()) and not replies[0]
	service.equip_result.disconnect(receive)
	return rejected and _slot_layout(player) == before

func _craft_field_gear(action: String, sequence_offset: int) -> bool:
	var service := get_tree().get_first_node_in_group(&"settlement_replication_service") as SettlementReplicationService
	var player := GameSession.get_local_player()
	var storage := GameSession.settlement.storage
	if service == null or NetworkManager.is_server():
		return false
	var race := action == "field_gear_race"
	var replay := action == "field_gear_replay"
	if not race and not await _wait(func() -> bool:
		return storage.count(&"moss_fiber") >= 2 and storage.count(&"rusty_scrap") >= 1
	):
		return false
	var revision := player.item_state_revision
	var before := _slot_layout(player)
	var inputs := storage.to_slot_dict()
	var moss := storage.count(&"moss_fiber")
	var scrap := storage.count(&"rusty_scrap")
	var replies: Array[CommandResult] = []
	var receive := func(success: bool, message: String) -> void: replies.append(CommandResult.make(success, message))
	service.craft_result.connect(receive)
	if replay:
		service._request_craft.rpc_id(1, &"field_gear_recipe", _field_gear_sequence + sequence_offset)
	elif role == "B" or not NetworkManager.is_multiplayer_active():
		var hud := app.get_node("UILayer/GameHUD")
		if not LocalInputContext.is_gameplay_blocked():
			service.craft_result.disconnect(receive)
			return false
		var craft_button: Button = hud.craft_buttons.get(&"field_gear_recipe")
		if craft_button == null or not await _click_hud(craft_button):
			service.craft_result.disconnect(receive)
			return false
		_field_gear_sequence = SettlementReplicationService._next_local_sequence
	else:
		service.request_craft(&"field_gear_recipe")
		_field_gear_sequence = SettlementReplicationService._next_local_sequence
	var received := await _wait(func() -> bool: return replies.size() == 1)
	service.craft_result.disconnect(receive)
	if not received:
		return false
	_field_gear_won = replies[0].success
	if replay or race and not _field_gear_won:
		return not _field_gear_won and player.item_state_revision == revision and _slot_layout(player) == before \
			and (not replay or (replies[0].message.contains("stale sequence") and storage.to_slot_dict() == inputs))
	if not _field_gear_won:
		print("Field gear crafting rejected: ", replies[0].message)
		return false
	return await _wait(func() -> bool:
		return player.item_state_revision == revision + 1 and player.inventory.count(&"leaf_hat") == 1 \
			and player.inventory.count(&"acorn_necklace") == 1 and player.inventory.count(&"seed_ring") == 1 \
			and storage.count(&"moss_fiber") == (0 if race else moss - 2) \
			and storage.count(&"rusty_scrap") == (0 if race else scrap - 1)
	)

func _item_ui(command: Dictionary) -> bool:
	var items: InventoryPresenter = app.get_node("UILayer/GameHUD").inventory_presenter
	var bag := items.inventory_window
	var gear := items.equipment_window
	var player := GameSession.get_local_player()
	var action := String(command.operation)
	var item_id := StringName(command.get("item", "leaf_vest" if action != "use" else "berry"))
	var definition := ContentRegistry.get_item(item_id) as EquipmentDefinition
	var gear_slot := definition.equipment_slot if definition != null else EquipmentDefinition.EquipmentSlot.BODY
	var stat_id := StringName(command.get("stat", "defense"))
	var target: ItemSlotView
	var instance_id := ""
	if action == "unequip":
		if not gear.visible:
			await _item_key(KEY_P)
		target = gear.slot_views[gear_slot]
	else:
		if not bag.visible:
			await _item_key(KEY_I)
		var tab := InventoryWindow.Tab.EQUIPMENT if action == "equip" else InventoryWindow.Tab.CONSUMABLE
		if not bag.visible or not await _click(bag.tab_buttons[tab]):
			return false
		if not await _wait(func() -> bool:
			return bag.slots.any(func(view: ItemSlotView) -> bool: return view.stack != null and view.stack.item_id == item_id)
		):
			return false
		for view in bag.slots:
			if view.stack != null and view.stack.item_id == item_id:
				target = view
				break
	if target == null or target.stack == null:
		return false
	var before := _slot_layout(player)
	var revision := player.item_state_revision
	var berry_count := player.inventory.count(&"berry")
	instance_id = target.stack.instance_id
	if action != "use" and instance_id.is_empty():
		return false
	if not await _click(target):
		return false
	var projected: StatBlock
	if action == "equip":
		projected = player.preview_equipment_stats(target.stack)
		if projected == null or not items.tooltip.body_label.text.contains(LocalizationManager.text("ITEM_TOOLTIP_CHANGE_HEADER")):
			return false
	var hold_response := bool(command.get("hold_response", false))
	var delay_response := hold_response or bool(command.get("delay_response", false))
	if delay_response:
		# The Host's reply is held where it arrives. The transport keeps polling: the connection, the
		# other players' snapshots and every other message go on as usual.
		if not _item_service().hold_inbound_for_validation():
			return false
		_begin_hold("inbound_hold")
		_held_berries = berry_count
	var event := InputEventMouseButton.new()
	event.position = target.get_global_rect().get_center()
	event.global_position = event.position
	event.button_index = MOUSE_BUTTON_LEFT
	event.double_click = true
	event.button_mask = MOUSE_BUTTON_MASK_LEFT
	event.pressed = true
	get_viewport().push_input(event, true)
	var up := event.duplicate() as InputEventMouseButton
	up.button_mask = 0
	up.pressed = false
	up.double_click = false
	get_viewport().push_input(up, true)
	if not NetworkManager.is_authoritative_simulation():
		var sequence := PlayerItemReplicationService._next_local_sequence
		var locked := items._pending_item_type >= 0 and bag._pending and _slot_layout(player) == before
		get_viewport().push_input(event, true)
		get_viewport().push_input(up, true)
		locked = locked and PlayerItemReplicationService._next_local_sequence == sequence
		if delay_response:
			var changed_tab := await _click(bag.tab_buttons[InventoryWindow.Tab.QUEST])
			# Wait until the reply is actually in hand, so "still pending" below is a statement about
			# a reply that arrived and was not applied, not about one that is still on its way.
			var arrived := await _wait(func() -> bool: return _item_service().held_inbound_kinds().has("command_result"))
			await get_tree().create_timer(0.2).timeout
			_hold["held_kinds"] = _item_service().held_inbound_kinds()
			locked = locked and changed_tab and arrived and bag._pending and player.item_state_revision == revision and _slot_layout(player) == before
			if not hold_response or not locked:
				_release_hold("delay elapsed" if locked else "the request did not lock")
		if not locked:
			print("Item GUI did not lock or submitted twice: pending=%s seq=%s->%s revision=%s->%s status=%s" % [
				bag._pending, sequence, PlayerItemReplicationService._next_local_sequence, revision, player.item_state_revision, bag._status.text])
			return false
	if hold_response:
		return true
	if not await _wait(func() -> bool: return items._pending_item_type == -1):
		return false
	if command.get("reject", false):
		return not bag._pending and player.item_state_revision == revision and _slot_layout(player) == before \
			and bag._status.text == "INVENTORY_WAIT_WORLD"
	if bag._pending or player.item_state_revision != revision + 1:
		return false
	match action:
		"equip":
			var equipped := player.equipment.equipped(gear_slot)
			return equipped != null and equipped.instance_id == instance_id and equipped.durability == int(command.get("durability", 37)) \
				and gear.slot_views[gear_slot].stack.instance_id == instance_id \
				and player.stats.value(stat_id) == float(command.get("value", 2.0)) \
				and player.stats.value(stat_id) == projected.value(stat_id) \
				and gear._stat_values[stat_id].text == "%.1f" % player.stats.value(stat_id)
		"unequip":
			return player.equipment.equipped(gear_slot) == null and gear.slot_views[gear_slot].stack == null \
				and player.inventory.stacks().any(func(stack: ItemStack) -> bool: return stack.instance_id == instance_id) \
				and player.stats.value(&"defense") == 0.0
		"use": return player.inventory.count(&"berry") == berry_count - 1
	return false

func _resume_pending_item() -> bool:
	var items: InventoryPresenter = app.get_node("UILayer/GameHUD").inventory_presenter
	var was_pending := items.inventory_window._pending
	_release_hold("resume")
	return was_pending and await _wait(func() -> bool:
		return _ready_world() and items._state == GameSession.get_local_player() and not items.inventory_window._pending
	)

func _check_equipped_display() -> bool:
	var items: InventoryPresenter = app.get_node("UILayer/GameHUD").inventory_presenter
	var gear := items.equipment_window
	if not gear.visible:
		await _item_key(KEY_P)
	var player := GameSession.get_local_player()
	if not gear.visible or items._state != player or items.inventory_window._pending or not _unique_item_instances(player):
		return false
	for item_id in [&"leaf_hat", &"acorn_necklace", &"seed_ring"]:
		var definition := ContentRegistry.get_item(item_id) as EquipmentDefinition
		var equipped := player.equipment.equipped(definition.equipment_slot)
		var view := gear.slot_views[definition.equipment_slot]
		if equipped == null or equipped.item_id != item_id or view.stack == null \
				or view.stack.instance_id != equipped.instance_id or view.stack.durability != equipped.durability \
				or not gear._durability[definition.equipment_slot].text.contains(str(equipped.durability)):
			return false
	for stat_id in gear._stat_values:
		if gear._stat_values[stat_id].text != "%.1f" % player.stats.value(stat_id):
			return false
	return true

func _item_windows_visible() -> bool:
	var items: InventoryPresenter = app.get_node("UILayer/GameHUD").inventory_presenter
	return items.get_instance_id() == _item_presenter_id and items.inventory_window.visible \
		and items.equipment_window.visible and items._state == GameSession.get_local_player()

func _item_snapshot() -> Dictionary:
	var player := GameSession.get_local_player()
	return {"inventory": player.inventory.to_array(), "protected": player.protected_inventory.to_array(), "equipment": player.equipment.to_dict()}

func _set_input_windows(command: Dictionary) -> bool:
	var items: InventoryPresenter = app.get_node("UILayer/GameHUD").inventory_presenter
	var bag := bool(command.bag)
	var gear := bool(command.gear)
	var connection := NetworkManager.state
	var session := GameSession.session_id
	if command.get("escape", false):
		await _item_key(KEY_ESCAPE)
	else:
		var focus := get_viewport().gui_get_focus_owner()
		if focus != null:
			focus.release_focus()
		if items.inventory_window.visible != bag:
			await _item_key(KEY_I)
		if items.equipment_window.visible != gear:
			await _item_key(KEY_P)
	return items.inventory_window.visible == bag and items.equipment_window.visible == gear \
		and LocalInputContext.is_gameplay_blocked() == (bag or gear) and not get_tree().paused \
		and NetworkManager.state == connection and GameSession.session_id == session

func _check_blocked_storage() -> bool:
	var player := GameSession.get_local_player()
	var service := _item_service()
	if not LocalInputContext.is_gameplay_blocked() or service == null or player.inventory.count(&"berry") == 0:
		return false
	var carried := player.inventory.count(&"berry")
	var storage := GameSession.settlement.storage
	var stored := storage.count(&"berry")
	var results: Array[bool] = []
	var receive := func(success: bool, _message: String) -> void: results.append(success)
	service.transfer_result.connect(receive)
	service.request_transfer(PlayerItemCommandService.TransferDirection.DEPOSIT, &"berry", 1)
	var deposited := await _wait(func() -> bool:
		return results == [true] and player.inventory.count(&"berry") == carried - 1 and storage.count(&"berry") == stored + 1
	)
	var restored := false
	if deposited:
		service.request_transfer(PlayerItemCommandService.TransferDirection.WITHDRAW, &"berry", 1)
		restored = await _wait(func() -> bool:
			return results == [true, true] and player.inventory.count(&"berry") == carried and storage.count(&"berry") == stored
		)
	service.transfer_result.disconnect(receive)
	return restored and LocalInputContext.is_gameplay_blocked()

func _probe_key(physical: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = physical
	event.physical_keycode = physical
	event.pressed = pressed
	if physical == KEY_SHIFT:
		event.location = KEY_LOCATION_LEFT
	_key_trace = "%s:%d:%s:%s" % [role, _sequence, OS.get_keycode_string(physical), "down" if pressed else "up"]
	_key_trace_frame = Engine.get_process_frames()
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func _tap_probe_key(physical: Key) -> void:
	_probe_key(physical, true)
	await get_tree().process_frame
	_probe_key(physical, false)
	await get_tree().process_frame

func _check_blocked_edges() -> bool:
	var actor := _actor(_player_id)
	if actor == null or not LocalInputContext.is_gameplay_blocked():
		return false
	var leaked: Array[bool] = []
	var edge := func() -> void: leaked.append(true)
	var dodge := func(_direction: float) -> void: leaked.append(true)
	var signals := [actor.input.jump_requested, actor.input.attack_requested,
		actor.input.interact_requested, actor.input.quick_item_requested]
	for input_signal: Signal in signals:
		input_signal.connect(edge)
	actor.input.dodge_requested.connect(dodge)
	var focus := get_viewport().gui_get_focus_owner()
	if focus != null:
		focus.release_focus()
	for name in ["jump", "attack", "dodge", "interact", "quick"]:
		_probe_key(INPUT_KEYS[name], true)
		await get_tree().process_frame
		_probe_key(INPUT_KEYS[name], false)
	for input_signal: Signal in signals:
		input_signal.disconnect(edge)
	actor.input.dodge_requested.disconnect(dodge)
	return leaked.is_empty() and actor.input.move_vector == Vector2.ZERO

func _check_authoritative_input(player_id: StringName, command: Dictionary) -> bool:
	if not NetworkManager.is_authoritative_simulation() \
			or (command.get("held_right", false) and not Input.is_action_pressed(&"move_right")):
		return false
	var peer := GameSession.get_local_peer_id() if player_id == _player_id or player_id.is_empty() else NetworkManager.peer_id_for_player(player_id)
	var actor := NetworkManager.authoritative_actor(peer)
	if actor == null or not actor.is_simulation_authority():
		return false
	var actor_id := actor.get_instance_id()
	if not _input_edges.has(actor_id):
		var edges := [0, 0, 0]
		_input_edges[actor_id] = edges
		actor.input.jump_requested.connect(func() -> void: edges[0] += 1)
		actor.input_buffer.attack_executed.connect(func(_sequence: int, _facing: float) -> void: edges[1] += 1)
		actor.input_buffer.dodge_executed.connect(func(_sequence: int, _direction: float) -> void: edges[2] += 1)
	var direction := float(command.get("axis", 0))
	if not await _wait(func() -> bool:
		_record_authoritative_input(actor)
		var axis_matches := actor.input.move_vector == Vector2.ZERO
		if not is_zero_approx(direction):
			# A slow runner can sample after the actor reaches a collider. Measure
			# the authoritative displacement from before the key press instead.
			var displacement := actor.position.x - float(command.from_x)
			axis_matches = actor.input.move_axis * direction > 0.5 and displacement * direction > 5.0
		return axis_matches and _input_sample.sequence > int(command.get("after", -2)) \
			and _input_sample.jump >= int(command.get("jump", 0)) \
			and _input_sample.attack >= int(command.get("attack", -1)) \
			and _input_sample.dodge >= int(command.get("dodge", -1)) \
			and _input_sample.attack_executed >= int(command.get("attack_executed", 0)) \
			and _input_sample.dodge_executed >= int(command.get("dodge_executed", 0)) \
			and (not command.get("ready_action", false) or (actor.combat_action.is_idle() and actor.is_on_floor())) \
			and (not is_zero_approx(direction) or absf(actor.velocity.x) < 0.01)
	):
		return false
	if is_zero_approx(direction):
		var stopped_x := actor.position.x
		var rested := _input_sample.duplicate()
		var rest_started := Time.get_ticks_msec()
		await get_tree().create_timer(0.1).timeout
		_record_authoritative_input(actor)
		var still := actor.input.move_vector == Vector2.ZERO and absf(actor.velocity.x) < 0.01 \
			and is_equal_approx(actor.position.x, stopped_x)
		if not still:
			# Diagnostics only: the sample that said "at rest", and what was different 0.1 s later.
			# Where every other authoritative player in that world stands: bodies that overlap push each
			# other apart a fraction of a pixel per tick, with no velocity.
			var others: Array[Dictionary] = []
			for other_peer: int in NetworkManager.players:
				var other := NetworkManager.authoritative_actor(other_peer)
				if other != null and other != actor and other.world_id == actor.world_id:
					others.append({"peer": other_peer, "x": other.position.x, "y": other.position.y,
						"distance_x": other.position.x - actor.position.x, "velocity": str(other.velocity)})
			_input_sample["rest_check"] = {"at_rest": rested, "stopped_x": stopped_x, "x_after": actor.position.x,
				"moved": actor.position.x - stopped_x, "waited_msec": Time.get_ticks_msec() - rest_started,
				"other_players": others}
		return still
	return true

func _record_authoritative_input(actor: PlayerActor) -> void:
	var state := actor.player_state()
	var effect: ActiveEffect = state.effects.active_effects.get(&"quick_paws")
	var edges := _input_edges[actor.get_instance_id()]
	_input_sample = {"sequence": actor.network._last_received_sequence, "jump": edges[0],
		"attack_executed": edges[1], "dodge_executed": edges[2],
		"attack": actor.network_combat._last_server_sequence, "dodge": actor.network_dodge._last_server_sequence,
		"axes": str(actor.input.move_vector), "x": actor.position.x,
		"position": str(actor.position), "velocity": str(actor.velocity),
		"hunger": state.survival.hunger, "thirst": state.survival.thirst, "quick_paws": effect.remaining if effect != null else -1.0,
		"snapshot": actor.network._snapshot_sequence,
		"move_commands_received": actor.network.move_commands_received,
		"jump_flags_received": actor.network.jump_flags_received,
		# Whose sample this is and when it was taken, so two samples can be compared as a rate.
		"peer": actor.peer_id, "player_id": String(NetworkManager.player_id_for_peer(actor.peer_id)), "actor_instance": actor.get_instance_id(),
		"world": String(GameSession.get_peer_world_id(actor.peer_id)),
		"world_revision": NetworkManager.world_revision_for_peer(actor.peer_id),
		"physics_tick": Engine.get_physics_frames(), "physics_hz": Engine.physics_ticks_per_second,
		"ticks_msec": Time.get_ticks_msec(),
		"host_ui_blocked": LocalInputContext.is_gameplay_blocked(), "controls_locked": actor.movement.controls_locked,
		"effect_id": "quick_paws", "effect_present": effect != null,
		"effect_duration": effect.definition.duration_seconds if effect != null else -1.0,
		"hunger_at_minimum": state.survival.hunger <= 0.0, "thirst_at_minimum": state.survival.thirst <= 0.0,
		# The parts of ready_action, so a mismatch names which one was missing.
		"action_idle": actor.combat_action.is_idle(), "on_floor": actor.is_on_floor(),
		"action_state": CombatActionController.State.keys()[actor.combat_action.current_state()],
		"dodge_active": actor.dodge.is_active(), "dodge_remaining": actor.dodge.remaining(),
		"stamina": GameSession.get_player_runtime(actor.peer_id).combat.stamina if GameSession.get_player_runtime(actor.peer_id) != null else -1.0,
		"movement_mode": MovementComponent.Mode.keys()[actor.movement.mode]}

func _check_blocked_enemy_tick(player_id: StringName) -> bool:
	if not NetworkManager.is_server() or not LocalInputContext.is_gameplay_blocked():
		return false
	var root := app.get_node("ServerWorldRoot") as ServerWorldRoot
	var runtime := root.runtime(GameSession.get_peer_world_id(NetworkManager.peer_id_for_player(player_id)))
	var manager := runtime.enemy_manager() if runtime != null else null
	if manager == null or manager._enemies.is_empty():
		return false
	var enemy: EnemyAgent = manager._enemies.values()[0]
	var origin := enemy.position
	var sequence := enemy.network._sequence
	return await _wait(func() -> bool:
		return LocalInputContext.is_gameplay_blocked() and is_instance_valid(enemy) and enemy.is_simulation_authority() \
			and enemy.position.distance_to(origin) > 2.0 and enemy.network._sequence > sequence
	)

func _item_key(key: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.pressed = true
	get_viewport().push_input(event, true)
	event = event.duplicate()
	event.pressed = false
	get_viewport().push_input(event, true)
	await get_tree().process_frame
	await get_tree().process_frame

## Clicks a HUD button while item windows block gameplay input, the way a player reaches it: an item window
## that lies over the button is closed with its key first and opened again after the click. The HUD's
## bottom panel starts near y 496 in a 1280x720 viewport, and the Inventory (top 100, about 420 tall) and
## Equipment (top 100, about 560 tall) windows reach into it. CI's 1024x768 desktop clamps the window to
## 1028x720, which canvas_items/expand turns into a 1280x896 viewport with the panel below both windows,
## so only there were the Save and Craft buttons uncovered. The window left open keeps input blocked.
func _click_hud(button: Button) -> bool:
	var covering := _item_windows_covering(button)
	for key in covering:
		await _item_key(key)
	var closed: Array = covering.map(func(key: Key) -> String: return OS.get_keycode_string(key))
	var clicked := LocalInputContext.is_gameplay_blocked()
	if clicked:
		clicked = await _click(button)
		_click_note += " covering_windows_closed=%s" % [closed]
	else:
		_click_note = "closing the item windows %s over %s left gameplay input unblocked; no click was sent" % [closed, button.text]
	for key in covering:
		await _item_key(key)
	return clicked

## The toggle keys of the open item windows that lie over the centre of a HUD control.
func _item_windows_covering(control: Control) -> Array[Key]:
	var items: InventoryPresenter = app.get_node("UILayer/GameHUD").inventory_presenter
	var centre := control.get_global_rect().get_center()
	var keys: Array[Key] = []
	for entry: Array in [[items.inventory_window, KEY_I], [items.equipment_window, KEY_P]]:
		var window := entry[0] as ItemWindowFrame
		if window.visible and window.get_global_rect().has_point(centre):
			var key: Key = entry[1]
			keys.append(key)
	return keys

func _check_item_windows() -> bool:
	var items: InventoryPresenter = app.get_node("UILayer/GameHUD").inventory_presenter
	_item_presenter_id = items.get_instance_id()
	var focus := get_viewport().gui_get_focus_owner()
	if focus != null:
		focus.release_focus()
	var before := _item_snapshot()
	if not items.inventory_window.visible:
		await _item_key(KEY_I)
	if not items.equipment_window.visible:
		await _item_key(KEY_P)
	if not _item_windows_visible() or items.inventory_window.slots.size() != 24 or items.equipment_window.slot_views.keys() != [0, 1, 2, 3, 4]:
		return false
	var bag := items.inventory_window
	if not await _click(bag.tab_buttons[InventoryWindow.Tab.CONSUMABLE]):
		return false
	var berry := -1
	for cell in bag.slots.size():
		var stack := bag.slots[cell].stack
		if stack != null and stack.item_id == &"berry":
			berry = cell
			break
	if berry < 0 or not await _click(bag.slots[berry]):
		return false
	if bag.selected_slot != berry or bag.slots[berry].item_icon.texture == null \
			or not items.tooltip.visible or not items.tooltip.body_label.text.contains(LocalizationManager.text("ITEM_TOOLTIP_QUANTITY", {"quantity": ""}).strip_edges()):
		return false
	for tab in [InventoryWindow.Tab.EQUIPMENT, InventoryWindow.Tab.OTHER, InventoryWindow.Tab.QUEST, InventoryWindow.Tab.CONSUMABLE]:
		if not await _click(bag.tab_buttons[tab]) or bag.current_tab != tab:
			return false
	await _item_key(KEY_I)
	await _item_key(KEY_P)
	if bag.visible or items.equipment_window.visible:
		return false
	await _item_key(KEY_I)
	await _item_key(KEY_P)
	_expect_item_windows = true
	return _item_windows_visible() and _item_snapshot() == before

func _click(button: Button) -> bool:
	var received := [false]
	var listener := func() -> void: received[0] = true
	var viewport := button.get_viewport()
	var hovered_before := viewport.gui_get_hovered_control()
	var traced := _input_events.size()
	var first_event: Dictionary = _input_events[0] if traced > 0 else {}
	_click_note = "before: dragging=%s hovered=%s focus=%s rect=%s disabled=%s visible=%s window_focused=%s" % [
		viewport.gui_is_dragging(), hovered_before.get_path() if hovered_before != null else NodePath(),
		viewport.gui_get_focus_owner(), button.get_global_rect(), button.disabled, button.is_visible_in_tree(),
		get_window().has_focus()]
	# The pointer goes to the control first, and the click waits until the control's rectangle has stopped
	# moving and the viewport itself reports the control (or a child of it) under the pointer. A click sent
	# at a rectangle that a pending layout pass is about to move lands somewhere else.
	var position := button.get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	var settled := false
	var hover_frames := 0
	while hover_frames < 30 and not settled:
		position = button.get_global_rect().get_center()
		motion = InputEventMouseMotion.new()
		motion.position = position
		motion.global_position = position
		viewport.push_input(motion, true)
		await get_tree().process_frame
		hover_frames += 1
		var under := viewport.gui_get_hovered_control()
		settled = position == button.get_global_rect().get_center() and under != null \
			and (under == button or button.is_ancestor_of(under))
	var hovered_ready := viewport.gui_get_hovered_control()
	_click_note += " pointer: settled=%s frames=%d hovered=%s" % [settled, hover_frames,
		hovered_ready.get_path() if hovered_ready != null else NodePath()]
	if not settled:
		_click_note += " (the pointer never reached the control; no click was sent)"
		return false
	button.pressed.connect(listener, CONNECT_ONE_SHOT)
	# Which half of the click the control itself saw: the press, the release, both or neither.
	var saw := [false, false]
	var on_down := func() -> void: saw[0] = true
	var on_up := func() -> void: saw[1] = true
	button.button_down.connect(on_down)
	button.button_up.connect(on_up)
	var down := InputEventMouseButton.new()
	down.position = position
	down.global_position = position
	down.button_index = MOUSE_BUTTON_LEFT
	down.button_mask = MOUSE_BUTTON_MASK_LEFT
	down.pressed = true
	button.get_viewport().push_input(down, true)
	var hovered_pressed := viewport.gui_get_hovered_control()
	var pressed_note := "down_seen=%s hovered=%s" % [saw[0], hovered_pressed.get_path() if hovered_pressed != null else NodePath()]
	# Press and release go in together. With a frame between them, anything the window is told in that frame
	# (it stops being the active window, for one) drops the viewport's mouse focus and the release never
	# reaches the control: seen 1 in 60 fresh release-EXE processes, 4 s after start. The control still gets
	# a real press and a real release through the viewport.
	if not _click_interrupt.is_empty():
		# Reproduction aid (click_interrupt): the click spans a frame, and the window is told in it that it
		# stopped being the active one.
		await get_tree().process_frame
		var interrupt := _click_interrupt
		_click_interrupt = ""
		get_window().propagate_notification(NOTIFICATION_WM_MOUSE_EXIT if interrupt == "mouse_exit" else NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	var up := down.duplicate() as InputEventMouseButton
	up.pressed = false
	up.button_mask = 0
	button.get_viewport().push_input(up, true)
	await get_tree().process_frame
	await get_tree().process_frame
	if button.pressed.is_connected(listener):
		button.pressed.disconnect(listener)
	button.button_down.disconnect(on_down)
	button.button_up.disconnect(on_up)
	_click_note += " press: %s up_seen=%s control_disabled=%s control_visible=%s rect_now=%s" % [
		pressed_note, saw[1], button.disabled, button.is_visible_in_tree(), button.get_global_rect()]
	var hovered_after := viewport.gui_get_hovered_control()
	# What the window was told while the click was in flight. The trace is a ring: find where it was.
	var during: Array[String] = []
	var from := traced
	if traced > 0 and (_input_events.is_empty() or _input_events[0] != first_event):
		from = 0
	for index in range(from, _input_events.size()):
		var kind := String(_input_events[index].kind)
		if kind.begins_with("window_") or kind.begins_with("application_"):
			during.append(kind)
	_click_note += " after: dragging=%s hovered=%s rect=%s received=%s window_focused=%s window_events_during_click=%s" % [
		viewport.gui_is_dragging(), hovered_after.get_path() if hovered_after != null else NodePath(),
		button.get_global_rect(), received[0], get_window().has_focus(), during]
	return received[0]

func _state_dump() -> Dictionary:
	var presented: Array[Dictionary] = []
	var manager := _manager()
	if manager != null:
		for peer in manager._actors:
			var actor := manager.get_actor(peer)
			presented.append({"peer": peer, "player_id": String(GameSession.get_player_id(peer)),
				"position": str(actor.position) if actor != null else "invalid", "visible": actor != null and actor.visible,
				"process": actor.process_mode if actor != null else -1, "simulation": actor != null and actor.simulation_enabled})
	var worlds: Array[Dictionary] = []
	for peer in GameSession.players:
		var world := GameSession.get_peer_world(peer)
		worlds.append({"peer": peer, "world": String(world.world_id) if world != null else "", "revision": world.revision if world != null else -1})
	var runtimes: Dictionary = {}
	if app != null:
		var root := app.get_node("ServerWorldRoot") as ServerWorldRoot
		for id in root.world_ids():
			runtimes[String(id)] = root.runtime(id).player_manager()._actors.keys()
	return {"NetworkManager": {"state": int(NetworkManager.state), "players": NetworkManager.players.keys(),
		"attachments": NetworkManager.peer_to_player, "ready": NetworkManager.world_ready_peers.keys(),
		"pending": NetworkManager._pending_world_transitions.keys(), "spawns": NetworkManager._spawn_assignments.keys(),
		"generation": NetworkManager._transport_generation, "error": NetworkManager.last_error},
		"GameSession": {"phase": int(GameSession.phase), "session_id": GameSession.session_id,
		"players": GameSession.players.keys(), "worlds": worlds, "adventures": GameSession._adventure_sessions_by_world.keys()},
		"SceneRouter": {"world": String(SceneRouter.current_world_id()), "session": SceneRouter._assignment_session_id,
		"revision": SceneRouter._assignment_revision},
		"PlayerSpawnManager": {"world": String(manager.world_id) if manager != null else "", "actors": presented, "runtimes": runtimes}}

func _wait(predicate: Callable) -> bool:
	var until := Time.get_ticks_msec() + 10000
	while not _failed and Time.get_ticks_msec() < until:
		if predicate.call():
			return true
		await get_tree().process_frame
	return false

func _write(status: String, error: String = "") -> void:
	var data := {"sequence": _sequence, "status": status, "error": error, "role": role,
		"profile_id": String(_player_id), "protocol": NetworkProtocol.VERSION, "save": SaveManager.CURRENT_VERSION,
		"profile": LocalPlayerProfile.PROFILE_VERSION, "display_server": DisplayServer.get_name(),
		"world": String(SceneRouter.current_world_id()), "peer_id": NetworkManager.local_peer_id(),
		"process_id": OS.get_process_id(), "rendering_method": RenderingServer.get_current_rendering_method(),
		"rendered_frames": Engine.get_frames_drawn(),
		"session_id": GameSession.session_id, "field_gear_won": _field_gear_won, "input_sample": _input_sample,
		# This process's own keyboard state when it answered (not when another role later failed).
		"local_input": {"gameplay_blocked": LocalInputContext.is_gameplay_blocked(),
			"move_left": Input.is_action_pressed(&"move_left"), "move_right": Input.is_action_pressed(&"move_right"),
			"window_focused": get_window().has_focus(), "ticks_msec": Time.get_ticks_msec()},
		"network": {"events": _net_events, "hold": _hold, "hold_open": _hold_open,
			"multiplayer_poll": get_tree().multiplayer_poll, "connection": _connection_note()},
		"input_trace": _input_events, "clock": _stamp(), "click_note": _click_note, "os_target": _os_target,
		"net_stats": _net_stats,
		"timing": _timing.merged({"finished_unix": Time.get_unix_time_from_system(),
			"finished_frame": Engine.get_process_frames(), "previous_publication": _last_publication}),
		"window": {"mouse_passthrough": get_window().mouse_passthrough, "real_mouse": _real_mouse,
			"position": str(get_window().position), "size": str(get_window().size)},
		"state": _state_dump(), "export_context": _context}
	var file := FileAccess.open(result_path + ".tmp", FileAccess.WRITE)
	file.store_string(JSON.stringify(data, "\t"))
	file.close()
	# Each result is published under its own name and never replaces a file. Replacing result.json failed for
	# a whole 3 s window on slow Windows runners while that file - complete, and openable by this process -
	# was being read by something else; a name nobody has opened yet cannot be in that state. A reader that
	# waits for (sequence, status) finds exactly that file, so a partial or an older result is never taken
	# for it. result.json remains as a copy of the latest result for people and artifacts; nothing waits on it.
	var published := _published_path(_sequence, status)
	var publication_started := Time.get_ticks_msec()
	var deadline := publication_started + 3000
	var attempts := 0
	while DirAccess.rename_absolute(result_path + ".tmp", published) != OK:
		# Retry publication only. Gameplay commands have already run exactly once.
		attempts += 1
		if Time.get_ticks_msec() >= deadline:
			# What the file system said. Godot reports its own Error codes, not the OS error; the
			# controller adds the OS side (failure.json, "publication").
			var rename_error := DirAccess.rename_absolute(result_path + ".tmp", published)
			var readable := FileAccess.open(published, FileAccess.READ)
			var read_error := FileAccess.get_open_error()
			if readable != null:
				readable.close()
			var writable := FileAccess.open(published, FileAccess.READ_WRITE)
			var write_error := FileAccess.get_open_error()
			if writable != null:
				writable.close()
			var report := {"sequence": _sequence, "attempts": attempts, "elapsed_msec": Time.get_ticks_msec() - (deadline - 3000),
				"rename_error": rename_error, "rename_error_text": error_string(rename_error),
				"temporary_exists": FileAccess.file_exists(result_path + ".tmp"),
				"temporary_bytes": FileAccess.get_file_as_bytes(result_path + ".tmp").size(),
				"target": published, "target_exists": FileAccess.file_exists(published),
				"target_open_read": error_string(read_error), "target_open_read_write": error_string(write_error),
				"clock": _stamp()}
			var sidecar := FileAccess.open(result_path + ".publication_failure.json", FileAccess.WRITE)
			if sidecar != null:
				sidecar.store_string(JSON.stringify(report, "\t"))
				sidecar.close()
			push_error("PLAYER ROSTER RESULT publication failed after %d attempts in 3000 ms: %s %s" % [
				attempts, result_path, JSON.stringify(report)])
			get_tree().quit(1)
			return
		# Paced by the clock, not by frames. The controller holds the old file for a moment each time it
		# reads it; when one frame of this process takes seconds (a scene change on a slow runner), a retry
		# per frame is one or two tries in the whole window. The window itself is unchanged.
		if attempts % 25 == 0:
			await get_tree().process_frame
		else:
			OS.delay_msec(10)
	var latest_copy := DirAccess.copy_absolute(published, result_path)
	_last_publication = {"sequence": _sequence, "failed_attempts": attempts, "msec": Time.get_ticks_msec() - publication_started,
		"bytes": FileAccess.get_file_as_bytes(published).size(), "latest_copy": error_string(latest_copy)}

func _published_path(sequence: int, status: String) -> String:
	return "%s.%d.%s.json" % [result_path.trim_suffix(".json"), sequence, status]

func _fail(message: String) -> void:
	_failed = true
	if _hold_open and _item_service() != null:
		_item_service().discard_inbound_for_validation() # A failed check leaves no hold behind.
		_end_hold("failure")
	print("SESSION FAILURE STATE %s" % JSON.stringify(_state_dump()))
	await _write("fail", message)
	push_error("PLAYER ROSTER PROBE FAIL %s: %s" % [role, message])
	get_tree().quit(1)
