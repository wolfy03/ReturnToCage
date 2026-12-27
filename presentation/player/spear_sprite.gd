class_name SpearSprite
extends Sprite2D
## Both melee weapons stay in the near paw between attacks. Coordinates
## are local to each unmirrored 256px cell, before the presenter flips it.
const CARRY := {
	&"idle": [Vector2(131,197), Vector2(131,194), Vector2(130,193), Vector2(130,196),
			Vector2(129,198), Vector2(130,198), Vector2(131,198), Vector2(132,197)],
	&"run": [Vector2(133,193), Vector2(134,198), Vector2(135,198), Vector2(137,194),
			Vector2(136,197), Vector2(136,198), Vector2(137,200), Vector2(133,193)],
	&"jump": [Vector2(133,193), Vector2(139,222), Vector2(151,242),
			Vector2(161,173), Vector2(171,194), Vector2(152,215)],
	&"fall": [Vector2(157,230), Vector2(151,241), Vector2(143,248),
			Vector2(150,231), Vector2(153,220), Vector2(153,213)],
	&"land": [Vector2(153,243), Vector2(146,242), Vector2(151,242),
			Vector2(144,241), Vector2(148,211), Vector2(134,197)],
}
const SPEARS := {
	&"twig_spear": preload("res://assets/weapons/twig_spear.svg"),
	&"fork_spear": preload("res://assets/weapons/fork_spear.svg"),
}
const GRIP := [Vector2(135,194), Vector2(99,221), Vector2(70,220), Vector2(136,209),
		Vector2(182,171), Vector2(129,194), Vector2(131,190), Vector2(130,193)]
const ANGLE := [-0.44, -0.28, -0.18, -0.08, -0.035, -0.05, -0.26, -0.44]

func follow(body: AnimatedSprite2D, weapon_id: StringName) -> void:
	var thrust := body.animation == &"attack_3"
	var anchors: Array = GRIP if thrust else CARRY.get(body.animation, [])
	visible = body.visible and SPEARS.has(weapon_id) and body.frame < anchors.size()
	if not visible:
		return
	texture = SPEARS[weapon_id]
	var hand: Vector2 = anchors[body.frame]
	position = body.position + hand - Vector2(128, 128)
	# Keep the butt above the ground when the paw dips on landing.
	rotation = ANGLE[body.frame] if thrust else -clampf((246.0 - hand.y) / 80.0, 0.0, 0.48)
