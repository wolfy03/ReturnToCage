extends RefCounted

const H := preload("res://tests/fixtures/quest_domain_harness.gd")
const F := preload("res://tests/fixtures/quest_achievement_fixtures.gd")
const T := QuestObjectiveDefinition.ObjectiveType

func run(t: Node) -> void:
	for count in [1, 256, 1024, 10000]:
		for observers in [1, 4]:
			_measure(t, count, observers, false)
	for observers in [1, 4]:
		_measure(t, 10000, observers, true)
	if GameSession.has_method("register_gameplay_state_consumer"):
		_measure(t, 10000, 0, false, 1)
		_measure(t, 10000, 3, false, 1)
	# STEP 3-4: achievement consumer on an isolated dispatcher.
	for definitions in [1, 50, 100, 500]:
		for owners in [1, 2, 4]:
			_measure_achievements(t, definitions, owners, 1024, "matching")
	_measure_achievements(t, 100, 4, 10000, "matching")
	_measure_achievements(t, 500, 4, 10000, "matching")
	_measure_achievements(t, 500, 4, 1024, "unrelated")
	_measure_achievements(t, 500, 4, 1024, "saturated")
	_measure_achievements(t, 500, 4, 1024, "unlocked")
	var callback := func(_event: GameplayEvent) -> void: pass
	var start := Time.get_ticks_usec()
	for index in 10000:
		GameSession.subscribe_gameplay_events(callback)
		GameSession.unsubscribe_gameplay_events(callback)
	print("EVENT BENCH subscription_pairs=10000 elapsed_us=%s" % (Time.get_ticks_usec() - start))
	var before := _monitors()
	for index in 64:
		GameSession.start_new_game()
		GameSession.subscribe_gameplay_events(callback)
	GameSession.start_new_game()
	print("EVENT BENCH reset_count=65 before=%s after=%s" % [before, _monitors()])

func _measure(t: Node, count: int, observer_count: int, burst: bool, state_consumers: int = 0) -> void:
	GameSession.start_new_game()
	GameSession.start_quest(&"sewer_supplies")
	var owner := GameSession.get_local_player_id()
	var meter := {"delivered": 0, "mutated": 0, "peak": 0, "sample": null}
	for index in state_consumers:
		GameSession.call("register_gameplay_state_consumer", func(event: GameplayEvent) -> void:
			meter.mutated += 1
			if meter.sample == null:
				meter.sample = weakref(event)
		)
	for slot in observer_count:
		GameSession.subscribe_gameplay_events(func(event: GameplayEvent) -> void:
			meter.delivered += 1
			if slot != 0:
				return
			if meter.delivered == 1:
				meter.sample = weakref(event)
				if burst:
					for index in range(1, count):
						GameSession.report_gameplay_event(GameplayEvent.collect_item(owner, &"berry", 1))
			meter.peak = maxi(meter.peak, GameSession._gameplay_events._pending.size())
		)
	var before := _monitors()
	var started := Time.get_ticks_usec()
	for index in (1 if burst else count):
		GameSession.report_gameplay_event(GameplayEvent.collect_item(owner, &"berry", 1))
	var elapsed := Time.get_ticks_usec() - started
	var pending := GameSession._gameplay_events._pending.size()
	t.assert_equal(meter.delivered, count * observer_count, "every benchmark source reaches every observer")
	t.assert_equal(meter.mutated, count * state_consumers, "each registered state consumer applies all sources")
	t.assert_equal(pending, 0, "benchmark drains the queue")
	t.assert_true(meter.sample.get_ref() == null, "the dispatcher releases the sampled event")
	print("EVENT BENCH events=%s observers=%s state_consumers=%s burst=%s elapsed_us=%s peak=%s pending=%s before=%s after=%s" % [
		count, observer_count, state_consumers, burst, elapsed, meter.peak, pending, before, _monitors(),
	])

func _monitors() -> Array[int]:
	return [
		int(Performance.get_monitor(Performance.MEMORY_STATIC)),
		int(Performance.get_monitor(Performance.OBJECT_COUNT)),
		int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)),
	]

## definitions: STAT_THRESHOLD KILL_ENEMY(sewer_beetle) with thresholds 1..N, so
## every kill checks all N and unlocks the ones it reaches. Modes:
## matching  kills spread over the owners
## unrelated collects of an item no achievement reads (only the all-items key)
## saturated kills whose statistics are already at the int32 limit
## unlocked  kills while every achievement is already unlocked (stats still move)
func _measure_achievements(t: Node, definition_count: int, owner_count: int, event_count: int, mode: String) -> void:
	var content: Array[ContentDefinition] = []
	for index in definition_count:
		content.append(F.achievement(StringName("bench_kills_%d" % index),
			[F.condition(&"kills", AchievementConditionDefinition.Kind.STAT_THRESHOLD, T.KILL_ENEMY, &"sewer_beetle", index + 1)]))
	var owners: Array[StringName] = []
	for index in owner_count:
		owners.append(StringName("bench_owner_%d" % index))
	var h := H.new(content, owners)
	var dispatch := GameplayEventDispatch.new()
	var meter := {"candidates": 0, "unlocked": 0, "published": 0, "sample": null}
	var publish := func(changes: AchievementSystem.Changes) -> void:
		meter.candidates += changes.candidates_checked
		meter.unlocked += changes.unlocked.size()
		if changes.has_changes():
			meter.published += 1
		h.achievements.publish_changes(changes)
	dispatch.register_state_consumer(Callable(h.achievements, "apply_gameplay_event"), publish)
	var kill_key := AchievementConditionDefinition.make_key(T.KILL_ENEMY, &"sewer_beetle")
	var all_kills := AchievementConditionDefinition.make_key(T.KILL_ENEMY, &"")
	for owner in owners:
		var record := h.achievements.state_for(owner)
		if mode == "saturated":
			for key in [kill_key, all_kills]:
				record.stats[key] = QuestObjectiveDefinition.MAX_AMOUNT
				record.seen[key] = true
		if mode == "unlocked":
			for definition in content:
				record.unlock(definition.id, 0, false, AchievementState.Cause.LIVE_EVENT)
	var revisions_before := 0
	for owner in owners:
		revisions_before += h.achievements.state_for(owner).revision
	var before := _monitors()
	var started := Time.get_ticks_usec()
	for index in event_count:
		var owner := owners[index % owner_count]
		var event: GameplayEvent
		if mode == "unrelated":
			event = GameplayEvent.new(T.COLLECT_ITEM, owner, &"water_drop", 1)
		else:
			event = GameplayEvent.new(T.KILL_ENEMY, owner, &"sewer_beetle", 1)
		if index == 0:
			meter.sample = weakref(event)
		dispatch.submit(event, h.system)
	var elapsed := Time.get_ticks_usec() - started
	var revisions := -revisions_before
	for owner in owners:
		revisions += h.achievements.state_for(owner).revision
	t.assert_true(not dispatch.has_pending() and dispatch.phase == GameplayEventDispatch.Phase.IDLE, "achievement benchmark drains")
	t.assert_true(meter.sample.get_ref() == null, "achievement benchmark releases its events")
	var expected_unlocks := 0
	if mode == "matching":
		for owner in owners:
			expected_unlocks += mini(definition_count, ceili(float(event_count - owners.find(owner)) / owner_count))
	t.assert_equal(meter.unlocked, expected_unlocks, "every reachable achievement unlocked exactly once (%s)" % mode)
	if mode == "saturated":
		t.assert_equal([revisions, meter.published], [0, 0], "saturated events publish nothing")
	if mode == "unlocked":
		t.assert_equal([meter.unlocked, revisions], [0, event_count], "already unlocked achievements stay single; statistics still count")
	print("ACH BENCH defs=%s owners=%s events=%s mode=%s elapsed_us=%s per_event_us=%.2f candidates=%s unlocked=%s revisions=%s published=%s peak=%s before=%s after=%s" % [
		definition_count, owner_count, event_count, mode, elapsed, float(elapsed) / event_count, meter.candidates,
		meter.unlocked, revisions, meter.published, dispatch.peak_pending, before, _monitors(),
	])
	h.dispose()
