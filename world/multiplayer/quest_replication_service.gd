class_name QuestReplicationService
extends Node
## Protocol v21 quest and achievement replication (STEP 5-3).
##
## Baseline (protocol v22): once per connection and session. When a peer first
## becomes world-ready the host sends one batch — begin(batch, session), every
## shared and own quest, the own achievement record, end(batch, quest count) —
## and from then on that connection receives every live change, whichever world
## it is in or loading. Moving between worlds sends no new batch. A new
## connection (reconnect, host change) or a replaced host session (load) starts
## over with a new batch. The client marks the baseline complete only when the
## end matches what it received for that batch, then commits it at once and
## drops quest mirrors the batch did not contain. A batch for another session or
## older than the latest begun one on the same transport is ignored; a new
## transport generation starts over. Reliable RPCs on one channel keep begin,
## records, end and later live updates in order, and a change made before the
## batch is read into it.
##
## Live: a quest change goes to its owner (PERSONAL) or every baselined remote
## peer (shared); an achievement change goes to its owner's peer only.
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
signal command_completed(result: QuestIntentResult)
signal intent_support_changed(supported: bool)
const INTENT_TIMEOUT_MSEC := 10_000

class PendingIntent:
	extends RefCounted
	var command: QuestIntentCommand
	var session: String
	var transport: int
	var deadline: int
	var follow_up: StringName
	var dialogue_generation: int
## Client: a baseline batch completed (QuestBaselineBatch decides which
## messages belong to it).
signal baseline_completed(batch: int)
signal live_quest_applied(quest_id: StringName)
signal live_achievement_applied
signal sync_state_changed(state: SyncState, reason: String)
enum SyncState { NOT_STARTED, SYNCHRONIZING, READY, FAILED }
const BASELINE_TIMEOUT_MSEC := 10_000

var _sync_state := SyncState.NOT_STARTED
var _sync_reason := ""
var _sync_deadline := 0
var _baseline_session := ""

var _baseline_serial := 0
# Host: peer -> session its baseline was sent for. The live-update audience.
var _baselined_peers: Dictionary[int, String] = {}
var _next_intent_sequence := 0
var _intent_capability_generation := -1
var _dialogue_generation := 0
var _executing_intents: Array[PendingIntent] = []
var _local_npc: StringName = &""
var _pending_intents: Dictionary[int, PendingIntent] = {}
# Host: last consumed intent sequence and approved conversation per peer.
var _intent_sequences: Dictionary[int, int] = {}
var _conversations: Dictionary[int, Dictionary] = {}
# Client-side state of the batch being received.
var _baseline := QuestBaselineBatch.new()
var baseline_complete: bool:
	get:
		return sync_state() == SyncState.READY

func sync_state() -> SyncState:
	if NetworkManager.is_authoritative_simulation():
		return SyncState.READY if GameSession.phase != GameSession.Phase.MENU \
				and not GameSession.session_id.is_empty() else SyncState.NOT_STARTED
	return _sync_state if NetworkManager.is_session_connected() else SyncState.NOT_STARTED

func sync_failure_reason() -> String:
	return _sync_reason if sync_state() == SyncState.FAILED else ""

func _bindings() -> Array[Array]:
	return [
		[GameSession.quest_state_changed, _on_quest_state_changed],
		[GameSession.achievement_state_changed, _on_achievement_state_changed],
		[NetworkManager.peer_world_ready, _on_peer_world_ready],
		[NetworkManager.peer_left, _on_peer_left],
		[NetworkManager.session_synchronized, _await_baseline],
		[NetworkManager.server_disconnected, _cancel_pending_intents],
		[NetworkManager.connection_failed, _cancel_pending_intents],
		[NetworkManager.multiplayer_session_ended, _cancel_pending_intents.unbind(1)],
		[GameSession.player_world_changed, _on_player_world_changed],
		[GameSession.session_reset, _on_session_reset],
	]

func _ready() -> void:
	add_to_group(&"quest_replication_service")
	for binding in _bindings():
		var event: Signal = binding[0]
		event.connect(binding[1])

func _exit_tree() -> void:
	for binding in _bindings():
		var event: Signal = binding[0]
		if event.is_connected(binding[1]):
			event.disconnect(binding[1])

func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if _sync_state == SyncState.SYNCHRONIZING and now >= _sync_deadline:
		_fail_baseline("Quest and achievement synchronization did not complete")
	if _pending_intents.is_empty():
		return
	for sequence in _pending_intents.keys():
		var pending: PendingIntent = _pending_intents.get(sequence)
		if pending == null:
			continue
		if not _matches_context(pending):
			cancel_intent(sequence)
		elif pending.deadline <= now:
			_pending_intents.erase(sequence)
			command_completed.emit(QuestIntentResult.make(pending.command, false, &"timed_out", "Quest request outcome is unknown"))

## Leaving a world ends its conversation and the requests made in it. The
## replicated quest and achievement state is not touched: the connection keeps
## its baseline and keeps receiving live changes during the transition.
func _on_player_world_changed(player_id: StringName, _world: PlayerWorldState) -> void:
	if NetworkManager.is_authoritative_simulation():
		var peer_id := NetworkManager.peer_id_for_player(player_id) if NetworkManager.is_multiplayer_active() \
			else NetworkManager.local_peer_id()
		_conversations.erase(peer_id)
	if player_id == GameSession.get_local_player_id():
		_cancel_pending_intents()

func _on_session_reset() -> void:
	_cancel_pending_intents()
	if _intent_capability_generation != -1:
		_intent_capability_generation = -1
		intent_support_changed.emit(false)
	_conversations.clear()
	_baselined_peers.clear()
	_baseline = QuestBaselineBatch.new()
	_baseline_session = ""
	_set_sync_state(SyncState.NOT_STARTED)
	_await_baseline()

func _await_baseline() -> void:
	if NetworkManager.is_authoritative_simulation() or not NetworkManager.is_session_connected():
		return
	_baseline.fail("")
	_baseline_session = ""
	_sync_deadline = Time.get_ticks_msec() + BASELINE_TIMEOUT_MSEC
	_set_sync_state(SyncState.SYNCHRONIZING)

func _set_sync_state(state: SyncState, reason: String = "") -> void:
	if _sync_state == state and _sync_reason == reason:
		return
	_sync_state = state
	_sync_reason = reason
	sync_state_changed.emit(state, reason)

func _fail_baseline(reason: String) -> void:
	_baseline.fail(reason)
	_set_sync_state(SyncState.FAILED, reason)

## Opens a conversation with npc_id and then asks for the one step this
## player's view of quest_id allows: accept a quest never started (or a claimed
## repeatable run), report a completed run that needs it, or claim it. The
## conversation is approved once per call, so TALK_TO_NPC counts once however
## many steps follow.
func request_npc_conversation(npc_id: StringName, quest_id: StringName) -> void:
	if supports_intent_results():
		_send_intent(QuestIntentCommand.Action.TALK, npc_id, 0, quest_id)
	elif _send_intent(QuestIntentCommand.Action.TALK, npc_id, 0) > 0:
		# A v21 host predating structured results still supports the Milo shortcut.
		_request_next_step(quest_id)

func request_talk(npc_id: StringName) -> int:
	return _send_intent(QuestIntentCommand.Action.TALK, npc_id, 0) if supports_intent_results() else 0

func request_quest_action(action: QuestIntentCommand.Action, quest_id: StringName, expected_run: int) -> int:
	if not QuestIntentCommand.uses_run(action):
		return 0
	return _send_intent(action, quest_id, expected_run) if supports_intent_results() else 0

func request_trade(action: QuestIntentCommand.Action, item_id: StringName, quantity: int = 1) -> int:
	if not supports_intent_results() or not QuestIntentCommand.is_trade(action) or QuestIntentCommand.is_batch(action):
		return 0
	if quantity < 1 or quantity > VillageTradeService.MAX_QUANTITY:
		return 0
	return _send_intent(action, item_id, 0, &"", quantity)

func request_batch(batch: VillageTradeBatch) -> int:
	if not supports_intent_results() or batch == null or batch.total() <= 0:
		return 0
	var action := QuestIntentCommand.Action.BUY_BATCH if batch.buying else QuestIntentCommand.Action.SELL_BATCH
	return _send_intent(action, VillageTradeService.MERCHANT, 0, &"", 0, batch)

func request_achievement_reward(achievement_id: StringName) -> int:
	return _send_intent(QuestIntentCommand.Action.CLAIM_ACHIEVEMENT, achievement_id, 0) if supports_intent_results() else 0

func _request_next_step(quest_id: StringName) -> void:
	var step := next_quest_step(quest_id, GameSession.get_local_player_id())
	if not step.is_empty():
		_send_intent(step.action, quest_id, step.run)

func supports_intent_results() -> bool:
	return NetworkManager.is_authoritative_simulation() or (NetworkManager.is_session_connected() \
		and _intent_capability_generation == NetworkManager._transport_generation)

func mark_intent_results_supported() -> void:
	var generation := NetworkManager._transport_generation
	if baseline_complete and _intent_capability_generation != generation:
		_intent_capability_generation = generation
		intent_support_changed.emit(true)

func is_intent_pending(sequence: int) -> bool:
	return _pending_intents.has(sequence)

func cancel_intent(sequence: int) -> void:
	var pending: PendingIntent = _pending_intents.get(sequence)
	if pending != null:
		_pending_intents.erase(sequence)
		command_completed.emit(QuestIntentResult.make(pending.command, false, &"cancelled", "Quest request tracking ended"))

func _cancel_pending_intents() -> void:
	_dialogue_generation += 1
	_local_npc = &""
	for sequence in _pending_intents.keys():
		cancel_intent(sequence)

func _matches_context(pending: PendingIntent) -> bool:
	var world := GameSession.get_local_player_world()
	return (NetworkManager.is_authoritative_simulation() or NetworkManager.is_session_connected()) \
		and GameSession.session_id == pending.session and NetworkManager._transport_generation == pending.transport \
		and world != null and world.world_id == pending.command.world_id and world.revision == pending.command.world_revision

func accept_intent_reply(success: bool, envelope: String) -> void:
	if not supports_intent_results() or envelope.length() > 2048:
		return
	var raw: Variant = JSON.parse_string(envelope)
	if not raw is Dictionary or not SaveData.is_integer(raw.get("sequence")):
		return
	var pending: PendingIntent = _pending_intents.get(int(raw.sequence))
	if pending == null or not _matches_context(pending):
		return
	var result := QuestIntentResult.decode(success, raw, pending.command)
	if result != null:
		_pending_intents.erase(result.sequence)
		_finish_request(pending, result)

func _finish_request(pending: PendingIntent, result: QuestIntentResult) -> void:
	if not _matches_context(pending):
		return
	if result.action != QuestIntentCommand.Action.CLAIM_ACHIEVEMENT and pending.dialogue_generation != _dialogue_generation:
		return
	if result.action == QuestIntentCommand.Action.TALK:
		_local_npc = result.target_id if result.success else &""
	command_completed.emit(result)
	if result.success and not pending.follow_up.is_empty() and pending.dialogue_generation == _dialogue_generation and _matches_context(pending):
		_request_next_step(pending.follow_up)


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

## Local display data only. The authority still validates every command.
func quest_view(quest_id: StringName) -> Dictionary:
	if sync_state() != SyncState.READY:
		return {}
	var definition := ContentRegistry.get_definition(quest_id) as QuestDefinition
	if definition == null:
		return {}
	var owner := GameSession.get_local_player_id()
	var state := GameSession.progression.get_quest_state(quest_id, owner, ContentRegistry)
	var context := QuestInteractionContext.new(_local_npc, owner) if not _local_npc.is_empty() else null
	var stage := state.active_stage(definition) if state != null else -1
	var objectives: Array[Dictionary] = []
	for objective in _objectives_by_stage(definition):
		var progress := state.objective_progress(objective.objective_id) if state != null else 0
		objectives.append({"id": objective.objective_id, "stage": objective.stage, "type": objective.type,
			"target_id": objective.target_id, "target_display_name": QuestDisplay.name_for(objective.target_id),
			"required": objective.required_amount, "progress": progress, "completed": progress >= objective.required_amount,
			"regions": objective.map_region_ids.duplicate(), "active": stage == objective.stage, "description": ContentText.objective(definition, objective)})
	var completed := state != null and state.completed
	var claimed := state != null and state.reward_claimed
	var reported := state != null and state.reported
	var personal := definition.scope == QuestDefinition.Scope.PERSONAL
	var offer_context := QuestInteractionContext.new(definition.offer_npc_id, owner)
	var journal_check := GameSession.can_start_quest(quest_id, offer_context)
	var can_accept := GameSession.can_start_quest(quest_id, context).success
	# An archive alone protects nothing: an unpaid one-time quest may start
	# again. Without an active state only an archive answers these two codes.
	var protected := state == null and journal_check.code in [ProgressionService.ARCHIVE_PROTECTED, &"reward_already_claimed"]
	var status := &"LOCKED"
	if protected:
		status = &"PROTECTED_HISTORY"
	elif claimed:
		status = &"REPEATABLE_AVAILABLE" if definition.repeatable and journal_check.success else &"REWARD_CLAIMED"
	elif completed:
		status = &"REPORT_REQUIRED" if definition.report_required and not reported else &"REWARD_AVAILABLE"
	elif state != null:
		status = &"IN_PROGRESS"
	elif journal_check.success:
		status = &"AVAILABLE"
	return {"id": quest_id, "scope": definition.scope, "title": ContentText.display_name(definition),
		"description": ContentText.quest_description(definition, completed, reported),
		"run": state.run_id if state != null else 0, "stage": stage, "stage_count": definition.stage_count(), "status": status, "completed": completed,
		"category": definition.category, "start_policy": definition.start_policy,
		"completion_count": state.completion_count if state != null else 0,
		"claimed_count": state.claimed_count if state != null else 0,
		"repeatable": definition.repeatable, "objectives": objectives, "offer_npc": definition.offer_npc_id,
		"report_npc": definition.report_npc_id, "requires_report": definition.report_required,
		"claim_available": completed and reported and not claimed,
		"report_available": completed and not reported and definition.report_required and _local_npc == definition.report_npc_id,
		"reported": reported, "reward_claimed": claimed, "can_accept": can_accept,
		"accept_reason": LocalizationManager.result_text(journal_check),
		"prerequisites": definition.prerequisite_quest_ids.map(QuestDisplay.name_for),
		"rewards": QuestDisplay.rewards(definition.reward_item_ids, definition.reward_amounts, personal),
		"unlock_rewards": QuestDisplay.unlocks(definition)}

## Display order: stages ascending, the authored order inside a stage. The
## definition itself keeps its order (Save v5 migration reads it).
static func _objectives_by_stage(definition: QuestDefinition) -> Array[QuestObjectiveDefinition]:
	var ordered: Array[QuestObjectiveDefinition] = []
	for stage in definition.stage_count():
		for objective in definition.objectives:
			if objective != null and objective.stage == stage:
				ordered.append(objective)
	return ordered

func definition_ids(achievements: bool) -> Array[StringName]:
	var ids: Array[StringName] = []
	for definition in ContentRegistry.all_definitions():
		if (achievements and definition is AchievementDefinition) or (not achievements and definition is QuestDefinition):
			ids.append(definition.id)
	# By text: StringName sorts by its internal address, so a resident would list
	# the same quests in another order on each run.
	ids.sort_custom(func(left: StringName, right: StringName) -> bool: return String(left) < String(right))
	return ids

func achievement_view(achievement_id: StringName) -> Dictionary:
	var system := GameSession.get_achievement_system()
	if sync_state() != SyncState.READY or system == null:
		return {}
	var view := system.presentation_for(GameSession.get_local_player_id(), achievement_id)
	if view.is_empty():
		return view
	var definition := ContentRegistry.get_definition(achievement_id) as AchievementDefinition
	view["rewards"] = [] if view.concealed else QuestDisplay.rewards(definition.reward_item_ids, definition.reward_amounts, true)
	view["reward_available"] = not view.concealed and view.reward_status == AchievementState.RewardStatus.PENDING
	var total := 0.0
	for condition in view.conditions:
		total += clampf(float(condition.progress) / maxf(1, condition.threshold), 0.0, 1.0)
	view["progress_ratio"] = 0.0 if view.conditions.is_empty() else total / view.conditions.size()
	return view

## achievement id -> AchievementState.Cause of everything the local player has
## unlocked. Cheap enough for every statistics change; rows are for the journal.
func unlock_causes() -> Dictionary[StringName, int]:
	var causes: Dictionary[StringName, int] = {}
	var personal := GameSession.progression.get_personal_progression(GameSession.get_local_player_id())
	if sync_state() == SyncState.READY and personal != null and personal.achievements != null:
		for id in personal.achievements.unlocked:
			causes[id] = personal.achievements.unlocked[id].cause
	return causes

## Closing the local UI discards its dialogue selection. The server rechecks
## reach for every subsequent command; a new GUI conversation starts via TALK.
func clear_conversation_view() -> void:
	_dialogue_generation += 1
	_local_npc = &""
	_cancel_previous_dialogue(_dialogue_generation)

func _cancel_previous_dialogue(generation: int) -> void:
	for sequence in _pending_intents.keys():
		var pending: PendingIntent = _pending_intents.get(sequence)
		if pending != null and pending.dialogue_generation < generation \
				and pending.command.action != QuestIntentCommand.Action.CLAIM_ACHIEVEMENT:
			cancel_intent(sequence)

func _send_intent(action: QuestIntentCommand.Action, target_id: StringName, run: int, follow_up: StringName = &"",
		quantity: int = 0, batch: VillageTradeBatch = null) -> int:
	# Replication stays READY across world changes; requests still need the
	# world they are made in to be loaded (the host checks it again).
	if not NetworkManager.is_authoritative_simulation() \
			and (sync_state() != SyncState.READY or not NetworkManager.is_local_world_ready()):
		return 0
	var world := GameSession.get_local_player_world()
	if world == null or _pending_intents.size() >= 32 or _next_intent_sequence >= QuestIntentCommand.MAX_SEQUENCE:
		return 0
	for pending: PendingIntent in _pending_intents.values() + _executing_intents:
		if pending.command.action == action and pending.command.target_id == target_id and pending.command.expected_run == run:
			return 0
	if action == QuestIntentCommand.Action.TALK:
		_dialogue_generation += 1
		_local_npc = &""
	_next_intent_sequence += 1
	var command := QuestIntentCommand.make(action, target_id, run, _next_intent_sequence, world.world_id, world.revision, quantity)
	command.batch = batch
	var request := PendingIntent.new()
	request.command = command
	request.follow_up = follow_up
	request.dialogue_generation = _dialogue_generation
	request.session = GameSession.session_id
	request.transport = NetworkManager._transport_generation
	request.deadline = Time.get_ticks_msec() + INTENT_TIMEOUT_MSEC
	# Reserve before cancellation signals too. A listener can attempt the same
	# TALK or retire this entire scene while the old request is being cancelled.
	_pending_intents[command.sequence] = request
	if action == QuestIntentCommand.Action.TALK:
		_cancel_previous_dialogue(request.dialogue_generation)
	if not _pending_intents.has(command.sequence):
		return command.sequence
	if not _matches_context(request):
		cancel_intent(command.sequence)
		return command.sequence
	if NetworkManager.is_authoritative_simulation():
		_executing_intents.append(request)
		var result := execute_intent(NetworkManager.local_peer_id(), command.to_payload())
		intent_result.emit(int(action), result.success, result.message)
		_executing_intents.erase(request)
		if _pending_intents.erase(command.sequence):
			_finish_request(request, _reply(NetworkManager.local_peer_id(), command, result))
	elif NetworkManager.is_session_connected():
		if not supports_intent_results():
			_pending_intents.erase(command.sequence)
		_request_intent.rpc_id(1, command.to_payload())
	return command.sequence

@rpc("any_peer", "call_remote", "reliable")
func _request_intent(payload: Dictionary) -> void:
	if not NetworkManager.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender <= 1 or NetworkManager.player_id_for_peer(sender).is_empty() \
			or NetworkManager.player_id_for_peer(sender) != GameSession.get_player_id(sender):
		return
	var result := execute_intent(sender, payload)
	var command := QuestIntentCommand.from_payload(payload)
	var transport := _result_transport()
	if transport != null and command.error_message.is_empty():
		transport.send_quest_intent_reply(sender, _reply(sender, command, result))

func _reply(peer_id: int, command: QuestIntentCommand, outcome: CommandResult) -> QuestIntentResult:
	var result := QuestIntentResult.make(command, outcome.success, outcome.code, outcome.message)
	if result.success and command.returns_loot():
		var loot := GameSession.village_loot_for_peer(peer_id)
		if loot != null:
			for stack in loot.stacks():
				if VillageTradeService.loot_price(stack.item_id) > 0:
					result.loot[stack.item_id] = result.loot.get(stack.item_id, 0) + stack.quantity
	return result

func _result_transport() -> SettlementReplicationService:
	return get_tree().get_first_node_in_group(&"settlement_replication_service") as SettlementReplicationService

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
		result = CommandResult.make(false, "Quest request rejected: stale sequence", [], &"stale_sequence")
	elif not command.error_message.is_empty():
		result = CommandResult.make(false, "Quest request rejected: %s" % command.error_message)
	else:
		result = _execute_valid_intent(peer_id, player_id, command)
	if result.success and command.action == QuestIntentCommand.Action.TALK:
		var label := GameSession.progression.get_quest_state(&"moving_label", player_id, ContentRegistry)
		if label != null and not label.reported and label.completed and command.target_id == VillageTradeService.MERCHANT:
			result.message = "DIALOGUE_PODO_LABEL"
		elif label != null and not label.completed and command.target_id == VillageTradeService.KEEPER:
			result.message = "DIALOGUE_BORI_TRUCK"
		elif command.target_id == VillageTradeService.MERCHANT:
			result.message = "DIALOGUE_PODO_GREETING"
		elif command.target_id == VillageTradeService.KEEPER:
			result.message = "DIALOGUE_BORI_GREETING" if GameSession.camp_available(&"camp_archive") else "DIALOGUE_BORI_LOST"
	elif result.success and QuestIntentCommand.uses_run(command.action):
		var definition := ContentRegistry.get_definition(command.target_id) as QuestDefinition
		if definition != null and VillageTradeService.KEEPER in [definition.offer_npc_id, definition.report_npc_id]:
			match command.action:
				QuestIntentCommand.Action.ACCEPT:
					result.message = "DIALOGUE_BORI_ACCEPTED"
				QuestIntentCommand.Action.REPORT:
					result.message = "DIALOGUE_BORI_REPORTED"
				QuestIntentCommand.Action.CLAIM:
					match definition.id:
						&"lost_hamster": result.message = "DIALOGUE_BORI_ARCHIVE"
						&"village_crate": result.message = "DIALOGUE_BORI_STORAGE"
						&"village_bench": result.message = "DIALOGUE_BORI_BENCH"
						&"village_escort": result.message = "DIALOGUE_BORI_NEIGHBORS"
						_: result.message = "QUEST_TOAST_REWARD_CLAIMED"
	GameSession.notifications.notify_player(player_id, result.message)
	return result

func _execute_valid_intent(peer_id: int, player_id: StringName, command: QuestIntentCommand) -> CommandResult:
	var world := GameSession.get_peer_world(peer_id)
	if world == null or world.world_id != command.world_id or world.revision != command.world_revision:
		return CommandResult.make(false, "Quest request was made in another world", [], &"stale_world")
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
		return CommandResult.make(false, "Talk to a resident first", [], &"conversation_required")
	if QuestIntentCommand.is_trade(command.action):
		if conversation.npc_id != VillageTradeService.MERCHANT:
			return CommandResult.make(false, "DIALOGUE_TRADE_INVALID", [], &"wrong_resident")
		return GameSession.trade_village_item(peer_id, command.target_id, command.action, command.quantity, command.batch)
	if conversation.npc_id == VillageTradeService.MERCHANT:
		return CommandResult.make(false, "DIALOGUE_TRADE_INVALID", [], &"wrong_resident")
	var quest := ContentRegistry.get_definition(command.target_id) as QuestDefinition
	if quest != null and (VillageTradeService.KEEPER in [quest.offer_npc_id, quest.report_npc_id]) != (conversation.npc_id == VillageTradeService.KEEPER):
		return CommandResult.make(false, "DIALOGUE_WRONG_RESIDENT", [], &"wrong_resident")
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
		return CommandResult.make(false, "Player world is not ready", [], &"world_not_ready")
	var runtime := GameSession.get_player_runtime(peer_id)
	if runtime == null or runtime.life_phase != PlayerRuntimeState.LifePhase.ALIVE:
		return CommandResult.make(false, "Only a living player can do that", [], &"actor_unavailable")
	var actor := NetworkManager.authoritative_actor(peer_id)
	if actor == null or not actor.is_simulation_authority() or actor.is_death_handled() \
			or (NetworkManager.is_multiplayer_active() and actor.world_id != world.world_id):
		return CommandResult.make(false, "Authoritative player actor is unavailable", [], &"actor_unavailable")
	if actor.hurt.is_active():
		return CommandResult.make(false, "Cannot do that while hurt", [], &"actor_busy")
	if actor.dodge.is_active():
		return CommandResult.make(false, "Cannot do that while dodging", [], &"actor_busy")
	return CommandResult.make(true)

func _open_conversation(peer_id: int, player_id: StringName, actor: PlayerActor, world: PlayerWorldState,
		npc_id: StringName) -> CommandResult:
	_conversations.erase(peer_id)
	var resident := GameSession.settlement.resident_states.get(npc_id) as ResidentState
	if not QuestObjectiveDefinition.is_resident(npc_id, ContentRegistry) or (resident != null and not resident.unlocked):
		return CommandResult.make(false, "Nobody to talk to", [], &"npc_unavailable")
	if not _in_reach(actor, npc_id):
		return CommandResult.make(false, "Too far away to talk", [], &"npc_out_of_range")
	var generation := GameSession.gameplay_event_generation
	var attachment := GameSession.event_attachment_id(player_id)
	var world_id := world.world_id
	var world_revision := world.revision
	var result := GameSession.report_npc_conversation(player_id, npc_id)
	if result.success:
		var current_world := GameSession.get_peer_world(peer_id)
		if generation != GameSession.gameplay_event_generation or GameSession.event_attachment_id(player_id) != attachment \
				or current_world == null or current_world.world_id != world_id or current_world.revision != world_revision \
				or not is_instance_valid(actor) or NetworkManager.authoritative_actor(peer_id) != actor:
			return CommandResult.make(false, "The conversation changed while opening", [], &"stale_world")
		_conversations[peer_id] = {
			"npc_id": npc_id,
			"player_id": player_id,
			"world_id": world_id,
			"world_revision": world_revision,
			"attachment_id": attachment,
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
	_baselined_peers.erase(peer_id)
	_intent_sequences.erase(peer_id)
	_conversations.erase(peer_id)

func _on_peer_world_ready(peer_id: int) -> void:
	if not NetworkManager.is_server() or not NetworkManager.can_send_to_peer(peer_id) \
			or _baselined_peers.get(peer_id, "") == GameSession.session_id:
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
	if achievements != null:
		_baselined_peers[peer_id] = GameSession.session_id
		var transport := _result_transport()
		if transport != null:
			transport.send_quest_intent_reply(peer_id)

## Bound to the connection and session, not to a world: a peer loading another
## world still receives every change made meanwhile.
func _can_publish_live(peer_id: int) -> bool:
	return _baselined_peers.get(peer_id, "") == GameSession.session_id and NetworkManager.can_send_to_peer(peer_id)

func _on_quest_state_changed(quest_id: StringName, scope: int, owner_player_id: StringName, _revision: int) -> void:
	if not NetworkManager.is_server():
		return
	var snapshot := GameSession.make_quest_snapshot(quest_id, owner_player_id)
	if snapshot == null:
		return
	if scope == QuestDefinition.Scope.PERSONAL:
		var peer_id := NetworkManager.peer_id_for_player(owner_player_id)
		if peer_id > 1 and _can_publish_live(peer_id):
			_receive_snapshot.rpc_id(peer_id, snapshot.to_payload())
		return
	for peer_id in _baselined_peers.keys():
		if peer_id > 1 and _can_publish_live(peer_id):
			_receive_snapshot.rpc_id(peer_id, snapshot.to_payload())

## Owner-private: only the owner's ready peer ever receives its record.
func _on_achievement_state_changed(player_id: StringName, _revision: int) -> void:
	if not NetworkManager.is_server():
		return
	var peer_id := NetworkManager.peer_id_for_player(player_id)
	if peer_id <= 1 or not _can_publish_live(peer_id):
		return
	var snapshot := GameSession.make_achievement_snapshot(player_id)
	if snapshot != null:
		_receive_achievement.rpc_id(peer_id, snapshot.to_payload())

@rpc("authority", "call_remote", "reliable")
func _receive_snapshot(payload: Dictionary) -> void:
	if NetworkManager.is_server() or not baseline_complete:
		return
	var snapshot := QuestStateSnapshot.from_payload(payload, ContentRegistry, GameSession.get_local_player_id())
	if not snapshot.error_message.is_empty():
		# A record this build cannot read would leave the journal READY without it.
		_set_sync_state(SyncState.FAILED, snapshot.error_message)
	elif GameSession.apply_quest_network_snapshot(snapshot):
		live_quest_applied.emit(snapshot.quest_id)

@rpc("authority", "call_remote", "reliable")
func _receive_achievement(payload: Dictionary) -> void:
	if NetworkManager.is_server() or not baseline_complete:
		return
	if GameSession.apply_achievement_network_snapshot(AchievementStateSnapshot.from_payload(payload, GameSession.get_local_player_id())):
		live_achievement_applied.emit()

@rpc("authority", "call_remote", "reliable")
func _receive_baseline_begin(batch: int, session_id: String) -> void:
	if NetworkManager.is_server():
		return
	if not NetworkManager.is_session_connected() or not _baseline.begin(batch,
			session_id == GameSession.session_id, NetworkManager._transport_generation):
		return
	_baseline_session = session_id
	_sync_deadline = Time.get_ticks_msec() + BASELINE_TIMEOUT_MSEC
	_set_sync_state(SyncState.SYNCHRONIZING)

func _accepts_baseline(batch: int) -> bool:
	return not NetworkManager.is_server() and NetworkManager.is_session_connected() \
		and _baseline_session == GameSession.session_id and _baseline.generation == NetworkManager._transport_generation \
		and _baseline.accepts(batch)

@rpc("authority", "call_remote", "reliable")
func _receive_baseline_quest(batch: int, payload: Dictionary) -> void:
	if not _accepts_baseline(batch):
		return
	var snapshot := QuestStateSnapshot.from_payload(payload, ContentRegistry, GameSession.get_local_player_id())
	if not snapshot.error_message.is_empty():
		_fail_baseline(snapshot.error_message)
	elif not _baseline.record_quest(batch, snapshot.owner_player_id, snapshot.quest_id):
		_fail_baseline(_baseline.failure)
	else:
		_baseline.quests.append(snapshot)

@rpc("authority", "call_remote", "reliable")
func _receive_baseline_achievement(batch: int, payload: Dictionary) -> void:
	if not _accepts_baseline(batch):
		return
	var snapshot := AchievementStateSnapshot.from_payload(payload, GameSession.get_local_player_id())
	if not _baseline.record_achievement(batch, snapshot):
		_fail_baseline(_baseline.failure)

@rpc("authority", "call_remote", "reliable")
func _receive_baseline_end(batch: int, quest_count: int) -> void:
	if not _accepts_baseline(batch):
		return
	if not _baseline.finish(batch, quest_count):
		_fail_baseline(_baseline.failure)
		return
	if _baseline_has_conflicting_revisions():
		_fail_baseline("Conflicting content at the same quest or achievement revision")
		return
	# VALIDATION ENDS HERE. All calls below operate on validated, owner-filtered
	# detached records without publication until the entire mirror is committed.
	var changed: Array[StringName] = []
	for snapshot in _baseline.quests:
		if GameSession.apply_quest_network_snapshot(snapshot, false):
			changed.append(snapshot.quest_id)
	var achievement := _baseline.achievement
	var achievement_changed := GameSession.apply_achievement_network_snapshot(achievement, false)
	changed.append_array(GameSession.retain_quest_mirrors(_baseline.keys))
	_baseline.keys.clear()
	_baseline.clear_staged_records()
	var generation := GameSession.gameplay_event_generation
	_set_sync_state(SyncState.READY)
	for quest_id in changed:
		if generation != GameSession.gameplay_event_generation or not baseline_complete:
			return
		GameSession.quest_changed.emit(quest_id)
	if generation != GameSession.gameplay_event_generation or not baseline_complete:
		return
	if achievement_changed:
		GameSession.achievement_state_changed.emit(achievement.owner_player_id, achievement.revision)
	if generation == GameSession.gameplay_event_generation and baseline_complete:
		baseline_completed.emit(batch)

func _baseline_has_conflicting_revisions() -> bool:
	var progression := GameSession.progression
	for snapshot in _baseline.quests:
		var state := progression.get_quest_state(snapshot.quest_id, snapshot.owner_player_id, ContentRegistry)
		if state != null and snapshot.revision == progression.quest_revision(snapshot.quest_id, snapshot.owner_player_id) \
				and snapshot.record != QuestSaveCodec.to_v6(state):
			return true
	var snapshot := _baseline.achievement
	if snapshot.revision == progression.achievement_revision(snapshot.owner_player_id):
		var owner := progression.get_personal_progression(snapshot.owner_player_id)
		return snapshot.record != AchievementSaveCodec.to_v6(owner.achievements if owner != null else null)
	return false
