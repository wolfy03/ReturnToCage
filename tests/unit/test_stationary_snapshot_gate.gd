extends RefCounted
## Stage 3 of the four-player simplification: stationary transform cadence.

const SLOT := 1.0 / 20.0

func run(t: Node) -> void:
	var gate := StationarySnapshotGate.new()
	var audience: Array[int] = [2, 3]
	var listeners := func() -> Array: return audience.duplicate()
	var still := [Vector2(10, 20), Vector2.ZERO, 1.0, 0]
	t.assert_true(gate.due(still, listeners, SLOT), "the first snapshot is always sent")
	var repeats := 0
	for slot in 9:
		repeats += int(gate.due(still, listeners, SLOT))
	t.assert_equal(repeats, 0, "an unchanged stationary state is not repeated before the heartbeat")
	t.assert_true(gate.due(still, listeners, SLOT), "the heartbeat re-sends the stationary state (0.5 s)")
	# A player who keeps standing still is repaired twice per second.
	var sent := 0
	for slot in 20:
		sent += int(gate.due(still, listeners, SLOT))
	t.assert_equal(sent, 2, "one second of standing sends two heartbeats")
	# Moving: every slot carries new content and is sent.
	sent = 0
	for slot in 10:
		sent += int(gate.due([Vector2(10 + slot * 8, 20), Vector2(160, 0), 1.0, 0], listeners, SLOT))
	t.assert_equal(sent, 10, "motion keeps the full snapshot rate")
	# Stopping: the first stationary slot is sent at once, then throttled.
	var stopped := [Vector2(90, 20), Vector2.ZERO, 1.0, 0]
	t.assert_true(gate.due(stopped, listeners, SLOT), "the stop is sent in its own slot")
	t.assert_true(not gate.due(stopped, listeners, SLOT), "the stop is not repeated immediately")
	# Turning or a mode change in place is a change.
	t.assert_true(gate.due([Vector2(90, 20), Vector2.ZERO, -1.0, 0], listeners, SLOT), "turning in place is sent")
	t.assert_true(gate.due([Vector2(90, 20), Vector2.ZERO, -1.0, 2], listeners, SLOT), "a locomotion mode change is sent")
	# A late entrant (or the host's presentation) joining the audience is sent at once.
	audience.append(4)
	t.assert_true(gate.due([Vector2(90, 20), Vector2.ZERO, -1.0, 2], listeners, SLOT), "a new receiver gets the stationary state at once")
	t.assert_true(not gate.due([Vector2(90, 20), Vector2.ZERO, -1.0, 2], listeners, SLOT), "and only once")
	# A lost final update is repaired within the heartbeat.
	var waited := 0.0
	while not gate.due([Vector2(90, 20), Vector2.ZERO, -1.0, 2], listeners, SLOT):
		waited += SLOT
	t.assert_true(waited + SLOT <= StationarySnapshotGate.HEARTBEAT_SECONDS + 0.001, "a lost stop is re-sent within the heartbeat")
	# Sub-step jitter is not motion; a real step is.
	var base := StationarySnapshotGate.quantize(Vector2(90.0, 20.0))
	t.assert_equal(StationarySnapshotGate.quantize(Vector2(90.004, 19.996)), base, "sub-0.05 px jitter quantizes to the same position")
	t.assert_true(StationarySnapshotGate.quantize(Vector2(90.2, 20.0)) != base, "a 0.2 px step is a change")
	gate.reset()
	t.assert_true(gate.due([Vector2(90, 20), Vector2.ZERO, -1.0, 2], listeners, SLOT), "reset sends the next slot")
