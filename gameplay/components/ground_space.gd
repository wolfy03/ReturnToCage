class_name GroundSpace
extends RefCounted
## X and Z span the ground in map pixels. The existing physics body still
## resolves X and elevation, including jumping, slopes and one-way landings.
## This geometry is available on the authority even with no rendered scene.
const PITCH := deg_to_rad(27.0)
const BACK := -164.0
const FRONT := 128.0
const LEDGE_BACK := -46.0
const LEDGE_FRONT := 6.0
const CLIMB_REACH := 25.0
const MELEE_REACH := 34.0
const GATE_Z := -42.0
const FACILITY_Z := -25.0
const ARCHIVE_Z := -19.0
const OAK_Z := -95.0
const HOUSE_X := 184.0
const HOUSE_Z := -142.0
const FOOT_RADIUS := 12.0

var _min_x := INF
var _max_x := -INF
var _props: Array[Rect2] = []
var _ledges: Array[CollisionShape2D] = []
var _ignored: Dictionary[int, bool] = {}

static func is_ground(size: Vector2) -> bool:
	return size.y >= 64.0 and size.y <= size.x

static func on_ledge(z: float) -> bool:
	return z >= LEDGE_BACK and z <= LEDGE_FRONT

static func target_z(id: StringName) -> float:
	match id:
		&"milo", &"workbench": return FACILITY_Z
		&"save_post": return ARCHIVE_Z
		&"sewer_gate", &"forest_gate", &"field_gate": return GATE_Z
	return 0.0

func configure(world: Node) -> void:
	var settlement := world.has_node("PlacementMarkers/Workbench")
	if settlement:
		# Solid footprints include clearance for the player's feet.
		_props.append(Rect2(HOUSE_X - 122, HOUSE_Z - 82, 244, 110))
		var bench := world.get_node("workbench") as Node2D
		_props.append(Rect2(bench.global_position.x - 51, FACILITY_Z - 21, 102, 42))
		var post := world.get_node("save_post") as Node2D
		_props.append(Rect2(post.global_position.x - 27, ARCHIVE_Z - 18, 54, 36))
	for point in world.find_children("*", "Marker2D", true, false):
		if point is FieldGatherPoint and point.enabled and point.item_id == &"tree_bark":
			_props.append(Rect2(point.global_position.x - 55, OAK_Z - 43, 110, 86))
	for terrain in world.find_children("*", "StaticBody2D", true, false):
		if not terrain is FieldPlatform and not (settlement and terrain.get_parent() == world):
			continue
		for shape: CollisionShape2D in terrain.find_children("*", "CollisionShape2D", false, false):
			if shape.disabled or not shape.shape is RectangleShape2D:
				continue
			var size: Vector2 = shape.shape.size
			if is_ground(size):
				_min_x = minf(_min_x, shape.global_position.x - size.x / 2 + FOOT_RADIUS)
				_max_x = maxf(_max_x, shape.global_position.x + size.x / 2 - FOOT_RADIUS)
			elif size.x >= size.y:
				_ledges.append(shape)

## Resolve each axis separately so a diagonal input slides along a fence.
func clip_x(start: float, end: float, z: float) -> float:
	if _min_x < _max_x:
		end = clampf(end, _min_x, _max_x)
	for prop in _props:
		if z > prop.position.y and z < prop.end.y:
			end = _clip(start, end, prop.position.x, prop.end.x)
	return end

func clip_z(body: CharacterBody2D, start: float, end: float) -> float:
	end = clampf(end, BACK, FRONT)
	for prop in _props:
		if body.global_position.x > prop.position.x and body.global_position.x < prop.end.x:
			end = _clip(start, end, prop.position.y, prop.end.y)
	# A solid step can be walked around, but not entered from its side.
	# One-way platforms remain passable from below.
	if not on_ledge(start) and (on_ledge(end) or signf(start) != signf(end)):
		var capsule := body.get_node_or_null("CollisionShape2D") as CollisionShape2D
		for ledge in _ledges:
			if not is_instance_valid(ledge) or ledge.one_way_collision or capsule == null:
				continue
			if capsule.shape.collide(capsule.global_transform, ledge.shape, ledge.global_transform):
				return start
	return end

static func _clip(start: float, end: float, low: float, high: float) -> float:
	if start <= low:
		return minf(end, low)
	if start >= high:
		return maxf(end, high)
	return end

func sync_collisions(body: CharacterBody2D, z: float) -> void:
	for ledge in _ledges:
		if is_instance_valid(ledge):
			_filter(body, ledge.get_parent(), not on_ledge(z))
	# Never change a platform's global mask. Two players can use different
	# sides of the same step at the same time.
	for other in body.get_parent().get_children():
		if other == body:
			continue
		if other is EnemyAgent:
			_filter(body, other, absf(z) > 24.0)
		elif other is PlayerActor and other.is_node_ready():
			_filter(body, other, absf(z - other.movement.depth) > 24.0)

func _filter(body: CharacterBody2D, other: PhysicsBody2D, ignore: bool) -> void:
	var id := other.get_instance_id()
	if _ignored.has(id) == ignore:
		return
	if ignore:
		body.add_collision_exception_with(other)
		_ignored[id] = true
	else:
		# Re-enable only after the two projected bodies have separated.
		if other is CharacterBody2D and absf(body.global_position.x - other.global_position.x) < 32.0 \
				and absf(body.global_position.y - other.global_position.y) < 32.0:
			return
		body.remove_collision_exception_with(other)
		_ignored.erase(id)
