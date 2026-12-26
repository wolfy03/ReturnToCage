extends RefCounted
## Background environment system: presentation-only resources, the presenter's
## failure tolerance, and the client-vs-server-runtime boundary.

const Billboard := preload("res://presentation/diorama/billboard.gd")
const LedgeGuide := preload("res://presentation/diorama/ledge_guide.gd")
const SETTLEMENT_PRESET := "res://world/environment/presets/settlement_environment.tres"
const SEWER_PRESET := "res://world/environment/presets/sewer_environment.tres"
const FOREST_PRESET := "res://world/environment/presets/forest_environment.tres"
const SETTLEMENT_SCENE := "res://world/settlement/settlement.tscn"
const SEWER_SCENE := "res://world/adventure/sewer_region.tscn"
const SEWER_WORLD: StringName = &"adventure:sewer_region"

func run(t: Node) -> void:
	_test_ledge_guide(t)
	_test_sound_variations(t)
	_test_resources(t)
	await _test_presenter_layers_and_layout(t)
	await _test_aspect_ratio_layout(t)
	await _test_repeat_axis_layout(t)
	await _test_presenter_failure_paths(t)
	await _test_pending_load_handoff(t)
	await _test_real_presets(t)
	await _test_forest_ambience(t)
	await _test_real_cloud_repeat_layout(t)
	_test_region_definition_environment_path(t)
	await _test_settlement_presentation_boundary(t)
	await _test_adventure_presentation_boundary(t)
	await _test_server_world_runtime_has_no_environment(t)

func _test_ledge_guide(t: Node) -> void:
	var base := AABB(Vector3(0, 535, -26), Vector3(130, 0, 52))
	var next := AABB(Vector3(132, 483, -26), Vector3(114, 0, 52))
	var high := AABB(Vector3(264, 431, -26), Vector3(130, 0, 52))
	var floor_tile := AABB(Vector3(0, 535, -215), Vector3(500, 0, 433))
	var tops: Array[AABB] = [floor_tile, base, next, high]
	t.assert_equal(LedgeGuide.select_ledge(tops, Vector2(75, 535), 0, true, 466), next,
			"guide skips the standing surface and the step above jump height")
	t.assert_equal(LedgeGuide.select_ledge(tops, Vector2(104, 490), 0, false, 466), next,
			"ascending keeps the next branch over the takeoff surface")
	t.assert_equal(LedgeGuide.select_ledge(tops, Vector2(170, 490), 0, false, 490), base,
			"falling below a branch removes it from the candidates")
	t.assert_equal(LedgeGuide.select_ledge(tops, Vector2(75, 535), -164, true, 466), next,
			"nearest edge is measured in the ground plane")
	t.assert_equal(LedgeGuide.select_ledge(tops, Vector2(10, 535), -164, true, 466), AABB(),
			"no guide outside proximity range")
	t.assert_equal(LedgeGuide.select_ledge([floor_tile], Vector2(30, 500), 0, false, 500), AABB(),
			"ordinary ground has no ledge marker")

func _test_sound_variations(t: Node) -> void:
	const Variations := preload("res://presentation/sound_variations.gd")
	for size in [1, 2, 4, 7]:
		var bag := Variations.Bag.new(size)
		var previous := -1
		for cycle in 64:
			var seen: Array[int] = []
			for i in size:
				var index := bag.draw()
				t.assert_true(index >= 0 and index < size and not seen.has(index), "bag draws each sample once")
				t.assert_true(size == 1 or previous != index, "bag boundary never repeats a sample")
				seen.append(index)
				previous = index
	var variations := Variations.new()
	var previous := Vector2.ZERO
	for i in 64:
		var tone := variations.next_tone()
		t.assert_true(tone.x != previous.x and tone.y != previous.y, "pitch and volume change together")
		t.assert_true(absf(tone.x - 1.0) <= 0.081 and absf(tone.y) <= 2.0, "variation stays near the original mix")
		previous = tone

func _texture(width: int, height: int) -> ImageTexture:
	return ImageTexture.create_from_image(Image.create_empty(width, height, false, Image.FORMAT_RGBA8))

func _layer(name: StringName, texture: Texture2D, z: int = -900) -> BackgroundLayerDefinition:
	var layer := BackgroundLayerDefinition.new()
	layer.layer_name = name
	layer.texture = texture
	layer.z_index = z
	return layer

func _test_resources(t: Node) -> void:
	var environment := EnvironmentDefinition.new()
	environment.fallback_color = Color.RED
	var sky := _layer(&"sky", _texture(8, 4), -1000)
	var disabled := _layer(&"disabled", _texture(2, 2))
	disabled.enabled = false
	var empty := _layer(&"empty", null)
	var band := BackgroundLayerDefinition.new()
	band.layer_name = &"band"
	var sprite := BackgroundSpriteDefinition.new()
	sprite.texture = _texture(4, 4)
	band.sprites.append(sprite)
	band.repeat_size = Vector2(-10, INF)
	environment.layers = [sky, disabled, empty, band]
	var script: Script = environment.get_script()
	t.assert_true(script.get_base_script() == null and script.get_instance_base_type() == &"Resource", "EnvironmentDefinition is a plain presentation Resource, not gameplay content")
	t.assert_equal(environment.layers.size(), 4, "environment stores several layers")
	t.assert_equal(environment.active_layers().size(), 2, "disabled and textureless layers are not active")
	t.assert_true(environment.find_layer(&"band") == band and environment.find_layer(&"nope") == null, "layers are found by name")
	t.assert_true(sky.has_content() and band.has_content() and not empty.has_content(), "layer content detection covers texture and placed sprites")
	t.assert_equal(band.sanitized_repeat_size(), Vector2.ZERO, "invalid repeat sizes are sanitized to zero")

func _test_presenter_layers_and_layout(t: Node) -> void:
	var presenter := EnvironmentPresenter.new()
	t.add_child(presenter)
	var viewport_size: Vector2 = t.get_viewport().get_visible_rect().size
	var environment := EnvironmentDefinition.new()
	environment.fallback_color = Color("336699")
	environment.reference_size = Vector2(1280, 720)
	var sky := _layer(&"sky", _texture(384, 216), -1000)
	sky.fit_mode = BackgroundLayerDefinition.FitMode.COVER
	var clouds := BackgroundLayerDefinition.new()
	clouds.layer_name = &"clouds"
	clouds.scroll_scale = Vector2(0.1, 0.05)
	clouds.autoscroll = Vector2(-10, 0)
	clouds.repeat_size = Vector2(2560, 0)
	clouds.z_index = 500 # outside the background range on purpose
	var cloud := BackgroundSpriteDefinition.new()
	cloud.texture = _texture(16, 8)
	cloud.position = Vector2(640, 100)
	cloud.scale = Vector2(0.5, 0.5)
	clouds.sprites.append(cloud)
	var moon := _layer(&"moon", _texture(4, 4))
	moon.enabled = false
	environment.layers = [sky, clouds, moon]
	presenter.report_warnings = false
	t.assert_true(presenter.configure(environment), "presenter builds an in-memory environment")
	t.assert_equal(presenter.layer_count(), 2, "presenter instantiates only enabled layers with content")
	t.assert_true(presenter.get_layer_node(&"moon") == null, "disabled layer produces no node")
	t.assert_true(presenter.get_node_or_null("Backdrop") is Parallax2D, "presenter owns a backdrop instead of a global clear color")
	t.assert_equal(presenter.fallback_color(), Color("336699"), "backdrop uses the environment fallback color")

	var sky_node := presenter.get_layer_node(&"sky")
	t.assert_true(sky_node is Parallax2D and sky_node.scroll_scale == Vector2.ZERO and sky_node.z_index == -1000, "sky layer becomes a fixed Parallax2D at its z-index")
	var sky_sprite := sky_node.get_node("Texture") as Sprite2D
	var expected_cover := maxf(viewport_size.x / 384.0, viewport_size.y / 216.0)
	t.assert_true(is_equal_approx(sky_sprite.scale.x, expected_cover) and is_equal_approx(sky_sprite.scale.y, expected_cover), "cover fit keeps aspect ratio while filling the viewport")
	t.assert_true(sky_sprite.position.is_equal_approx(viewport_size * 0.5), "cover-fit sprite is centered on the viewport")

	var cloud_node := presenter.get_layer_node(&"clouds")
	var layout_scale := viewport_size.y / 720.0
	t.assert_true(cloud_node.scroll_scale == Vector2(0.1, 0.05), "parallax depth comes from the layer definition")
	t.assert_true(cloud_node.autoscroll.is_equal_approx(Vector2(-10, 0) * layout_scale), "autoscroll is applied through Parallax2D")
	t.assert_true(cloud_node.repeat_size.is_equal_approx(Vector2(2560, 0) * layout_scale), "repeat size is applied through Parallax2D")
	t.assert_equal(cloud_node.z_index, EnvironmentPresenter.Z_BACKGROUND_MAX, "layer z-index is clamped below gameplay")
	var cloud_sprite := cloud_node.get_node("Sprite0") as Sprite2D
	t.assert_true(cloud_sprite.scale.is_equal_approx(Vector2(0.5, 0.5) * layout_scale), "placed sprite scale follows the layout scale")
	t.assert_true(is_equal_approx(cloud_sprite.position.y, 100.0 * layout_scale), "placed sprite position follows the layout scale")
	t.assert_true(cloud_node.get_children().all(func(child: Node) -> bool: return not child is CollisionObject2D), "background layers carry no collision")

	presenter.set_time_normalized(1.7)
	t.assert_equal(presenter.time_normalized, 1.0, "day/night input is clamped and stored without a local clock")
	t.assert_true(presenter.configure(environment), "presenter can be reconfigured")
	t.assert_equal(presenter.layer_count(), 2, "reconfiguring replaces layers instead of duplicating them")
	presenter.queue_free()
	await t.get_tree().process_frame

func _test_aspect_ratio_layout(t: Node) -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1024, 768)
	t.add_child(viewport)
	var presenter := EnvironmentPresenter.new()
	viewport.add_child(presenter)
	var environment := EnvironmentDefinition.new()
	environment.reference_size = Vector2(1280, 720)
	var sky := _layer(&"sky", _texture(384, 216), -1000)
	sky.fit_mode = BackgroundLayerDefinition.FitMode.COVER
	environment.layers = [sky]
	t.assert_true(presenter.configure(environment), "aspect-ratio probe environment configures")
	for size: Vector2i in [Vector2i(1024, 768), Vector2i(1440, 900), Vector2i(2560, 1080)]:
		viewport.size = size
		presenter.relayout()
		var sprite := presenter.get_layer_node(&"sky").get_node("Texture") as Sprite2D
		var covered := sprite.texture.get_size() * sprite.scale
		t.assert_true(
			covered.x >= size.x - 0.5 and covered.y >= size.y - 0.5,
			"cover fit fills non-16:9 viewport %s" % size
		)
		var backdrop := presenter.get_node("Backdrop/Color") as Polygon2D
		var bounds := Rect2(backdrop.polygon[0], Vector2.ZERO)
		for point in backdrop.polygon:
			bounds = bounds.expand(point)
		t.assert_true(
			bounds.position.x <= 0.0 and bounds.position.y <= 0.0 \
				and bounds.end.x >= size.x and bounds.end.y >= size.y,
			"fallback backdrop fills non-16:9 viewport %s" % size
		)
	viewport.queue_free()
	await t.get_tree().process_frame

func _test_repeat_axis_layout(t: Node) -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	t.add_child(viewport)
	var presenter := EnvironmentPresenter.new()
	viewport.add_child(presenter)
	var environment := EnvironmentDefinition.new()
	environment.reference_size = Vector2(1280, 720)
	var repeating := BackgroundLayerDefinition.new()
	repeating.layer_name = &"repeating"
	repeating.repeat_size = Vector2(1000, 0)
	var repeated_sprite := BackgroundSpriteDefinition.new()
	repeated_sprite.texture = _texture(20, 10)
	repeated_sprite.position = Vector2(100, 100)
	repeating.sprites = [repeated_sprite]
	var fixed := BackgroundLayerDefinition.new()
	fixed.layer_name = &"fixed"
	var fixed_sprite := BackgroundSpriteDefinition.new()
	fixed_sprite.texture = _texture(20, 10)
	fixed_sprite.position = Vector2(100, 100)
	fixed.sprites = [fixed_sprite]
	environment.layers = [repeating, fixed]
	t.assert_true(presenter.configure(environment), "repeat-axis layout probe configures")
	for size: Vector2i in [Vector2i(1024, 768), Vector2i(1280, 720), Vector2i(2560, 1080)]:
		viewport.size = size
		presenter.relayout()
		var layout_scale := size.y / 720.0
		var layout_offset_x := (size.x - 1280.0 * layout_scale) * 0.5
		var repeated_node := presenter.get_layer_node(&"repeating")
		var repeated_child := repeated_node.get_node("Sprite0") as Sprite2D
		var fixed_child := presenter.get_layer_node(&"fixed").get_node("Sprite0") as Sprite2D
		t.assert_true(
			is_equal_approx(repeated_child.position.x, 100.0 * layout_scale),
			"repeating X keeps authored canvas coordinate at %s" % size
		)
		t.assert_true(
			is_equal_approx(fixed_child.position.x, 100.0 * layout_scale + layout_offset_x),
			"non-repeating X keeps viewport centering at %s" % size
		)
		t.assert_true(
			is_equal_approx(repeated_child.position.y, 100.0 * layout_scale) \
				and is_equal_approx(fixed_child.position.y, 100.0 * layout_scale),
			"non-repeating Y keeps the reference layout at %s" % size
		)
	viewport.queue_free()
	await t.get_tree().process_frame

func _test_presenter_failure_paths(t: Node) -> void:
	var presenter := EnvironmentPresenter.new()
	presenter.report_warnings = false
	t.add_child(presenter)
	t.assert_true(not presenter.configure_from_path("", true), "empty environment path falls back without error")
	t.assert_equal(presenter.layer_count(), 0, "empty path shows only the backdrop")
	t.assert_true(presenter.get_node_or_null("Backdrop") != null, "backdrop exists even without an environment")
	t.assert_true(not presenter.configure_from_path("res://world/environment/presets/does_not_exist.tres", true), "missing environment resource fails safely")
	t.assert_true(presenter.last_warning.contains("missing"), "missing resource is reported as a warning")
	t.assert_true(not presenter.configure_from_path("res://data/content/regions/sewer_region.tres", true), "wrong resource type fails safely")
	t.assert_true(presenter.last_warning.contains("not an EnvironmentDefinition"), "wrong type is reported as a warning")
	t.assert_true(not presenter.configure(null), "null definition falls back")
	var empty := EnvironmentDefinition.new()
	t.assert_true(presenter.configure(empty), "empty environment (no layers) is accepted")
	t.assert_equal(presenter.layer_count(), 0, "empty environment builds no layers")
	var broken := EnvironmentDefinition.new()
	broken.layers = [null, _layer(&"blank", null)]
	t.assert_true(presenter.configure(broken) and presenter.layer_count() == 0, "null and textureless layers are skipped without crashing")
	presenter.relayout()
	presenter.queue_free()
	await t.get_tree().process_frame

func _test_pending_load_handoff(t: Node) -> void:
	var presenter := EnvironmentPresenter.new()
	t.add_child(presenter)
	t.assert_true(presenter.configure_from_path(SETTLEMENT_PRESET), "threaded environment request starts")
	# Start explicitly before the next frame so the coordinator owns the request
	# while this test removes the world node immediately.
	presenter._start_threaded_load(SETTLEMENT_PRESET)
	var coordinator := t.get_tree().root.get_node_or_null("EnvironmentLoadCoordinator") as EnvironmentLoadCoordinator
	t.assert_true(coordinator != null and coordinator.pending_path_count() == 1, "persistent coordinator owns the threaded loader token")
	t.remove_child(presenter)
	t.assert_true(not presenter.is_loading(), "removed presenter detaches its pending callback")
	t.assert_true(coordinator.pending_path_count() == 1, "world removal does not synchronously collect the pending load")
	presenter.free()
	for frame in 300:
		if coordinator.pending_path_count() == 0:
			break
		await t.get_tree().process_frame
	t.assert_equal(coordinator.pending_path_count(), 0, "coordinator eventually collects an abandoned loader token")

func _test_real_presets(t: Node) -> void:
	var presenter := EnvironmentPresenter.new()
	t.add_child(presenter)
	t.assert_true(presenter.configure_from_path(SETTLEMENT_PRESET, true), "settlement preset loads")
	t.assert_true(presenter.layer_count() >= 3, "settlement preset builds sky and cloud layers")
	t.assert_true(presenter.get_layer_node(&"sky") != null and presenter.get_layer_node(&"clouds_far") != null and presenter.get_layer_node(&"clouds_near") != null, "settlement preset uses the real sky and cloud atlases")
	var far := presenter.get_layer_node(&"clouds_far")
	var near := presenter.get_layer_node(&"clouds_near")
	t.assert_true(far.scroll_scale.x < near.scroll_scale.x and far.autoscroll.x != 0.0 and near.autoscroll.x != 0.0, "near clouds move faster than far clouds")
	t.assert_true(far.repeat_size.x > 0.0 and near.repeat_size.x > 0.0, "cloud bands repeat horizontally")
	t.assert_true(far.z_index < near.z_index and near.z_index < EnvironmentPresenter.Z_GAMEPLAY, "cloud layers stay behind gameplay in depth order")
	var viewport_size: Vector2 = t.get_viewport().get_visible_rect().size
	var sky_sprite := presenter.get_layer_node(&"sky").get_node("Texture") as Sprite2D
	t.assert_true(sky_sprite.material == null, "the settlement sky keeps its default rendering")
	var covered := sky_sprite.texture.get_size() * sky_sprite.scale
	t.assert_true(covered.x >= viewport_size.x - 0.5 and covered.y >= viewport_size.y - 0.5, "3840x2160 sky covers the viewport")
	t.assert_true(presenter.configure_from_path(SEWER_PRESET, true), "sewer preset loads")
	t.assert_equal(presenter.layer_count(), 1, "sewer preset builds one background layer")
	var sewer_wall := presenter.get_layer_node(&"sewer_wall")
	var sewer_sprite := sewer_wall.get_node_or_null("Texture") as Sprite2D if sewer_wall != null else null
	t.assert_true(sewer_sprite != null and sewer_sprite.texture.resource_path == "res://assets/backgrounds/sewer/sewer_start_background.png", "sewer uses the authored wall texture")
	t.assert_true(sewer_wall != null and sewer_wall.scroll_scale == Vector2.ZERO and sewer_wall.z_index < EnvironmentPresenter.Z_GAMEPLAY, "sewer wall stays fixed behind gameplay")
	var sewer_definition := presenter.definition.find_layer(&"sewer_wall") if presenter.definition != null else null
	var water := sewer_sprite.material as ShaderMaterial if sewer_sprite != null else null
	t.assert_true(water != null and water.shader != null and water.shader.resource_path == "res://world/environment/sewer_water.gdshader", "sewer water animates on the fitted wall texture")
	t.assert_true(sewer_definition != null and sewer_definition.fit_mode == BackgroundLayerDefinition.FitMode.COVER, "sewer wall fills the viewport while preserving aspect ratio")
	t.assert_equal(presenter.fallback_color(), Color("091a24"), "sewer preset keeps the dark backdrop")
	var effect := sewer_sprite.get_node("SewerWater")
	var flow := effect.get_node("Flow") as AudioStreamPlayer
	var loop := flow.stream as AudioStreamOggVorbis
	t.assert_true(flow.playing and loop != null and loop.loop, "the sewer starts a looping water bed")
	var tunnel := effect.get_node("Tunnel") as AudioStreamPlayer
	var left := effect.get_node("Left") as AudioStreamPlayer
	var right := effect.get_node("Right") as AudioStreamPlayer
	effect.set_process(false)
	effect._process(0.7)
	t.assert_true(not tunnel.playing and not left.playing and not right.playing, "droplets are silent before impact")
	effect._process(0.2)
	t.assert_true(tunnel.playing and not left.playing and not right.playing, "only the first splash sounds when a frame crosses its impact")
	effect._process(2.0)
	t.assert_true(left.playing and not right.playing, "the left splash uses its own timing")
	effect._process(2.0)
	t.assert_true(right.playing, "the right splash follows the left")
	var loading_color := Color("5a2748")
	t.assert_true(presenter.configure_from_path(SETTLEMENT_PRESET, false, loading_color), "threaded preset load is accepted")
	t.assert_equal(presenter.fallback_color(), loading_color, "caller-provided fallback is drawn before the threaded preset applies")
	t.assert_true(presenter.is_loading() or presenter.layer_count() > 0, "threaded load reports pending state until layers exist")
	if presenter.is_loading():
		await presenter.environment_applied
	t.assert_true(not presenter.is_loading() and presenter.layer_count() >= 3 and presenter.environment_path == SETTLEMENT_PRESET, "threaded preset load builds the same layers without blocking the caller")
	t.assert_true(presenter.get_layer_node(&"sky").get_node("Texture").material == null, "switching back to settlement clears the sewer effect")
	t.assert_true(presenter.find_children("*", "AudioStreamPlayer", true, false).is_empty(), "leaving the sewer removes all water audio players")
	t.assert_true(presenter.find_child("FloorMist", true, false) == null, "the mist leaves with the sewer preset")
	presenter.queue_free()
	await t.get_tree().process_frame

func _test_forest_ambience(t: Node) -> void:
	var saved_time := GameSession.play_time_seconds
	GameSession.play_time_seconds = 0.0
	var presenter := EnvironmentPresenter.new()
	t.add_child(presenter)
	t.assert_true(presenter.configure_from_path(FOREST_PRESET, true), "forest preset loads")
	var effects := presenter.find_children("ForestAmbience", "Node2D", true, false)
	t.assert_equal(effects.size(), 1, "only the non-repeating sky owns the forest soundscape")
	var air := presenter.get_layer_node(&"far").get_node("Texture/ForestAmbience") as Node2D
	t.assert_true(air.z_index < 0 and not air.z_as_relative, "forest particles stay behind gameplay")
	for layer in [&"mid", &"near"]:
		var sprite := presenter.get_layer_node(layer).get_node("Texture") as Sprite2D
		var wind := sprite.material as ShaderMaterial
		t.assert_true(wind != null and wind.shader != null, "forest foliage has a wind shader")
	var breeze := air.get_node("Breeze") as AudioStreamPlayer
	t.assert_true(breeze.playing and (breeze.stream as AudioStreamOggVorbis).loop, "forest breeze loops")
	air.set_process(false)
	air._process(3.1)
	var call := air.get_node("Call") as AudioStreamPlayer
	var trill := air.get_node("Trill") as AudioStreamPlayer
	var rustle := air.get_node("Rustle") as AudioStreamPlayer
	t.assert_true(call.playing != trill.playing and not rustle.playing, "one bird calls before the first gust")
	air._process(2.5)
	t.assert_true(rustle.playing and not (rustle.stream as AudioStreamOggVorbis).loop, "gusts play a single rustle")
	var crickets := air.get_node("Crickets") as AudioStreamPlayer
	var owl := air.get_node("OwlCall") as AudioStreamPlayer
	var reply := air.get_node("OwlReply") as AudioStreamPlayer
	t.assert_true(not crickets.playing and not owl.playing and not reply.playing, "daytime has no night wildlife")
	GameSession.play_time_seconds = 240.0 # 22:00
	air._process(0.5)
	var fading_in := crickets.volume_linear
	t.assert_true(not call.playing and not trill.playing, "dusk fades out daytime birds")
	t.assert_true(crickets.playing and (crickets.stream as AudioStreamOggVorbis).loop, "night insects loop")
	air._process(2.0)
	t.assert_true(fading_in > 0 and fading_in < crickets.volume_linear, "insects fade in before the owl")
	t.assert_true(not owl.playing and not reply.playing, "owl leaves space at nightfall")
	air._process(14.0)
	t.assert_true(owl.playing != reply.playing, "one owl calls at night")
	var next_owl := reply if owl.playing else owl
	air._process(21.0)
	t.assert_true(not next_owl.playing, "owl calls are sparse")
	air._process(20.0)
	t.assert_true(next_owl.playing and not call.playing and not trill.playing, "next owl differs and birds remain silent")
	GameSession.play_time_seconds = 420.0 # 07:00
	air._process(0.5)
	t.assert_true(not owl.playing and not reply.playing and crickets.playing, "dawn ends owl calls and fades insects")
	air._process(2.6)
	t.assert_true(not crickets.playing and call.playing != trill.playing, "morning birds return after the insects stop")
	GameSession.play_time_seconds = saved_time
	t.assert_true(presenter.configure_from_path(SEWER_PRESET, true), "sewer replaces the forest")
	t.assert_true(not air.is_inside_tree() and not breeze.is_inside_tree(), "forest players leave with their sky")
	presenter.queue_free()
	await t.get_tree().process_frame

func _test_real_cloud_repeat_layout(t: Node) -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	t.add_child(viewport)
	var presenter := EnvironmentPresenter.new()
	viewport.add_child(presenter)
	t.assert_true(presenter.configure_from_path(SETTLEMENT_PRESET, true), "real cloud repeat probe loads settlement preset")
	for size: Vector2i in [
		Vector2i(1024, 768),
		Vector2i(1280, 720),
		Vector2i(1440, 900),
		Vector2i(2560, 1080),
	]:
		viewport.size = size
		presenter.relayout()
		var layout_scale := size.y / 720.0
		for layer_name: StringName in [&"clouds_far", &"clouds_near"]:
			var layer := presenter.definition.find_layer(layer_name)
			var node := presenter.get_layer_node(layer_name)
			var repeat_width := layer.sanitized_repeat_size().x * layout_scale
			t.assert_true(repeat_width > 0.0 and is_equal_approx(node.repeat_size.x, repeat_width), "%s repeat width matches its authored canvas at %s" % [layer_name, size])
			for child in node.get_children():
				var sprite := child as Sprite2D
				if sprite == null or not sprite.has_meta(&"sprite_definition"):
					continue
				var sprite_definition: BackgroundSpriteDefinition = sprite.get_meta(&"sprite_definition")
				var half_size := sprite.texture.get_size() * sprite.scale.abs() * 0.5
				var left := sprite.position.x - half_size.x
				var right := sprite.position.x + half_size.x
				t.assert_true(
					is_equal_approx(sprite.position.x, sprite_definition.position.x * layout_scale),
					"%s sprite keeps repeat-canvas X at %s" % [layer_name, size]
				)
				t.assert_true(
					left >= -0.01 and right <= repeat_width + 0.01,
					"%s sprite bounds stay inside repeat canvas at %s" % [layer_name, size]
				)
	viewport.queue_free()
	await t.get_tree().process_frame

func _test_region_definition_environment_path(t: Node) -> void:
	var region := (ContentRegistry.get_definition(&"sewer_region") as RegionDefinition)
	t.assert_equal(region.environment_path, SEWER_PRESET, "sewer region selects its environment by path")
	t.assert_true(ResourceLoader.exists(region.environment_path), "region environment path exists")
	var copy := region.duplicate() as RegionDefinition
	copy.environment_path = "res://world/environment/presets/missing.tres"
	var errors := copy.validate_definition(ContentRegistry)
	t.assert_true(errors.size() == 1 and errors[0].contains("environment missing"), "region validation reports a missing environment preset")
	copy.environment_path = ""
	t.assert_true(copy.validate_definition(ContentRegistry).is_empty(), "empty region environment path is valid")
	copy.environment_path = "res://data/content/regions/sewer_region.tres"
	errors = copy.validate_definition(ContentRegistry)
	t.assert_true(errors.size() == 1 and errors[0].contains("must be EnvironmentDefinition"), "region validation rejects an existing resource of the wrong type without loading it")

func _test_settlement_presentation_boundary(t: Node) -> void:
	GameSession.start_new_game()
	var packed := load(SETTLEMENT_SCENE) as PackedScene
	var visible: Variant = packed.instantiate()
	t.add_child(visible)
	var presenter := visible.get_node_or_null("EnvironmentPresenter") as EnvironmentPresenter
	t.assert_true(presenter != null, "visible Settlement creates an EnvironmentPresenter")
	if presenter.is_loading():
		await presenter.environment_applied
	t.assert_true(presenter.layer_count() > 0, "visible Settlement presenter builds layers once its preset is loaded")
	t.assert_equal(presenter.environment_path, visible.environment_path, "Settlement presenter uses the scene environment path")
	var roadside := presenter.get_layer_node(&"roadside")
	t.assert_true(roadside != null and roadside.scroll_scale == Vector2.ZERO, "first Settlement scene uses the fixed park background")
	var backdrop := roadside.get_node("Texture") as Sprite2D
	var breeze := backdrop.material as ShaderMaterial
	t.assert_true(breeze != null and breeze.shader != null, "park breeze uses the fitted image")
	var music := backdrop.get_node("ParkAmbience/AcornRoad") as AudioStreamPlayer
	t.assert_true(music.playing and music.bus == &"Music", "settlement starts its music on the music bus")
	t.assert_true((music.stream as AudioStreamOggVorbis).loop, "the settlement theme loops")
	presenter.relayout()
	t.assert_equal(presenter.find_children("*", "AudioStreamPlayer", true, false).size(), 1, "relayout preserves one music player")
	var park := visible.get_node_or_null("ParkVisuals") as Node2D
	t.assert_true(park != null, "visible Settlement builds the park art")
	if park != null:
		var ground := park.get_node("Ground") as NinePatchRect
		var ledge := park.get_node("Ledge") as NinePatchRect
		t.assert_equal(Rect2(ground.position, ground.size), Rect2(-50, 535, 1500, 70), "park ground follows the existing floor")
		t.assert_equal(Rect2(ledge.position, ledge.size), Rect2(530, 413, 240, 24), "park ledge follows the existing platform")
		for gate_name: String in ["sewer_gate", "forest_gate", "field_gate"]:
			var portal := park.get_node(NodePath(gate_name)) as Sprite2D
			var gate := visible.get_node(NodePath(gate_name)) as InteractionTarget
			t.assert_equal(portal.position, Vector2(gate.position.x, 535), "portal matches its existing gate " + gate_name)
		var ladybug := park.get_node("Ladybug") as AnimatedSprite2D
		t.assert_true(ladybug.is_playing(), "Settlement ladybug plays its wing animation")
	var spawns := visible.get_node("PlayerSpawnManager") as PlayerSpawnManager
	var peer := GameSession.get_local_peer_id()
	var original := spawns.get_actor(peer)
	spawns._replace_actor_local(peer, original.position)
	await t.get_tree().process_frame
	await t.get_tree().process_frame
	var replacement := spawns.get_actor(peer)
	var sprite := (replacement.player_visual() as PlayerVisual).presenter.sprite
	var overlay: ShaderMaterial
	for card in visible.get_node("Diorama/Stage/Set").get_children():
		if card is Billboard and card.source == sprite:
			overlay = card.material_overlay as ShaderMaterial
			t.assert_true(card.has_node("LedgeGuide"), "respawn restores the local ledge guide")
	t.assert_true(overlay != null and overlay.get_shader_parameter("sheet") != null, "respawn restores the local silhouette and its texture")
	t.assert_true(presenter.configure_from_path(FOREST_PRESET, true), "the forest can replace the park")
	t.assert_true(not music.is_inside_tree(), "leaving settlement detaches the theme")
	visible.queue_free()
	await t.get_tree().process_frame

	var server: Variant = packed.instantiate()
	server.configure_server_runtime(&"settlement")
	t.add_child(server)
	t.assert_true(server.get_node_or_null("EnvironmentPresenter") == null, "server runtime Settlement creates no EnvironmentPresenter")
	t.assert_true(server.environment_presenter == null, "server runtime Settlement keeps no presenter reference")
	t.assert_true(server.get_node_or_null("ParkVisuals") == null, "server runtime Settlement creates no park art")
	t.assert_true(server.find_child("ParkAmbience", true, false) == null, "server runtime never creates settlement music")
	server.queue_free()
	await t.get_tree().process_frame

func _test_adventure_presentation_boundary(t: Node) -> void:
	GameSession.start_new_game()
	var packed := load(SEWER_SCENE) as PackedScene
	var visible: Variant = packed.instantiate()
	visible.configure(AdventureContext.new(&"sewer_region", &"sewer_gate", &"sewer_entrance", GameSession.difficulty.id, GameSession.session_id))
	t.add_child(visible)
	var presenter := visible.get_node_or_null("EnvironmentPresenter") as EnvironmentPresenter
	t.assert_true(presenter != null, "visible Adventure region creates an EnvironmentPresenter")
	if presenter.is_loading():
		await presenter.environment_applied
	t.assert_equal(presenter.environment_path, SEWER_PRESET, "Adventure environment comes from the region definition of the context")
	t.assert_equal(presenter.fallback_color(), Color("091a24"), "Adventure presenter applies the region preset")
	t.assert_true(presenter.get_layer_node(&"sewer_wall") != null, "the visible sewer loads its background layer")
	var wall := presenter.get_layer_node(&"sewer_wall").get_node("Texture") as Sprite2D
	var mist := wall.get_node("SewerWater/FloorMist") as Polygon2D
	var ground := visible.get_node("Terrain/Floor") as FieldPlatform
	var top := ground.global_position - Vector2(0.0, ground.size.y * 0.5)
	t.assert_true(mist.top_level and mist.z_index < EnvironmentPresenter.Z_GAMEPLAY, "mist stays in world space behind the actors")
	t.assert_true(mist.global_position.is_equal_approx(top), "the mist rests on the top of the sewer floor")
	t.assert_true(mist.polygon[2].x - mist.polygon[3].x == ground.size.x, "the mist covers the width of the floor")
	t.assert_true(mist.material is ShaderMaterial and (mist.material as ShaderMaterial).shader != null, "the mist uses its animated material")
	visible.queue_free()
	await t.get_tree().process_frame

	var server: Variant = packed.instantiate()
	server.configure_server_runtime(SEWER_WORLD, &"sewer_region")
	t.add_child(server)
	t.assert_true(server.get_node_or_null("EnvironmentPresenter") == null, "server runtime Adventure region creates no EnvironmentPresenter")
	t.assert_true(server.find_child("SewerWater", true, false) == null, "server runtime never starts the sewer ambience")
	server.queue_free()
	await t.get_tree().process_frame

func _test_server_world_runtime_has_no_environment(t: Node) -> void:
	GameSession.start_new_game()
	var runtime := ServerWorldRuntime.new()
	var model := WorldRuntime.new(PlayerWorldState.SETTLEMENT_WORLD_ID, PlayerWorldState.WorldKind.SETTLEMENT)
	t.assert_true(runtime.configure(model, SETTLEMENT_SCENE), "server world runtime configures the Settlement scene")
	t.add_child(runtime)
	await t.get_tree().process_frame
	t.assert_true(bool(runtime.runtime_scene.get("server_runtime_mode")), "server world runtime scene runs in server mode")
	t.assert_true(runtime.runtime_scene.get_node_or_null("EnvironmentPresenter") == null, "ServerWorldRuntime scene never instantiates background presentation")
	t.assert_true(runtime.runtime_scene.find_children("*", "Parallax2D", true, false).is_empty(), "ServerWorldRuntime scene contains no Parallax2D layers")
	runtime.queue_free()
	await t.get_tree().process_frame
