class_name SpearSprite
extends Sprite2D
## The grip is at the center of each texture. Use the same paw as the bow
## for locomotion, then track the near paw through the low wind-up and thrust.
const SPEARS := {
	&"twig_spear": preload("res://assets/weapons/twig_spear.svg"),
	&"fork_spear": preload("res://assets/weapons/fork_spear.svg"),
}
const GRIP := [Vector2(133,194), Vector2(101,221), Vector2(70,220), Vector2(136,207),
		Vector2(182,174), Vector2(126,195), Vector2(123,193), Vector2(126,193)]
const ANGLE := [-0.44, -0.28, -0.18, -0.08, -0.035, -0.05, -0.26, -0.44]

func follow(body: AnimatedSprite2D, weapon_id: StringName) -> void:
	var thrust := body.animation == &"attack_3"
	var anchors: Array = GRIP if thrust else BowSprite.HAND.get(body.animation, [])
	visible = body.visible and SPEARS.has(weapon_id) and body.frame < anchors.size()
	if not visible:
		return
	texture = SPEARS[weapon_id]
	var hand: Vector2 = anchors[body.frame]
	position = body.position + hand - Vector2(128, 128)
	# Keep the butt above the ground when the paw dips on landing.
	rotation = ANGLE[body.frame] if thrust else -clampf((246.0 - hand.y) / 80.0, 0.0, 0.48)
