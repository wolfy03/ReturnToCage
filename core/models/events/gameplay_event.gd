class_name GameplayEvent
extends RefCounted
## Producers own one value per committed execution and submit it without changing
## its captured context. The dispatcher stores a sealed receipt copy and gives
## each callable a separate, non-submittable copy. This is an in-process contract.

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
	p_amount: int = 1,
	receipt: GameplayEvent = null
) -> void:
	type = p_type
	actor_player_id = p_actor_player_id
	target_id = p_target_id
	amount = p_amount
	if receipt != null:
		source_id = receipt.source_id
		generation = receipt.generation
		attachment_id = receipt.attachment_id
		world_revision = receipt.world_revision
		_submitted = true
		return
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
	return GameplayEvent.new(type, actor_player_id, target_id, amount, self)

## The per-kind contract (target meaning, amount range, contributor) lives in
## QuestObjectiveDefinition so content validation and event validation agree.
func is_valid(registry: Node) -> bool:
	if not QuestObjectiveDefinition.is_known_type(type) or target_id.is_empty():
		return false
	if amount <= 0 or amount > QuestObjectiveDefinition.max_event_amount(type):
		return false
	if QuestObjectiveDefinition.requires_actor(type) and actor_player_id.is_empty():
		return false
	return QuestObjectiveDefinition.valid_target(type, target_id, registry)

static func kill_enemy(player_id: StringName, enemy_id: StringName) -> GameplayEvent:
	return GameplayEvent.new(QuestObjectiveDefinition.ObjectiveType.KILL_ENEMY, player_id, enemy_id, 1)

static func collect_item(player_id: StringName, item_id: StringName, quantity: int) -> GameplayEvent:
	return GameplayEvent.new(QuestObjectiveDefinition.ObjectiveType.COLLECT_ITEM, player_id, item_id, quantity)
