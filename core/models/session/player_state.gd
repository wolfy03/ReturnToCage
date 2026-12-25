class_name PlayerState
extends RefCounted

signal vitals_changed
signal item_state_changed(revision: int)
signal private_state_changed

var perk_effects := PerkEffectResolver.Effects.new()
var effects: EffectRuntimeModel
## Per-player skill cooldowns. Owned here (not by PlayerRuntimeState, which is
## rebuilt on every attach) so the remaining time follows the player_id.
var skills: SkillState
var hotbar := SkillHotbar.new()
## Client only: when the owner skill state was last mirrored (Time msec), so the HUD
## can count down between host corrections. Runtime only, never saved.
var skill_mirror_received_msec: int = -1
var _gear_sources: Dictionary[StringName, Array] = {}

var stats: StatBlock = StatBlock.new()
var inventory: InventoryModel
var equipment: EquipmentModel
var protected_inventory: InventoryModel
var survival: SurvivalState = SurvivalState.new()
var health: float = 0.0
const DEFAULT_MANA_REGEN: float = StatBlock.OPTIONAL_BASE_VALUES[&"mana_regen"]
var _mana_progress := 0.0
var _applying_mana_regen := false

## A missing current value means the starting pool. Increasing its capacity
## never grants a free refill, even before a character's first spell.
var max_mana: float:
	get:
		return maxf(0.0, stats.value(&"max_mana"))
var mana: float:
	get:
		var current := stats.value(&"mana") if stats.base_values.has(&"mana") else stats.base_value(&"max_mana")
		return clampf(current, 0.0, max_mana)

var _last_safe_position: Vector2 = Vector2.ZERO
var last_safe_position: Vector2:
	get:
		return _last_safe_position
	set(value):
		update_last_safe_position(value)
var _item_state_revision: int = 0
var item_state_revision: int:
	get:
		return _item_state_revision
var _item_update_depth: int = 0
var _item_change_pending: bool = false
var _applying_item_snapshot: bool = false
var _item_mutation_guard: Callable

func _init(resolver: Callable, mutation_guard: Callable = Callable()) -> void:
	_item_mutation_guard = mutation_guard
	skills = SkillState.new(Callable(self, "_can_mutate_domain"))
	inventory = InventoryModel.new(0, resolver, Callable(self, "_can_mutate_items"))
	equipment = EquipmentModel.new(resolver, Callable(self, "_can_mutate_items"))
	inventory.changed.connect(_on_item_model_changed)
	equipment.changed.connect(_on_equipment_changed)
	_reset_effects()
	protected_inventory = InventoryModel.new(0, resolver, Callable(self, "_can_mutate_items"))
	protected_inventory.changed.connect(_on_item_model_changed)

func set_item_mutation_guard(guard: Callable) -> void:
	_item_mutation_guard = guard

func reset(start: GameStartDefinition, registry: Node, fresh_grant: bool = false) -> void:
	_applying_item_snapshot = true
	stats = StatBlock.new()
	stats.base_values = start.player_stats.duplicate()
	_reset_effects()
	skills.reset()
	hotbar.reset()
	survival = SurvivalState.new()
	survival.reset(start)
	health = start.player_health
	_last_safe_position = start.last_safe_position
	inventory.initialize(start.create_stacks(start.inventory_items, registry, fresh_grant), start.inventory_capacity)
	protected_inventory.initialize(start.create_stacks(start.protected_items, registry, fresh_grant), start.protected_capacity)
	equipment.restore({})
	for stack in start.create_stacks(start.equipment_items, registry, fresh_grant):
		equipment.equip(stack)
	_item_state_revision = 0
	_item_update_depth = 0
	_item_change_pending = false
	_applying_item_snapshot = false

func to_save_dict(indexed: bool = false) -> Dictionary:
	return {
		"player_stats": stats.to_dict(), "player_inventory": inventory.to_slot_dict() if indexed else inventory.to_array(),
		"equipment": equipment.to_dict(), "protected_inventory": protected_inventory.to_slot_dict() if indexed else protected_inventory.to_array(),
		"active_effects": effects.to_array(), "survival_state": survival.to_dict(), "player_health": health,
		"last_safe_position": [last_safe_position.x, last_safe_position.y]
	}

func restore(data: Dictionary, start: GameStartDefinition, instances: Dictionary[String, String] = {}, legacy_repairs: bool = false) -> PackedStringArray:
	var errors := PackedStringArray()
	_applying_item_snapshot = true
	stats = StatBlock.new()
	stats.base_values = start.player_stats.duplicate()
	_reset_effects()
	# Save v6 has no cooldown records yet (S3). A restore never inherits the
	# cooldowns of whatever this object held before.
	skills.reset()
	hotbar.restore(data.get(SkillHotbar.FIELD))
	errors.append_array(stats.restore(SaveData.dictionary(data, "player_stats", errors)))
	if stats.value(&"max_health") <= 0.0:
		stats.set_base(&"max_health", start.player_stats[&"max_health"])
		errors.append("invalid max_health restored to start value")
	errors.append_array(SaveData.restore_inventory(inventory, data.get("player_inventory", []), instances, "player_inventory", start.inventory_capacity, legacy_repairs))
	equipment.begin_update()
	var equipment_errors := equipment.restore(SaveData.dictionary(data, "equipment", errors), instances)
	if data.get("player_inventory") is Dictionary and not legacy_repairs and not equipment_errors.is_empty():
		errors.append("invalid slot inventory equipment: " + "; ".join(equipment_errors))
	errors.append_array(equipment_errors)
	errors.append_array(SaveData.restore_inventory(protected_inventory, data.get("protected_inventory", []), instances, "protected_inventory", start.protected_capacity, legacy_repairs))
	survival = SurvivalState.new()
	survival.reset(start)
	errors.append_array(survival.restore(SaveData.dictionary(data, "survival_state", errors)))
	_last_safe_position = SaveData.position(data, "last_safe_position", start.last_safe_position, errors)
	errors.append_array(effects.restore(SaveData.array(data, "active_effects", errors), Callable(ContentRegistry, "get_definition")))
	equipment.end_update()
	set_health(SaveData.clamped_number(data, "player_health", stats.value(&"max_health"), 0.0, maxf(1.0, stats.value(&"max_health")), errors))
	_item_state_revision = 0
	_item_update_depth = 0
	_item_change_pending = false
	_applying_item_snapshot = false
	return errors

func begin_item_update() -> void:
	_item_update_depth += 1
	inventory.begin_update()
	protected_inventory.begin_update()
	equipment.begin_update()

func end_item_update() -> void:
	if _item_update_depth <= 0:
		return
	equipment.end_update()
	protected_inventory.end_update()
	inventory.end_update()
	_item_update_depth -= 1
	if _item_update_depth == 0 and _item_change_pending:
		_item_change_pending = false
		_commit_item_change()

func prepare_network_item_mirror() -> void:
	_applying_item_snapshot = true
	inventory.initialize([])
	protected_inventory.initialize([])
	equipment.initialize({})
	_item_state_revision = -1
	_item_change_pending = false
	_applying_item_snapshot = false

func apply_item_network_mirror(snapshot: PlayerItemStateSnapshot) -> bool:
	if snapshot == null or not snapshot.error_message.is_empty() or snapshot.revision <= item_state_revision:
		return false
	var validated := PlayerItemStateSnapshot.from_payload(snapshot.to_payload(), ContentRegistry, snapshot.owner_player_id)
	if not validated.error_message.is_empty():
		return false
	snapshot = validated
	_applying_item_snapshot = true
	inventory.begin_update()
	protected_inventory.begin_update()
	equipment.begin_update()
	var inventory_result := inventory.initialize_slots(snapshot.inventory, snapshot.inventory_capacity)
	var protected_result := protected_inventory.initialize_slots(snapshot.protected_inventory, snapshot.protected_capacity)
	var equipment_result := equipment.initialize(snapshot.equipment)
	equipment.end_update()
	protected_inventory.end_update()
	inventory.end_update()
	if not inventory_result.success or not protected_result.success or not equipment_result.success:
		_applying_item_snapshot = false
		return false
	if not is_equal_approx(mana, snapshot.mana):
		# The perk mirror may follow this bag on join. Clamp on read only.
		stats.set_base(&"mana", snapshot.mana)
	_item_state_revision = snapshot.revision
	_item_change_pending = false
	_applying_item_snapshot = false
	item_state_changed.emit(item_state_revision)
	return true

func apply_private_network_mirror(
	snapshot: PlayerPrivateStateSnapshot,
	start: GameStartDefinition,
	registry: Node
) -> bool:
	if snapshot == null or not snapshot.error_message.is_empty() or start == null or registry == null:
		return false
	# Build every replacement model first. Live state is swapped only after all
	# four private domains have passed the same restore rules used by Save v5.
	var next_stats := StatBlock.new()
	next_stats.base_values = start.player_stats.duplicate()
	var errors := next_stats.restore(snapshot.stats)
	if next_stats.value(&"max_health") <= 0.0:
		errors.append("invalid private max_health")
	var next_survival := SurvivalState.new()
	next_survival.reset(start)
	errors.append_array(next_survival.restore(snapshot.survival))
	var next_effects := EffectRuntimeModel.new(next_stats)
	errors.append_array(next_effects.restore(snapshot.effects, Callable(registry, "get_definition")))
	if not snapshot.last_safe_position.is_finite():
		errors.append("invalid private last_safe_position")
	if not errors.is_empty():
		return false

	_disconnect_effect_callbacks()
	stats = next_stats
	survival = next_survival
	effects = next_effects
	_last_safe_position = snapshot.last_safe_position
	_gear_sources.clear()
	effects.periodic.connect(_on_periodic)
	stats.stat_changed.connect(_on_persistent_stat_changed)
	# Equipment remains in the separate revisioned owner-item mirror. Rebuild its
	# derived modifiers once against the replaced base stats/effects models.
	sync_equipment()
	effects.paused = false
	set_health(health)
	private_state_changed.emit()
	return true

func update_last_safe_position(value: Vector2) -> bool:
	if not value.is_finite() or not _can_mutate_domain():
		return false
	_last_safe_position = value
	return true

func _on_equipment_changed() -> void:
	sync_equipment()
	_on_item_model_changed()

func _on_item_model_changed() -> void:
	if _applying_item_snapshot:
		return
	if _item_update_depth > 0:
		_item_change_pending = true
	else:
		_commit_item_change()

func _commit_item_change() -> void:
	_item_state_revision += 1
	item_state_changed.emit(_item_state_revision)

func _can_mutate_items() -> bool:
	return _applying_item_snapshot or _can_mutate_domain()

func _can_mutate_domain() -> bool:
	return not _item_mutation_guard.is_valid() or bool(_item_mutation_guard.call())

func _reset_effects() -> void:
	perk_effects = PerkEffectResolver.Effects.new()
	# A scene/test may retain the retired model. Disconnect before dropping it;
	# RefCounted lifetime alone does not protect this PlayerState from callbacks.
	_disconnect_effect_callbacks()
	_mana_progress = 0.0
	effects = EffectRuntimeModel.new(stats)
	effects.periodic.connect(_on_periodic)
	_gear_sources.clear()
	stats.stat_changed.connect(_on_persistent_stat_changed)

func _disconnect_effect_callbacks() -> void:
	if effects != null:
		effects.paused = true
		if effects.periodic.is_connected(_on_periodic):
			effects.periodic.disconnect(_on_periodic)
		if effects.stats != null and effects.stats.stat_changed.is_connected(_on_persistent_stat_changed):
			effects.stats.stat_changed.disconnect(_on_persistent_stat_changed)

func _on_persistent_stat_changed(stat_id: StringName, _value: float) -> void:
	# Mana shares the owner-only bag snapshot with potion use. Spell casts
	# also advance its revision so an older snapshot cannot undo a payment.
	if stat_id == &"mana":
		if mana >= max_mana:
			_mana_progress = 0.0
		if not _applying_mana_regen:
			_on_item_model_changed()
	if stat_id == &"max_health":
		set_health(health)

## Accumulate fractional MP in gameplay time. Publish whole points so the HUD
## never rounds up to a cast it cannot afford. Full mana banks no future gain.
func regenerate_mana(delta: float) -> bool:
	if not is_finite(delta) or delta <= 0.0 or health <= 0.0 or not _can_mutate_domain():
		return false
	var missing := max_mana - mana
	if missing <= 0.0:
		_mana_progress = 0.0
		return false
	var rate := stats.value(&"mana_regen")
	if not is_finite(rate) or rate <= 0.0:
		return false
	_mana_progress += rate * delta
	var gain := missing if _mana_progress >= missing else floorf(_mana_progress + 0.0000001)
	if gain <= 0.0:
		return false
	_mana_progress = maxf(0.0, _mana_progress - gain)
	_set_regenerated_mana(minf(max_mana, mana + gain))
	return true

## A cast or potion changes the bag revision. Until then regeneration only
## increases mana, so a duplicate or late update cannot undo either action.
func apply_mana_regeneration(revision: int, value: float) -> bool:
	if revision < 0 or revision != item_state_revision or not is_finite(value) or value <= mana or value > max_mana:
		return false
	_set_regenerated_mana(value)
	return true

func _set_regenerated_mana(value: float) -> void:
	# Passive recovery must not invalidate inventory drags or publish a full bag.
	_applying_mana_regen = true
	stats.set_base(&"mana", value)
	_applying_mana_regen = false

func _on_periodic(amount: float, damage: bool) -> void:
	set_health(health - amount if damage else health + amount)

func set_health(value: float) -> void:
	if not is_finite(value):
		return
	var next: float = clampf(value, 0.0, maxf(1.0, stats.value(&"max_health")))
	if not is_equal_approx(health, next):
		health = next
		vitals_changed.emit()

# Client-only network mirrors may use a server max-health value that is not yet
# represented by local stats. This updates health only; stats and their modifier,
# equipment, and effect ownership remain untouched.
func apply_replicated_health(value: float, authoritative_max_health: float) -> bool:
	if not is_finite(value) or not is_finite(authoritative_max_health) or authoritative_max_health <= 0.0:
		return false
	var next := clampf(value, 0.0, authoritative_max_health)
	if not is_equal_approx(health, next):
		health = next
		vitals_changed.emit()
	return true

func sync_equipment() -> void:
	stats.begin_update()
	_gear_sources = _rebuild_equipment_stats(stats, effects, equipment.all_equipped())
	stats.end_update()

## Evaluate the same replacement the item transaction would perform, against
## detached copies of the live stats and effects. Previewing never clamps HP,
## refreshes an effect timer, publishes a revision, or changes either item bag.
func preview_equipment_stats(candidate: ItemStack) -> StatBlock:
	var definition := _equipment_definition(candidate)
	if definition == null or candidate.quantity != 1 or not StackValidation.runtime_error(candidate, definition).is_empty():
		return null
	var loadout := equipment.all_equipped()
	var replaced := false
	for index in loadout.size():
		var current := _equipment_definition(loadout[index])
		if current != null and current.equipment_slot == definition.equipment_slot:
			loadout[index] = candidate
			replaced = true
			break
	if not replaced:
		loadout.append(candidate)
	var preview_stats := stats.detached_copy()
	_rebuild_equipment_stats(preview_stats, effects.detached_copy(preview_stats), loadout)
	return preview_stats

func _equipment_definition(stack: ItemStack) -> EquipmentDefinition:
	return equipment.definition_resolver.call(stack.item_id) as EquipmentDefinition \
		if stack != null and equipment.definition_resolver.is_valid() else null

func _rebuild_equipment_stats(block: StatBlock, runtime: EffectRuntimeModel, loadout: Array[ItemStack]) -> Dictionary[StringName, Array]:
	var sources: Dictionary[StringName, Array] = {}
	for stack in loadout:
		if stack.durability == 0:
			continue
		var definition := _equipment_definition(stack)
		if definition == null:
			continue
		var source := StringName("equipment:%d" % definition.equipment_slot)
		sources[source] = [definition, stack.instance_id]
	for source in _gear_sources:
		if not sources.has(source) or sources[source] != _gear_sources[source]:
			block.remove_source(source)
			runtime.remove_source(source, true)
	for source in sources:
		if _gear_sources.has(source) and _gear_sources[source] == sources[source]:
			continue
		var definition: EquipmentDefinition = sources[source][0]
		for stat_id in definition.stat_modifiers:
			block.add_modifier(StatModifier.new(source, stat_id, definition.stat_modifiers[stat_id], 1.0))
		for effect in definition.equip_effects:
			runtime.apply_effect(effect, ItemDefinition.FoodSlot.NONE, source, true)
	return sources
