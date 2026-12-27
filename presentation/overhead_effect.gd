extends AnimatedSprite2D
## Independent of the body atlas, facing, and invulnerability blink.
const CLIPS := [&"", &"sweat", &"stars", &"chicks"]

static func display(body: Node2D, reaction: DamageContext.Reaction, height: float, facing: float) -> void:
	var sprite := body.get_node_or_null("OverheadEffect") as AnimatedSprite2D
	if reaction == DamageContext.Reaction.NONE:
		if sprite != null and sprite.visible:
			sprite.stop()
			sprite.hide()
		return
	if sprite == null:
		sprite = AnimatedSprite2D.new()
		sprite.name = "OverheadEffect"
		sprite.sprite_frames = load("res://assets/effects/overhead/reactions.tres")
		sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		sprite.scale = Vector2(1.3, 1.3)
		sprite.z_index = 5
		body.add_child(sprite)
	var running := reaction == DamageContext.Reaction.SWEAT
	sprite.flip_h = running and facing < 0.0
	sprite.position = Vector2(-facing * 9.0 if running else 0.0, -height)
	sprite.show()
	if sprite.animation != CLIPS[reaction] or not sprite.is_playing():
		sprite.play(CLIPS[reaction])
