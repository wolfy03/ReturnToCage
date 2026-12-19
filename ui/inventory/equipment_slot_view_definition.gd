class_name EquipmentSlotViewDefinition
extends Resource
## UI layout data, independent of item ownership and equipment mutations.

@export var slot: EquipmentDefinition.EquipmentSlot = EquipmentDefinition.EquipmentSlot.MAIN_HAND
## Translation key of the slot caption.
@export var label: String = "EQUIPMENT_SLOT_MAIN_HAND"
@export var row: int = 0
@export var empty_icon: Texture2D
