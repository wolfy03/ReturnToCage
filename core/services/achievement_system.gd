class_name AchievementSystem
extends RefCounted
## Personal achievement domain. Independent of QuestSystem: every approved event
## counts toward its contributor's statistics whether or not any quest is
## active, matches, is complete or is saturated, and whether or not an
## achievement reads that statistic yet.
##
## Owner = event.actor_player_id resolved to that player's
## PersonalProgressionState.achievements (created on first use). Events without
## a contributor (environment kills, ownerless shared facts) build no personal
## statistics. Only the authority calls this; it knows nothing about the network.
##
## apply_gameplay_event() mutates canonical state and emits nothing, so it can
## run as a GameplayEventDispatch state consumer in APPLYING. publish_changes()
## emits the signals in the PUBLISHING step. GameSession builds one per session.

signal achievement_unlocked(player_id: StringName, achievement_id: StringName, cause: AchievementState.Cause)
signal achievement_state_changed(player_id: StringName, revision: int)

## The result of one apply_* call, handed to publish_changes().
class Changes:
	extends RefCounted
	var player_id: StringName
	var revision: int = 0
	var unlocked: Array[StringName] = []
	var cause: AchievementState.Cause = AchievementState.Cause.LIVE_EVENT
	var candidates_checked: int = 0
	func has_changes() -> bool:
		return revision > 0

var progression: ProgressionState
var registry: Node
var player_state_resolver: Callable
var clock: Callable
## stat key -> achievements with a condition on it. Each achievement is listed
## once per key even when two of its conditions read the same key.
var _index: Dictionary[StringName, Array] = {}
var _definitions: Array[AchievementDefinition] = []
## condition -> its stat key, computed once per index build (formatting the key
## for every evaluation dominated the cost with hundreds of achievements).
var _condition_keys: Dictionary = {}
## [owner, state] pairs whose newer revision waits for the announcement in
## progress.
var _announce_queue: Array[Array] = []
var _announcing := false
## Set when the session replaces this system: nothing it still has queued is
## announced afterwards.
var _retired := false

func _init(p_progression: ProgressionState, p_registry: Node, p_player_state_resolver: Callable,
		p_clock: Callable = Callable()) -> void:
	progression = p_progression
	registry = p_registry
	player_state_resolver = p_player_state_resolver
	clock = p_clock
	rebuild_index()

## Re-reads achievement definitions from the registry. Call after content
## changes, then reevaluate_owner() for existing players.
func rebuild_index() -> void:
	_index.clear()
	_definitions.clear()
	_condition_keys.clear()
	for content in registry.all_definitions():
		if content is AchievementDefinition:
			_definitions.append(content)
	_definitions.sort_custom(func(left: AchievementDefinition, right: AchievementDefinition) -> bool:
		return String(left.id) < String(right.id))
	for definition in _definitions:
		for condition in definition.conditions:
			if condition == null:
				continue
			var key := condition.stat_key()
			_condition_keys[condition] = key
			var listed: Array = _index.get_or_add(key, [])
			if not listed.has(definition):
				listed.append(definition)

func indexed_definitions(key: StringName) -> Array:
	return _index.get(key, []).duplicate()

func state_for(player_id: StringName) -> AchievementState:
	var personal := progression.get_personal_progression(player_id) if not player_id.is_empty() else null
	if personal == null:
		return null
	if personal.achievements == null:
		personal.achievements = AchievementState.new(player_id)
	return personal.achievements

func apply_gameplay_event(event: GameplayEvent) -> Changes:
	var changes := Changes.new()
	if event == null or event.actor_player_id.is_empty() or event.amount <= 0 or event.target_id.is_empty():
		return changes
	changes.player_id = event.actor_player_id
	var state := state_for(event.actor_player_id)
	if state == null or not state.record_event(event.type, event.target_id, event.amount):
		return changes
	# Only achievements reading this event's keys can have just become true. An
	# achievement on both keys is checked once (dictionary, not Array.has, which
	# made this quadratic in the number of achievements per key).
	var specific: Array = _index.get(AchievementConditionDefinition.make_key(event.type, event.target_id), [])
	var bucket: Array = _index.get(AchievementConditionDefinition.make_key(event.type, &""), [])
	var candidates: Array = specific
	if not bucket.is_empty():
		var listed: Dictionary = {}
		candidates = []
		for definition in specific + bucket:
			if not listed.has(definition):
				listed[definition] = true
				candidates.append(definition)
	_unlock_satisfied(state, candidates, AchievementState.Cause.LIVE_EVENT, changes)
	changes.revision = state.revision
	return changes

## Evaluates every not-yet-unlocked achievement against the owner's stored
## statistics. GameSession calls it once for each saved player after a load, for
## definitions added since the save. Unlocks are marked REEVALUATION. Existing
## unlocks are never repeated and nothing is paid.
func reevaluate_owner(player_id: StringName) -> Changes:
	var changes := Changes.new()
	changes.player_id = player_id
	changes.cause = AchievementState.Cause.REEVALUATION
	var state := state_for(player_id)
	if state == null:
		return changes
	var before := state.revision
	_unlock_satisfied(state, _definitions, AchievementState.Cause.REEVALUATION, changes)
	if state.revision != before:
		changes.revision = state.revision
	return changes

## Unlock signals first, then one state announcement. A handler may claim a
## reward synchronously and announce a newer revision itself; the closing
## announcement then carries the state's current revision or is skipped, so
## observers never see the revision go backwards.
func publish_changes(changes: Changes) -> void:
	if changes == null or not changes.has_changes() or _retired:
		return
	for achievement_id in changes.unlocked:
		achievement_unlocked.emit(changes.player_id, achievement_id, changes.cause)
	_announce(changes.player_id, state_for(changes.player_id))

## Stops this instance from announcing anything more (session replacement).
func retire() -> void:
	_retired = true
	_announce_queue.clear()

## Emits achievement_state_changed only for a revision newer than the last one
## announced for this state. One revision reaches every subscriber before the
## next is emitted (STEP 5.1): an announcement requested while one is being
## delivered (a subscriber claiming a reward) is queued, and the queue then
## emits the state's latest revision once. So each subscriber sees strictly
## increasing revisions per owner and the last one it sees is the current one.
func _announce(player_id: StringName, state: AchievementState) -> void:
	if _retired or state == null or state.revision <= state.published_revision:
		return
	var entry: Array = [player_id, state]
	if not _announce_queue.has(entry):
		_announce_queue.append(entry)
	if _announcing:
		return
	_announcing = true
	while not _announce_queue.is_empty() and not _retired:
		var next: Array = _announce_queue.pop_front()
		var queued: AchievementState = next[1]
		if queued.revision <= queued.published_revision:
			continue
		queued.published_revision = queued.revision
		achievement_state_changed.emit(next[0], queued.revision)
	_announcing = false

func is_satisfied(state: AchievementState, definition: AchievementDefinition) -> bool:
	if definition.conditions.is_empty():
		return false
	for condition in definition.conditions:
		if condition == null:
			return false
		var key: StringName = _condition_keys.get(condition, &"")
		if key.is_empty():
			key = condition.stat_key()
		match condition.kind:
			AchievementConditionDefinition.Kind.STAT_THRESHOLD:
				if state.stat(key) < condition.threshold:
					return false
			AchievementConditionDefinition.Kind.EVENT_OCCURRED:
				if not state.has_seen(key):
					return false
			_:
				return false
	return true

func _unlock_satisfied(state: AchievementState, candidates: Array, cause: AchievementState.Cause, changes: Changes) -> void:
	for definition: AchievementDefinition in candidates:
		changes.candidates_checked += 1
		if state.is_unlocked(definition.id) or not is_satisfied(state, definition):
			continue
		if state.unlock(definition.id, _now(), definition.has_reward(), cause):
			changes.unlocked.append(definition.id)

func _now() -> int:
	return int(clock.call()) if clock.is_valid() else int(Time.get_unix_time_from_system())

## Pays a pending reward into the owner's general bag. requester_player_id is
## the validated player asking; only the owner may claim. A full bag keeps the
## reward PENDING. Grants never report COLLECT_ITEM.
func claim_reward(owner_player_id: StringName, achievement_id: StringName, requester_player_id: StringName) -> CommandResult:
	if requester_player_id != owner_player_id:
		return CommandResult.make(false, "Only the owner can claim this achievement reward")
	var definition := registry.get_definition(achievement_id) as AchievementDefinition
	if definition == null:
		return CommandResult.make(false, "Unknown achievement")
	var personal := progression.get_personal_progression(owner_player_id)
	var state := personal.achievements if personal != null else null
	var record := state.unlock_record(achievement_id) if state != null else null
	if record == null:
		return CommandResult.make(false, "Achievement not unlocked")
	if record.reward_status == AchievementState.RewardStatus.NONE:
		return CommandResult.make(false, "Achievement has no reward")
	if record.reward_status == AchievementState.RewardStatus.CLAIMED:
		return CommandResult.make(false, "Achievement reward already claimed")
	var player_state := player_state_resolver.call(owner_player_id) as PlayerState
	var bag := player_state.inventory if player_state != null else null
	if bag == null:
		return CommandResult.make(false, "Achievement reward owner is unavailable")
	if not definition.has_reward() or not definition.validate_reward(registry).is_empty():
		return CommandResult.make(false, "Achievement reward content is unavailable", [], &"reward_content_unavailable")
	if not state.begin_reward_claim(achievement_id):
		return CommandResult.make(false, "Achievement reward is being claimed")
	bag.begin_update()
	var outputs := ProgressionService.item_amounts(definition.reward_item_ids, definition.reward_amounts)
	var reward := bag.exchange([], ItemStack.issue_grant_instances(outputs, bag.definition_resolver))
	if reward.success:
		# Committed before end_update so bag observers see the item and the
		# CLAIMED status together, and a re-entrant claim finds it paid.
		state.commit_reward_claim(achievement_id)
	bag.end_update()
	state.end_reward_claim(achievement_id)
	if not reward.success:
		reward.code = &"reward_inventory_rejected"
		return reward
	_announce(owner_player_id, state)
	return CommandResult.make(true, "Achievement reward claimed")

## Display contract for a journal (STEP 6). A hidden achievement that the
## player has not unlocked shows no title, description or conditions.
func presentation_for(player_id: StringName, achievement_id: StringName) -> Dictionary:
	var definition := registry.get_definition(achievement_id) as AchievementDefinition
	if definition == null:
		return {}
	var personal := progression.get_personal_progression(player_id)
	var state := personal.achievements if personal != null else null
	var record := state.unlock_record(achievement_id) if state != null else null
	var concealed := definition.hidden and record == null
	return {
		"id": definition.id,
		"category": definition.category,
		"hidden": definition.hidden,
		"concealed": concealed,
		"title": "" if concealed else ContentText.display_name(definition),
		"description": "" if concealed else ContentText.description(definition),
		"conditions": [] if concealed else definition.conditions.map(func(c: AchievementConditionDefinition) -> Dictionary:
			return {"condition_id": c.condition_id, "progress": state.stat(c.stat_key()) if state != null else 0,
				"threshold": c.threshold, "kind": c.kind, "type": c.event_type,
				"target_id": c.target_id if not c.all_targets else &""}),
		"unlocked": record != null,
		"live_unlock": record != null and record.cause == AchievementState.Cause.LIVE_EVENT,
		"unlocked_at_utc": record.unlocked_at_utc if record != null else 0,
		"reward_status": record.reward_status if record != null else AchievementState.RewardStatus.NONE,
	}
