class_name QuestSystem
extends RefCounted

signal quest_mutated(quest_id: StringName, scope: int, owner_player_id: StringName, revision: int)

var progression: ProgressionState
var settlement: SettlementState
var registry: Node
var player_state_resolver: Callable

func _init(
	p_progression: ProgressionState,
	p_settlement: SettlementState,
	p_registry: Node,
	p_player_state_resolver: Callable
) -> void:
	progression = p_progression
	settlement = p_settlement
	registry = p_registry
	player_state_resolver = p_player_state_resolver

func start_quest(quest_id: StringName, actor_player_id: StringName) -> CommandResult:
	var check := _start_quest(quest_id, actor_player_id)
	if check.success:
		_notify(registry.get_definition(quest_id), actor_player_id)
	return check

func _start_quest(quest_id: StringName, actor_player_id: StringName) -> CommandResult:
	var definition := registry.get_definition(quest_id) as QuestDefinition
	var check := ProgressionService.check_quest_start(quest_id, progression, registry, actor_player_id)
	if not check.success or definition == null:
		return check
	var state := QuestState.new(quest_id)
	state.initialize(definition)
	if not progression.set_quest_state(quest_id, actor_player_id, state, registry):
		return CommandResult.make(false, "Quest owner is unavailable")
	return CommandResult.make(true, "Quest started: %s" % definition.title)

func report(event: GameplayEvent) -> void:
	var changes := apply_gameplay_event(event)
	if event != null:
		publish_event_changes(changes, event.actor_player_id)

func apply_gameplay_event(event: GameplayEvent) -> Dictionary[QuestState, int]:
	var changed: Dictionary[QuestState, int] = {}
	if event == null or event.amount <= 0 or event.target_id.is_empty():
		return changed
	# Kill and collect credit require a concrete player contribution. This prevents
	# environment deaths or ownerless drops from advancing either ownership scope.
	if event.type in [QuestObjectiveDefinition.ObjectiveType.KILL_ENEMY, QuestObjectiveDefinition.ObjectiveType.COLLECT_ITEM] \
			and event.actor_player_id.is_empty():
		return changed
	# Commit every affected model before publishing any synchronous signal. A
	# quest accepted by a callback cannot join this event's recipient set.
	var states := progression.shared_quest_states.values()
	var personal := progression.get_personal_progression(event.actor_player_id)
	if personal != null:
		states.append_array(personal.quest_states.values())
	for state: QuestState in states:
		var definition := registry.get_definition(state.quest_id) as QuestDefinition
		if definition != null and state.apply_event(definition, event.type, event.target_id, event.amount, false):
			changed[state] = _bump_revision(definition, event.actor_player_id)
	return changed

func publish_event_changes(changed: Dictionary[QuestState, int], actor_player_id: StringName) -> void:
	var generation := GameSession.gameplay_event_generation
	for state in changed:
		if generation != GameSession.gameplay_event_generation:
			break
		var definition := registry.get_definition(state.quest_id) as QuestDefinition
		if definition == null or progression.get_quest_state(state.quest_id, actor_player_id, registry) != state:
			continue
		state.changed.emit()
		if generation == GameSession.gameplay_event_generation:
			_publish_revision(definition, actor_player_id, changed[state])

func claim_reward(quest_id: StringName, actor_player_id: StringName) -> CommandResult:
	var definition := registry.get_definition(quest_id) as QuestDefinition
	if definition == null:
		return CommandResult.make(false, "Unknown quest")
	var owner := actor_player_id if definition.scope == QuestDefinition.Scope.PERSONAL else &""
	var state := progression.get_quest_state(quest_id, actor_player_id, registry)
	if state == null or not state.begin_reward_claim():
		return CommandResult.make(false, "Quest reward is unavailable")
	var destination: InventoryModel
	if definition.scope == QuestDefinition.Scope.PERSONAL:
		var player_state := player_state_resolver.call(actor_player_id) as PlayerState
		destination = player_state.inventory if player_state != null else null
	else:
		destination = settlement.storage
	if destination == null:
		state.finish_reward_claim(false)
		return CommandResult.make(false, "Quest reward owner is unavailable")
	destination.begin_update()
	var outputs := ProgressionService.item_amounts(definition.reward_item_ids, definition.reward_amounts)
	var reward := destination.exchange([], ItemStack.issue_grant_instances(outputs, destination.definition_resolver))
	state.finish_reward_claim(reward.success)
	if not reward.success:
		destination.end_update()
		return reward
	var generation := GameSession.gameplay_event_generation
	var parent_revision := _bump_revision(definition, owner)
	var started: Dictionary[QuestDefinition, int] = {}
	for follow_up_id in definition.follow_up_quest_ids:
		if _start_quest(follow_up_id, actor_player_id).success:
			var follow_up := registry.get_definition(follow_up_id) as QuestDefinition
			started[follow_up] = _bump_revision(follow_up, actor_player_id)
	destination.end_update()
	if generation == GameSession.gameplay_event_generation:
		_publish_revision(definition, owner, parent_revision)
	for follow_up in started:
		if generation != GameSession.gameplay_event_generation:
			break
		_publish_revision(follow_up, actor_player_id, started[follow_up])
	return CommandResult.make(true, "Quest reward claimed")

func _notify(definition: QuestDefinition, owner_player_id: StringName) -> void:
	_publish_revision(definition, owner_player_id, _bump_revision(definition, owner_player_id))

func _bump_revision(definition: QuestDefinition, owner_player_id: StringName) -> int:
	var owner := owner_player_id if definition.scope == QuestDefinition.Scope.PERSONAL else &""
	return progression.bump_quest_revision(definition.id, owner)

func _publish_revision(definition: QuestDefinition, owner_player_id: StringName, revision: int) -> void:
	var owner := owner_player_id if definition.scope == QuestDefinition.Scope.PERSONAL else &""
	if progression.quest_revision(definition.id, owner) == revision:
		quest_mutated.emit(definition.id, int(definition.scope), owner, revision)
