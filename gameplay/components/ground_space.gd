class_name GroundSpace
extends RefCounted
## X and Z span the ground in map pixels. The existing physics body still
## resolves X and elevation, including jumping, slopes and one-way landings.
## This geometry is available on the authority even with no rendered scene.
const MIN_ANGLE := 27
const MAX_ANGLE := 40
const DEFAULT_ANGLE := 35
const BASE_PITCH := deg_to_rad(DEFAULT_ANGLE)
static var camera_angle := DEFAULT_ANGLE:
	set(value):
		camera_angle = clampi(value, MIN_ANGLE, MAX_ANGLE)
static var PITCH: float:
	get:
		return deg_to_rad(camera_angle)
const BACK := -164.0
const FRONT := 128.0
const MIN_GROUND_HEIGHT := 64.0
const LEDGE_BACK := -46.0
const LEDGE_FRONT := 6.0
const CLIMB_REACH := 25.0
const MELEE_REACH := 34.0
const GATE_Z := -42.0
const FACILITY_Z := -25.0
const ARCHIVE_Z := -19.0
const CAGE_TILE := 52.0
const CAGE_DEPTH := 0.74 * CAGE_TILE
const HOUSE_X := 184.0
const CAGE_GATE := -1.6
const CAGE_CENTER := HOUSE_X - CAGE_GATE * CAGE_TILE
const HOUSE_Z := -142.0
const FOOT_RADIUS := 12.0
const LANDING_MARGIN := 10.0

var _min_x := INF
var _max_x := -INF
var _props: Array[Rect2] = []
var _ledges: Array[CollisionShape2D] = []
var _ignored: Dictionary[int, bool] = {}

static func is_ground(size: Vector2) -> bool:
	return size.y >= MIN_GROUND_HEIGHT and size.y <= size.x

static func valid_depth(value: Variant) -> bool:
	return (value is float or value is int) and value >= BACK and value <= FRONT

static func ledge_depth(shape: CollisionShape2D) -> float:
	var platform := shape.get_parent() as FieldPlatform
	return platform.depth if platform != null else 0.0

static func on_ledge(z: float) -> bool:
	return z >= LEDGE_BACK and z <= LEDGE_FRONT

static func target_z(id: StringName) -> float:
	match id:
		&"milo", &"workbench", &"storage_chest": return FACILITY_Z
		&"save_post": return ARCHIVE_Z
		&"sewer_gate", &"forest_gate", &"field_gate": return GATE_Z
	return 0.0

func configure(world: Node) -> void:
	_props.clear()
	_ledges.clear()
	_min_x = INF
	_max_x = -INF
	var settlement := world.has_node("PlacementMarkers/Workbench")
	if settlement:
		# Solid footprints include clearance for the actor’s feet.
		var half_width := 5.12 * CAGE_TILE + FOOT_RADIUS
		_props.append(Rect2(CAGE_CENTER - half_width, HOUSE_Z - 3.6 * CAGE_DEPTH,
			2.0 * half_width, 3.6 * CAGE_DEPTH + 28.0))
		var bench := world.get_node_or_null("workbench") as Node2D
		if bench != null:
			_props.append(Rect2(bench.global_position.x - 51, FACILITY_Z - 21, 102, 42))
		var chest := world.get_node_or_null("storage_chest") as Node2D
		if chest != null:
			_props.append(Rect2(chest.global_position.x - 50, FACILITY_Z - 21, 100, 42))
		var post := world.get_node_or_null("save_post") as Node2D
		if post != null:
			_props.append(Rect2(post.global_position.x - 27, ARCHIVE_Z - 18, 54, 36))
	for point in world.find_children("*", "Marker2D", true, false):
		if point is TrailLandmark:
			_props.append(point.obstacle())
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

## Route ground movement around a solid obstacle or step. The footprints
## already include body clearance. A small margin keeps turns clear of corners.
func waypoint(body: CharacterBody2D, start: Vector2, goal: Vector2) -> Vector2:
	for prop in _props:
		if _crosses(prop, start, goal):
			return _corner(prop, start, goal)
	for ledge in _ledges:
		if not is_instance_valid(ledge) or ledge.one_way_collision:
			continue
		var size: Vector2 = ledge.shape.size
		if body.global_position.y <= ledge.global_position.y - size.y / 2.0:
			continue
		var width := size.x + 2.0 * FOOT_RADIUS
		var step := Rect2(ledge.global_position.x - width / 2.0, ledge_depth(ledge) + LEDGE_BACK, width, LEDGE_FRONT - LEDGE_BACK)
		if not step.has_point(goal) and _crosses(step, start, goal):
			return _corner(step, start, goal)
	return goal

static func _crosses(rect: Rect2, start: Vector2, goal: Vector2) -> bool:
	# Treat travel along a boundary as clear.
	var r := rect.grow(-0.1)
	var box := AABB(Vector3(r.position.x, 0, r.position.y), Vector3(r.size.x, 1, r.size.y))
	return box.intersects_segment(Vector3(start.x, 0.5, start.y), Vector3(goal.x, 0.5, goal.y)) != null

static func _corner(rect: Rect2, start: Vector2, goal: Vector2) -> Vector2:
	var r := rect.grow(4.0)
	var corners := [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]
	var best := goal
	var cost := INF
	for point: Vector2 in corners:
		if start.distance_to(point) < 2.0 or _crosses(rect, start, point):
			continue
		# For opposite sides, account for the second turn as well.
		for exit_point: Vector2 in corners:
			if _crosses(rect, point, exit_point) or _crosses(rect, exit_point, goal):
				continue
			var length := start.distance_to(point) + point.distance_to(exit_point) + exit_point.distance_to(goal)
			if length < cost:
				best = point
				cost = length
	return best

## Correct only a near miss. An outward input always lets the player leave.
static func landing_depth(z: float, offset: float, direction: float) -> float:
	var edge := clampf(z, offset + LEDGE_BACK, offset + LEDGE_FRONT)
	var gap := edge - z
	if is_zero_approx(gap) or absf(gap) > LANDING_MARGIN or gap * direction < 0:
		return z
	return clampf(edge + signf(gap) * 2.0, BACK, FRONT)

func _assist_landing(body: CharacterBody2D, z: float, speed_z: float, delta: float) -> float:
	var collider := body.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if collider == null or collider.shape == null:
		return z
	var feet := collider.global_position.y + collider.shape.get_rect().end.y
	var x := body.global_position.x + body.velocity.x * delta
	var best_y := INF
	var result := z
	for ledge in _ledges:
		if not is_instance_valid(ledge) or ledge.disabled:
			continue
		var rect := ledge.shape.get_rect()
		var top := ledge.global_position.y + rect.position.y
		if top < feet - 0.1 or top > feet + body.velocity.y * delta + 0.1 or top >= best_y:
			continue
		if absf(x - ledge.global_position.x) > rect.size.x * 0.5:
			continue
		var offset := ledge_depth(ledge)
		var target := landing_depth(z, offset, speed_z)
		if on_ledge(target - offset) and is_equal_approx(clip_z(body, z, target), target):
			result = target
			best_y = top
	return result

## Apply the same terrain bounds and per-body exceptions to players and enemies.
func move_body(body: CharacterBody2D, z: float, speed_z: float, delta: float, assist := false) -> float:
	if not is_zero_approx(speed_z):
		z = clip_z(body, z, z + speed_z * delta)
	if assist and body.velocity.y > 0 and not body.is_on_floor():
		z = _assist_landing(body, z, speed_z, delta)
	sync_collisions(body, z)
	var start := body.global_position.x
	var end := start + body.velocity.x * delta
	var clipped := clip_x(start, end, z)
	if not is_equal_approx(end, clipped):
		body.velocity.x = (clipped - start) / delta
	body.move_and_slide()
	return z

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
	var capsule := body.get_node_or_null("CollisionShape2D") as CollisionShape2D
	for ledge in _ledges:
		if not is_instance_valid(ledge) or ledge.one_way_collision or capsule == null:
			continue
		var offset := ledge_depth(ledge)
		if on_ledge(start - offset) or maxf(start, end) < offset + LEDGE_BACK or minf(start, end) > offset + LEDGE_FRONT:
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

func ray_exclusions(body: CharacterBody2D, z: float) -> Array[RID]:
	var excluded: Array[RID] = [body.get_rid()]
	for ledge in _ledges:
		if is_instance_valid(ledge) and not on_ledge(z - ledge_depth(ledge)):
			excluded.append(ledge.get_parent().get_rid())
	return excluded

func sync_collisions(body: CharacterBody2D, z: float) -> void:
	for ledge in _ledges:
		if is_instance_valid(ledge):
			_filter(body, ledge.get_parent(), not on_ledge(z - ledge_depth(ledge)))
	# Never change a platform's global mask. Two players can use different
	# sides of the same step at the same time.
	for other in body.get_parent().get_children():
		if other == body:
			continue
		if other is EnemyAgent:
			_filter(body, other, absf(z - other.depth) > 24.0)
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
