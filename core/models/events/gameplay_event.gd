class_name GameplayEvent
extends RefCounted

var type: QuestObjectiveDefinition.ObjectiveType
var actor_player_id: StringName = &""
var target_id: StringName = &""
var amount: int = 1
# A source is one committed execution, not a content ID or a network entity ID.
# The receipt dies with the event. There is no session-long set of old keys.
var source_id: int
var generation: int
var attachment_id: int
var world_revision: int
var _submitted := false

func _init(
	p_type: QuestObjectiveDefinition.ObjectiveType = QuestObjectiveDefinition.ObjectiveType.COLLECT_ITEM,
	p_actor_player_id: StringName = &"",
	p_target_id: StringName = &"",
	p_amount: int = 1
) -> void:
	type = p_type
	actor_player_id = p_actor_player_id
	target_id = p_target_id
	amount = p_amount
	source_id = get_instance_id()
	generation = GameSession.gameplay_event_generation
	attachment_id = GameSession.event_attachment_id(actor_player_id)
	var world := GameSession.get_player_world(actor_player_id)
	world_revision = world.revision if world != null else -1

func take_for_dispatch() -> bool:
	if _submitted:
		return false
	_submitted = true
	return true

func delivery_copy() -> GameplayEvent:
	var result := GameplayEvent.new(type, actor_player_id, target_id, amount)
	result.source_id = source_id
	result.generation = generation
	result.attachment_id = attachment_id
	result.world_revision = world_revision
	result._submitted = true
	return result

func is_valid(registry: Node) -> bool:
	if amount <= 0 or amount > 0x7fffffff or target_id.is_empty():
		return false
	if type in [QuestObjectiveDefinition.ObjectiveType.KILL_ENEMY, QuestObjectiveDefinition.ObjectiveType.COLLECT_ITEM] and actor_player_id.is_empty():
		return false
	return QuestObjectiveDefinition.valid_target(type, target_id, registry)

static func kill_enemy(player_id: StringName, enemy_id: StringName) -> GameplayEvent:
	return GameplayEvent.new(QuestObjectiveDefinition.ObjectiveType.KILL_ENEMY, player_id, enemy_id, 1)

static func collect_item(player_id: StringName, item_id: StringName, quantity: int) -> GameplayEvent:
	return GameplayEvent.new(QuestObjectiveDefinition.ObjectiveType.COLLECT_ITEM, player_id, item_id, quantity)
