class_name SettlementCommandService
extends RefCounted

var settlement: SettlementState
var progression: ProgressionState
var registry: Node
## Receives the Array[GameplayEvent] of one committed command.
var quest_event_reporter: Callable
var publish_after_events: Callable

func _init(
	p_settlement: SettlementState,
	p_progression: ProgressionState,
	p_registry: Node,
	p_quest_event_reporter: Callable,
	p_publish_after_events: Callable = Callable()
) -> void:
	settlement = p_settlement
	progression = p_progression
	registry = p_registry
	quest_event_reporter = p_quest_event_reporter
	publish_after_events = p_publish_after_events

func try_craft(recipe_id: StringName, actor_player_id: StringName, owner_inventory: InventoryModel = null, ignore_materials := false) -> CommandResult:
	if actor_player_id.is_empty() or recipe_id.is_empty():
		return CommandResult.make(false, "Craft command requires a known player and recipe")
	var recipe := registry.get_definition(recipe_id) as RecipeDefinition
	if recipe == null:
		return CommandResult.make(false, "Unknown recipe")
	# The storage and the owner's bag stay batched until the CRAFT_ITEM facts are
	# applied, so an observer (including a synchronous save) sees the crafted
	# items and their statistics together.
	settlement.begin_update()
	if owner_inventory != null:
		owner_inventory.begin_update()
	var result := CraftingService.craft(recipe, settlement, progression, owner_inventory, ignore_materials)
	if result.success and quest_event_reporter.is_valid():
		# One fact per output item ID with its committed quantity (a repeated ID
		# is summed). All of them are reported as one transaction: a save asked
		# for while the first is observed is refused until the last is applied.
		var crafted: Dictionary[StringName, int] = {}
		for index in recipe.output_item_ids.size():
			var item_id: StringName = recipe.output_item_ids[index]
			crafted[item_id] = crafted.get(item_id, 0) + recipe.output_amounts[index]
		var events: Array[GameplayEvent] = []
		for item_id in crafted:
			events.append(GameplayEvent.new(
				QuestObjectiveDefinition.ObjectiveType.CRAFT_ITEM, actor_player_id, item_id, crafted[item_id]))
		quest_event_reporter.call(events)
	var publish := func() -> void:
		if owner_inventory != null:
			owner_inventory.end_update()
		settlement.end_update()
	if result.success and publish_after_events.is_valid():
		publish_after_events.call(publish)
	else:
		publish.call()
	return result

func try_upgrade_facility(facility_id: StringName, actor_player_id: StringName, ignore_requirements := false) -> CommandResult:
	if actor_player_id.is_empty() or facility_id.is_empty():
		return CommandResult.make(false, "Facility command requires a known player and facility")
	var free := OS.is_debug_build() and ignore_requirements
	var check := ProgressionService.facility_check(facility_id, settlement, progression, registry, false, free)
	if not check.success:
		return check
	var definition := registry.get_definition(facility_id) as FacilityDefinition
	var next_level: int = settlement.facility_levels.get(facility_id, 0) + 1
	var level := definition.get_level_data(next_level) if definition != null else null
	if definition == null or level == null:
		return CommandResult.make(false, "Missing facility level data")
	settlement.begin_update()
	if not free:
		var costs := ProgressionService.item_amounts(level.cost_item_ids, level.cost_amounts)
		var payment := settlement.storage.exchange(costs, [])
		if not payment.success:
			settlement.end_update()
			return payment
	# All failure-prone validation is complete before the deterministic commit.
	settlement.set_facility_level(facility_id, next_level)
	var unlock_changed := false
	for flag in level.unlock_flags:
		if not progression.unlocked_flags.has(flag):
			progression.unlocked_flags.append(flag)
			unlock_changed = true
	if quest_event_reporter.is_valid():
		var events: Array[GameplayEvent] = [GameplayEvent.new(
			QuestObjectiveDefinition.ObjectiveType.UPGRADE_FACILITY,
			actor_player_id,
			facility_id,
			1
		)]
		quest_event_reporter.call(events)
	var publish := func() -> void:
		if unlock_changed:
			progression.mark_shared_changed()
		settlement.end_update()
	if publish_after_events.is_valid():
		publish_after_events.call(publish)
	else:
		publish.call()
	return CommandResult.make(true, "%s upgraded to level %d" % [definition.display_name, next_level])
