class_name ItemUseService
extends RefCounted

## Called inside the owner's item update so that consumption and restoration
## are published together. Stamina belongs to this life, not the saved stats.
static func use_potion(player: PlayerState, combat: CombatRuntimeState, item: ItemDefinition) -> CommandResult:
	if player.health <= 0.0 or not is_finite(item.recovery_amount) or item.recovery_amount <= 0.0:
		return CommandResult.make(false, "Item cannot be used")
	match item.recovery:
		ItemDefinition.Recovery.HEALTH:
			if player.health >= player.stats.value(&"max_health"):
				return CommandResult.make(false, "INVENTORY_HEALTH_FULL")
		ItemDefinition.Recovery.MANA:
			if player.mana >= player.max_mana:
				return CommandResult.make(false, "INVENTORY_MANA_FULL")
		ItemDefinition.Recovery.STAMINA:
			if combat == null:
				return CommandResult.make(false, "Combat state unavailable")
			if combat.stamina >= combat.max_stamina:
				return CommandResult.make(false, "INVENTORY_STAMINA_FULL")
		_:
			return CommandResult.make(false, "Unknown recovery resource")
	if player.inventory.remove_item(item.id, 1).changed != 1:
		return CommandResult.make(false, "Item use failed")
	match item.recovery:
		ItemDefinition.Recovery.HEALTH:
			player.set_health(player.health + item.recovery_amount)
		ItemDefinition.Recovery.MANA:
			player.stats.set_base(&"mana", minf(player.max_mana, player.mana + item.recovery_amount))
		ItemDefinition.Recovery.STAMINA:
			combat.regenerate(item.recovery_amount)
	return CommandResult.make(true, "Used %s" % item.id)

static func use_item(inventory: InventoryModel, survival: SurvivalComponent, effects: EffectController, item_id: StringName, resolver: Callable) -> bool:
	var definition: ItemDefinition = resolver.call(item_id) if resolver.is_valid() else null
	if definition == null or definition.recovery != ItemDefinition.Recovery.NONE or not definition.is_consumable() or inventory.count(item_id) <= 0:
		return false
	if inventory.remove_item(item_id, 1).changed != 1:
		return false
	if survival != null:
		survival.consume(definition)
	if effects != null:
		effects.apply_item(definition)
	return true
