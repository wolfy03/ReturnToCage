class_name ItemTooltip
extends PanelContainer

var _anchor: Control

@onready var title_label: Label = %Title
@onready var body_label: Label = %Body

func _ready() -> void:
	theme = ItemUIStyle.make_theme()
	body_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	get_viewport().size_changed.connect(_place)

func _exit_tree() -> void:
	if get_viewport().size_changed.is_connected(_place):
		get_viewport().size_changed.disconnect(_place)

## Translation keys, indexed by ItemDefinition.ItemCategory.
const CATEGORY_KEYS := ["ITEM_CATEGORY_RESOURCE", "ITEM_CATEGORY_FOOD", "ITEM_CATEGORY_DRINK", "ITEM_CATEGORY_RETURN_ITEM",
	"ITEM_CATEGORY_WEAPON", "ITEM_CATEGORY_ARMOR", "ITEM_CATEGORY_QUEST_ITEM"]

static func category_name(definition: ItemDefinition) -> String:
	if definition == null:
		return LocalizationManager.text("ITEM_CATEGORY_UNKNOWN")
	return LocalizationManager.text(CATEGORY_KEYS[definition.category])

func show_item(stack: ItemStack, definition: ItemDefinition, owner: PlayerState = null, anchor: Control = null) -> void:
	if stack == null:
		clear()
		return
	_anchor = anchor
	title_label.text = ContentText.display_name(definition) if definition != null else String(stack.item_id)
	var lines: Array[String] = [category_name(definition)]
	var description := ContentText.description(definition) if definition != null else ""
	lines.append(description if not description.is_empty() else LocalizationManager.text("ITEM_NO_DESCRIPTION"))
	lines.append(LocalizationManager.text("ITEM_TOOLTIP_QUANTITY", {"quantity": stack.quantity}))
	if definition != null:
		lines.append(LocalizationManager.text("ITEM_TOOLTIP_WEIGHT", {
			"each": "%.2f" % definition.weight, "total": "%.2f" % (definition.weight * stack.quantity)}))
		lines.append(LocalizationManager.text("ITEM_TOOLTIP_VALUE", {"value": definition.base_value}))
	if definition is EquipmentDefinition:
		var keys: Array = definition.stat_modifiers.keys()
		keys.sort()
		for key in keys:
			lines.append(LocalizationManager.text("ITEM_TOOLTIP_STAT", {
				"stat": ItemUIStyle.stat_text(key), "value": "%+.1f" % definition.stat_modifiers[key]}))
		if definition is WeaponDefinition:
			lines.append(LocalizationManager.text("ITEM_TOOLTIP_DAMAGE", {"value": "%.1f" % definition.base_damage}))
			lines.append(LocalizationManager.text("ITEM_TOOLTIP_STAMINA_COST", {"value": "%.1f" % definition.stamina_cost}))
		lines.append(LocalizationManager.text("ITEM_TOOLTIP_DURABILITY", {"current": stack.durability, "max": definition.max_durability}) \
			if definition.max_durability > 0 else LocalizationManager.text("ITEM_TOOLTIP_DURABILITY_NONE"))
		if stack.durability == 0:
			lines.append(LocalizationManager.text("ITEM_TOOLTIP_BROKEN"))
		if owner != null:
			lines.append_array(_comparison(owner, stack, definition))
	body_label.text = "\n\n".join(lines)
	reset_size()
	show()
	_place()
	call_deferred("_place")

func _comparison(owner: PlayerState, stack: ItemStack, definition: EquipmentDefinition) -> Array[String]:
	var projected := owner.preview_equipment_stats(stack)
	if projected == null:
		return []
	var equipped := owner.equipment.equipped(definition.equipment_slot)
	var current := ContentRegistry.get_item(equipped.item_id) as EquipmentDefinition if equipped != null else null
	var name_text := ContentText.display_name(current) if current != null else LocalizationManager.text("EQUIPMENT_EMPTY_SLOT")
	if equipped != null and equipped.durability == 0:
		name_text = LocalizationManager.text("ITEM_TOOLTIP_BROKEN_NAME", {"item": name_text})
	var current_lines: Array[String] = [LocalizationManager.text("ITEM_TOOLTIP_EQUIPPED", {"item": name_text})]
	if current != null and equipped.durability != 0:
		for stat_id: StringName in ItemUIStyle.STAT_LABELS:
			if current.stat_modifiers.has(stat_id):
				current_lines.append(LocalizationManager.text("ITEM_TOOLTIP_STAT", {
					"stat": ItemUIStyle.stat_text(stat_id), "value": "%+.1f" % current.stat_modifiers[stat_id]}))
	var changes: Array[String] = [LocalizationManager.text("ITEM_TOOLTIP_CHANGE_HEADER")]
	for stat_id: StringName in ItemUIStyle.STAT_LABELS:
		var before := owner.stats.value(stat_id)
		var after := projected.value(stat_id)
		if not is_equal_approx(before, after):
			changes.append(LocalizationManager.text("ITEM_TOOLTIP_STAT_CHANGE", {"stat": ItemUIStyle.stat_text(stat_id),
				"delta": "%+.1f" % (after - before), "before": "%.1f" % before, "after": "%.1f" % after}))
	if changes.size() == 1:
		changes.append(LocalizationManager.text("ITEM_TOOLTIP_NO_CHANGE"))
	return ["\n".join(current_lines), "\n".join(changes)]

func clear() -> void:
	_anchor = null
	hide()
	if is_node_ready():
		title_label.text = ""
		body_label.text = ""

func _process(_delta: float) -> void:
	if visible:
		_place()

func _place() -> void:
	if not is_inside_tree():
		return
	var bounds := get_viewport_rect().size
	var factor := minf(LocalSettings.ui_scale / 100.0, minf((bounds.x - 16.0) / size.x, (bounds.y - 16.0) / size.y))
	scale = Vector2.ONE * maxf(0.1, factor)
	var origin := get_global_mouse_position()
	if is_instance_valid(_anchor) and _anchor.is_visible_in_tree():
		var rect := _anchor.get_global_rect()
		origin = Vector2(rect.end.x, rect.position.y)
	position = (origin + Vector2(18, 18)).clamp(Vector2(8, 8), (bounds - size * scale - Vector2(8, 8)).max(Vector2(8, 8)))
