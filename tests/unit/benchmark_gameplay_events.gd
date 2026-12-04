extends RefCounted

func run(t: Node) -> void:
	for count in [1, 256, 1024, 10000]:
		for observers in [1, 4]:
			_measure(t, count, observers, false)
	for observers in [1, 4]:
		_measure(t, 10000, observers, true)
	if GameSession.has_method("register_gameplay_state_consumer"):
		_measure(t, 10000, 0, false, 1)
		_measure(t, 10000, 3, false, 1)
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
