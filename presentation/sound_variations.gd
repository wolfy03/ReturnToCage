extends RefCounted
## Each sound source owns its draw order and never advances gameplay randomness.
class Bag:
	var _rng := RandomNumberGenerator.new()
	var _size: int
	var _remaining: Array[int] = []
	var _last := -1

	func _init(count: int) -> void:
		assert(count > 0)
		_size = count

	func draw() -> int:
		var choices := _remaining.size()
		if choices == 0:
			_remaining.assign(range(_size))
			choices = _size
			# Park the last sound outside the first draw only.
			if _last >= 0 and _size > 1:
				choices -= 1
				_remaining[_last] = choices
				_remaining[choices] = _last
		_last = _remaining.pop_at(_rng.randi_range(0, choices - 1))
		return _last

# Draw pitch and gain independently of the recording order. Small jitter
# keeps a recording from always returning with exactly the same timbre.
const TONES := [Vector2(0.93, -0.6), Vector2(0.977, 1.5), Vector2(1.023, -1.6), Vector2(1.07, 0.5)]
var _tones := Bag.new(TONES.size())
var _rng := RandomNumberGenerator.new()
var _base_db: float

func _init(base_db := 0.0) -> void:
	_base_db = base_db

func next_tone() -> Vector2:
	var tone: Vector2 = TONES[_tones.draw()]
	return tone + Vector2(_rng.randf_range(-0.01, 0.01), _rng.randf_range(-0.3, 0.3))

func play(player: AudioStreamPlayer) -> void:
	var tone := next_tone()
	player.pitch_scale = tone.x
	player.volume_db = _base_db + tone.y
	player.play()
