extends Node
## One trajectory for both the rendered vehicles and authoritative impacts.
## Coordinates are ground pixels, with +Z pointing towards the viewer.
const WALK := 20.0
const PERIOD := 30.0
const SPACING := 6200.0
const COUNT := 3
const BRAKE := 1.6
const CAR_SCALE := 1.9
const HALF_WIDTH := 260.0 * CAR_SCALE
const HALF_LENGTH := 536.0 * CAR_SCALE
const DAMAGE := 30.0
var _hit_masks: Dictionary[int, int] = {}
var width: float

static func phase() -> float:
	return fposmod(GameSession.time_of_day() * GameSession.DAY_SECONDS, PERIOD)

static func lane_x(road_width: float, lane: int) -> float:
	return road_width * (0.3 if lane == 0 else 0.7)

static func distance_at(seconds: float) -> float:
	var t := maxf(0, seconds - WALK)
	var duration := PERIOD - WALK
	# Integral of a trapezoidal speed profile, stopping exactly at the line.
	var travel := t - BRAKE * 0.5
	if t < BRAKE:
		travel = t * t / (2 * BRAKE)
	elif t > duration - BRAKE:
		travel = duration - BRAKE - pow(duration - t, 2) / (2 * BRAKE)
	var loop := SPACING * COUNT
	return loop * travel / (duration - BRAKE)

static func car_z(index: int, distance: float) -> float:
	var loop := SPACING * COUNT
	# Keep the near lane's hood clear of the crossing in the pitched camera.
	var front := -465.0 if index < COUNT else -1320.0
	var start := front - HALF_LENGTH - (index % COUNT) * SPACING
	var z := fposmod(start + distance + loop * 0.5, loop) - loop * 0.5
	return z if index < COUNT else -z

func _physics_process(_delta: float) -> void:
	resolve(phase())

func resolve(seconds: float) -> void:
	if seconds < WALK:
		_hit_masks.clear()
		return
	var distance := distance_at(seconds)
	var manager := get_parent().get_node("PlayerSpawnManager") as PlayerSpawnManager
	for peer: int in GameSession.players.keys():
		var actor := manager.get_actor(peer)
		if actor == null or not actor.is_simulation_authority() or not actor.has_current_life():
			continue
		if NetworkManager.is_multiplayer_active() and not NetworkManager.is_peer_world_ready(peer):
			continue
		var lane := 0 if actor.position.x < width * 0.5 else 1
		var offset := actor.position.x - lane_x(width, lane)
		if absf(offset) > HALF_WIDTH + GroundSpace.FOOT_RADIUS:
			continue
		for index in range(lane * COUNT, (lane + 1) * COUNT):
			if absf(actor.movement.depth - car_z(index, distance)) > HALF_LENGTH + GroundSpace.FOOT_RADIUS:
				continue
			var mask := _hit_masks.get(peer, 0) as int
			if mask & (1 << index):
				break
			# Consume this pass even on a dodge. Don't hit again as the rear moves past.
			_hit_masks[peer] = mask | (1 << index)
			var away := -1.0 if offset < 0 or (offset == 0 and lane == 0) else 1.0
			var impulse := Vector2(away * 980.0, -365.0) - actor.velocity
			actor.health.receive_damage(DamageContext.new(DAMAGE, &"physical", self, &"environment", impulse))
			break
