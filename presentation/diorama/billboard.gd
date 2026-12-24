extends Sprite3D
## Mirror the displayed frame, not a second animation clock. This also
## follows network interpolation, profile scaling, hurt flashes and facing.
const OakWind := preload("res://presentation/diorama/oak.gdshader")
var source: Node2D
var _unit: float
var _rise: float
var _depth := -8.0

func bind(item: Node2D, unit: float, rise: float) -> void:
	source = item
	_unit = unit
	_rise = rise
	name = item.name
	pixel_size = unit
	billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	alpha_scissor_threshold = 0.32
	texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var owner_node := item.get_parent()
	if owner_node is PlayerAnimationPresenter:
		_depth = 2.0
	elif owner_node is EnemyAnimationPresenter:
		_depth = -1.0
	elif owner_node is ResidentAgent:
		_depth = -15.0
	elif item.name == &"MiloVisual" or item.name == &"WorkbenchVisual":
		_depth = -25.0
	elif item.name == &"Oak":
		_depth = -95.0
		material_override = oak_material(item.texture)
	elif String(item.name).ends_with("_gate"):
		_depth = -42.0
	elif owner_node is FieldDecoration:
		_depth = -36.0
	if item.texture_filter == CanvasItem.TEXTURE_FILTER_LINEAR:
		texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	# Preserve visible/is_visible_in_tree and the presenter's normal logic.
	if item.name == &"Harvest":
		# Hide only the sprite, keeping the pickup glint in the 2D overlay.
		RenderingServer.canvas_item_set_self_modulate(item.get_canvas_item(), Color.TRANSPARENT)
	else:
		item.visibility_layer = 0
	item.tree_exiting.connect(queue_free, CONNECT_ONE_SHOT)
	process_priority = 100
	_sync()

static func oak_material(leaves: Texture2D) -> ShaderMaterial:
	var wind := ShaderMaterial.new()
	wind.shader = OakWind
	wind.set_shader_parameter("foliage", leaves)
	return wind

func _process(_delta: float) -> void:
	_sync()

func _sync() -> void:
	if not is_instance_valid(source) or not source.is_inside_tree():
		hide()
		return
	visible = source.is_visible_in_tree()
	if not visible:
		return
	if source is AnimatedSprite2D:
		var animated := source as AnimatedSprite2D
		var frames := animated.sprite_frames
		if frames == null or not frames.has_animation(animated.animation) or frames.get_frame_count(animated.animation) == 0:
			hide()
			return
		texture = frames.get_frame_texture(animated.animation, animated.frame)
	elif source is Sprite2D:
		var sprite := source as Sprite2D
		texture = sprite.texture
		hframes = sprite.hframes
		vframes = sprite.vframes
		frame = sprite.frame
	var pose := source.global_transform
	position = Vector3(pose.origin.x * _unit, -pose.origin.y * _rise, _depth * _unit)
	scale = Vector3(pose.x.length(), pose.y.length() * _rise / _unit, 1.0)
	flip_h = source.flip_h != (pose.x.x < 0.0)
	flip_v = source.flip_v != (pose.y.y < 0.0)
	centered = source.centered
	# Canvas Y points down, but Sprite3D offsets point up.
	offset = source.offset * Vector2(1, -1)
	var tint := source.self_modulate
	var parent: Node = source
	while parent is CanvasItem:
		tint *= parent.modulate
		parent = parent.get_parent()
	modulate = tint
