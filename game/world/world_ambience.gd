class_name WorldAmbience
extends Node3D
## Lighting and looping ambient tracks. Time comes from the shared simulation.

var _sun: DirectionalLight3D
var _sky: WorldEnvironment
var _lamps: Array[OmniLight3D] = []
var _night := -1.0

func build(soundtrack: Array[Array], day_fraction: float) -> void:
	_build_sky()
	update_sky(day_fraction)
	_build_sound(soundtrack)

func forget_lamps(parent: Node3D) -> void:
	_lamps = _lamps.filter(func(lamp: OmniLight3D) -> bool: return not parent.is_ancestor_of(lamp))

func add_lamp(parent: Node3D, at: Vector3, reach: float, power: float) -> void:
	var lamp := OmniLight3D.new()
	lamp.position = at
	lamp.omni_range = reach
	lamp.light_color = Color("ffc36b")
	lamp.set_meta(&"power", power)
	parent.add_child(lamp)
	if reach < 10.0:
		var bulb := MeshInstance3D.new()
		var ball := SphereMesh.new()
		ball.radius = 0.262
		ball.height = 0.62
		bulb.mesh = ball
		var glow := StandardMaterial3D.new()
		glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		glow.albedo_color = Color(1.9, 1.35, 0.55)
		bulb.material_override = glow
		bulb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		lamp.add_child(bulb)
	_lamps.append(lamp)
	_night = -1.0

# --------------------------------------------------------------- day cycle

func _build_sky() -> void:
	_sun = DirectionalLight3D.new()
	_sky = WorldEnvironment.new()
	_sun.shadow_enabled = true
	_sun.directional_shadow_max_distance = 110.0
	_sun.directional_shadow_split_1 = 0.08
	_sun.directional_shadow_split_2 = 0.22
	_sun.shadow_blur = 1.4
	add_child(_sun)
	var environment := Environment.new()
	var sky := ProceduralSkyMaterial.new()
	sky.sun_angle_max = 8.0
	environment.sky = Sky.new()
	environment.sky.sky_material = sky
	environment.background_mode = Environment.BG_SKY
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.tonemap_exposure = 1.05
	environment.tonemap_white = 4.0
	environment.ssao_enabled = true
	environment.ssao_radius = 1.4
	environment.ssao_intensity = 1.8
	environment.glow_enabled = true
	environment.glow_intensity = 0.35
	environment.fog_enabled = true
	environment.fog_density = 0.0016
	environment.fog_aerial_perspective = 0.35
	environment.adjustment_enabled = true
	environment.adjustment_saturation = 1.1
	environment.adjustment_contrast = 1.05
	_sky.environment = environment
	add_child(_sky)

func update_sky(day_fraction: float) -> void:
	var angle := (day_fraction - 0.25) * TAU
	var height := sin(angle)
	var night := smoothstep(0.12, -0.16, height)
	var dusk := clampf(1.0 - absf(height - 0.05) / 0.34, 0.0, 1.0)
	if absf(night - _night) < 0.0001 and night in [0.0, 1.0] and dusk == 0.0 and Engine.get_process_frames() % 30 != 0:
		return
	_night = night
	# After sunset the same light becomes a moon on a fixed arc.
	var tilt := maxf(absf(height), 0.24) if night < 0.5 else 0.8
	_sun.basis = Basis.from_euler(Vector3(-asin(clampf(tilt, 0.0, 0.93)), 0.7 + cos(angle) * 0.9, 0))
	_sun.light_color = Color("fff0d6").lerp(Color("ff9a55"), dusk).lerp(Color("8fb0ff"), night)
	_sun.light_energy = lerpf(1.7, 1.25, dusk) * (1.0 - night) + 0.38 * night
	var environment := _sky.environment
	var sky := environment.sky.sky_material as ProceduralSkyMaterial
	sky.sky_top_color = Color("3f86cc").lerp(Color("4d5a9c"), dusk).lerp(Color("0b1433"), night)
	sky.sky_horizon_color = Color("bfdcea").lerp(Color("ffb27a"), dusk).lerp(Color("26345f"), night)
	sky.ground_horizon_color = sky.sky_horizon_color
	sky.ground_bottom_color = sky.sky_horizon_color.darkened(0.3)
	environment.ambient_light_color = Color("cfe0ee").lerp(Color("e0b4a4"), dusk).lerp(Color("5a72b8"), night)
	environment.ambient_light_energy = lerpf(0.5, 0.42, night)
	environment.fog_light_color = sky.sky_horizon_color
	environment.fog_light_energy = lerpf(0.9, 0.35, night)
	for lamp in _lamps:
		lamp.light_energy = lamp.get_meta(&"power") * smoothstep(0.1, 0.7, night + dusk * 0.4)
		lamp.visible = lamp.light_energy > 0.01

func _build_sound(soundtrack: Array[Array]) -> void:
	for entry in soundtrack:
		var stream := (load(entry[0]) as AudioStreamOggVorbis).duplicate() as AudioStreamOggVorbis
		stream.loop = true
		var player := AudioStreamPlayer.new()
		player.stream = stream
		player.bus = entry[1]
		player.volume_db = entry[2]
		add_child(player)
		player.tree_exiting.connect(player.stop)
		player.play()
