class_name GameplayEventDispatch
extends RefCounted
## Synchronous FIFO. Mutation completes before any quest signals or observers.

enum Phase { IDLE, APPLYING, PUBLISHING, OBSERVING }

var phase := Phase.IDLE
var _state_consumers: Array[Callable] = []
var _observers: Dictionary[Callable, int] = {}
var _next_subscription := 0
var _pending: Array[GameplayEvent] = []
var _publications: Array[Callable] = []

func register_state_consumer(consumer: Callable) -> bool:
	if phase != Phase.IDLE or not consumer.is_valid() or _state_consumers.has(consumer):
		return false
	_state_consumers.append(consumer)
	return true

func subscribe(consumer: Callable) -> void:
	if consumer.is_valid() and not _observers.has(consumer):
		_next_subscription += 1
		_observers[consumer] = _next_subscription

func unsubscribe(consumer: Callable) -> void:
	_observers.erase(consumer)

func reset() -> void:
	_state_consumers.clear()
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
	if not event.take_for_dispatch():
		return
	_pending.append(event.delivery_copy())
	if phase != Phase.IDLE:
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
		phase = Phase.APPLYING
		var changes := quests.apply_gameplay_event(current)
		for consumer: Callable in _state_consumers:
			if consumer.is_valid():
				consumer.call(current.delivery_copy())
		phase = Phase.PUBLISHING
		quests.publish_event_changes(changes, current.actor_player_id)
		phase = Phase.OBSERVING
		for consumer: Callable in observers:
			if not consumer.is_valid():
				unsubscribe(consumer)
			elif _observers.get(consumer, -1) == observers[consumer]:
				consumer.call(current.delivery_copy())
	phase = Phase.IDLE
