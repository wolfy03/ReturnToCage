extends AnimatedSprite2D

const BOB_HEIGHT := 5.0
const BOB_HZ := 0.65
const ACCELERATION := 125.0
const MIN_TRAVEL_X := 90.0
const MAX_TRAVEL_X := 220.0

## Bounds for the sprite's center, in the parent node's local coordinates.
@export var flight_bounds: Rect2

var _random := RandomNumberGenerator.new()
var _waypoint_area: Rect2
var _flight_position: Vector2
var _target: Vector2
var _cruise_speed: float
var _speed: float
var _bob_height: float
var _bob_phase: float


func _ready() -> void:
	if not flight_bounds.has_area():
		set_process(false)
		return
	_random.randomize()
	# Leave vertical room for the full bob at every point along a leg.
	_bob_height = minf(BOB_HEIGHT, flight_bounds.size.y * 0.25)
	_waypoint_area = flight_bounds.grow_individual(0.0, -_bob_height, 0.0, -_bob_height)
	_flight_position = position.clamp(_waypoint_area.position, _waypoint_area.end)
	position = _flight_position
	_pick_target()


func _process(delta: float) -> void:
	var distance := _flight_position.distance_to(_target)
	var approach_speed := minf(_cruise_speed, sqrt(2.0 * ACCELERATION * distance))
	_speed = move_toward(_speed, approach_speed, ACCELERATION * delta)
	_flight_position = _flight_position.move_toward(_target, _speed * delta)
	_bob_phase = fposmod(_bob_phase + TAU * BOB_HZ * delta, TAU)
	position = _flight_position + Vector2(0.0, sin(_bob_phase) * _bob_height)
	if _flight_position == _target:
		_speed = 0.0
		_pick_target()


func _pick_target() -> void:
	# Keep each leg long enough to give the silhouette a steady facing.
	var min_travel := minf(MIN_TRAVEL_X, _waypoint_area.size.x * 0.5)
	var left_end := _flight_position.x - min_travel
	var right_start := _flight_position.x + min_travel
	var fly_right := right_start <= _waypoint_area.end.x and (
		left_end < _waypoint_area.position.x or _random.randf() < 0.5
	)
	var limits := Vector2(
		maxf(_flight_position.x - MAX_TRAVEL_X, _waypoint_area.position.x),
		minf(_flight_position.x + MAX_TRAVEL_X, _waypoint_area.end.x)
	)
	var target_x := _random.randf_range(right_start, limits.y) if fly_right \
		else _random.randf_range(limits.x, left_end)
	_target = Vector2(target_x, _random.randf_range(_waypoint_area.position.y, _waypoint_area.end.y))
	_cruise_speed = _random.randf_range(45.0, 70.0)
	flip_h = not fly_right
