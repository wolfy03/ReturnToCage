class_name QuestUICommandController
extends Node
## Owns only this screen's request. The service owns timeout and authority.

signal changed
signal completed(result: QuestIntentResult)

var service: QuestReplicationService
var busy: bool:
	get:
		return _request != null

class Request:
	var action: QuestIntentCommand.Action
	var target: StringName
	var run: int
	var quantity: int
	var sequence := 0
	var early: Dictionary[int, QuestIntentResult] = {}

var _request: Request

func bind(source: QuestReplicationService) -> void:
	service = source
	service.command_completed.connect(_receive)

func submit(action: QuestIntentCommand.Action, target: StringName, run: int = 0, quantity: int = 0,
		batch: VillageTradeBatch = null) -> bool:
	if busy or not is_instance_valid(service) or not service.supports_intent_results():
		return false
	var request := Request.new()
	request.action = action
	request.target = target
	request.run = run
	request.quantity = quantity
	_request = request
	changed.emit()
	if _request != request:
		return false
	match action:
		QuestIntentCommand.Action.TALK:
			request.sequence = service.request_talk(target)
		QuestIntentCommand.Action.SELL_BATCH, QuestIntentCommand.Action.BUY_BATCH:
			request.sequence = service.request_batch(batch)
		QuestIntentCommand.Action.BUY, QuestIntentCommand.Action.SELL, QuestIntentCommand.Action.SELL_LOOT:
			request.sequence = service.request_trade(action, target, quantity)
		QuestIntentCommand.Action.CLAIM_ACHIEVEMENT:
			request.sequence = service.request_achievement_reward(target)
		_:
			request.sequence = service.request_quest_action(action, target, run)
	if _request != request:
		if request.sequence > 0 and is_instance_valid(service):
			service.cancel_intent(request.sequence)
		return false
	var early: QuestIntentResult = request.early.get(request.sequence)
	request.early.clear()
	if early != null:
		_finish(early)
	elif request.sequence == 0 or not service.is_intent_pending(request.sequence):
		_request = null
		changed.emit()
		return false
	return true

func _receive(result: QuestIntentResult) -> void:
	var request := _request
	if request == null or result.action != request.action or result.target_id != request.target or result.expected_run != request.run \
			or result.quantity != request.quantity:
		return
	if request.sequence == 0:
		request.early[result.sequence] = result
	elif result.sequence == request.sequence:
		_finish(result)

func _finish(result: QuestIntentResult) -> void:
	_request = null
	completed.emit(result)
	changed.emit()

func cancel() -> void:
	var request := _request
	_request = null
	if request != null:
		if request.sequence > 0 and is_instance_valid(service):
			service.cancel_intent(request.sequence)
		changed.emit()

func _exit_tree() -> void:
	if is_instance_valid(service) and service.command_completed.is_connected(_receive):
		service.command_completed.disconnect(_receive)
	cancel()
