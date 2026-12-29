class_name CraftingService
extends RefCounted

## Each order produces one piece for the requesting player's personal cage.
const FURNITURE := {
	"bed": {&"tree_bark": 3, &"moss_fiber": 4},
	"wheel": {&"rusty_scrap": 4, &"tree_bark": 2},
	"house": {&"tree_bark": 4, &"moss_fiber": 2},
	"sofa": {&"moss_fiber": 4, &"tree_bark": 2},
	"table": {&"tree_bark": 3, &"rusty_scrap": 1},
	"stool": {&"tree_bark": 2},
	"shelf": {&"tree_bark": 4, &"rusty_scrap": 2},
	"lamp": {&"rusty_scrap": 2, &"clean_pebble": 2},
	"plant": {&"clean_pebble": 1, &"moss_fiber": 2},
	"dish": {&"clean_pebble": 2},
	"rug": {&"moss_fiber": 3},
	"fence": {&"tree_bark": 2, &"moss_fiber": 1},
	"waterer": {&"rusty_scrap": 2, &"water_drop": 1},
}

# Personal restoration orders share the host-validated storage exchange.
const CLEARANCE := {
	"repair_tray": {&"tree_bark": 2, &"moss_fiber": 2},
	"repair_wire": {&"rusty_scrap": 3, &"tree_bark": 2},
	"repair_roof": {&"rusty_scrap": 4, &"moss_fiber": 3},
	"clear_wheel": {&"rusty_scrap": 2, &"tree_bark": 2},
	"clear_house": {&"rusty_scrap": 4, &"moss_fiber": 4},
}

static func craft_furniture(kind: String, settlement: SettlementState, ignore_materials := false) -> CommandResult:
	var recipe: Dictionary = CLEARANCE.get(kind, FURNITURE.get(kind, {}))
	if recipe.is_empty():
		return CommandResult.make(false, "Unknown recipe")
	var costs: Array[ItemStack] = []
	for id: StringName in recipe:
		costs.append(ItemStack.new(id, recipe[id]))
	if OS.is_debug_build() and ignore_materials:
		return CommandResult.make(true)
	return settlement.storage.exchange(costs, [])

static func craft(recipe: RecipeDefinition, settlement: SettlementState, progression: ProgressionState, owner_inventory: InventoryModel = null, ignore_materials := false) -> CommandResult:
	if recipe == null:
		return CommandResult.make(false, "Unknown recipe")
	if not recipe.required_facility_id.is_empty() and (not settlement.facility_levels.has(recipe.required_facility_id) or settlement.facility_levels[recipe.required_facility_id] < recipe.required_facility_level):
		return CommandResult.make(false, "Required crafting facility level missing")
	for flag in recipe.unlock_flags:
		if not progression.unlocked_flags.has(flag):
			return CommandResult.make(false, "Crafting recipe locked")
	if recipe.input_item_ids.size() != recipe.input_amounts.size() or recipe.output_item_ids.size() != recipe.output_amounts.size():
		return CommandResult.make(false, "Invalid recipe data")
	for amount in recipe.input_amounts + recipe.output_amounts:
		if amount <= 0:
			return CommandResult.make(false, "Invalid recipe quantity")
	var inputs := ProgressionService.item_amounts(recipe.input_item_ids, recipe.input_amounts)
	if OS.is_debug_build() and ignore_materials:
		inputs.clear()
	var outputs := ProgressionService.item_amounts(recipe.output_item_ids, recipe.output_amounts)
	if recipe.output_to_player_inventory:
		if owner_inventory == null or not owner_inventory.definition_resolver.is_valid():
			return CommandResult.make(false, "Recipe requires a player inventory")
		for stack in outputs:
			var gear := owner_inventory.definition_resolver.call(stack.item_id) as EquipmentDefinition
			if gear != null and gear.max_durability > 0:
				stack.durability = gear.max_durability
		return settlement.storage.transfer_to(owner_inventory, inputs, outputs)
	# Storage recipes are grants too, including recipes that produce equipment.
	return settlement.storage.exchange(inputs, ItemStack.issue_grant_instances(outputs, settlement.storage.definition_resolver))
