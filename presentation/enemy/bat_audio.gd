extends AudioStreamPlayer2D
## Sound follows the displayed frames for both local and replicated bats.
# Original Sound-generated Foley, trimmed and faded to mono 48 kHz WAVs.
# Four individual downstrokes, a reversed air rush and a shortened claw swipe.
const Variations := preload("res://presentation/sound_variations.gd")
const WINGS := [
	preload("res://assets/audio/bat/wing_a.wav"),
	preload("res://assets/audio/bat/wing_b.wav"),
	preload("res://assets/audio/bat/wing_c.wav"),
	preload("res://assets/audio/bat/wing_d.wav"),
]
# Match the recorded levels before adding small variations.
const WING_DB := [-8.0, -13.0, -11.0, -9.5]
const DIVE := preload("res://assets/audio/bat/dive.wav")
const SLASH := preload("res://assets/audio/bat/slash.wav")

@onready var presenter := get_parent() as EnemyAnimationPresenter
var _wings := Variations.Bag.new(WINGS.size())
var _wing_tones := Variations.new()

func _ready() -> void:
	name = "BatAudio"
	bus = &"Effects"
	max_distance = 680.0
	panning_strength = 0.75
	presenter.sprite.animation_changed.connect(_on_animation_changed)
	presenter.sprite.frame_changed.connect(_on_frame_changed)

func _on_animation_changed() -> void:
	var clip := presenter.sprite.animation
	var profile := presenter.profile
	if clip == profile.hurt_animation or clip == profile.death_animation or clip == profile.attack_animation:
		stop()

func _on_frame_changed() -> void:
	var sprite := presenter.sprite
	var profile := presenter.profile
	if sprite.animation == profile.idle_animation or sprite.animation == profile.move_animation:
		# One downstroke per six-frame loop; the orbit animation flaps faster.
		if sprite.frame == 2:
			var index := _wings.draw()
			var tone := _wing_tones.next_tone()
			_play_cue(WINGS[index], WING_DB[index] + tone.y, tone.x)
	elif sprite.animation == profile.attack_animation:
		if sprite.frame == 2: # Wings tuck after the 0.25 s windup.
			_play_cue(DIVE, -10.0)
		elif sprite.frame == profile.attack_hit_frame:
			_play_cue(SLASH, -9.0)

func _play_cue(clip: AudioStream, level: float, pitch := 1.0) -> void:
	stream = clip
	pitch_scale = pitch
	volume_db = level
	play()
