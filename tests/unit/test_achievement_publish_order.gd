extends RefCounted
## STEP 4-0: achievement change publication never goes back in revision.
## A synchronous achievement_unlocked handler that claims the reward raises the
## revision while publish_changes() is still running; the older revision of the
## event must not be announced after the newer one.

const F := preload("res://tests/fixtures/quest_achievement_fixtures.gd")
const H := preload("res://tests/fixtures/quest_domain_harness.gd")
const T := QuestObjectiveDefinition.ObjectiveType

func run(t: Node) -> void:
	var shipped := F.set_aside_achievements()
	_test_single_unlock(t)
	_test_multiple_unlocks_one_event(t)
	_test_claim_from_unlock_handler(t)
	_test_reclaim_from_bag_handler(t)
	F.put_back(shipped)

func _rewarded(id: StringName, target: StringName, all_targets: bool = false) -> AchievementDefinition:
	var definition := F.achievement(id, [F.condition(&"seen", F.OCCURRED, T.COLLECT_ITEM, target, 1, all_targets)])
	definition.reward_item_ids = [&"berry"]
	definition.reward_amounts = [2]
	return definition

func _harness(definitions: Array[AchievementDefinition]) -> H:
	var content: Array[ContentDefinition] = []
	content.assign(definitions)
	return H.new(content)

func _record(h: H) -> Array[int]:
	var published: Array[int] = []
	h.achievements.achievement_state_changed.connect(func(_player: StringName, revision: int) -> void: published.append(revision))
	return published

func _monotonic(values: Array[int]) -> bool:
	for index in range(1, values.size()):
		if values[index] <= values[index - 1]:
			return false
	return true

func _test_single_unlock(t: Node) -> void:
	var h := _harness([F.achievement(&"saw_stew", [F.condition(&"seen", F.OCCURRED, T.COLLECT_ITEM, &"mushroom_stew")])])
	var published := _record(h)
	h.achieve(T.COLLECT_ITEM, &"player_a", &"mushroom_stew")
	var state := h.achievements.state_for(&"player_a")
	t.assert_equal(published, [state.revision] as Array[int], "a single unlock announces the final revision once")
	h.dispose()

func _test_multiple_unlocks_one_event(t: Node) -> void:
	var h := _harness([
		F.achievement(&"saw_stew", [F.condition(&"seen", F.OCCURRED, T.COLLECT_ITEM, &"mushroom_stew")]),
		F.achievement(&"saw_any", [F.condition(&"any", F.OCCURRED, T.COLLECT_ITEM, &"", 1, true)]),
	])
	var published := _record(h)
	var unlocked: Array[StringName] = []
	h.achievements.achievement_unlocked.connect(func(_player: StringName, id: StringName, _cause: int) -> void: unlocked.append(id))
	h.achieve(T.COLLECT_ITEM, &"player_a", &"mushroom_stew")
	var state := h.achievements.state_for(&"player_a")
	unlocked.sort()
	t.assert_equal(unlocked, [&"saw_any", &"saw_stew"] as Array[StringName], "one event unlocks both achievements")
	t.assert_equal(published, [state.revision] as Array[int], "both unlocks are announced with one final revision")
	h.dispose()

func _test_claim_from_unlock_handler(t: Node) -> void:
	var h := _harness([_rewarded(&"stew_reward", &"mushroom_stew"), _rewarded(&"any_reward", &"", true)])
	var published := _record(h)
	var bag := h.players[&"player_a"].inventory
	var berries := bag.count(&"berry")
	var claims: Array[bool] = []
	var achievements := h.achievements
	var on_unlock := func(player: StringName, id: StringName, _cause: int) -> void:
		claims.append(achievements.claim_reward(player, id, player).success)
	achievements.achievement_unlocked.connect(on_unlock)
	h.achieve(T.COLLECT_ITEM, &"player_a", &"mushroom_stew")
	achievements.achievement_unlocked.disconnect(on_unlock)
	var state := achievements.state_for(&"player_a")
	t.assert_equal(claims, [true, true] as Array[bool], "each unlock handler claims its reward")
	t.assert_true(_monotonic(published), "published revisions only go forward: %s" % [published])
	t.assert_equal(published.back() if not published.is_empty() else -1, state.revision, "the last announcement is the final revision")
	t.assert_equal(bag.count(&"berry"), berries + 4, "each reward is paid exactly once")
	t.assert_equal(state.stat(AchievementConditionDefinition.make_key(T.COLLECT_ITEM, &"berry")), 0,
		"a reward grant records no COLLECT_ITEM statistic")
	h.dispose()

func _test_reclaim_from_bag_handler(t: Node) -> void:
	var h := _harness([_rewarded(&"stew_reward", &"mushroom_stew")])
	var published := _record(h)
	var achievements := h.achievements
	var bag := h.players[&"player_a"].inventory
	var berries := bag.count(&"berry")
	var attempts: Array[bool] = []
	var on_bag := func() -> void: attempts.append(achievements.claim_reward(&"player_a", &"stew_reward", &"player_a").success)
	var on_unlock := func(player: StringName, id: StringName, _cause: int) -> void:
		bag.changed.connect(on_bag)
		attempts.append(achievements.claim_reward(player, id, player).success)
		bag.changed.disconnect(on_bag)
	achievements.achievement_unlocked.connect(on_unlock)
	h.achieve(T.COLLECT_ITEM, &"player_a", &"mushroom_stew")
	achievements.achievement_unlocked.disconnect(on_unlock)
	var state := achievements.state_for(&"player_a")
	t.assert_true(attempts.size() >= 2 and attempts.count(true) == 1 and attempts.back() == true,
		"the bag-signal re-claim is refused and the handler claim succeeds once: %s" % [attempts])
	t.assert_true(_monotonic(published), "published revisions only go forward: %s" % [published])
	t.assert_equal(published.back() if not published.is_empty() else -1, state.revision, "the last announcement is the final revision")
	t.assert_equal(bag.count(&"berry"), berries + 2, "one payout")
	h.dispose()
