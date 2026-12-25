class_name BowSprite
extends Sprite2D
## Grip coordinates in unmirrored 256px hamster frames. Each bow cell is
## centered on its grip, so the presenter mirrors both around one origin.

const SHEETS := {
	&"wooden_bow": preload("res://assets/weapons/wooden_bow.svg"),
	&"safety_pin_bow": preload("res://assets/weapons/safety_pin_bow.svg"),
}
const HAND := {
	&"idle": [Vector2(151,197), Vector2(150,194), Vector2(149,193), Vector2(150,196),
			Vector2(149,198), Vector2(149,198), Vector2(150,198), Vector2(152,197)],
	&"run": [Vector2(152,193), Vector2(152,198), Vector2(152,198), Vector2(152,194),
			Vector2(152,197), Vector2(153,198), Vector2(155,200), Vector2(151,193)],
	&"jump": [Vector2(153,194), Vector2(157,222), Vector2(167,239),
			Vector2(171,170), Vector2(184,190), Vector2(171,213)],
	&"fall": [Vector2(177,230), Vector2(172,239), Vector2(165,248),
			Vector2(170,230), Vector2(170,220), Vector2(172,211)],
	&"land": [Vector2(170,242), Vector2(167,242), Vector2(167,240),
			Vector2(168,241), Vector2(166,209), Vector2(153,197)],
	&"shoot": [Vector2(148,197), Vector2(161,184), Vector2(174,177), Vector2(179,179),
			Vector2(180,179), Vector2(180,179), Vector2(174,188), Vector2(147,197)],
}
# Arms rotate together around the chest during draw and release. The
# same pivot in world units is authored on the attack for the arrow tip.
const SHOULDER := Vector2(128, 179)
var arm_angle := 0.0

const SHOOT_FRAMES := [0, 1, 2, 3, 4, 4, 4, 0]

func follow(body: AnimatedSprite2D, weapon_id: StringName, aiming: bool, angle: float) -> void:
	var anchors: Array = HAND.get(body.animation, [])
	arm_angle = 0.0
	visible = body.visible and SHEETS.has(weapon_id) and body.frame < anchors.size()
	if not visible:
		return
	rotation = angle if aiming else 0.0
	texture = SHEETS[weapon_id]
	var hand: Vector2 = anchors[body.frame]
	if body.animation == &"shoot" and body.frame in [1, 2, 3, 4, 5, 6]:
		arm_angle = rotation
		hand = SHOULDER + (hand - SHOULDER).rotated(arm_angle)
	position = body.position + hand - Vector2(128, 128)
	# Lowered paws need a horizontal carry so the lower limb clears the floor.
	if body.animation == &"shoot":
		frame = SHOOT_FRAMES[body.frame]
	else:
		frame = 5 if anchors[body.frame].y > 211 else 0
	if aiming and frame in [0, 5]:
		frame = 4
