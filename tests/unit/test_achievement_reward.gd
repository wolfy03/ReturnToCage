extends RefCounted
## STEP 3-3: achievement reward transaction (scenario 8 and every refusal).

const F := preload("res://tests/fixtures/quest_achievement_fixtures.gd")
const H := preload("res://tests/fixtures/quest_domain_harness.gd")
const T := QuestObjectiveDefinition.ObjectiveType

func run(t: Node) -> void:
	var content: Array[ContentDefinition] = []
	content.assign(F.verification_achievements())
	var stew_watch := F.quest(&"test_berry_watch", [F.objective(&"collect_berry", T.COLLECT_ITEM, &"berry", 5)], QuestDefinition.Scope.PERSONAL)
	content.append(stew_watch)
	var h := H.new(content)
	var a := &"player_a"
	var b := &"player_b"
	h.system.start_quest(stew_watch.id, a)
	var system := h.achievements

	t.assert_equal(system.claim_reward(a, &"stew_tester", a).message, "Achievement not unlocked", "no claim before the unlock")
	h.achieve(T.COLLECT_ITEM, a, &"mushroom_stew")
	h.achieve(T.COLLECT_ITEM, a, &"berry", 5)
	var state := system.state_for(a)
	t.assert_true(state.is_unlocked(&"stew_tester") and state.is_unlocked(&"berry_picker"), "rewarded and unrewarded achievements unlocked")
	t.assert_equal(system.claim_reward(a, &"berry_picker", a).message, "Achievement has no reward", "an achievement without reward cannot be claimed")
	t.assert_equal(system.claim_reward(a, &"stew_tester", b).message, "Only the owner can claim this achievement reward", "another player cannot claim it")
	t.assert_equal(system.claim_reward(b, &"stew_tester", b).message, "Achievement not unlocked", "B has no unlock of their own")

	# Scenario 8: full bag keeps the reward pending.
	var bag := h.players[a].inventory
	var capacity := bag.capacity
	bag.clear()
	bag.capacity = 1
	bag.add_item(&"rusty_scrap", 1)
	var storage_before := h.settlement.storage.count(&"berry")
	var b_before := h.players[b].inventory.count(&"berry")
	var failed := system.claim_reward(a, &"stew_tester", a)
	t.assert_true(not failed.success, "a full bag refuses the reward")
	t.assert_equal([state.is_unlocked(&"stew_tester"), state.unlock_record(&"stew_tester").reward_status, bag.count(&"berry")],
		[true, AchievementState.RewardStatus.PENDING, 0], "the unlock stays and the reward stays PENDING")
	bag.clear()
	bag.capacity = capacity

	var received: Array[GameplayEvent] = []
	var observe := func(event: GameplayEvent) -> void: received.append(event)
	GameSession.subscribe_gameplay_events(observe)
	var seen: Array = []
	var reentry: Array = []
	var on_bag := func() -> void:
		seen.append([state.unlock_record(&"stew_tester").reward_status, bag.count(&"berry")])
		reentry.append(system.claim_reward(a, &"stew_tester", a).success)
	bag.changed.connect(on_bag)
	t.assert_true(system.claim_reward(a, &"stew_tester", a).success, "retry succeeds once there is room")
	bag.changed.disconnect(on_bag)
	GameSession.unsubscribe_gameplay_events(observe)
	t.assert_true(not seen.is_empty() and seen.all(func(row: Array) -> bool: return row == [AchievementState.RewardStatus.CLAIMED, 2]),
		"bag observers see the items and the CLAIMED status together")
	t.assert_true(not reentry.is_empty() and not reentry.has(true), "a re-entrant claim from the bag signal pays nothing")
	t.assert_equal(bag.count(&"berry"), 2, "exactly one payout of the defined amount")
	t.assert_equal(system.claim_reward(a, &"stew_tester", a).message, "Achievement reward already claimed", "a paid reward cannot be claimed again")
	t.assert_equal([h.settlement.storage.count(&"berry"), h.players[b].inventory.count(&"berry")], [storage_before, b_before],
		"the reward goes to the owner's bag only")
	t.assert_true(received.is_empty(), "the grant reports no gameplay event")
	t.assert_equal(h.state(stew_watch.id, a).objective_progress(&"collect_berry"), 0, "rewarded berries are not collected for quests")
	t.assert_equal(system.state_for(a).stat(AchievementConditionDefinition.make_key(T.COLLECT_ITEM, &"berry")), 5, "nor for achievement statistics")
	h.dispose()
