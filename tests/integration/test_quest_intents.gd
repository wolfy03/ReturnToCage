extends RefCounted
## STEP 5-4: quest and achievement intents through the one authoritative path
## (QuestReplicationService.execute_intent) on a real GameSession, PlayerActor
## and resident target. Every rejection leaves quest, bag and event state as it was.

const F := preload("res://tests/fixtures/quest_achievement_fixtures.gd")
const T := QuestObjectiveDefinition.ObjectiveType
const A := QuestIntentCommand.Action
const PLAYER_SCENE := preload("res://gameplay/actors/player/player.tscn")
const MILO_AT := Vector2(300, 500)

var _service: QuestReplicationService
var _actor: PlayerActor
var _milo: InteractionTarget
var _sequence := 1000
var _events: Array[GameplayEvent] = []

func run(t: Node) -> void:
	_test_payload_table(t)
	NetworkManager.leave_game()
	t.assert_true(GameSession.activate_offline_local_identity(), "intent tests start offline")
	var offered := F.simple_quest(&"test_intent_offer", QuestDefinition.Scope.PERSONAL)
	offered.start_policy = QuestDefinition.StartPolicy.NPC
	offered.offer_npc_id = &"milo"
	offered.report_required = true
	offered.report_npc_id = &"milo"
	offered.reward_item_ids = [&"berry"]
	offered.reward_amounts = [1]
	var talker := F.achievement(&"test_intent_talker", [F.condition(&"talk", F.OCCURRED, T.TALK_TO_NPC, &"milo")])
	talker.reward_item_ids = [&"berry"]
	talker.reward_amounts = [2]
	for definition: ContentDefinition in [offered, talker]:
		ContentRegistry._definitions[definition.id] = definition
	GameSession.start_new_game()
	var layer := Node2D.new()
	t.add_child(layer)
	_actor = PLAYER_SCENE.instantiate() as PlayerActor
	_actor.setup_player(NetworkManager.local_peer_id(), true, false)
	_actor.position = MILO_AT
	layer.add_child(_actor)
	_milo = WorldHelpers.add_interaction(layer, &"milo", "Talk to Milo", MILO_AT, Vector2(42, 62), Color.WHITE)
	_service = QuestReplicationService.new()
	t.add_child(_service)
	await t.get_tree().process_frame
	_actor.set_physics_process(false)
	_actor.global_position = MILO_AT
	GameSession.subscribe_gameplay_events(_observe)

	_test_rejections_before_conversation(t, offered)
	_test_conversation_flow(t, offered)
	_test_achievement_claim(t)
	_test_requester_flow(t, offered)
	_test_pending_lifecycle(t)

	GameSession.unsubscribe_gameplay_events(_observe)
	_service.queue_free()
	layer.queue_free()
	await t.get_tree().process_frame
	for id in [offered.id, talker.id]:
		ContentRegistry._definitions.erase(id)
	GameSession.start_new_game()

func _observe(event: GameplayEvent) -> void:
	_events.append(event)

func _talks() -> int:
	return _events.filter(func(e: GameplayEvent) -> bool: return e.type == T.TALK_TO_NPC).size()

func _payload(action: A, target: StringName, run: int, sequence: int = -1) -> Dictionary:
	var world := GameSession.get_local_player_world()
	if sequence < 0:
		_sequence += 1
		sequence = _sequence
	return QuestIntentCommand.make(action, target, run, sequence, world.world_id, world.revision).to_payload()

func _send(payload: Dictionary) -> CommandResult:
	return _service.execute_intent(NetworkManager.local_peer_id(), payload)

func _intent(action: A, target: StringName, run: int) -> CommandResult:
	return _send(_payload(action, target, run))

func _quest() -> QuestState:
	return GameSession.progression.get_quest_state(&"test_intent_offer", GameSession.get_local_player_id(), ContentRegistry)

func _test_payload_table(t: Node) -> void:
	var good := QuestIntentCommand.make(A.ACCEPT, &"sewer_supplies", 0, 7, &"adventure:sewer_region", 3).to_payload()
	var parsed := QuestIntentCommand.from_payload(good)
	t.assert_true(parsed.error_message.is_empty() and parsed.action == A.ACCEPT and parsed.target_id == &"sewer_supplies" \
			and parsed.sequence == 7 and parsed.world_id == &"adventure:sewer_region" and parsed.world_revision == 3,
		"a quest intent round-trips its six fields")
	var cases: Dictionary = {
		"extra field": func(p: Dictionary) -> void: p["quantity"] = 99,
		"missing target": func(p: Dictionary) -> void: p.erase("target_id"),
		"text action": func(p: Dictionary) -> void: p.action = "1",
		"unknown action": func(p: Dictionary) -> void: p.action = 9,
		"float run": func(p: Dictionary) -> void: p.expected_run = 1.0,
		"negative run": func(p: Dictionary) -> void: p.expected_run = -1,
		"run on talk": func(p: Dictionary) -> void: p.action = A.TALK; p.expected_run = 1,
		"run on achievement": func(p: Dictionary) -> void: p.action = A.CLAIM_ACHIEVEMENT; p.expected_run = 2,
		"uppercase id": func(p: Dictionary) -> void: p.target_id = "Sewer",
		"empty id": func(p: Dictionary) -> void: p.target_id = "",
		"long id": func(p: Dictionary) -> void: p.target_id = "a".repeat(65),
		"colon in target": func(p: Dictionary) -> void: p.target_id = "a:b",
		"empty world": func(p: Dictionary) -> void: p.world_id = "",
		"negative revision": func(p: Dictionary) -> void: p.world_revision = -1,
		"zero sequence": func(p: Dictionary) -> void: p.sequence = 0,
		"huge sequence": func(p: Dictionary) -> void: p.sequence = 0x80000000,
	}
	for name in cases:
		var bad := good.duplicate(true)
		cases[name].call(bad)
		t.assert_true(not QuestIntentCommand.from_payload(bad).error_message.is_empty(), "quest intent refuses: %s" % name)
	var broken := good.duplicate(true)
	broken.action = 9
	t.assert_equal(QuestIntentCommand.from_payload(broken).sequence, 7, "a malformed intent still exposes its sequence to be consumed")
	t.assert_true(not QuestIntentCommand.from_payload([good]).error_message.is_empty(), "a non-dictionary payload is refused")

func _test_rejections_before_conversation(t: Node, offered: QuestDefinition) -> void:
	var bag_before := GameSession.get_local_player().inventory.count(&"berry")
	t.assert_true(not _service.execute_intent(77, _payload(A.TALK, &"milo", 0)).success, "an unknown peer is refused")
	t.assert_true(not _intent(A.ACCEPT, offered.id, 0).success and _quest() == null, "no quest step before a conversation")
	_milo.global_position = MILO_AT + Vector2(900, 0)
	t.assert_true(not _intent(A.TALK, &"milo", 0).success and _talks() == 0, "a resident out of reach cannot be talked to")
	_milo.global_position = MILO_AT
	t.assert_true(not _intent(A.TALK, &"sewer_beetle", 0).success and _talks() == 0, "only a resident can be talked to")
	var world := GameSession.get_local_player_world()
	var stale := QuestIntentCommand.make(A.TALK, &"milo", 0, _sequence + 1, world.world_id, world.revision + 1).to_payload()
	_sequence += 1
	t.assert_true(not _send(stale).success and _talks() == 0, "a request from another world revision is refused")
	var elsewhere := QuestIntentCommand.make(A.TALK, &"milo", 0, _sequence + 1, &"adventure:sewer_region", world.revision).to_payload()
	_sequence += 1
	t.assert_true(not _send(elsewhere).success and _talks() == 0, "a request from another world is refused")
	_actor.combat_action.enter_hurt()
	t.assert_true(not _intent(A.TALK, &"milo", 0).success and _talks() == 0, "a hurt player cannot talk")
	_actor.combat_action.reset()
	_actor.combat_action.enter_dodge()
	t.assert_true(not _intent(A.TALK, &"milo", 0).success and _talks() == 0, "a dodging player cannot talk")
	_actor.combat_action.reset()
	var runtime := GameSession.get_player_runtime(NetworkManager.local_peer_id())
	var phase := runtime.life_phase
	runtime.life_phase = PlayerRuntimeState.LifePhase.DEAD
	t.assert_true(not _intent(A.TALK, &"milo", 0).success and _talks() == 0, "a dead player cannot talk")
	runtime.life_phase = phase
	t.assert_equal(GameSession.get_local_player().inventory.count(&"berry"), bag_before, "rejections change no bag")

func _test_conversation_flow(t: Node, offered: QuestDefinition) -> void:
	t.assert_true(_intent(A.TALK, &"milo", 0).success and _talks() == 1, "an approved conversation reports one TALK_TO_NPC")
	t.assert_true(not _intent(A.ACCEPT, offered.id, 1).success and _quest() == null, "a delayed expected run cannot accept")
	var accept := _payload(A.ACCEPT, offered.id, 0)
	t.assert_true(_send(accept).success and _quest() != null and _quest().run_id == 1, "the conversation accepts the NPC-offered quest")
	t.assert_true(not _send(accept).success and _quest().run_id == 1, "a duplicated sequence is refused")
	var broken := _payload(A.CLAIM, offered.id, 1)
	broken.action = 9
	t.assert_true(not _send(broken).success, "a malformed intent is refused")
	broken.action = A.CLAIM
	t.assert_true(not _send(broken).success, "the malformed intent consumed its sequence")
	t.assert_true(not _intent(A.REPORT, offered.id, 1).success and not _quest().reported, "an unfinished run cannot be reported")
	GameSession.report_quest_event(T.COLLECT_ITEM, &"berry", 1)
	t.assert_true(_quest().completed, "the objective completes the run")
	t.assert_true(not _intent(A.CLAIM, offered.id, 1).success and not _quest().reward_claimed, "an unreported run cannot be claimed")
	t.assert_true(not _intent(A.REPORT, offered.id, 2).success and not _quest().reported, "a report for a later run is refused")
	_milo.global_position = MILO_AT + Vector2(900, 0)
	t.assert_true(not _intent(A.REPORT, offered.id, 1).success and not _quest().reported, "walking away ends the conversation's reach")
	_milo.global_position = MILO_AT
	t.assert_true(_intent(A.REPORT, offered.id, 1).success and _quest().reported, "the completed run is reported to Milo")
	var bag := GameSession.get_local_player().inventory
	var before := bag.count(&"berry")
	_actor.combat_action.enter_hurt()
	t.assert_true(not _intent(A.CLAIM, offered.id, 1).success and not _quest().reward_claimed, "a hurt player cannot claim")
	_actor.combat_action.reset()
	t.assert_true(_intent(A.CLAIM, offered.id, 1).success and bag.count(&"berry") == before + 1, "the claim pays the reported run once")
	t.assert_true(not _intent(A.CLAIM, offered.id, 1).success and bag.count(&"berry") == before + 1, "a second claim pays nothing")
	t.assert_equal(_talks(), 1, "accept, report and claim inside the conversation report no further talks")

func _test_achievement_claim(t: Node) -> void:
	var local := GameSession.get_local_player_id()
	var record := GameSession.progression.get_personal_progression(local).achievements
	t.assert_true(record != null and record.unlock_record(&"test_intent_talker") != null \
			and record.unlock_record(&"test_intent_talker").reward_status == AchievementState.RewardStatus.PENDING,
		"the talk unlocked a pending achievement reward")
	var bag := GameSession.get_local_player().inventory
	var before := bag.count(&"berry")
	t.assert_true(not _intent(A.CLAIM_ACHIEVEMENT, &"test_intent_missing", 0).success, "an unknown achievement is refused")
	t.assert_true(_intent(A.CLAIM_ACHIEVEMENT, &"test_intent_talker", 0).success and bag.count(&"berry") == before + 2,
		"the owner claims its achievement reward")
	t.assert_true(not _intent(A.CLAIM_ACHIEVEMENT, &"test_intent_talker", 0).success and bag.count(&"berry") == before + 2,
		"an already paid achievement reward is refused")

func _test_requester_flow(t: Node, offered: QuestDefinition) -> void:
	GameSession.start_new_game()
	_events.clear()
	GameSession.subscribe_gameplay_events(_observe)
	# The service's own requests continue after the sequences this test sent by hand.
	_service._next_intent_sequence = _sequence
	var local := GameSession.get_local_player_id()
	t.assert_equal(QuestReplicationService.next_quest_step(offered.id, local), {"action": A.ACCEPT, "run": 0}, "a new quest offers acceptance")
	var results: Array = []
	var on_result := func(action: int, success: bool, _message: String) -> void: results.append([action, success])
	_service.intent_result.connect(on_result)
	_service.request_npc_conversation(&"milo", offered.id)
	t.assert_equal(results, [[A.TALK, true], [A.ACCEPT, true]], "one conversation request talks and accepts")
	t.assert_true(_quest() != null and _talks() == 1, "the requester path counts one talk")
	t.assert_equal(QuestReplicationService.next_quest_step(offered.id, local), {}, "a run in progress offers nothing")
	GameSession.report_quest_event(T.COLLECT_ITEM, &"berry", 1)
	t.assert_equal(QuestReplicationService.next_quest_step(offered.id, local), {"action": A.REPORT, "run": 1}, "a completed run offers its report")
	results.clear()
	_service.request_npc_conversation(&"milo", offered.id)
	_service.request_npc_conversation(&"milo", offered.id)
	t.assert_equal(results, [[A.TALK, true], [A.REPORT, true], [A.TALK, true], [A.CLAIM, true]], "report, then claim in the next conversation")
	t.assert_true(_quest().reward_claimed and _talks() == 3, "each conversation counts once")
	t.assert_equal(QuestReplicationService.next_quest_step(offered.id, local), {}, "a claimed one-off quest offers nothing")
	_service.intent_result.disconnect(on_result)


func _test_pending_lifecycle(t: Node) -> void:
	var world := GameSession.get_local_player_world()
	var results: Array[QuestIntentResult] = []
	var on_result := func(result: QuestIntentResult) -> void: results.append(result)
	_service.command_completed.connect(on_result)
	for index in 4:
		var request := QuestReplicationService.PendingIntent.new()
		request.command = QuestIntentCommand.make(A.CLAIM_ACHIEVEMENT, &"test_intent_talker", 0, 9000 + index,
			world.world_id, world.revision)
		request.session = GameSession.session_id
		request.transport = NetworkManager._transport_generation
		request.deadline = Time.get_ticks_msec() + 1000
		_service._pending_intents[request.command.sequence] = request
	var first: QuestIntentCommand = _service._pending_intents[9000].command
	var payload := QuestIntentResult.make(first, true, &"ok", "Received").encode()
	_service.accept_intent_reply(true, payload)
	_service.accept_intent_reply(true, payload)
	t.assert_equal(results.size(), 1, "duplicate result arrives at the requester once")
	t.assert_true(not _service.is_intent_pending(9000), "matching reply completes pending state")
	_service.cancel_intent(9001)
	t.assert_equal(results.back().code, &"cancelled", "closing tracking distinguishes cancellation")
	_service._pending_intents[9002].deadline = 0
	_service._pending_intents[9003].transport -= 1
	var stale: QuestIntentCommand = _service._pending_intents[9003].command
	_service.accept_intent_reply(true, QuestIntentResult.make(stale, true, &"ok", "Late").encode())
	t.assert_equal(results.size(), 2, "old transport result is discarded")
	_service._process(0.0)
	t.assert_equal(results.map(func(result: QuestIntentResult) -> StringName: return result.code),
		[&"ok", &"cancelled", &"timed_out", &"cancelled"], "deadline and retired context end separately")
	t.assert_true(_service._pending_intents.is_empty(), "results, cancellation and timeout release every request")
	_service.command_completed.disconnect(on_result)
