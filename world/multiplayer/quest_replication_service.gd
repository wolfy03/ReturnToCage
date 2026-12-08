class_name QuestReplicationService
extends Node
## Protocol v21 quest and achievement replication (STEP 5-3).
##
## Live: a quest change goes to its owner (PERSONAL) or every ready remote peer
## (shared); an achievement change goes to its owner's peer only.
## Baseline: when a peer becomes world-ready the host sends one batch —
## begin(batch, session), every shared and own quest, the own achievement
## record, end(batch, quest count). The client marks the baseline complete only
## when the end matches what it received for that batch, then drops quest
## mirrors the batch did not contain. A batch for another session or older than
## the latest begun one on the same transport is ignored; a new transport
## generation (reconnect, a restarted host reusing its saved session ID) starts
## over. Reliable RPCs on one channel keep begin, records, end and later live
## updates in order.

signal reward_result(success: bool, message: String)
## Client: a baseline batch completed (QuestBaselineBatch decides which
## messages belong to it).
signal baseline_completed(batch: int)

var _baseline_serial := 0
# Client-side state of the batch being received.
var _baseline := QuestBaselineBatch.new()
var baseline_complete: bool:
	get:
		return _baseline.complete

func _ready() -> void:
	GameSession.quest_state_changed.connect(_on_quest_state_changed)
	GameSession.achievement_state_changed.connect(_on_achievement_state_changed)
	NetworkManager.peer_world_ready.connect(_on_peer_world_ready)

func _exit_tree() -> void:
	if GameSession.quest_state_changed.is_connected(_on_quest_state_changed):
		GameSession.quest_state_changed.disconnect(_on_quest_state_changed)
	if GameSession.achievement_state_changed.is_connected(_on_achievement_state_changed):
		GameSession.achievement_state_changed.disconnect(_on_achievement_state_changed)
	if NetworkManager.peer_world_ready.is_connected(_on_peer_world_ready):
		NetworkManager.peer_world_ready.disconnect(_on_peer_world_ready)

func request_reward(quest_id: StringName) -> void:
	if NetworkManager.is_authoritative_simulation():
		var result := GameSession.claim_quest_reward_result(quest_id, GameSession.get_local_player_id())
		reward_result.emit(result.success, result.message)
	elif NetworkManager.is_session_connected():
		_request_reward.rpc_id(1, quest_id)

func _on_peer_world_ready(peer_id: int) -> void:
	if not NetworkManager.is_server() or not NetworkManager.can_send_to_peer(peer_id):
		return
	var player_id := NetworkManager.player_id_for_peer(peer_id)
	_baseline_serial += 1
	var batch := _baseline_serial
	_receive_baseline_begin.rpc_id(peer_id, batch, GameSession.session_id)
	var quests := GameSession.quest_snapshots_for_player(player_id)
	for snapshot in quests:
		_receive_baseline_quest.rpc_id(peer_id, batch, snapshot.to_payload())
	var achievements := GameSession.make_achievement_snapshot(player_id)
	if achievements != null:
		_receive_baseline_achievement.rpc_id(peer_id, batch, achievements.to_payload())
	_receive_baseline_end.rpc_id(peer_id, batch, quests.size())

func _on_quest_state_changed(quest_id: StringName, scope: int, owner_player_id: StringName, _revision: int) -> void:
	if not NetworkManager.is_server():
		return
	var snapshot := GameSession.make_quest_snapshot(quest_id, owner_player_id)
	if snapshot == null:
		return
	if scope == QuestDefinition.Scope.PERSONAL:
		var peer_id := NetworkManager.peer_id_for_player(owner_player_id)
		if peer_id > 1 and NetworkManager.can_send_to_peer(peer_id) and NetworkManager.is_peer_world_ready(peer_id):
			_receive_snapshot.rpc_id(peer_id, snapshot.to_payload())
		return
	for peer_id in NetworkManager.all_ready_remote_peer_ids():
		if NetworkManager.can_send_to_peer(peer_id):
			_receive_snapshot.rpc_id(peer_id, snapshot.to_payload())

## Owner-private: only the owner's ready peer ever receives its record.
func _on_achievement_state_changed(player_id: StringName, _revision: int) -> void:
	if not NetworkManager.is_server():
		return
	var peer_id := NetworkManager.peer_id_for_player(player_id)
	if peer_id <= 1 or not NetworkManager.can_send_to_peer(peer_id) or not NetworkManager.is_peer_world_ready(peer_id):
		return
	var snapshot := GameSession.make_achievement_snapshot(player_id)
	if snapshot != null:
		_receive_achievement.rpc_id(peer_id, snapshot.to_payload())

@rpc("any_peer", "call_remote", "reliable")
func _request_reward(quest_id: StringName) -> void:
	if not NetworkManager.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	var player_id := NetworkManager.player_id_for_peer(sender)
	if sender <= 1 or player_id.is_empty() or not GameSession.has_player(sender):
		return
	var result := GameSession.claim_quest_reward_result(quest_id, player_id)
	if NetworkManager.can_send_to_peer(sender):
		_receive_reward_result.rpc_id(sender, result.success, result.message)

@rpc("authority", "call_remote", "reliable")
func _receive_snapshot(payload: Dictionary) -> void:
	if NetworkManager.is_server():
		return
	var snapshot := QuestStateSnapshot.from_payload(payload, ContentRegistry, GameSession.get_local_player_id())
	if snapshot.error_message.is_empty():
		GameSession.apply_quest_network_snapshot(snapshot)

@rpc("authority", "call_remote", "reliable")
func _receive_achievement(payload: Dictionary) -> void:
	if NetworkManager.is_server():
		return
	GameSession.apply_achievement_network_snapshot(AchievementStateSnapshot.from_payload(payload, GameSession.get_local_player_id()))

@rpc("authority", "call_remote", "reliable")
func _receive_baseline_begin(batch: int, session_id: String) -> void:
	if NetworkManager.is_server():
		return
	_baseline.begin(batch, session_id == GameSession.session_id, NetworkManager._transport_generation)

@rpc("authority", "call_remote", "reliable")
func _receive_baseline_quest(batch: int, payload: Dictionary) -> void:
	if NetworkManager.is_server() or not _baseline.accepts(batch):
		return
	var snapshot := QuestStateSnapshot.from_payload(payload, ContentRegistry, GameSession.get_local_player_id())
	if snapshot.error_message.is_empty() and _baseline.record_quest(batch, snapshot.owner_player_id, snapshot.quest_id):
		GameSession.apply_quest_network_snapshot(snapshot)

@rpc("authority", "call_remote", "reliable")
func _receive_baseline_achievement(batch: int, payload: Dictionary) -> void:
	if NetworkManager.is_server() or not _baseline.accepts(batch):
		return
	GameSession.apply_achievement_network_snapshot(AchievementStateSnapshot.from_payload(payload, GameSession.get_local_player_id()))

@rpc("authority", "call_remote", "reliable")
func _receive_baseline_end(batch: int, quest_count: int) -> void:
	if NetworkManager.is_server() or not _baseline.finish(batch, quest_count):
		return
	GameSession.retain_quest_mirrors(_baseline.keys)
	baseline_completed.emit(batch)

@rpc("authority", "call_remote", "reliable")
func _receive_reward_result(success: bool, message: String) -> void:
	reward_result.emit(success, message)
