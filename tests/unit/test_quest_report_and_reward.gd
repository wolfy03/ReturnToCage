extends RefCounted
## STEP 3-2: extended acceptance, report and reward contract, unlocks, follow-ups
## and AUTO start, in an isolated domain (GameSession models untouched).

const F := preload("res://tests/fixtures/quest_achievement_fixtures.gd")
const H := preload("res://tests/fixtures/quest_domain_harness.gd")
const T := QuestObjectiveDefinition.ObjectiveType

func run(t: Node) -> void:
	_test_milo_journey(t)
	_test_report_rules(t)
	_test_reward_destinations(t)
	_test_unlocks(t)
	_test_follow_ups(t)
	_test_auto_start(t)

## Scenario 1: parallel objectives, Milo report, one storage payout.
func _test_milo_journey(t: Node) -> void:
	var quest := F.sewer_supplies_extended()
	var berries := F.quest(&"test_stew_watch", [F.objective(&"collect_stew", T.COLLECT_ITEM, &"mushroom_stew")])
	var h := H.new([quest, berries])
	var a := &"player_a"
	var b := &"player_b"
	t.assert_true(not h.system.start_quest(quest.id, a).success, "NPC policy refuses a start without a conversation")
	t.assert_true(h.state(quest.id) == null, "a refused start creates no state")
	t.assert_true(h.system.start_quest(quest.id, a, h.milo(a), 0).success, "accepted from Milo")
	h.system.start_quest(berries.id, a)
	h.event(T.COLLECT_ITEM, b, &"rusty_scrap", 3)
	h.event(T.UPGRADE_FACILITY, a, &"workbench")
	var state := h.state(quest.id)
	t.assert_equal([state.completed, state.reported, state.completion_count], [true, false, 1], "objectives complete, report pending")
	t.assert_true(not h.system.claim_reward(quest.id, a, 1).success, "no reward before the report")
	t.assert_true(not state.reward_claimed and not state.is_reward_claim_pending(), "a refused claim leaves no lock behind")
	t.assert_true(h.system.report_quest(quest.id, b, h.milo(b), 1).success, "any player may report a shared quest to Milo")
	var stew := h.settlement.storage.count(&"mushroom_stew")
	var bag := h.players[a].inventory.count(&"mushroom_stew")
	var received: Array[GameplayEvent] = []
	var observe := func(event: GameplayEvent) -> void: received.append(event)
	GameSession.subscribe_gameplay_events(observe)
	t.assert_true(h.system.claim_reward(quest.id, a, 1).success, "reward claimed after report")
	GameSession.unsubscribe_gameplay_events(observe)
	t.assert_equal([h.settlement.storage.count(&"mushroom_stew"), h.players[a].inventory.count(&"mushroom_stew")], [stew + 1, bag],
		"PARTY reward goes to shared storage once, not to the claimant")
	t.assert_equal([state.reward_claimed, state.claimed_count], [true, 1], "claim recorded")
	t.assert_true(received.is_empty(), "a reward grant reports no gameplay event")
	t.assert_equal(h.state(berries.id).objective_progress(&"collect_stew"), 0, "a rewarded item does not count as collected")
	t.assert_true(not h.system.claim_reward(quest.id, b, 1).success, "the run is not paid twice")
	t.assert_equal(state.invariant_errors(quest), PackedStringArray(), "finished run is consistent")
	h.dispose()

func _test_report_rules(t: Node) -> void:
	var quest := F.sewer_supplies_extended()
	var plain := F.simple_quest(&"test_no_report")
	var h := H.new([quest, plain])
	var a := &"player_a"
	t.assert_true(not h.system.report_quest(quest.id, a, h.milo(a), 1).success, "cannot report a quest that was never accepted")
	h.system.start_quest(quest.id, a, h.milo(a))
	t.assert_equal(h.system.report_quest(quest.id, a, h.milo(a), 1).message, "Quest objectives are not complete", "cannot report before completion")
	h.event(T.COLLECT_ITEM, a, &"rusty_scrap", 3)
	h.event(T.UPGRADE_FACILITY, a, &"workbench")
	var revision := h.progression.quest_revision(quest.id)
	t.assert_equal(h.system.report_quest(quest.id, a, h.milo(a), 2).message, "Quest run changed", "report for another run refused")
	t.assert_true(not h.system.report_quest(quest.id, a, null, 1).success, "report needs an approved conversation")
	t.assert_true(not h.system.report_quest(quest.id, a, QuestInteractionContext.new(&"nobody", a), 1).success, "report to the wrong resident refused")
	t.assert_true(not h.system.report_quest(quest.id, a, QuestInteractionContext.new(&"milo", &"player_b"), 1).success, "another player's conversation refused")
	t.assert_equal(h.progression.quest_revision(quest.id), revision, "refused reports publish no revision")
	t.assert_true(h.system.report_quest(quest.id, a, h.milo(a), 1).success, "valid report")
	t.assert_equal(h.progression.quest_revision(quest.id), revision + 1, "a report publishes one revision")
	t.assert_equal(h.system.report_quest(quest.id, a, h.milo(a), 1).message, "Quest already reported", "duplicate report refused")
	h.system.start_quest(plain.id, a)
	h.event(T.COLLECT_ITEM, a, &"berry")
	t.assert_equal(h.system.report_quest(plain.id, a, h.milo(a), 1).message, "Quest needs no report", "quests without a report requirement reject reports")
	t.assert_true(h.state(plain.id).reported, "no-report quests meet the report condition at completion")
	h.dispose()

func _test_reward_destinations(t: Node) -> void:
	var personal := F.simple_quest(&"test_personal_reward", QuestDefinition.Scope.PERSONAL)
	personal.reward_item_ids = [&"berry"]
	personal.reward_amounts = [2]
	var h := H.new([personal])
	var a := &"player_a"
	var b := &"player_b"
	h.system.start_quest(personal.id, a)
	h.system.start_quest(personal.id, b)
	t.assert_true(not h.system.claim_reward(personal.id, a, 1).success, "no reward before completion")
	h.event(T.COLLECT_ITEM, a, &"berry")
	t.assert_equal([h.state(personal.id, a).completed, h.state(personal.id, b).completed], [true, false], "PERSONAL progress is the collector's only")
	var storage := h.settlement.storage.count(&"berry")
	var bag_b := h.players[b].inventory.count(&"berry")
	var inventory := h.players[a].inventory
	var saved_capacity := inventory.capacity
	inventory.clear()
	inventory.capacity = 1
	inventory.add_item(&"rusty_scrap", 1)
	t.assert_true(not h.system.claim_reward(personal.id, a, 1).success, "a full bag refuses the reward")
	var state := h.state(personal.id, a)
	t.assert_equal([state.reward_claimed, state.claimed_count, state.is_reward_claim_pending(), inventory.count(&"berry")], [false, 0, false, 0],
		"a refused exchange changes nothing and releases the claim lock")
	inventory.clear()
	inventory.capacity = saved_capacity
	var seen: Array = []
	var observe := func() -> void: seen.append([state.reward_claimed, state.claimed_count, inventory.count(&"berry")])
	inventory.changed.connect(observe)
	t.assert_true(h.system.claim_reward(personal.id, a, 1).success, "retry after making room")
	inventory.changed.disconnect(observe)
	t.assert_true(not seen.is_empty() and seen.all(func(row: Array) -> bool: return row == [true, 1, 2]),
		"inventory observers see the claim flags together with the items")
	t.assert_equal([h.settlement.storage.count(&"berry"), h.players[b].inventory.count(&"berry")], [storage, bag_b],
		"PERSONAL reward goes to the owner's bag only")
	h.dispose()

func _test_unlocks(t: Node) -> void:
	var gate := F.simple_quest(&"test_forest_gate")
	gate.unlock_region_ids = [&"forest_region"]
	gate.unlock_exit_ids = [&"forest_gate"]
	gate.unlock_flags = [&"field_route_unlocked"]
	var h := H.new([gate])
	var a := &"player_a"
	h.progression.unlocked_regions.erase(&"forest_region")
	h.progression.unlocked_exits.erase(&"forest_gate")
	var revisions: Array[int] = []
	h.progression.shared_changed.connect(func(revision: int) -> void: revisions.append(revision))
	h.system.start_quest(gate.id, a)
	h.event(T.COLLECT_ITEM, a, &"berry")
	t.assert_true(revisions.is_empty(), "completion alone unlocks nothing")
	h.system.claim_reward(gate.id, a, 1)
	t.assert_true(h.progression.unlocked_regions.has(&"forest_region") and h.progression.unlocked_exits.has(&"forest_gate")
		and h.progression.unlocked_flags.has(&"field_route_unlocked"), "claim grants region, exit and flag")
	t.assert_equal(revisions.size(), 1, "one shared progression revision for the whole grant")
	t.assert_equal(h.progression.unlocked_flags.count(&"field_route_unlocked"), 1, "a flag is added once")
	h.dispose()

func _test_follow_ups(t: Node) -> void:
	var left := F.simple_quest(&"test_left_parent")
	var right := F.simple_quest(&"test_right_parent")
	var joined := F.simple_quest(&"test_joined_child")
	left.follow_up_quest_ids = [joined.id]
	right.follow_up_quest_ids = [joined.id]
	var shared := F.simple_quest(&"test_shared_parent")
	var personal := F.simple_quest(&"test_personal_child", QuestDefinition.Scope.PERSONAL)
	shared.follow_up_quest_ids = [personal.id]
	var h := H.new([left, right, joined, shared, personal])
	var a := &"player_a"
	for quest in [left, right, shared]:
		h.system.start_quest(quest.id, a)
	h.event(T.COLLECT_ITEM, a, &"berry")
	h.system.claim_reward(left.id, a, 1)
	t.assert_true(h.state(joined.id) == null, "a follow-up with two parents waits for both claims")
	h.system.claim_reward(right.id, a, 1)
	t.assert_true(h.state(joined.id) != null, "the second parent claim starts it")
	h.system.claim_reward(shared.id, &"player_b", 1)
	t.assert_true(h.state(personal.id, &"player_b") != null, "a PERSONAL follow-up of a shared quest starts for the claimant")
	t.assert_true(h.state(personal.id, a) == null and h.state(personal.id, &"player_c") == null, "it is not copied to other players")
	h.dispose()

func _test_auto_start(t: Node) -> void:
	var opener := F.simple_quest(&"test_auto_opener")
	opener.start_policy = QuestDefinition.StartPolicy.AUTO
	var earned := F.simple_quest(&"test_auto_earned", QuestDefinition.Scope.PERSONAL)
	earned.start_policy = QuestDefinition.StartPolicy.AUTO
	earned.prerequisite_quest_ids = [opener.id]
	var h := H.new([opener, earned])
	var a := &"player_a"
	t.assert_true(not h.system.start_quest(opener.id, a).success, "an AUTO quest is not started by command")
	t.assert_equal(h.system.evaluate_auto_starts(a), [&"lost_hamster", opener.id], "initial evaluation starts the unconditioned AUTO quest")
	t.assert_true(h.state(earned.id, a) == null, "the dependent AUTO quest waits for its prerequisite")
	var opener_state := h.state(opener.id)
	h.event(T.COLLECT_ITEM, a, &"berry")
	t.assert_true(opener_state.completed and h.state(earned.id, a) != null, "completing the prerequisite starts the dependent quest for the completer")
	t.assert_equal(h.state(earned.id, a).objective_progress(&"collect_berry"), 0, "the completing event is not applied to the quest it started")
	t.assert_true(h.state(earned.id, &"player_b") == null, "other players get it at their own evaluation")
	t.assert_equal(h.system.evaluate_auto_starts(&"player_b"), [earned.id], "player B's evaluation starts it for B")
	h.event(T.COLLECT_ITEM, a, &"berry")
	t.assert_true(h.state(earned.id, a).completed, "A's run continues")
	t.assert_equal(h.system.evaluate_auto_starts(a), [], "re-evaluation (load, reconnect, replay) never restarts or resets a run")
	t.assert_true(h.state(earned.id, a).completed, "A's completed run is untouched")
	h.dispose()
