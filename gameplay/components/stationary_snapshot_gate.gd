class_name StationarySnapshotGate
extends RefCounted
## Host-side cadence of one actor's unreliable transform snapshots. The caller
## keeps its fixed snapshot slot (20 Hz); the gate only skips a slot whose
## snapshot would repeat the last one sent to the same audience:
##
## - any change of the quantized state (moving, starting, stopping, turning,
##   a teleport) is sent in its slot, so motion keeps the full rate;
## - a change of audience (a peer became replication-ready in this world, the
##   host's own presentation entered it) is sent at once, so a late entrant does
##   not wait for the heartbeat;
## - an unchanged state is still re-sent every HEARTBEAT_SECONDS, so a lost final
##   "stopped" packet is repaired within that time.
##
## Measured with tools/measure_multiplayer_traffic.py: with four players idle in
## the Forest the player transforms were 240 of ~511 RPC/s, all repeats.

const HEARTBEAT_SECONDS := 0.5
const POSITION_STEP := Vector2(0.1, 0.1)

var _last_state: Array = []
var _last_audience: Array = []
var _since_send := INF

## Whether this slot's snapshot should be sent. state is the quantized
## snapshot content (see quantize()); audience is called only when the state is
## unchanged and returns the current recipients.
func due(state: Array, audience: Callable, elapsed: float) -> bool:
	_since_send += elapsed
	# The epsilon absorbs the rounding of summed slot lengths (10 x 0.05 < 0.5).
	if state != _last_state or _since_send >= HEARTBEAT_SECONDS - 0.0001:
		_remember(state, audience.call())
		return true
	var current: Array = audience.call()
	if current != _last_audience:
		_remember(state, current)
		return true
	return false

## Sends the next slot whatever it holds.
func reset() -> void:
	_last_state = []
	_last_audience = []
	_since_send = INF

static func quantize(value: Vector2) -> Vector2:
	return value.snapped(POSITION_STEP)

func _remember(state: Array, audience: Array) -> void:
	_last_state = state
	_last_audience = audience
	_since_send = 0.0
