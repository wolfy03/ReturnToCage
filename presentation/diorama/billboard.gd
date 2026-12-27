extends Sprite3D
## Mirror the displayed frame, not a second animation clock. This also
## follows network interpolation, profile scaling, hurt flashes and facing.
const OakWind := preload("res://presentation/diorama/oak.gdshader")
const ContactShadow := preload("res://presentation/diorama/contact_shadow.gd")
var shadow: ContactShadow
var _tops: Array[AABB]
var _foot_offset := NAN
var source: Node2D
var background: EnvironmentPresenter
var tint_strength := 1.0
var _unit: float
var _rise: float
var _depth := -8.0
var _enemy: EnemyAnimationPresenter
var _player: PlayerAnimationPresenter
var _silhouette: ShaderMaterial
var _archery: ShaderMaterial
var _targeted := false
var _overhead: Node2D

func bind(item: Node2D, unit: float, rise: float, tops: Array[AABB] = []) -> void:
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
	if item.name == &"OverheadEffect":
		_overhead = owner_node as Node2D
		cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		no_depth_test = true
		render_priority = 10
	elif owner_node is PlayerAnimationPresenter:
		_player = owner_node
		if item is Sprite2D:
			billboard = BaseMaterial3D.BILLBOARD_DISABLED
	elif owner_node is EnemyAnimationPresenter:
		_enemy = owner_node
		_enable_silhouette(Color(1.0, 0.26, 0.14, 0.46))
	elif owner_node is ResidentAgent:
		_depth = -15.0
	elif item.name == &"MiloVisual" or item.name == &"WorkbenchVisual":
		_depth = GroundSpace.FACILITY_Z
	elif owner_node is FieldDecoration and owner_node.name == &"WoodlandPath":
		var trail := ShaderMaterial.new()
		trail.shader = preload("res://presentation/diorama/woodland_path.gdshader")
		trail.set_shader_parameter("painting", item.texture)
		material_override = trail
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
	if item is AnimatedSprite2D and (_player != null or _enemy != null
			or owner_node is ResidentAgent or item.name == &"MiloVisual"):
		enable_shadow(tops)
	process_priority = 100
	_sync()

func enable_shadow(tops: Array[AABB]) -> void:
	_tops = tops
	shadow = ContactShadow.new()
	add_child(shadow)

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
		var needs_frame_update := next != texture
		if _enemy != null and _targeted != _enemy.bow_targeted:
			_targeted = _enemy.bow_targeted
			_silhouette.render_priority = 100 if _targeted else 0
			_silhouette.set_shader_parameter("targeted", _targeted)
			needs_frame_update = true
		if needs_frame_update:
			texture = next
			if _silhouette != null:
				var sheet: Texture2D = next.atlas if next is AtlasTexture else next
				_silhouette.set_shader_parameter("sheet", sheet)
				if _targeted:
					var rect: Rect2 = next.region if next is AtlasTexture else Rect2(Vector2.ZERO, sheet.get_size())
					var lo := rect.position / sheet.get_size()
					var hi := rect.end / sheet.get_size()
					_silhouette.set_shader_parameter("frame_uv", Vector4(lo.x, lo.y, hi.x, hi.y))
		if _player != null:
			_sync_arms(animated, next)
	elif source is Sprite2D:
		var sprite := source as Sprite2D
		texture = sprite.texture
		if _silhouette != null:
			_silhouette.set_shader_parameter("sheet", texture)
		hframes = sprite.hframes
		vframes = sprite.vframes
		frame = sprite.frame
	if _overhead is PlayerActor:
		_depth = (_overhead as PlayerActor).movement.depth + 3.0
	elif _overhead is EnemyAgent:
		_depth = (_overhead as EnemyAgent).depth + 3.0
	elif _player != null:
		_depth = _player.actor.movement.depth + 2.0
	elif _enemy != null and is_instance_valid(_enemy.agent):
		_depth = _enemy.agent.depth - 1.0
	var pose := source.global_transform
	position = Vector3(pose.origin.x * _unit, -pose.origin.y * _rise, _depth * _unit)
	if _player != null:
		# Counteract the two-pixel sorting bias along the view axis.
		position.y += 2.0 * sin(GroundSpace.PITCH) * _rise
	# Put the weapon just in front of the player card along the camera axis.
	# Compensating for pitch keeps the grip on the same screen pixel.
	if _player != null and source is Sprite2D:
		position += Vector3(0, sin(GroundSpace.PITCH) / cos(GroundSpace.BASE_PITCH), 1) * _unit
		# Project both axes, including their rotation, before compensating
		# for camera pitch. A steep aim is not a facing change.
		flip_h = pose.determinant() < 0.0
		var right := Vector3(pose.x.x, -pose.x.y * _rise / _unit, 0)
		var up := Vector3(-pose.y.x, pose.y.y * _rise / _unit, 0)
		basis = Basis(-right if flip_h else right, up, Vector3.BACK)
	else:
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
	if background != null:
		tint *= Color.WHITE.lerp(background.scenery_tint, tint_strength)
	modulate = tint
	if shadow != null:
		_sync_shadow()

func _sync_shadow() -> void:
	var body := source.get_parent() as Node2D
	var width := 39.0
	if _player != null:
		body = _player.actor
		width = 48.0
	elif _enemy != null:
		if not is_instance_valid(_enemy.agent):
			shadow.hide()
			return
		body = _enemy.agent
		width = 53.0
	if is_nan(_foot_offset):
		_foot_offset = 10.0 # Milo's interaction marker sits just above the path.
		if body is CharacterBody2D:
			for collider: CollisionShape2D in body.find_children("*", "CollisionShape2D", false, false):
				if collider.shape != null:
					_foot_offset = collider.position.y + collider.shape.get_rect().end.y
					break
	var feet := body.global_position + Vector2.DOWN * _foot_offset
	var local := _player != null and _player.actor.is_local_player()
	# The sprite's draw-order bias must not move the shadow past a ledge edge.
	var depth := _player.actor.movement.depth if local else _depth
	var prediction := _player.actor.movement.predicted_landing(_tops, feet) if local else Vector3.INF
	shadow.project(_tops, feet, depth, width, _unit, _unit / cos(GroundSpace.PITCH), modulate.a, local, prediction)

# Unmirrored rear paw centers for draw, release and recovery.
const DRAW_PAW := [Vector2.ZERO, Vector2(139,187), Vector2(114,187), Vector2(108,173),
		Vector2(101,166), Vector2(107,183), Vector2(112,187)]

func _sync_arms(body: AnimatedSprite2D, cell: Texture2D) -> void:
	var angle := _player.bow.arm_angle
	if is_zero_approx(angle) or body.animation != &"shoot" or body.frame >= DRAW_PAW.size() or not cell is AtlasTexture:
		if material_override != null:
			material_override = null
			if _silhouette != null:
				_silhouette.set_shader_parameter("arm_angle", 0.0)
		return
	if _archery == null:
		_archery = ShaderMaterial.new()
		_archery.shader = preload("res://presentation/diorama/archery.gdshader")
	material_override = _archery
	_archery.set_shader_parameter("sheet", cell.atlas)
	for material: ShaderMaterial in [_archery, _silhouette]:
		if material != null:
			material.set_shader_parameter("arm_angle", angle)
			material.set_shader_parameter("shoulder", BowSprite.SHOULDER)
			material.set_shader_parameter("grip", BowSprite.HAND[&"shoot"][body.frame])
			material.set_shader_parameter("draw_paw", DRAW_PAW[body.frame])
