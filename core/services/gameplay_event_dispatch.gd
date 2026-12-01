class_name GameplayEventDispatch
extends RefCounted
## Synchronous FIFO. Only pending work and currently subscribed observers are retained.

var _consumers: Array[Callable] = []
var _pending: Array[GameplayEvent] = []
var _delivering := false

func subscribe(consumer: Callable) -> void:
	if consumer.is_valid() and not _consumers.has(consumer):
		_consumers.append(consumer)

func unsubscribe(consumer: Callable) -> void:
	_consumers.erase(consumer)

func reset() -> void:
	_consumers.clear()
	_pending.clear()

func has_pending() -> bool:
	return not _pending.is_empty()

func submit(event: GameplayEvent, quests: QuestSystem) -> void:
	if not event.take_for_dispatch():
		return
	_pending.append(event.delivery_copy())
	if _delivering:
		return
	_delivering = true
	while not _pending.is_empty():
		var current: GameplayEvent = _pending.pop_front()
		var observers := _consumers.duplicate()
		quests.report(current)
		for consumer: Callable in observers:
			if current.generation != GameSession.gameplay_event_generation:
				break
			if not consumer.is_valid():
				unsubscribe(consumer)
			elif _consumers.has(consumer):
				consumer.call(current.delivery_copy())
	_delivering = false
