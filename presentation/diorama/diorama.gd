extends Sprite2D
## The 2D simulation owns input, animation clocks and network state. This
## viewport composites a lit 3D stage between parallax and the existing UI.
const Scenery := preload("res://presentation/diorama/scenery.gd")
const Terrain := preload("res://presentation/diorama/terrain.gd")
const Billboard := preload("res://presentation/diorama/billboard.gd")
const PITCH := GroundSpace.PITCH
const UNIT := 0.01
const RISE := UNIT / cos(PITCH)
const ZOOM := 1.55

@onready var stage: SubViewport = $Stage
@onready var camera: Camera3D = $Stage/Camera3D
@onready var set_root: Node3D = $Stage/Set
@onready var region: Node2D = get_parent()
var _view: Camera2D
var _bounds := Rect2()

func _ready() -> void:
	texture = stage.get_texture()
	camera.rotation.x = -PITCH
	var terrain := Terrain.new()
	_bounds = terrain.build(region, set_root, UNIT, RISE)
	Scenery.new().build(region, set_root, UNIT, RISE)
	if terrain.underground:
		$Stage/Sun.light_color = Color("ffebc8")
		$Stage/Sun.light_energy = 0.85
	# Gather visuals are attached in the region's ready signal. Scan after them.
	region.ready.connect(_start_tracking, CONNECT_ONE_SHOT)
	RenderingServer.frame_pre_draw.connect(_sync_camera)
	_sync_camera()

func _start_tracking() -> void:
	_scan(region)
	get_tree().node_added.connect(_on_added)

func _exit_tree() -> void:
	if get_tree().node_added.is_connected(_on_added):
		get_tree().node_added.disconnect(_on_added)
	RenderingServer.frame_pre_draw.disconnect(_sync_camera)

func _scan(node: Node) -> void:
	if node == self or node is EnvironmentPresenter or node is CanvasLayer or node is LootActor:
		return
	if node is Label:
		node.add_theme_font_size_override("font_size", 13)
		node.add_theme_color_override("font_outline_color", Color("302016"))
		node.add_theme_constant_override("outline_size", 4)
	if node is AnimatedSprite2D or node is Sprite2D:
		_project(node)
	for child in node.get_children(true):
		_scan(child)

func _on_added(node: Node) -> void:
	var held_weapon := node is Sprite2D and node.get_parent() is PlayerAnimationPresenter
	if (node is AnimatedSprite2D or held_weapon) and region.is_ancestor_of(node):
		_project(node)

func _project(source: Node2D) -> void:
	var card := Billboard.new()
	set_root.add_child(card)
	card.bind(source, UNIT, RISE)

func _sync_camera() -> void:
	var viewport := get_viewport()
	var view := viewport.get_camera_2d()
	if view != _view and view != null and region.is_ancestor_of(view):
		_view = view
		view.zoom = Vector2.ONE * ZOOM
		view.position.y = -42
		if _bounds.has_area():
			view.limit_left = floori(_bounds.position.x)
			view.limit_right = ceili(_bounds.end.x)
		view.reset_smoothing()
		view.force_update_scroll()
	# Invert the actual smoothed canvas transform, including window stretch.
	# At z=0 the projected world exactly coincides with the collision plane.
	var screen := viewport.get_visible_rect().size
	var inverse := viewport.canvas_transform.affine_inverse()
	var target := inverse * (screen * 0.5)
	var pixels := Vector2i(viewport.get_texture().get_size())
	if pixels.x < 2 or pixels.y < 2:
		return
	if stage.size != pixels:
		stage.size = pixels
	global_transform = inverse.scaled_local(screen / Vector2(pixels))
	camera.size = screen.y * inverse.y.length() * UNIT
	camera.position = Vector3(target.x * UNIT, -target.y * RISE, 0) + camera.basis.z * 12.0
