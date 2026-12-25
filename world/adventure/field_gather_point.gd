@tool
class_name FieldGatherPoint
extends Marker2D

const TARGET_SIZE := Vector2(42, 42)
const SERVER_DISTANCE := 90.0

@export var interaction_id: StringName
@export var item_id: StringName
@export_range(1, 9999, 1, "or_greater") var amount: int = 1
@export var enabled: bool = true
## Legacy sites keep the oak behind the pickup. Explicit Z moves both together.
@export var custom_depth := false
@export_range(GroundSpace.BACK, GroundSpace.FRONT, 1, "suffix:px") var depth := 0.0:
	get:
		# Saving with Custom Depth off must omit the old value, or loading it would re-enable Z.
		return depth if custom_depth else 0.0
	set(value):
		depth = value
		custom_depth = true

func trunk_depth() -> float:
	return depth if custom_depth else GroundSpace.OAK_Z
