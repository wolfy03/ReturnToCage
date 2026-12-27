extends "res://gameplay/actors/enemies/orbit_agent.gd"

func _create_presentation() -> void:
	super._create_presentation()
	if animation_presenter != null:
		animation_presenter.add_child(load("res://presentation/enemy/bat_audio.gd").new())
