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
##
## Intents (STEP 5-4): a player asks — TALK to a resident, ACCEPT/REPORT/CLAIM
## a quest inside that conversation, CLAIM_ACHIEVEMENT for its own record — and
## the host decides. execute_intent() is the one validation path for remote
## peers, the host player and offline play. Its order is fixed: sender and
## attachment, then the sequence is consumed, then the payload, world revision,
## living authoritative actor (not HURT, not DODGE), resident reach and the
## approved conversation, and only then the quest or achievement rules. The
## result reaches the player once, through GameplayNotificationService.

## Local requester only (host or offline): the result of its own intent.
signal intent_result(action: int, success: bool, message: String)
## Client: a baseline batch completed (QuestBaselineBatch decides which
## messages belong to it).
signal baseline_completed(batch: int)

var _baseline_serial := 0
var _next_intent_sequence := 0
# Host: last consumed intent sequence and approved conversation per peer.
var _intent_sequences: Dictionary[int, int] = {}
var _conversations: Dictionary[int, Dictionary] = {}
# Client-side state of the batch being received.
var _baseline := QuestBaselineBatch.new()
var baseline_complete: bool:
	get:
		return _baseline.complete

func _ready() -> void:
	add_to_group(&"quest_replication_service")
	GameSession.quest_state_changed.connect(_on_quest_state_changed)
	GameSession.achievement_state_changed.connect(_on_achievement_state_changed)
	NetworkManager.peer_world_ready.connect(_on_peer_world_ready)
	NetworkManager.peer_left.connect(_on_peer_left)

func _exit_tree() -> void:
	if GameSession.quest_state_changed.is_connected(_on_quest_state_changed):
		GameSession.quest_state_changed.disconnect(_on_quest_state_changed)
	if GameSession.achievement_state_changed.is_connected(_on_achievement_state_changed):
		GameSession.achievement_state_changed.disconnect(_on_achievement_state_changed)
	if NetworkManager.peer_world_ready.is_connected(_on_peer_world_ready):
		NetworkManager.peer_world_ready.disconnect(_on_peer_world_ready)
	if NetworkManager.peer_left.is_connected(_on_peer_left):
		NetworkManager.peer_left.disconnect(_on_peer_left)

## Opens a conversation with npc_id and then asks for the one step this
## player's view of quest_id allows: accept a quest never started (or a claimed
## repeatable run), report a completed run that needs it, or claim it. The
## conversation is approved once per call, so TALK_TO_NPC counts once however
## many steps follow.
func request_npc_conversation(npc_id: StringName, quest_id: StringName) -> void:
	_send_intent(QuestIntentCommand.Action.TALK, npc_id, 0)
	var step := next_quest_step(quest_id, GameSession.get_local_player_id())
	if not step.is_empty():
		_send_intent(step.action, quest_id, step.run)

func request_quest_action(action: QuestIntentCommand.Action, quest_id: StringName, expected_run: int) -> void:
	_send_intent(action, quest_id, expected_run)

func request_achievement_reward(achievement_id: StringName) -> void:
	_send_intent(QuestIntentCommand.Action.CLAIM_ACHIEVEMENT, achievement_id, 0)

## {action, run} for the step a conversation offers, read from the requester's
## own state (the mirror on a client). Empty while the run is in progress.
static func next_quest_step(quest_id: StringName, player_id: StringName) -> Dictionary:
	var definition := ContentRegistry.get_definition(quest_id) as QuestDefinition
	if definition == null:
		return {}
	var state := GameSession.progression.get_quest_state(quest_id, player_id, ContentRegistry)
	if state == null:
		return {"action": QuestIntentCommand.Action.ACCEPT, "run": 0}
	if state.reward_claimed:
		return {"action": QuestIntentCommand.Action.ACCEPT, "run": state.run_id} if definition.repeatable else {}
	if not state.completed:
		return {}
	if definition.report_required and not state.reported:
		return {"action": QuestIntentCommand.Action.REPORT, "run": state.run_id}
	return {"action": QuestIntentCommand.Action.CLAIM, "run": state.run_id}

func _send_intent(action: QuestIntentCommand.Action, target_id: StringName, run: int) -> void:
	var world := GameSession.get_local_player_world()
	_next_intent_sequence = _next_intent_sequence + 1 if _next_intent_sequence < QuestIntentCommand.MAX_SEQUENCE else 1
	var command := QuestIntentCommand.make(action, target_id, run, _next_intent_sequence,
		world.world_id if world != null else &"", world.revision if world != null else -1)
	if NetworkManager.is_authoritative_simulation():
		var result := execute_intent(NetworkManager.local_peer_id(), command.to_payload())
		intent_result.emit(int(action), result.success, result.message)
	elif NetworkManager.is_session_connected():
		_request_intent.rpc_id(1, command.to_payload())

@rpc("any_peer", "call_remote", "reliable")
func _request_intent(payload: Dictionary) -> void:
	if not NetworkManager.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender > 1:
		execute_intent(sender, payload)

## The single authoritative validation path (see the class comment). Returns
## the result and notifies the requesting player once; an unknown sender gets
## nothing.
func execute_intent(peer_id: int, payload: Variant) -> CommandResult:
	if not NetworkManager.is_authoritative_simulation():
		return CommandResult.make(false, "Only the server can change quest state")
	var player_id := GameSession.get_player_id(peer_id)
	if player_id.is_empty() or not GameSession.has_player(peer_id):
		return CommandResult.make(false, "Unknown quest intent player")
	if NetworkManager.is_multiplayer_active() and (not NetworkManager.has_peer(peer_id) \
			or NetworkManager.player_id_for_peer(peer_id) != player_id):
		return CommandResult.make(false, "Unknown quest intent player")
	var command := QuestIntentCommand.from_payload(payload)
	var result: CommandResult
	if not _accept_intent_sequence(peer_id, command.sequence):
		result = CommandResult.make(false, "Quest request rejected: stale sequence")
	elif not command.error_message.is_empty():
		result = CommandResult.make(false, "Quest request rejected: %s" % command.error_message)
	else:
		result = _execute_valid_intent(peer_id, player_id, command)
	GameSession.notifications.notify_player(player_id, result.message)
	return result

func _execute_valid_intent(peer_id: int, player_id: StringName, command: QuestIntentCommand) -> CommandResult:
	var world := GameSession.get_peer_world(peer_id)
	if world == null or world.world_id != command.world_id or world.revision != command.world_revision:
		return CommandResult.make(false, "Quest request was made in another world")
	var actor_check := _actor_check(peer_id, world)
	if not actor_check.success:
		return actor_check
	var actor := NetworkManager.authoritative_actor(peer_id)
	match command.action:
		QuestIntentCommand.Action.TALK:
			return _open_conversation(peer_id, player_id, actor, world, command.target_id)
		QuestIntentCommand.Action.CLAIM_ACHIEVEMENT:
			return GameSession.claim_achievement_reward_command(player_id, command.target_id)
	var conversation := _current_conversation(peer_id, player_id, actor, world)
	if conversation == null:
		return CommandResult.make(false, "Talk to a resident first")
	match command.action:
		QuestIntentCommand.Action.ACCEPT:
			return GameSession.start_quest_command(command.target_id, player_id, conversation, command.expected_run)
		QuestIntentCommand.Action.REPORT:
			return GameSession.report_quest_command(command.target_id, player_id, conversation, command.expected_run)
	return GameSession.claim_quest_reward_command(command.target_id, player_id, command.expected_run)

## The living, authoritative actor of this peer in its current world. Remote
## presentation actors never answer this: HURT and DODGE are not replicated.
func _actor_check(peer_id: int, world: PlayerWorldState) -> CommandResult:
	if NetworkManager.is_multiplayer_active() and not NetworkManager.is_peer_world_ready(peer_id):
		return CommandResult.make(false, "Player world is not ready")
	var runtime := GameSession.get_player_runtime(peer_id)
	if runtime == null or runtime.life_phase != PlayerRuntimeState.LifePhase.ALIVE:
		return CommandResult.make(false, "Only a living player can do that")
	var actor := NetworkManager.authoritative_actor(peer_id)
	if actor == null or not actor.is_simulation_authority() or actor.is_death_handled() \
			or (NetworkManager.is_multiplayer_active() and actor.world_id != world.world_id):
		return CommandResult.make(false, "Authoritative player actor is unavailable")
	if actor.hurt.is_active():
		return CommandResult.make(false, "Cannot do that while hurt")
	if actor.dodge.is_active():
		return CommandResult.make(false, "Cannot do that while dodging")
	return CommandResult.make(true)

func _open_conversation(peer_id: int, player_id: StringName, actor: PlayerActor, world: PlayerWorldState,
		npc_id: StringName) -> CommandResult:
	_conversations.erase(peer_id)
	var resident := GameSession.settlement.resident_states.get(npc_id) as ResidentState
	if not QuestObjectiveDefinition.is_resident(npc_id, ContentRegistry) or (resident != null and not resident.unlocked):
		return CommandResult.make(false, "Nobody to talk to")
	if not _in_reach(actor, npc_id):
		return CommandResult.make(false, "Too far away to talk")
	var result := GameSession.report_npc_conversation(player_id, npc_id)
	if result.success:
		_conversations[peer_id] = {
			"npc_id": npc_id,
			"player_id": player_id,
			"world_id": world.world_id,
			"world_revision": world.revision,
			"attachment_id": GameSession.event_attachment_id(player_id),
		}
	return result

## The approved conversation, if it still belongs to this attachment and world
## and the resident is still within reach.
func _current_conversation(peer_id: int, player_id: StringName, actor: PlayerActor,
		world: PlayerWorldState) -> QuestInteractionContext:
	var conversation: Dictionary = _conversations.get(peer_id, {})
	if conversation.is_empty() or conversation.player_id != player_id or conversation.world_id != world.world_id \
			or conversation.world_revision != world.revision \
			or conversation.attachment_id != GameSession.event_attachment_id(player_id):
		_conversations.erase(peer_id)
		return null
	if not _in_reach(actor, conversation.npc_id):
		return null
	return QuestInteractionContext.new(conversation.npc_id, player_id)

## Resident targets live beside the authoritative actor in its world scene
## (the server world runtime in multiplayer, the local world offline).
func _in_reach(actor: PlayerActor, npc_id: StringName) -> bool:
	var world_scene := actor.get_parent()
	if world_scene == null:
		return false
	for child in world_scene.get_children():
		if child is InteractionTarget and child.interaction_id == npc_id and not child.is_queued_for_deletion():
			return child.can_interact(actor) and child.is_in_range(actor)
	return false

func _accept_intent_sequence(peer_id: int, sequence: int) -> bool:
	if sequence <= 0 or sequence <= int(_intent_sequences.get(peer_id, 0)):
		return false
	# Consumed before any gameplay check, so a rejected request cannot be
	# replayed once the state has changed.
	_intent_sequences[peer_id] = sequence
	return true

func _on_peer_left(peer_id: int) -> void:
	_intent_sequences.erase(peer_id)
	_conversations.erase(peer_id)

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
