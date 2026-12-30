class_name ProgressionService
extends RefCounted

## An archived repeatable quest whose history could not be resumed.
const ARCHIVE_PROTECTED := &"archived_history_protected"

## history = false is the shipped rule: prerequisites and parents are read from
## the current run. history = true (extended quest rules) reads the all-time
## totals, so re-accepting a repeatable quest never takes back what its earlier
## completions or claims already granted.
static func check_quest_start(id: StringName, progression: ProgressionState, registry: Node, player_id: StringName = &"", history: bool = false) -> CommandResult:
	var definition := registry.get_definition(id) as QuestDefinition
	if definition == null:
		return CommandResult.make(false, "Unknown quest")
	if id in QuestDefinition.INTRO_CHAIN and not progression.unlocked_flags.has(&"crash_landing"):
		return CommandResult.make(false, "Settlement already established")
	if definition.scope == QuestDefinition.Scope.PERSONAL and player_id.is_empty():
		return CommandResult.make(false, "Personal quest requires a player")
	var previous: QuestState = progression.get_quest_state(id, player_id, registry)
	if previous != null and not (definition.repeatable and previous.completed and previous.reward_claimed):
		return CommandResult.make(false, "Quest already started", [], &"quest_already_started")
	if history and previous != null and previous.run_id >= QuestObjectiveDefinition.MAX_AMOUNT:
		return CommandResult.make(false, "Quest has reached its run limit", [], &"run_limit_reached")
	if previous == null:
		var personal := definition.scope == QuestDefinition.Scope.PERSONAL
		if not definition.repeatable and progression.archived_reward_paid(id, player_id, personal):
			return CommandResult.make(false, "Quest reward already claimed", [], &"reward_already_claimed")
		if history and definition.repeatable and progression.has_archived_quest(id, player_id, personal):
			return CommandResult.make(false, "Archived quest history cannot safely resume", [], ARCHIVE_PROTECTED)
	for required in definition.prerequisite_quest_ids:
		var state: QuestState = progression.get_quest_state(required, player_id, registry)
		if state == null or not (state.ever_completed() if history else state.completed):
			return CommandResult.make(false, "Prerequisite quest incomplete", [], &"prerequisite_incomplete")
	# Follow-up-only quests are also gated by their parent reward claim.
	for content in registry.all_definitions():
		if content is QuestDefinition and content.follow_up_quest_ids.has(id):
			var parent: QuestState = progression.get_quest_state(content.id, player_id, registry)
			if parent == null or not (parent.ever_claimed() if history else parent.reward_claimed):
				return CommandResult.make(false, "Parent quest reward not claimed", [], &"parent_reward_unclaimed")
	return CommandResult.make(true)

static func facility_check(id: StringName, settlement: SettlementState, progression: ProgressionState, registry: Node, history: bool = false, ignore_requirements := false) -> CommandResult:
	var definition := registry.get_definition(id) as FacilityDefinition
	if definition == null:
		return CommandResult.make(false, "Unknown facility")
	var next_level: int = settlement.facility_levels.get(id, 0) + 1
	if next_level > definition.max_level:
		return CommandResult.make(false, "Maximum level")
	var level: FacilityLevelDefinition = definition.get_level_data(next_level)
	if level == null:
		return CommandResult.make(false, "Missing facility level data")
	if OS.is_debug_build() and ignore_requirements:
		return CommandResult.make(true, "")
	for required in definition.prerequisite_facility_ids:
		if settlement.facility_levels.get(required, 0) < 1:
			return CommandResult.make(false, "Prerequisite facility missing")
	for required in definition.prerequisite_quest_ids:
		var quest: QuestState = progression.quest_states.get(required)
		if quest == null or not (quest.ever_completed() if history else quest.completed):
			return CommandResult.make(false, "Prerequisite quest incomplete")
	return settlement.storage.preview_exchange(item_amounts(level.cost_item_ids, level.cost_amounts), [])

static func item_amounts(ids: Array[StringName], amounts: Array[int]) -> Array[ItemStack]:
	var result: Array[ItemStack] = []
	for index in mini(ids.size(), amounts.size()):
		if amounts[index] > 0:
			result.append(ItemStack.new(ids[index], amounts[index]))
	return result
