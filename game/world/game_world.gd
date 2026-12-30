class_name GameWorld
extends Node3D
## The playable world: builds the scene from [MapLayout] and mirrors [GameState].

signal loot_taken(item: StringName, amount: int)
signal acorn_taken(total: int)
## Every wish ends here, at once for the host and after a round trip for a guest.
## answer: {ok, code, ...} plus what [method execute] adds for the command.
signal answered(command: StringName, args: Array, answer: Dictionary)

const DAY_SECONDS := 720.0
const REACH := 2.6
var state: GameState
var layout: MapLayout
var visuals := DisplayServer.get_name() != "headless"
var hero := PlayerBody.new()             ## the player at this screen
var heroes: Dictionary[int, PlayerBody] = {}   ## slot -> hero
var deciding := true                 ## false on a guest: the host owns the state
var wilds := CombatSystem.new()
var net: CoopSession
var camera := FollowCamera.new()
var ground := Terrain.new()
var focus: Dictionary = {}           ## the nearest thing E would act on
var _targets: Array[Dictionary] = [] ## {kind, id, node, at}
var _shapes: Dictionary[String, Shape3D] = {}
var _canopy := TreeCanopy.new()
var _structures: Dictionary[int, Node3D] = {}
var _npc_rigs: Dictionary[StringName, AnimalRig] = {}
var _strikes := {}                   ## [slot, node] -> strikes so far
var _waits: Dictionary[int, float] = {}
var _wait := 0.0
var _environment: WorldAmbience

func setup(p_state: GameState) -> void:
	state = p_state
	layout = p_state.layout

func _ready() -> void:
	if visuals:
		_environment = WorldAmbience.new()
		add_child(_environment)
	add_child(ground)
	ground.build(layout, visuals)
	_build_trees()
	for prop in layout.props:
		var body := _solid(prop.model, prop.model == "lamp_post")
		body.transform = Transform3D(Basis(Vector3.UP, prop.yaw).scaled(Vector3.ONE * prop.scale), prop.at)
		if visuals and prop.model == "lamp_post":
			_environment.add_lamp(body, Vector3(0, 23.4, 0), 24.0, 5.0)
	_build_nodes()
	_build_npcs()
	if visuals:
		_build_edge()
		_environment.build(layout.soundtrack, time_of_day())
	wilds.setup(self)
	add_child(wilds)
	hero.position = state.position if deciding else state.layout.on_ground(layout.spawn + Vector2(1.5 * hero.slot, 0), 0.6)
	hero.fight.health = maxf(state.health, 1.0) if deciding else GameRules.HEALTH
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
func add_hero(slot: int, role: PlayerBody.Role) -> PlayerBody:
	var other := PlayerBody.new()
	other.role = role
	other.slot = slot
	other.position = layout.on_ground(layout.spawn + Vector2(1.5 * slot, 0), 0.6)
	_enlist(other)
	_sync_hero()
	return other

func _enlist(other: PlayerBody) -> void:
	other.layout = layout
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

## Tools and acorns belong to the world, so every hero shares them.
func _sync_hero() -> void:
	for each: PlayerBody in heroes.values():
		each.can_glide = state.tools.has(&"glider")
		each.max_stamina = state.max_stamina()
		each.arsenal = [true, state.tools.has(&"spear"), state.tools.has(&"sling")]

# --------------------------------------------------------------- building

func _shape_of(model: String) -> Shape3D:
	if not _shapes.has(model):
		_shapes[model] = GameArt.mesh(model).create_trimesh_shape()
	return _shapes[model]

func _solid(model: String, climbable: bool = false) -> StaticBody3D:
	var body := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	collision.shape = _shape_of(model)
	body.add_child(collision)
	if visuals:
		body.add_child(GameArt.model(model))
	if climbable:
		body.add_to_group(&"climbable")
	add_child(body)
	return body

func _build_trees() -> void:
	var trunks: Array[StaticBody3D] = []
	for tree in layout.trees:
		var body := _solid(tree.model, true)
		body.transform = Transform3D(Basis(Vector3.UP, tree.yaw).scaled(Vector3.ONE * tree.scale), tree.at)
		trunks.append(body)
		if visuals:
			body.add_child(_canopy.crown(tree.model))
			body.add_child(_canopy.crown(tree.model, false))
	for index in layout.acorn_spots.size():
		var spot := layout.acorn_spots[index]
		var at: Vector3
		if spot.has("tree"):
			var model: String = layout.trees[spot.tree].model
			var tip: Transform3D = _canopy.branch_tips(model)[spot.tip]
			at = trunks[spot.tree].transform * (tip.origin + Vector3.UP * spot.lift)
		else:
			at = spot.at
		_acorn(layout.acorn_ids[index], at)

func _build_edge() -> void:
	for entry in layout.scenery:
		var prop := GameArt.model(entry.model)
		if entry.get("crown", false):
			var crown := _canopy.crown(entry.model, false)
			crown.visibility_range_begin = 0.0
			prop.add_child(crown)
		prop.transform = entry.transform
		add_child(prop)

func _build_nodes() -> void:
	for id in layout.nodes:
		var plan: Dictionary = layout.nodes[id]
		var node := Node3D.new()
		if visuals:
			node.add_child(GameArt.model("node_" + plan.kind))
		node.transform = Transform3D(Basis(Vector3.UP, plan.yaw), plan.at)
		add_child(node)
		_targets.append({"kind": &"gather", "id": id, "node": node, "at": plan.at + Vector3.UP * 0.4})

func _acorn(id: StringName, at: Vector3) -> void:
	if state.acorns.has(id):
		return
	var node := Node3D.new()
	if visuals:
		var view := GameArt.model("acorn")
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
	for id: StringName in layout.npcs:
		var rule: Dictionary = layout.npcs[id]
		var node := Node3D.new()
		node.position = layout.on_ground(rule.at)
		add_child(node)
		if visuals:
			var rig := AnimalRig.create(rule.model)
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
		body.add_child(GameArt.model("build_" + record.piece))
	body.transform = Transform3D(Basis(Vector3.UP, record.yaw * PI / 2), record.at)
	if visuals and record.piece == &"lantern":
		_environment.add_lamp(body, Vector3(0, 1.75, -0.55), 9.0, 2.2)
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
		if visuals:
			_environment.forget_lamps(_structures[id])
		_structures[id].queue_free()
		_structures.erase(id)

# ------------------------------------------------------------- interaction

func _physics_process(delta: float) -> void:
	state.tick(delta)
	_wait -= delta
	if deciding:
		state.position = hero.global_position
		state.health = hero.fight.health
		for slot in _waits:
			_waits[slot] -= delta
		for each: PlayerBody in heroes.values():
			var at := each.global_position
			if each.mode in [PlayerBody.Mode.GROUND, PlayerBody.Mode.CLIMB]:
				for id: StringName in layout.landmarks:
					var mark: Dictionary = layout.landmarks[id]
					if at.y > mark.min_height and Vector2(at.x, at.z).distance_to(mark.center) < mark.radius:
						state.reach(id)
			for target in _targets:
				if target.kind == &"acorn" and each.chest().distance_to(target.at) < 1.35:
					state.collect_acorn(target.id)
					break
	_find_focus()

func _find_focus() -> void:
	focus = {}
	if hero.fight.action == CombatState.Action.FAINT:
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

## What the player at this screen wants done to the world.
func request(command: StringName, args: Array = []) -> void:
	if deciding:
		answered.emit(command, args, execute(hero.slot, command, args))
	else:
		net.ask(command, args)

## Runs a wish for one hero. The host calls it for guests too, so nothing in
## args is trusted: types, reach and rules are all checked here or in GameState.
func execute(slot: int, command: StringName, args: Array) -> Dictionary:
	var who: PlayerBody = heroes.get(slot)
	var result := CommandResult.make(false, &"game_too_far")
	var extra := {}
	if who == null or who.fight.action == CombatState.Action.FAINT:
		return {"ok": false, "code": &"game_too_far"}
	match command:
		&"strike":
			if args.size() == 1 and args[0] is StringName and layout.nodes.has(args[0]):
				var target := _target(&"gather", args[0])
				# A guest is a few ticks away from where it sees itself.
				if who.chest().distance_to(target.at) < REACH + 1.0 and _waits.get(slot, 0.0) <= 0.0:
					result = _strike(who, target, extra)
		&"talk":
			if args.size() == 1 and args[0] is StringName and layout.npcs.has(args[0]):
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

func _strike(who: PlayerBody, target: Dictionary, extra: Dictionary) -> CommandResult:
	var result := state.can_gather(target.id)
	if not result.success:
		return result
	var rule: Dictionary = GameRules.NODES[layout.nodes[target.id].kind]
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
	var rule: Dictionary = GameRules.NODES[layout.nodes[id].kind]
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

func time_of_day() -> float:
	return fposmod(0.36 + state.seconds / DAY_SECONDS, 1.0)

func _process(delta: float) -> void:
	if not visuals:
		return
	_environment.update_sky(time_of_day())
	ground.part_grass(hero.global_position)
	ground.update_ripples(heroes)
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

func rig_of(npc: StringName) -> AnimalRig:
	return _npc_rigs.get(npc)
