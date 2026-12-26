extends Node
## Each component is time relative to splashdown in the tunnel, left and right.
## The same zero crossing starts both the shader ring and its sound.
const Variations := preload("res://presentation/sound_variations.gd")
const PERIODS := Vector3(5.3, 6.7, 7.9)

@onready var _wall: Sprite2D = get_parent() as Sprite2D
@onready var _flow: AudioStreamPlayer = $Flow
@onready var _drops: Array[AudioStreamPlayer] = [$Tunnel, $Left, $Right]

# Preserve each recording's stereo position and its shader impact time.
var _drop_sounds: Array[Variations] = []
var _since_impact := Vector3(-0.83, -2.78, -4.78)
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	for drop in _drops:
		_drop_sounds.append(Variations.new(drop.volume_db))
	_wall.set_instance_shader_parameter(&"since_impact", _since_impact)
	var level := _flow.volume_linear
	_flow.volume_linear = 0.0
	_flow.play(_rng.randf_range(0.0, _flow.stream.get_length()))
	create_tween().tween_property(_flow, "volume_linear", level, 0.8)

func _process(delta: float) -> void:
	for i in _drops.size():
		var previous := _since_impact[i]
		_since_impact[i] += delta
		if previous < 0.0 and _since_impact[i] >= 0.0:
			_drop_sounds[i].play(_drops[i])
		# Wait until the ring has faded before scheduling the next drop.
		if _since_impact[i] >= 1.0:
			_since_impact[i] -= PERIODS[i] + _rng.randf_range(-0.45, 0.45)
	_wall.set_instance_shader_parameter(&"since_impact", _since_impact)
