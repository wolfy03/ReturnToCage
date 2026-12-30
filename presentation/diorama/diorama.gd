extends Sprite2D
## The 2D simulation owns input, animation clocks and network state. This
## viewport composites a lit 3D stage between parallax and the existing UI.
const VillageLife := preload("res://presentation/diorama/village_life.gd")
const Scenery := preload("res://presentation/diorama/scenery.gd")
const Terrain := preload("res://presentation/diorama/terrain.gd")
const Billboard := preload("res://presentation/diorama/billboard.gd")
const PITCH := GroundSpace.BASE_PITCH
const UNIT := 0.01
const RISE := UNIT / cos(PITCH)
const ZOOM := 1.55

@onready var sun: DirectionalLight3D = $Stage/Sun
var _outdoors: EnvironmentPresenter
var _plants: Array[Sprite3D]
var _archive_light: OmniLight3D
var _previous_light := Vector2(-1, -1)

@onready var stage: SubViewport = $Stage
@onready var camera: Camera3D = $Stage/Camera3D
@onready var set_root: Node3D = $Stage/Set
@onready var region: Node2D = get_parent()
var _life: VillageLife
var _view: Camera2D
var _zoom := ZOOM
var _camera_y := -42.0
var _camera_distance := 12.0
var _pitch := GroundSpace.PITCH
var _bounds := Rect2()
var _tops: Array[AABB]

func _ready() -> void:
	texture = stage.get_texture()
	_apply_pitch()
	var terrain := Terrain.new()
	_bounds = terrain.build(region, set_root, UNIT, RISE)
	_tops = terrain.tops
	if terrain.wide_view:
		_zoom = 1.18
	if terrain.crossing:
		_zoom = 0.57
		_camera_y = -315.0
		_camera_distance = 48.0
		camera.far = 115.0
		sun.directional_shadow_max_distance = 75.0
		var traffic := preload("res://presentation/diorama/crossing_traffic.gd").new()
		traffic.name = "CrossingTraffic"
		traffic.position.y = -_bounds.position.y * RISE
		traffic.scale = Vector3.ONE * UNIT
		set_root.add_child(traffic)
		traffic.build(_bounds.size.x)
	var scenery := Scenery.new()
	scenery.build(region, set_root, UNIT, RISE)
	_plants = scenery.plants
	if terrain.underground:
		$Stage/Sun.light_color = Color("ffebc8")
		$Stage/Sun.light_energy = 0.85
	else:
		_outdoors = region.get_node_or_null("EnvironmentPresenter")
		camera.environment = camera.environment.duplicate()
		var archive := region.get_node_or_null("save_post") as Node2D
		if archive != null:
			add_archive(archive)
		elif _outdoors != null:
			var fireflies := preload("res://presentation/diorama/fireflies.gd").new()
			fireflies.background = _outdoors
			add_child(fireflies)
		_update_lighting()
	# Gather visuals are attached in the region's ready signal. Scan after them.
	region.ready.connect(_start_tracking, CONNECT_ONE_SHOT)
	RenderingServer.frame_pre_draw.connect(_sync_camera)
	_sync_camera()

func add_archive(archive: Node2D) -> void:
	Scenery.new().build_archive(archive, set_root, UNIT, RISE)
	_archive_light = OmniLight3D.new()
	_archive_light.position = Vector3(archive.global_position.x * UNIT,
			-archive.global_position.y * RISE + 0.66, GroundSpace.ARCHIVE_Z * UNIT)
	_archive_light.light_color = Color("ffab49")
	_archive_light.omni_range = 1.65
	_archive_light.omni_attenuation = 1.1
	set_root.add_child(_archive_light)

func _update_lighting() -> void:
	if _outdoors == null:
		return
	_outdoors.set_time_normalized(GameSession.time_of_day())
	var night := _outdoors.night
	var twilight := _outdoors.twilight
	if _previous_light == Vector2(night, twilight):
		return
	_previous_light = Vector2(night, twilight)
	for plant in _plants:
		plant.modulate = Scenery.PLANT_COLOR * _outdoors.scenery_tint
	if _archive_light != null:
		_archive_light.light_energy = 1.65 * night
	sun.light_color = Color(1, 0.9, 0.72).lerp(Color("ff9552"), twilight).lerp(Color("aacaff"), night)
	sun.light_energy = 1.25 - 0.28 * twilight - 0.67 * night
	sun.rotation_degrees.x = -47.0 + 22.0 * twilight
	camera.environment.ambient_light_color = Color(0.82, 0.84, 0.96).lerp(Color("bb91ac"), twilight).lerp(Color("8498ea"), night)
	camera.environment.ambient_light_energy = 0.62 - 0.22 * night
	# Also grade unshaded foliage and billboard sprites, leaving the HUD alone.
	self_modulate = Color.WHITE.lerp(Color("ffdec7"), twilight).lerp(Color("9fb6ef"), night)

func _start_tracking() -> void:
	var village := region.get_node_or_null("MouseVillage") as Node2D
	if village != null:
		_life = VillageLife.new()
		set_root.add_child(_life)
		_life.setup(village, UNIT, RISE)
	_scan(region)
	# Treetop platforms have hand-placed plants without a generated verge.
	var breeze := preload("res://presentation/diorama/meadow_wind.gd").new()
	if breeze.setup(set_root, camera, UNIT, region):
		breeze.name = "MeadowWind"
		set_root.add_child(breeze)
	else:
		breeze.free()
	if _life != null:
		_life.begin()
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
	var camp_sprite := node is Sprite2D and node.name in [&"WorkbenchVisual", &"StorageVisual", &"MiloVisual"]
	if (node is AnimatedSprite2D or held_weapon or camp_sprite) and region.is_ancestor_of(node):
		_project(node)

func _project(source: Node2D) -> void:
	var marker := source.get_parent() as FieldDecoration
	if _life != null and source is AnimatedSprite2D and marker != null and marker.get_parent() == _life.village.get_node("Residents"):
		_life.bind_mouse(source, marker)
		return
	var card := Billboard.new()
	if source is Sprite2D:
		if source.name == &"Harvest" or String(source.name).ends_with("_gate"):
			# Keep interactive props legible against the surrounding foliage.
			card.background = _outdoors
			card.tint_strength = 0.6
		elif source.name == &"Grass" or (marker != null and marker.use_background_tint):
			card.background = _outdoors
	set_root.add_child(card)
	card.bind(source, UNIT, RISE, _tops)

# Update before billboards sample the sky at process priority 100.
func _process(_delta: float) -> void:
	_update_lighting()

# Scale the stage around its origin so an authored Y coordinate projects
# to the same canvas pixel at every angle, including while settings are open.
func _apply_pitch() -> void:
	var previous := _pitch
	_pitch = GroundSpace.PITCH
	var factor := cos(PITCH) / cos(_pitch)
	camera.rotation.x = -_pitch
	set_root.scale.y = factor
	if previous == _pitch:
		return
	# The glints and dropped items live on the 2D canvas, outside Set.
	var shift := sin(_pitch) - sin(previous)
	for node in region.get_children():
		if node is LootActor:
			var visual := node.get_node_or_null("Visual") as Sprite2D
			if visual != null:
				visual.position.y += node.depth * shift
		elif node is InteractionTarget and node.is_in_group(&"world_gather") and is_finite(node.gather_depth):
			for marker in node.find_children("*", "Polygon2D", true, false):
				marker.global_position.y += node.gather_depth * shift
	# Pause menus can change the view while gameplay processing is stopped.
	for card in set_root.get_children():
		if card is Billboard:
			card._sync()

func _sync_camera() -> void:
	if _pitch != GroundSpace.PITCH:
		_apply_pitch()
	var viewport := get_viewport()
	var view := viewport.get_camera_2d()
	if view != _view and view != null and region.is_ancestor_of(view):
		_view = view
		view.zoom = Vector2.ONE * _zoom
		view.position.y = _camera_y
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
	# ViewportTexture.get_size() can include an extra stretch factor. Map the
	# logical canvas to render pixels once, excluding any letterbox margins.
	var pixels := Vector2i(viewport.get_stretch_transform().basis_xform(screen).round())
	if pixels.x < 2 or pixels.y < 2:
		return
	if stage.size != pixels:
		stage.size = pixels
	global_transform = inverse.scaled_local(screen / Vector2(pixels))
	camera.size = screen.y * inverse.y.length() * UNIT
	camera.position = Vector3(target.x * UNIT, -target.y * RISE * set_root.scale.y, 0) + camera.basis.z * _camera_distance
