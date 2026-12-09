class_name GameplayEventDispatch
extends RefCounted
## Synchronous FIFO. Mutation completes before any quest signals or observers.
##
## Per event:
##   APPLYING    QuestSystem applies the event, then every state consumer's
##               apply callable (canonical state only, no external signals).
##               Facts the quest domain derived from the event (COMPLETE_QUEST,
##               DEFEAT_BOSS) are queued behind it, never applied recursively.
##   PUBLISHING  quest changes/revisions, then each consumer's publish callable
##               with the value its apply returned.
##   OBSERVING   ordinary subscribers read the committed event.
## While anything is applying or queued, saves, exports and session
## replacement are refused (callers check can_read_committed_state()). The
## facts of one transaction are queued together (submit_all) so that holds from
## its first fact to its last.

enum Phase { IDLE, APPLYING, PUBLISHING, OBSERVING }

var phase := Phase.IDLE
var _state_consumers: Array[Callable] = []
var _state_publishers: Array[Callable] = []
var _observers: Dictionary[Callable, int] = {}
var _next_subscription := 0
var _pending: Array[GameplayEvent] = []
var _publications: Array[Callable] = []
## Deepest the queue got (original + derived + re-entrant); for measurement.
var peak_pending := 0

## apply(event) mutates canonical state and may return a value; publish(value)
## receives that value in PUBLISHING. Registration and removal happen only
## between events.
func register_state_consumer(consumer: Callable, publisher: Callable = Callable()) -> bool:
	if phase != Phase.IDLE or not consumer.is_valid() or _state_consumers.has(consumer):
		return false
	_state_consumers.append(consumer)
	_state_publishers.append(publisher)
	return true

func unregister_state_consumer(consumer: Callable) -> bool:
	var index := _state_consumers.find(consumer)
	if phase != Phase.IDLE or index < 0:
		return false
	_state_consumers.remove_at(index)
	_state_publishers.remove_at(index)
	return true

func state_consumer_count() -> int:
	return _state_consumers.size()

func subscribe(consumer: Callable) -> void:
	if consumer.is_valid() and not _observers.has(consumer):
		_next_subscription += 1
		_observers[consumer] = _next_subscription

func unsubscribe(consumer: Callable) -> void:
	_observers.erase(consumer)

func reset() -> void:
	_state_consumers.clear()
	_state_publishers.clear()
	_observers.clear()
	_pending.clear()
	_publications.clear()

func has_pending() -> bool:
	return not _pending.is_empty()

func can_read_committed_state() -> bool:
	return phase != Phase.APPLYING and not has_pending()

func publish_after_events(callback: Callable) -> void:
	if can_read_committed_state():
		callback.call()
	else:
		_publications.append(callback)

func submit(event: GameplayEvent, quests: QuestSystem) -> void:
	var events: Array[GameplayEvent] = [event]
	submit_all(events, quests)

## Submits the facts of one committed transaction together (STEP 5.1). Every
## event is queued before the first is applied, so no observer of an earlier
## event (and no synchronous save it makes) can see the transaction without its
## later facts: has_pending() stays true until the last one has been applied.
## Each event is still applied, published and observed on its own, in order.
func submit_all(events: Array[GameplayEvent], quests: QuestSystem) -> void:
	var queued := false
	for event in events:
		if _enqueue(event):
			queued = true
	if not queued or phase != Phase.IDLE:
		return
	while has_pending() or not _publications.is_empty():
		if not has_pending():
			phase = Phase.PUBLISHING
			var publish: Callable = _publications.pop_front()
			if publish.is_valid():
				publish.call()
			continue
		var current: GameplayEvent = _pending.pop_front()
		var observers := _observers.duplicate()
		var consumers := _state_consumers.duplicate()
		var publishers := _state_publishers.duplicate()
		phase = Phase.APPLYING
		var changes := quests.apply_gameplay_event(current)
		var results: Array = []
		for consumer: Callable in consumers:
			results.append(consumer.call(current.delivery_copy()) if consumer.is_valid() else null)
		for fact in quests.take_derived_events():
			_enqueue(fact)
		phase = Phase.PUBLISHING
		quests.publish_event_changes(changes, current.actor_player_id)
		for index in publishers.size():
			if publishers[index].is_valid() and consumers[index].is_valid():
				publishers[index].call(results[index])
		phase = Phase.OBSERVING
		for consumer: Callable in observers:
			if not consumer.is_valid():
				unsubscribe(consumer)
			elif _observers.get(consumer, -1) == observers[consumer]:
				consumer.call(current.delivery_copy())
	phase = Phase.IDLE

func _enqueue(event: GameplayEvent) -> bool:
	if event == null or not event.take_for_dispatch():
		return false
	_pending.append(event.delivery_copy())
	peak_pending = maxi(peak_pending, _pending.size())
	return true
