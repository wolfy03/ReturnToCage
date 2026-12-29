class_name QuestSystem
extends RefCounted
## Authoritative quest commands and gameplay-event progress. Knows nothing about
## the network; callers (GameSession, adapters) establish authority and identity.
##
## Two rule sets share this one implementation:
## - legacy (extended_rules = false, what GameSession builds today): the shipped
##   behaviour. Start policy, reports, expected runs, unlock rewards and
##   history-based gates are ignored, and a repeatable quest restarts at run 1,
##   so every state stays exactly representable in Save v5 / protocol v20.
## - extended (fixtures now; production once Save v6 / protocol v21 exist):
##   start policy and NPC context, reports, expected_run on commands, run
##   history kept across repeats, history-based prerequisites, shared unlocks on
##   claim, and AUTO start evaluation.
##
## Compatibility boundary (Save v6): a loaded state that the legacy rules could
## not have produced (a later run, a pending report, history beyond the current
## run) is protected under legacy rules. It earns no progress and accepts no
## start or claim, so the legacy rules can never reset its history or overwrite
## its report and claim flags. It waits, unchanged, for the extended rules.

signal history_completed(event: GameplayEvent)
signal quest_mutated(quest_id: StringName, scope: int, owner_player_id: StringName, revision: int)

enum StartVia { COMMAND, FOLLOW_UP, AUTO }

var progression: ProgressionState
var settlement: SettlementState
var registry: Node
var player_state_resolver: Callable
var extended_rules: bool = false
## Facts derived while applying the current event; the dispatcher queues them
## behind it (take_derived_events). Extended rules only.
var _derived: Array[GameplayEvent] = []

func _init(
	p_progression: ProgressionState,
	p_settlement: SettlementState,
	p_registry: Node,
	p_player_state_resolver: Callable,
	p_extended_rules: bool = false
) -> void:
	progression = p_progression
	settlement = p_settlement
	registry = p_registry
	player_state_resolver = p_player_state_resolver
	extended_rules = p_extended_rules

## Accepts a quest for actor_player_id. context is the approved NPC conversation
## (required by the NPC start policy under extended rules). expected_previous_run
## is the run the requester saw (0 before the first acceptance); -1 skips the check.
func start_quest(quest_id: StringName, actor_player_id: StringName,
		context: QuestInteractionContext = null, expected_previous_run: int = -1) -> CommandResult:
	var check := _start_quest(quest_id, actor_player_id, context, expected_previous_run, StartVia.COMMAND)
	if check.success:
		var definition := registry.get_definition(quest_id) as QuestDefinition
		var state := progression.get_quest_state(quest_id, actor_player_id, registry)
		var completed_now := credit_prior_progress(definition, state)
		var revision := _bump_revision(definition, actor_player_id)
		if completed_now:
			var fact := GameplayEvent.new(QuestObjectiveDefinition.ObjectiveType.COMPLETE_QUEST, actor_player_id, quest_id)
			fact.domain_scope = definition.scope
			fact.run_id = state.run_id
			history_completed.emit(fact)
		_publish_revision(definition, actor_player_id, revision)
	return check

## Use the same saved party records on acceptance and on recovery of an
## unfinished save. Never replay kills, pickups or upgrades into other quests.
func credit_prior_progress(definition: QuestDefinition, state: QuestState) -> bool:
	if not extended_rules or definition == null or state == null or state.completed or definition.repeatable:
		return false
	for objective in definition.objectives:
		if not objective.credit_history:
			continue
		var amount := 0
		var target := objective.target_id
		if objective.type == QuestObjectiveDefinition.ObjectiveType.UPGRADE_FACILITY:
			amount = settlement.facility_levels.get(target, 0)
		else:
			var key := AchievementConditionDefinition.make_key(objective.type, target)
			for owner in progression.personal_progression:
				var history := progression.get_personal_progression(owner).achievements
				if history != null:
					amount = maxi(amount, history.stat(key))
				if objective.type == QuestObjectiveDefinition.ObjectiveType.COLLECT_ITEM:
					var player := player_state_resolver.call(owner) as PlayerState
					if player != null:
						amount = maxi(amount, player.inventory.count(target))
			if objective.type == QuestObjectiveDefinition.ObjectiveType.COLLECT_ITEM:
				amount = maxi(amount, settlement.storage.count(target))
		amount -= state.objective_progress(objective.objective_id)
		if amount > 0:
			state.apply_event(definition, objective.type, target, amount, false, definition.report_required)
	return state.completed

func reconcile_loaded_goals() -> void:
	for id in progression.shared_quest_states:
		credit_prior_progress(registry.get_definition(id) as QuestDefinition, progression.shared_quest_states[id])

## Whether start_quest would succeed now. Read-only: a journal derives
## "can accept" from this instead of storing it.
func can_start_quest(quest_id: StringName, actor_player_id: StringName,
		context: QuestInteractionContext = null, expected_previous_run: int = -1) -> CommandResult:
	return _start_check(quest_id, actor_player_id, context, expected_previous_run, StartVia.COMMAND)

func _start_check(quest_id: StringName, actor_player_id: StringName, context: QuestInteractionContext,
		expected_previous_run: int, via: StartVia) -> CommandResult:
	var definition := registry.get_definition(quest_id) as QuestDefinition
	var check := ProgressionService.check_quest_start(quest_id, progression, registry, actor_player_id, extended_rules)
	if not check.success or definition == null:
		return check
	var previous := progression.get_quest_state(quest_id, actor_player_id, registry)
	if is_protected(previous):
		return CommandResult.make(false, PROTECTED_MESSAGE)
	if expected_previous_run >= 0 and expected_previous_run != (previous.run_id if previous != null else 0):
		return CommandResult.make(false, "Quest run changed", [], &"run_changed")
	if extended_rules:
		match definition.start_policy:
			QuestDefinition.StartPolicy.NPC:
				if via != StartVia.COMMAND or context == null or not context.is_for(definition.offer_npc_id, actor_player_id):
					return CommandResult.make(false, "Accept this quest from %s" % definition.offer_npc_id)
			QuestDefinition.StartPolicy.AUTO:
				if via == StartVia.COMMAND:
					return CommandResult.make(false, "Quest starts automatically")
	return CommandResult.make(true)

func _start_quest(quest_id: StringName, actor_player_id: StringName, context: QuestInteractionContext,
		expected_previous_run: int, via: StartVia) -> CommandResult:
	var check := _start_check(quest_id, actor_player_id, context, expected_previous_run, via)
	var definition := registry.get_definition(quest_id) as QuestDefinition
	if not check.success or definition == null:
		return check
	var state := progression.get_quest_state(quest_id, actor_player_id, registry)
	if state != null:
		# A claimed repeatable run: the same object starts its next run.
		if not state.begin_next_run(definition, extended_rules):
			return CommandResult.make(false, "Quest has reached its run limit")
	else:
		state = QuestState.new(quest_id)
		state.initialize(definition)
		if not progression.set_quest_state(quest_id, actor_player_id, state, registry):
			return CommandResult.make(false, "Quest owner is unavailable")
	return CommandResult.make(true, "Quest started: %s" % definition.title)

## Starts every AUTO quest whose conditions now hold and that actor_player_id's
## domain has never started. Never resets an existing run, so calling it again
## after a load, reconnect or replayed event changes nothing. Callers invoke it
## at the defined evaluation points (new game, new personal state); completions,
## claims and unlocks inside this system evaluate it themselves.
func evaluate_auto_starts(actor_player_id: StringName) -> Array[StringName]:
	var started: Array[StringName] = []
	for definition in _auto_start(actor_player_id):
		started.append(definition.id)
		_notify(definition, actor_player_id)
	return started

func _auto_start(actor_player_id: StringName) -> Array[QuestDefinition]:
	var started: Array[QuestDefinition] = []
	if not extended_rules:
		return started
	var candidates: Array[QuestDefinition] = []
	for content in registry.all_definitions():
		if content is QuestDefinition and content.start_policy == QuestDefinition.StartPolicy.AUTO:
			candidates.append(content)
	candidates.sort_custom(func(left: QuestDefinition, right: QuestDefinition) -> bool: return String(left.id) < String(right.id))
	for definition in candidates:
		if definition.scope == QuestDefinition.Scope.PERSONAL and actor_player_id.is_empty():
			continue
		if progression.get_quest_state(definition.id, actor_player_id, registry) != null:
			continue
		if _start_quest(definition.id, actor_player_id, null, -1, StartVia.AUTO).success:
			started.append(definition)
	return started

func report(event: GameplayEvent) -> void:
	var changes := apply_gameplay_event(event)
	if event != null:
		publish_event_changes(changes, event.actor_player_id)

## Facts derived from the last applied event, handed over once.
func take_derived_events() -> Array[GameplayEvent]:
	var result := _derived
	_derived = []
	return result

func apply_gameplay_event(event: GameplayEvent) -> Dictionary[QuestState, int]:
	var changed: Dictionary[QuestState, int] = {}
	_derived.clear()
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
	var completed_any := false
	for state: QuestState in states:
		var definition := registry.get_definition(state.quest_id) as QuestDefinition
		if definition == null or is_protected(state):
			continue
		var was_completed := state.completed
		if state.apply_event(definition, event.type, event.target_id, event.amount, false, _requires_report(definition)):
			changed[state] = _bump_revision(definition, event.actor_player_id)
			if state.completed and not was_completed:
				completed_any = true
				_derive_completion(event, definition, state)
	_derive_boss(event)
	# A completion can satisfy an AUTO quest's prerequisites. Newly started quests
	# did not exist when this event began, so they start at zero progress.
	if completed_any:
		for definition in _auto_start(event.actor_player_id):
			var started := progression.get_quest_state(definition.id, event.actor_player_id, registry)
			changed[started] = _bump_revision(definition, event.actor_player_id)
	return changed

## COMPLETE_QUEST once per owner-domain + quest + run, at the completion
## transition (not at the claim). A PERSONAL fact belongs to its owner, who is
## the event's contributor. A shared fact is one fact for the shared domain;
## its actor is the player whose event met the last objective (the only one who
## gets personal credit), or empty for an ownerless completion.
func _derive_completion(event: GameplayEvent, definition: QuestDefinition, state: QuestState) -> void:
	if not extended_rules:
		return
	var personal := definition.scope == QuestDefinition.Scope.PERSONAL
	_derived.append(GameplayEvent.derived_from(event, QuestObjectiveDefinition.ObjectiveType.COMPLETE_QUEST,
		definition.id, int(definition.scope), event.actor_player_id if personal else &"", state.run_id))

## DEFEAT_BOSS from a contributed kill of an explicitly classified boss. The
## kill itself still counts as KILL_ENEMY; an environment death derives nothing.
func _derive_boss(event: GameplayEvent) -> void:
	if not extended_rules or event.type != QuestObjectiveDefinition.ObjectiveType.KILL_ENEMY or event.actor_player_id.is_empty():
		return
	var enemy := registry.get_definition(event.target_id) as EnemyDefinition
	if enemy != null and enemy.is_boss:
		_derived.append(GameplayEvent.derived_from(event, QuestObjectiveDefinition.ObjectiveType.DEFEAT_BOSS, event.target_id))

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

## Records that the completed current run was reported to its report NPC.
## Extended rules only. Distance, life and sender belong to the NPC adapter.
func report_quest(quest_id: StringName, actor_player_id: StringName,
		context: QuestInteractionContext, expected_run: int) -> CommandResult:
	if not extended_rules:
		return CommandResult.make(false, "Quest reports are not enabled")
	var definition := registry.get_definition(quest_id) as QuestDefinition
	if definition == null:
		return CommandResult.make(false, "Unknown quest")
	var state := progression.get_quest_state(quest_id, actor_player_id, registry)
	if state == null:
		return CommandResult.make(false, "Quest not started")
	if state.run_id != expected_run:
		return CommandResult.make(false, "Quest run changed", [], &"run_changed")
	if not definition.report_required:
		return CommandResult.make(false, "Quest needs no report")
	if not state.completed:
		return CommandResult.make(false, "Quest objectives are not complete")
	if state.reported:
		return CommandResult.make(false, "Quest already reported")
	if context == null or not context.is_for(definition.report_npc_id, actor_player_id):
		return CommandResult.make(false, "Report this quest to %s" % definition.report_npc_id)
	state.mark_reported()
	_notify(definition, actor_player_id)
	return CommandResult.make(true, "Quest reported")

## Pays the current run's reward. Under extended rules expected_run must name
## the current run, so a request made for an earlier run can never pay a later one.
func claim_reward(quest_id: StringName, actor_player_id: StringName, expected_run: int = -1) -> CommandResult:
	var definition := registry.get_definition(quest_id) as QuestDefinition
	if definition == null:
		return CommandResult.make(false, "Unknown quest")
	var owner := actor_player_id if definition.scope == QuestDefinition.Scope.PERSONAL else &""
	var state := progression.get_quest_state(quest_id, actor_player_id, registry)
	if is_protected(state):
		return CommandResult.make(false, PROTECTED_MESSAGE)
	if state != null and (expected_run >= 0 or extended_rules) and state.run_id != expected_run:
		return CommandResult.make(false, "Quest run changed", [], &"run_changed")
	if state == null or not state.begin_reward_claim():
		return CommandResult.make(false, "Quest reward is unavailable", [], &"reward_unavailable")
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
		reward.code = &"reward_inventory_rejected"
		return reward
	# Everything below is deterministic and happens before any observer runs:
	# claim flags, shared unlocks and follow-up runs commit together with the
	# items, so a save made from the inventory signal sees all of them.
	var generation := GameSession.gameplay_event_generation
	var parent_revision := _bump_revision(definition, owner)
	var unlocked := extended_rules and progression.grant_unlocks(
		definition.unlock_region_ids, definition.unlock_exit_ids, definition.unlock_flags)
	var started: Dictionary[QuestDefinition, int] = {}
	for follow_up_id in definition.follow_up_quest_ids:
		var follow_up := registry.get_definition(follow_up_id) as QuestDefinition
		# An NPC-offered follow-up becomes acceptable at its NPC instead.
		if follow_up == null or (extended_rules and follow_up.start_policy == QuestDefinition.StartPolicy.NPC):
			continue
		if _start_quest(follow_up_id, actor_player_id, null, -1, StartVia.FOLLOW_UP).success:
			started[follow_up] = _bump_revision(follow_up, actor_player_id)
	for auto_started in _auto_start(actor_player_id):
		started[auto_started] = _bump_revision(auto_started, actor_player_id)
	if unlocked:
		progression.mark_shared_changed()
	destination.end_update()
	if generation == GameSession.gameplay_event_generation:
		_publish_revision(definition, owner, parent_revision)
	for follow_up in started:
		if generation != GameSession.gameplay_event_generation:
			break
		_publish_revision(follow_up, actor_player_id, started[follow_up])
	return CommandResult.make(true, "Quest reward claimed")

const PROTECTED_MESSAGE := "This quest's saved history needs a newer quest system"

## True for a state the active rules must not change (see the class comment).
func is_protected(state: QuestState) -> bool:
	return not extended_rules and state != null and not state.is_v5_representable()

func _requires_report(definition: QuestDefinition) -> bool:
	return extended_rules and definition.report_required

func _notify(definition: QuestDefinition, owner_player_id: StringName) -> void:
	_publish_revision(definition, owner_player_id, _bump_revision(definition, owner_player_id))

func _bump_revision(definition: QuestDefinition, owner_player_id: StringName) -> int:
	var owner := owner_player_id if definition.scope == QuestDefinition.Scope.PERSONAL else &""
	return progression.bump_quest_revision(definition.id, owner)

func _publish_revision(definition: QuestDefinition, owner_player_id: StringName, revision: int) -> void:
	var owner := owner_player_id if definition.scope == QuestDefinition.Scope.PERSONAL else &""
	if progression.quest_revision(definition.id, owner) == revision:
		quest_mutated.emit(definition.id, int(definition.scope), owner, revision)
