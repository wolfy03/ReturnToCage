class_name TwigSprite
extends Sprite2D
## Unmirrored paw centers and blade angles for the swing, overhead chop and lunge.
const GRIP := {
	&"attack_1": [Vector2(131,197), Vector2(113,181), Vector2(98,154), Vector2(146,188),
			Vector2(164,179), Vector2(114,182), Vector2(126,195), Vector2(132,197)],
	&"attack_2": [Vector2(132,196), Vector2(141,179), Vector2(142,158), Vector2(96,145),
			Vector2(157,197), Vector2(138,214), Vector2(142,183), Vector2(132,197)],
	&"attack_3": SpearSprite.GRIP,
}
const ANGLE := {
	&"attack_1": [-0.56, -1.47, -2.12, -0.36, 0.19, 0.34, -0.18, -0.56],
	&"attack_2": [-0.56, -0.85, -1.15, -2.04, -0.21, 0.19, -0.38, -0.56],
	&"attack_3": [-0.56, -0.28, 0.12, 0.04, -0.12, -0.22, -0.45, -0.56],
}

func follow(body: AnimatedSprite2D, weapon_id: StringName) -> void:
	var anchors: Array = GRIP.get(body.animation, SpearSprite.CARRY.get(body.animation, []))
	visible = body.visible and weapon_id == &"twig_sword" and body.frame < anchors.size()
	if not visible:
		return
	var hand: Vector2 = anchors[body.frame]
	position = body.position + hand - Vector2(128, 128)
	if ANGLE.has(body.animation):
		rotation = ANGLE[body.animation][body.frame]
	else:
		rotation = -clampf((246.0 - hand.y) / 32.0, 0.0, 0.56)
