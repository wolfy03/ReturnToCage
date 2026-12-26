extends Node2D
## One local instance on the non-repeating sky, behind all playable terrain.
const Variations := preload("res://presentation/sound_variations.gd")
const LEAF_COLORS := [Color("a7c952"), Color("e5c55e"), Color("71ab4e")]

@onready var _breeze: AudioStreamPlayer = $Breeze
@onready var _rustle: AudioStreamPlayer = $Rustle
@onready var _birds: Array[AudioStreamPlayer] = [$Call, $Trill]

# Original Sound recordings: a crossfaded insect loop and two isolated owl calls.
@onready var _crickets: AudioStreamPlayer = $Crickets
@onready var _cricket_level := _crickets.volume_linear
@onready var _owls: Array[AudioStreamPlayer] = [$OwlCall, $OwlReply]
@onready var _owl_calls := Variations.Bag.new(_owls.size())

var _leaf := PackedVector2Array([Vector2(-7, 0), Vector2(-2, -3), Vector2(3, -2),
		Vector2(7, 0), Vector2(1, 3), Vector2(-4, 2)])
var _rng := RandomNumberGenerator.new()
var _pollen := PackedVector2Array()
@onready var _calls := Variations.Bag.new(_birds.size())
@onready var _gust_sound := Variations.new(_rustle.volume_db)
var _sounds: Dictionary[AudioStreamPlayer, Variations] = {}
var _night := false
var _call_wait := 0.0
var _gust_wait := 0.0
var _time := 0.0
var _drift := 0.0

func _ready() -> void:
	for i in 64:
		_pollen.append(Vector2(_rng.randf_range(0.0, 1300.0), _rng.randf_range(55.0, 565.0)))
	_time = _rng.randf_range(0.0, 60.0)
	for voice in _birds + _owls:
		_sounds[voice] = Variations.new(voice.volume_db)
	_crickets.volume_linear = 0.0
	_set_night(GameSession.is_night())
	_gust_wait = _rng.randf_range(3.8, 5.4)
	var level := _breeze.volume_linear
	_breeze.volume_linear = 0.0
	_breeze.play(_rng.randf_range(0.0, _breeze.stream.get_length()))
	create_tween().tween_property(_breeze, "volume_linear", level, 1.2)

func _set_night(night: bool) -> void:
	_night = night
	if night:
		_call_wait = _rng.randf_range(8.0, 16.0)
		if not _crickets.playing:
			_crickets.play(_rng.randf_range(0.0, _crickets.stream.get_length()))
	else:
		_call_wait = _rng.randf_range(1.6, 3.0)

func _update_wildlife(delta: float) -> void:
	var night := GameSession.is_night()
	if night != _night:
		_set_night(night)
	# Fade a call already in progress without leaving a delayed stop on the next call.
	for voice in (_birds if night else _owls):
		if voice.playing:
			voice.volume_db -= 150.0 * delta
			if voice.volume_db <= -65.0:
				voice.stop()
	if _crickets.playing:
		var target := _cricket_level if night else 0.0
		_crickets.volume_linear = move_toward(_crickets.volume_linear, target, _cricket_level * delta / 2.0)
		if not night and is_zero_approx(_crickets.volume_linear):
			_crickets.stop()
	_call_wait -= delta
	if _call_wait <= 0.0:
		var voice := _owls[_owl_calls.draw()] if night else _birds[_calls.draw()]
		_sounds[voice].play(voice)
		_call_wait = _rng.randf_range(22.0, 40.0) if night else _rng.randf_range(5.5, 11.0)

func _process(delta: float) -> void:
	_update_wildlife(delta)
	_gust_wait -= delta
	if _gust_wait <= 0.0:
		_gust_sound.play(_rustle)
		_gust_wait = _rng.randf_range(8.0, 14.0)
	var gust := 0.0
	if _rustle.playing:
		# The strongest rustle is about 1.4 seconds into the clip.
		gust = 1.0 - smoothstep(0.0, 1.4, absf(_rustle.get_playback_position() - 1.4))
	_time += delta
	_drift += delta * (14.0 + 50.0 * gust)
	queue_redraw()

func _draw() -> void:
	# Pollen moves slowly across the gaps between trunks.
	for i in _pollen.size():
		var phase := i * 2.4 + _time * 0.82
		var x := fposmod(_pollen[i].x + _drift * 0.56 + 12.0 * sin(phase), 1300.0) - 10.0
		var y := _pollen[i].y + 15.0 * cos(phase * 0.81)
		var alpha := 0.42 + 0.32 * sin(phase * 1.42)
		draw_circle(Vector2(x, y), 0.9 + 0.4 * (i % 3), Color(1.0, 0.96, 0.63, alpha), true, -1.0, true)

	# Each falling leaf turns edge-on, then catches the light on its other face.
	for i in 14:
		var phase := _time * (1.15 + 0.18 * (i % 4)) + i * 1.9
		var x := fposmod(353.0 * i + _drift + 22.0 * sin(phase), 1330.0) - 25.0
		var y := fposmod(i * 229.0 + _time * (25.0 + (i % 5) * 4.5), 575.0)
		var fade := smoothstep(0.0, 70.0, y) * (1.0 - smoothstep(430.0, 575.0, y))
		var turn := sin(phase * 1.34)
		var color: Color = LEAF_COLORS[i % LEAF_COLORS.size()]
		color = color.darkened(0.16 * (1.0 - turn))
		color.a = 0.87 * fade
		draw_set_transform(Vector2(x, y + 6.0 * sin(phase * 2.0)), 0.92 * cos(phase),
				Vector2(1.0, 0.18 + absf(turn)) * (0.72 + 0.18 * (i % 3)))
		draw_colored_polygon(_leaf, color)
		draw_line(Vector2(-7, 0), Vector2(3, 0), color.darkened(0.34), 0.8, true)
