class_name ParkWorld
extends Node3D
## The playable park: builds the scene from [ParkLayout] and mirrors [ParkState].

signal loot_taken(item: StringName, amount: int)
signal acorn_taken(total: int)
## Every wish ends here, at once for the host and after a round trip for a guest.
## answer: {ok, code, ...} plus what [method execute] adds for the command.
signal answered(command: StringName, args: Array, answer: Dictionary)

const DAY_SECONDS := 720.0
const REACH := 2.6
const FAR_CROWN := 48.0
var state: ParkState
var layout: ParkLayout
var visuals := DisplayServer.get_name() != "headless"
var hero := ParkHero.new()             ## the player at this screen
var heroes: Dictionary[int, ParkHero] = {}   ## slot -> hero
var deciding := true                 ## false on a guest: the host owns the state
var wilds := ParkWilds.new()
var net: ParkNet
var camera := ParkCamera.new()
var ground := ParkGround.new()
var focus: Dictionary = {}           ## the nearest thing E would act on
var _targets: Array[Dictionary] = [] ## {kind, id, node, at}
var _shapes: Dictionary[String, Shape3D] = {}
var _crowns: Dictionary[String, MultiMesh] = {}
var _structures: Dictionary[int, Node3D] = {}
var _npc_rigs: Dictionary[StringName, ParkRig] = {}
var _strikes := {}                   ## [slot, node] -> strikes so far
var _waits: Dictionary[int, float] = {}
var _wait := 0.0
var _sun: DirectionalLight3D
var _sky: WorldEnvironment
var _lamps: Array[OmniLight3D] = []
var _music: AudioStreamPlayer
var _night := -1.0

func setup(p_state: ParkState) -> void:
	state = p_state
	layout = p_state.layout

func _ready() -> void:
	add_child(ground)
	ground.build(layout, visuals)
	_build_trees()
	for prop in layout.props:
		var body := _solid(prop.model, prop.model == "lamp_post")
		body.transform = Transform3D(Basis(Vector3.UP, prop.yaw).scaled(Vector3.ONE * prop.scale), prop.at)
		if prop.model == "lamp_post":
			_lamp(body, Vector3(0, 23.4, 0), 24.0, 5.0)
	_build_nodes()
	_build_npcs()
	if visuals:
		_build_edge()
		_build_sky()
		_build_sound()
	wilds.setup(self)
	add_child(wilds)
	hero.position = state.position if deciding else state.layout.on_ground(ParkLayout.start() + Vector2(1.5 * hero.slot, 0), 0.6)
	hero.fight.health = maxf(state.health, 1.0) if deciding else ParkRules.HEALTH
	_enlist(hero)
	add_child(camera)
	camera.follow(hero, 0.5)
	state.structure_added.connect(_raise)
	state.structure_removed.connect(_dismantle)
	state.tools_changed.connect(_sync_hero)
	state.acorns_changed.connect(_sync_hero)
	state.acorns_changed.connect(_drop_found_acorns)
	for record in state.structures:
		_raise(record)
	_sync_hero()
	hero.stamina = hero.max_stamina

## A hero in slot 0..3. Guests start next to the cage, like everyone did.
func add_hero(slot: int, role: ParkHero.Role) -> ParkHero:
	var other := ParkHero.new()
	other.role = role
	other.slot = slot
	other.position = layout.on_ground(ParkLayout.start() + Vector2(1.5 * slot, 0), 0.6)
	_enlist(other)
	_sync_hero()
	return other

func _enlist(other: ParkHero) -> void:
	other.name = "Hero%d" % other.slot
	heroes[other.slot] = other
	add_child(other)
	wilds.add_hero(other)
	if deciding:
		other.glided.connect(state.record_glide)

func remove_hero(slot: int) -> void:
	if heroes.has(slot) and heroes[slot] != hero:
		heroes[slot].queue_free()
		heroes.erase(slot)

## Tools and acorns belong to the park, so every hero shares them.
func _sync_hero() -> void:
	for each: ParkHero in heroes.values():
		each.can_glide = state.tools.has(&"glider")
		each.max_stamina = state.max_stamina()
		each.arsenal = [true, state.tools.has(&"spear"), state.tools.has(&"sling")]

# --------------------------------------------------------------- building

func _shape_of(model: String) -> Shape3D:
	if not _shapes.has(model):
		_shapes[model] = ParkArt.mesh(model).create_trimesh_shape()
	return _shapes[model]

func _solid(model: String, climbable: bool = false) -> StaticBody3D:
	var body := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	collision.shape = _shape_of(model)
	body.add_child(collision)
	if visuals:
		body.add_child(ParkArt.model(model))
	if climbable:
		body.add_to_group(&"climbable")
	add_child(body)
	return body

func _build_trees() -> void:
	var acorn := 0
	for index in layout.trees.size():
		var tree: Dictionary = layout.trees[index]
		var body := _solid(tree.model, true)
		body.transform = Transform3D(Basis(Vector3.UP, tree.yaw).scaled(Vector3.ONE * tree.scale), tree.at)
		if visuals:
			body.add_child(_crown(tree.model))
			body.add_child(_crown(tree.model, false))
		# Acorns sit on limbs: five in the giant oak, then one per tree.
		var spots: Array = [1, 5, 13, 21, 29] if index == 0 else [1 + 4 * (index % 5)]
		for spot: int in spots:
			if acorn < layout.acorn_ids.size() - 3:
				_acorn(layout.acorn_ids[acorn], body.transform * (_tips(tree.model)[spot].origin + Vector3.UP * (1.55 if index == 0 else 0.75)))
				acorn += 1
	for at: Vector3 in [layout.on_ground(Vector2(-50.28, 30.62), 9.4), layout.on_ground(Vector2(-55, -56), 0.6), layout.on_ground(Vector2(-20, 58), 1.0)]:
		_acorn(layout.acorn_ids[acorn], at)
		acorn += 1

var _tip_cache: Dictionary[String, Array] = {}
func _tips(model: String) -> Array:
	if not _tip_cache.has(model):
		var root := (load(ParkArt.ROOT % model) as PackedScene).instantiate()
		var found := []
		for i in 64:
			var tip := root.find_child("Tip%d" % i, true, false) as Node3D
			if tip == null:
				break
			found.append(tip.transform)
		root.free()
		_tip_cache[model] = found
	return _tip_cache[model]

static func _leaf_mesh() -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ring := [Vector3(0, 0, 0), Vector3(0.24, 0.07, 0.25), Vector3(0.27, 0.05, 0.6), Vector3(0, -0.12, 1.0), Vector3(-0.27, 0.05, 0.6), Vector3(-0.24, 0.07, 0.25)]
	for i in 6:
		for p: Vector3 in [Vector3(0, -0.03, 0.45), ring[i], ring[(i + 1) % 6]]:
			tool.set_uv(Vector2(p.x + 0.5, p.z))
			tool.add_vertex(p)
	tool.generate_normals()
	return tool.commit()

## Two crowns per tree model, shared by every tree of that kind: a full one up
## close and one of fewer, larger leaves from [constant FAR_CROWN] on.
func _crown(model: String, close: bool = true) -> MultiMeshInstance3D:
	var key := model + ("" if close else "_far")
	if not _crowns.has(key):
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(model)
		var birch := model == "birch"
		var many := MultiMesh.new()
		many.transform_format = MultiMesh.TRANSFORM_3D
		many.use_custom_data = true
		many.mesh = _leaf_mesh()
		var tips := _tips(model)
		var each := int((110 if birch else 150) * (1.0 if close else 0.4))
		many.instance_count = tips.size() * each
		var top := 0.0
		for tip: Transform3D in tips:
			top = maxf(top, tip.origin.y)
		var index := 0
		for tip: Transform3D in tips:
			var size := (2.3 if birch else 3.5) * tip.basis.get_scale().x
			for i in each:
				var d := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized()
				d.y = absf(d.y) if rng.randf() < 0.55 else d.y
				var at := tip.origin + Vector3.UP * size * 0.28 + d * Vector3(size, size * 0.66, size) * pow(rng.randf(), 0.28)
				var facing := Basis.looking_at(-(d + Vector3(0, -0.45, 0)).normalized(), Vector3(0.01, 1, 0.02))
				facing = facing.rotated(d, rng.randf_range(-1.2, 1.2)) * Basis(Vector3.BACK, rng.randf_range(-0.7, 0.7))
				many.set_instance_transform(index, Transform3D(facing.scaled(Vector3.ONE * rng.randf_range(1.0, 1.65) * (0.72 if birch else 1.0) * (1.0 if close else 1.5)), at))
				var normal := (d + Vector3.UP * 0.35).normalized() * 0.5 + Vector3.ONE * 0.5
				var bright := clampf(0.12 + 0.5 * at.y / top + 0.3 * d.y + rng.randf_range(-0.2, 0.2), 0, 1)
				many.set_instance_custom_data(index, Color(normal.x, normal.y, normal.z, bright))
				index += 1
		_crowns[key] = many
	var view := MultiMeshInstance3D.new()
	view.multimesh = _crowns[key]
	if close:
		view.visibility_range_end = FAR_CROWN
	else:
		view.visibility_range_begin = FAR_CROWN
	view.material_override = _leaf_material(model, close)
	return view

var _leaf_materials: Dictionary[String, ShaderMaterial] = {}
func _leaf_material(model: String, close: bool) -> ShaderMaterial:
	var key := model + str(close)
	if not _leaf_materials.has(key):
		var material := ShaderMaterial.new()
		material.shader = preload("res://park3d/shaders/leaves.gdshader")
		material.set_shader_parameter(&"fade", 1.0 if close else 0.0)
		if model == "birch":
			material.set_shader_parameter(&"dark", Color("5d7a24"))
			material.set_shader_parameter(&"light", Color("e0c545"))
		elif model == "oak_b":
			material.set_shader_parameter(&"dark", Color("7a4a1c"))
			material.set_shader_parameter(&"light", Color("e09a3a"))
		_leaf_materials[key] = material
	return _leaf_materials[key]

func _build_edge() -> void:
	for side in 4:
		var turn := Basis(Vector3.UP, side * PI / 2)
		for i in range(-5, 5):
			var at := turn * Vector3(i * 20 + 10, 0, ParkLayout.PLAY)
			if ParkLayout.path_distance(Vector2(at.x, at.z)) < 6.0:
				continue
			var wall := ParkArt.model("park_wall")
			wall.transform = Transform3D(turn, at + Vector3.UP * (layout.height(at.x, at.z) - 0.3))
			add_child(wall)
		for i in 8:
			var at := turn * Vector3(-98 + i * 27 + (side * 7) % 11, 0, 110 + (i * 13 + side * 5) % 14)
			if ParkLayout.path_distance(Vector2(at.x, at.z)) < 7.0:
				continue
			var model: String = ["oak_a", "oak_b", "oak_a"][(i + side) % 3]
			var tree := ParkArt.model(model)
			var crown := _crown(model, false)
			crown.visibility_range_begin = 0.0
			tree.add_child(crown)
			tree.transform = Transform3D(Basis(Vector3.UP, i * 2.1).scaled(Vector3.ONE * (1.15 + 0.1 * (i % 3))), Vector3(at.x, layout.height(at.x, at.z) - 0.3, at.z))
			add_child(tree)

func _build_nodes() -> void:
	for id in layout.nodes:
		var plan: Dictionary = layout.nodes[id]
		var node := Node3D.new()
		if visuals:
			node.add_child(ParkArt.model("node_" + plan.kind))
		node.transform = Transform3D(Basis(Vector3.UP, plan.yaw), plan.at)
		add_child(node)
		_targets.append({"kind": &"gather", "id": id, "node": node, "at": plan.at + Vector3.UP * 0.4})

func _acorn(id: StringName, at: Vector3) -> void:
	if state.acorns.has(id):
		return
	var node := Node3D.new()
	if visuals:
		var view := ParkArt.model("acorn")
		view.position.y = -0.3
		view.scale = Vector3.ONE * 1.25
		node.add_child(view)
		var glow := OmniLight3D.new()
		glow.light_color = Color("ffc65c")
		glow.light_energy = 0.8
		glow.omni_range = 2.6
		glow.distance_fade_enabled = true
		glow.distance_fade_begin = 30
		node.add_child(glow)
	node.position = at
	add_child(node)
	_targets.append({"kind": &"acorn", "id": id, "node": node, "at": at})

func _build_npcs() -> void:
	for id: StringName in ParkRules.NPCS:
		var rule: Dictionary = ParkRules.NPCS[id]
		var node := Node3D.new()
		node.position = layout.on_ground(rule.at)
		add_child(node)
		if visuals:
			var rig := ParkRig.create(rule.model)
			rig.scale = Vector3.ONE * 1.25
			node.add_child(rig)
			_npc_rigs[id] = rig
			var mark := Label3D.new()
			mark.name = "Mark"
			mark.position.y = 2.1
			mark.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			mark.font_size = 110
			mark.outline_size = 26
			mark.pixel_size = 0.006
			mark.modulate = Color("ffd45e")
			mark.outline_modulate = Color("4a2c14")
			node.add_child(mark)
		_targets.append({"kind": &"talk", "id": id, "node": node, "at": node.position + Vector3.UP * 0.7})
	state.quests_changed.connect(_refresh_marks)
	state.items_changed.connect(_refresh_marks)
	state.tools_changed.connect(_refresh_marks)
	state.acorns_changed.connect(_refresh_marks)
	_refresh_marks()

func _refresh_marks() -> void:
	for id in _npc_rigs:
		var mark := _npc_rigs[id].get_parent().get_node("Mark") as Label3D
		var quest := state.quest_of(id)
		mark.text = "" if quest.is_empty() else ("!" if not state.quests.has(quest) else ("?" if state.is_goal_met(quest) else "…"))

# ------------------------------------------------------------- structures

func _raise(record: Dictionary) -> void:
	var body := StaticBody3D.new()
	body.set_meta(&"structure", record.id)
	body.add_child(piece_collision(record.piece))
	if visuals:
		body.add_child(ParkArt.model("build_" + record.piece))
	body.transform = Transform3D(Basis(Vector3.UP, record.yaw * PI / 2), record.at)
	if record.piece == &"lantern":
		_lamp(body, Vector3(0, 1.75, -0.55), 9.0, 2.2)
	add_child(body)
	_structures[record.id] = body

func piece_collision(piece: StringName) -> CollisionShape3D:
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	collision.shape = box
	match piece:
		&"floor":
			box.size = Vector3(4, 0.3, 4)
			collision.position.y = -0.15
		&"wall":
			box.size = Vector3(4, 3, 0.2)
			collision.position.y = 1.5
		&"fence":
			box.size = Vector3(4, 1.2, 0.2)
			collision.position.y = 0.6
		&"ramp":
			box.size = Vector3(2.6, 0.2, 5)
			collision.transform = Transform3D(Basis(Vector3.RIGHT, atan2(3.0, 4.0)), Vector3(0, 1.42, 0))
		&"roof":
			box.size = Vector3(4, 0.2, 4.8)
			collision.transform = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(27)), Vector3(0, 1.1, 0))
		_:
			collision.shape = _shape_of("build_" + piece)
	return collision

func _dismantle(id: int) -> void:
	if _structures.has(id):
		_lamps = _lamps.filter(func(lamp: OmniLight3D) -> bool: return not _structures[id].is_ancestor_of(lamp))
		_structures[id].queue_free()
		_structures.erase(id)

func _lamp(parent: Node3D, at: Vector3, reach: float, power: float) -> void:
	if not visuals:
		return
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
	_update_sky()

func time_of_day() -> float:
	return fposmod(0.36 + state.seconds / DAY_SECONDS, 1.0)

func _update_sky() -> void:
	var angle := (time_of_day() - 0.25) * TAU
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

func _build_sound() -> void:
	for entry: Array in [["res://assets/audio/settlement/acorn_road.ogg", &"Music", -9.0], ["res://assets/audio/forest/breeze.ogg", &"Ambience", -12.0]]:
		var stream := (load(entry[0]) as AudioStreamOggVorbis).duplicate() as AudioStreamOggVorbis
		stream.loop = true
		var player := AudioStreamPlayer.new()
		player.stream = stream
		player.bus = entry[1]
		player.volume_db = entry[2]
		add_child(player)
		player.play()

# ------------------------------------------------------------- interaction

func _physics_process(delta: float) -> void:
	state.tick(delta)
	_wait -= delta
	if deciding:
		state.position = hero.global_position
		state.health = hero.fight.health
		for slot in _waits:
			_waits[slot] -= delta
		for each: ParkHero in heroes.values():
			var at := each.global_position
			if at.y > 26.0 and Vector2(at.x, at.z).length() < 16.0 and each.mode in [ParkHero.Mode.GROUND, ParkHero.Mode.CLIMB]:
				state.reach(&"summit")
			for target in _targets:
				if target.kind == &"acorn" and each.chest().distance_to(target.at) < 1.35:
					state.collect_acorn(target.id)
					break
	_find_focus()

func _find_focus() -> void:
	focus = {}
	if hero.fight.action == ParkFight.Action.FAINT:
		return
	var chest := hero.chest()
	var best := REACH
	for target in _targets:
		var away: float = chest.distance_to(target.at)
		if away < best and (target.kind == &"talk" or target.kind == &"gather" and state.is_node_ready(target.id)):
			best = away
			focus = target

func _drop_found_acorns() -> void:
	for target: Dictionary in _targets.filter(func(each: Dictionary) -> bool: return each.kind == &"acorn" and state.acorns.has(each.id)):
		(target.node as Node3D).queue_free()
		_targets.erase(target)
	acorn_taken.emit(state.acorns.size())

func _target(kind: StringName, id: StringName) -> Dictionary:
	for target in _targets:
		if target.kind == kind and target.id == id:
			return target
	return {}

func act() -> void:
	if focus.is_empty() or _wait > 0.0 or not hero.fight.is_free():
		return
	hero.face(focus.at - hero.global_position)
	if focus.kind == &"talk":
		request(&"talk", [focus.id])
		return
	_wait = 0.32
	if state.can_gather(focus.id).success:
		show_strike(focus.id)
	else:
		_wait = 0.4
	request(&"strike", [focus.id])

## What the player at this screen wants done to the park.
func request(command: StringName, args: Array = []) -> void:
	if deciding:
		answered.emit(command, args, execute(hero.slot, command, args))
	else:
		net.ask(command, args)

## Runs a wish for one hero. The host calls it for guests too, so nothing in
## args is trusted: types, reach and rules are all checked here or in ParkState.
func execute(slot: int, command: StringName, args: Array) -> Dictionary:
	var who: ParkHero = heroes.get(slot)
	var result := CommandResult.make(false, "", [], &"park_too_far")
	var extra := {}
	if who == null or who.fight.action == ParkFight.Action.FAINT:
		return {"ok": false, "code": &"park_too_far"}
	match command:
		&"strike":
			if args.size() == 1 and args[0] is StringName and layout.nodes.has(args[0]):
				var target := _target(&"gather", args[0])
				# A guest is a few ticks away from where it sees itself.
				if who.chest().distance_to(target.at) < REACH + 1.0 and _waits.get(slot, 0.0) <= 0.0:
					result = _strike(who, target, extra)
		&"talk":
			if args.size() == 1 and args[0] is StringName and ParkRules.NPCS.has(args[0]):
				if who.chest().distance_to(_target(&"talk", args[0]).at) < REACH + 1.5:
					result = CommandResult.make(true)
					extra = _talk(args[0])
		&"craft":
			if args.size() == 1 and args[0] is StringName:
				result = state.craft(args[0])
		&"place":
			if args.size() == 3 and args[0] is StringName and args[1] is Vector3 and args[1].is_finite() and args[2] is int:
				if who.global_position.distance_to(args[1]) < 24.0:
					result = state.place(args[0], args[1], args[2])
		&"remove":
			if args.size() == 1 and args[0] is int and _structures.has(args[0]):
				if who.global_position.distance_to(_structures[args[0]].position) < 24.0:
					result = state.remove(args[0])
		&"eat":
			result = wilds.eat(who)
	extra.merge({"ok": result.success, "code": result.code})
	return extra

func _strike(who: ParkHero, target: Dictionary, extra: Dictionary) -> CommandResult:
	var result := state.can_gather(target.id)
	if not result.success:
		return result
	var rule: Dictionary = ParkRules.NODES[layout.nodes[target.id].kind]
	var key := [who.slot, target.id]
	_waits[who.slot] = 0.24
	_strikes[key] = _strikes.get(key, 0) + 1
	if _strikes[key] < rule.strikes:
		return result
	_strikes.erase(key)
	extra.item = rule.item
	extra.amount = state.gather_yield(target.id)
	return state.gather(target.id)

func _talk(npc: StringName) -> Dictionary:
	var quest := state.quest_of(npc)
	if quest.is_empty():
		return {"line": "IDLE"}
	if not state.quests.has(quest):
		state.accept(quest)
		return {"line": "OFFER", "quest": quest}
	return {"line": "DONE" if state.complete(quest).success else "WAIT", "quest": quest}

## Shown by whoever struck, before a guest has its answer.
func show_strike(id: StringName) -> void:
	var rule: Dictionary = ParkRules.NODES[layout.nodes[id].kind]
	var tool: StringName = rule.get("needs_tool", rule.get("bonus_tool", &""))
	if hero.rig != null:
		hero.rig.strike(tool if state.tools.has(tool) else &"")
	_shake(_target(&"gather", id).node)

func _shake(node: Node3D) -> void:
	if not visuals:
		return
	var tween := node.create_tween()
	tween.tween_property(node, "scale", Vector3(1.14, 0.84, 1.14), 0.07)
	tween.tween_property(node, "scale", Vector3.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func _process(delta: float) -> void:
	if not visuals:
		return
	_update_sky()
	ground.part_grass(hero.global_position)
	for target in _targets:
		var node: Node3D = target.node
		match target.kind:
			&"acorn":
				node.rotate_y(delta * 1.6)
			&"gather":
				var part := node.find_child("Harvest", true, false) as Node3D
				part.visible = state.is_node_ready(target.id)
			&"talk":
				var toward := hero.global_position - node.global_position
				toward.y = 0
				var rig := _npc_rigs[target.id]
				if toward.length() < 9.0 and toward.length() > 0.2:
					rig.basis = Basis(rig.basis.get_rotation_quaternion().slerp(Basis.looking_at(toward).get_rotation_quaternion(), 1.0 - exp(-5.0 * delta))).scaled(Vector3.ONE * 1.25)

func rig_of(npc: StringName) -> ParkRig:
	return _npc_rigs.get(npc)
