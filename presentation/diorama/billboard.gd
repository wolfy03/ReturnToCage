extends Sprite3D
## Mirror the displayed frame, not a second animation clock. This also
## follows network interpolation, profile scaling, hurt flashes and facing.
const OakWind := preload("res://presentation/diorama/oak.gdshader")
var source: Node2D
var _unit: float
var _rise: float
var _depth := -8.0
var _enemy: EnemyAnimationPresenter
var _player: PlayerAnimationPresenter
var _silhouette: ShaderMaterial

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
		_player = owner_node
	elif owner_node is EnemyAnimationPresenter:
		_enemy = owner_node
		_enable_silhouette(Color(1.0, 0.26, 0.14, 0.46))
	elif owner_node is ResidentAgent:
		_depth = -15.0
	elif item.name == &"MiloVisual" or item.name == &"WorkbenchVisual":
		_depth = GroundSpace.FACILITY_Z
	elif item.name == &"Oak":
		_depth = GroundSpace.OAK_Z
		material_override = oak_material(item.texture)
	elif String(item.name).ends_with("_gate"):
		_depth = GroundSpace.GATE_Z
	# Harvest moves from the gather scene to its target. The trunk stays at the marker.
	if owner_node is InteractionTarget and is_finite(owner_node.gather_depth):
		_depth = owner_node.gather_depth
		for child in item.get_children():
			if child is Polygon2D:
				child.global_position.y += _depth * sin(GroundSpace.PITCH)
	else:
		var ancestor := owner_node
		while ancestor is Node2D:
			if ancestor is FieldDecoration:
				_depth = ancestor.depth
				break
			if ancestor is FieldGatherPoint and ancestor.custom_depth:
				_depth = ancestor.depth
				break
			ancestor = ancestor.get_parent()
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

func _enable_silhouette(tint: Color) -> void:
	_silhouette = ShaderMaterial.new()
	_silhouette.shader = preload("res://presentation/diorama/player_occlusion.gdshader")
	_silhouette.set_shader_parameter("tint", tint)
	material_overlay = _silhouette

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
	# A respawn adds the sprite to the tree before configuring its presenter.
	if _player != null:
		if not is_instance_valid(_player.actor):
			hide()
			return
		if _silhouette == null and _player.actor.is_local_player():
			_enable_silhouette(Color(1.0, 0.77, 0.38, 0.58))
	visible = source.is_visible_in_tree()
	if not visible:
		return
	if source is AnimatedSprite2D:
		var animated := source as AnimatedSprite2D
		var frames := animated.sprite_frames
		if frames == null or not frames.has_animation(animated.animation) or frames.get_frame_count(animated.animation) == 0:
			hide()
			return
		var next := frames.get_frame_texture(animated.animation, animated.frame)
		if next != texture:
			texture = next
			if _silhouette != null:
				_silhouette.set_shader_parameter("sheet", next.atlas if next is AtlasTexture else next)
	elif source is Sprite2D:
		var sprite := source as Sprite2D
		texture = sprite.texture
		if _silhouette != null:
			_silhouette.set_shader_parameter("sheet", texture)
		hframes = sprite.hframes
		vframes = sprite.vframes
		frame = sprite.frame
	if _player != null:
		_depth = _player.actor.movement.depth + 2.0
	elif _enemy != null and is_instance_valid(_enemy.agent):
		_depth = _enemy.agent.depth - 1.0
	var pose := source.global_transform
	position = Vector3(pose.origin.x * _unit, -pose.origin.y * _rise, _depth * _unit)
	# Put the bow just in front of the player card along the camera axis.
	# Compensating for pitch keeps the grip on the same screen pixel.
	if source is BowSprite:
		position += Vector3(0, tan(GroundSpace.PITCH), 1) * _unit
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
