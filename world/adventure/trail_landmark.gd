@tool
class_name TrailLandmark
extends Marker2D
## Location and solid footprint are shared by the server and the local diorama.
enum Kind { SIGN, ARCH, COTTAGE, MARKET, WELL, BOARD, BAKERY, MILL, CART }

@export var kind: Kind = Kind.SIGN
@export_range(GroundSpace.BACK, GroundSpace.FRONT, 1) var depth := -96.0
@export var footprint := Vector2(22, 18)

func obstacle() -> Rect2:
	var center := Vector2(global_position.x, depth)
	return Rect2(center - footprint * 0.5, footprint).grow(GroundSpace.FOOT_RADIUS)
