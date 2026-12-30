extends Node
## One player of tools/test_park3d_multiplayer.py. Host and guests are separate
## processes over real ENet; the host's markers name the phase everyone is in.

var app: GameApp
var net: CoopSession
var role := "host"
var index := 0
var players := 2
var port := 0
var failures := 0

func _ready() -> void:
	for argument in OS.get_cmdline_user_args():
		var value := argument.get_slice("=", 1)
		match argument.get_slice("=", 0):
			"--role": role = value
			"--index": index = int(value)
			"--players": players = int(value)
			"--port": port = int(value)
	_run.call_deferred()

func say(text: String) -> void:
	print("PARK NET %s%d %s" % [role, index, text])

func check(ok: bool, what: String) -> void:
	say(("ok: " if ok else "FAIL: ") + what)
	failures += int(not ok)

func frames(count: int) -> void:
	for i in count:
		await get_tree().physics_frame

func until(test: Callable, what: String, seconds: float = 12.0) -> bool:
	var left := int(seconds * 60)
	while left > 0 and not test.call():
		left -= 1
		await frames(1)
	check(left > 0, what)
	return left > 0

func press(action: StringName) -> void:
	for down: bool in [true, false]:
		var event := InputEventAction.new()
		event.action = action
		event.pressed = down
		Input.parse_input_event(event)
		await frames(2)

func phase(name_: StringName) -> bool:
	return app.world != null and app.world.state.markers.has(name_)

func _run() -> void:
	LocalizationManager.set_language("en", false)
	app = preload("res://game/app/game_app.tscn").instantiate()
	app.map_script = ParkLayout
	app.save_path = "user://game_net.json"
	app.capture_mouse = false
	add_child(app)
	net = app.net
	await frames(2)
	match role:
		"host": await _host()
		"guest": await _guest()
		"extra": await _extra()
	app.queue_free()
	await frames(3)
	say("PASS" if failures == 0 else "FAILED %d" % failures)
	get_tree().quit(int(failures > 0))

# -------------------------------------------------------------------- host

func _host() -> void:
	var state := GameState.new(app.layout)
	for item in GameRules.ITEMS:
		state.items[item] = 40
	app.enter(state)
	check(app.open_to_friends(port), "the park opens")
	say("LISTENING")
	var world := app.world
	var early := players - 1 if players > 2 else players
	if not await until(func() -> bool: return world.heroes.size() == early, "early guests arrive"):
		return
	await frames(30)
	var from := {}
	for slot in world.heroes:
		from[slot] = world.heroes[slot].global_position
	state.reach(&"walk")
	await frames(150)
	for slot in world.heroes:
		if slot != 0:
			check(from[slot].distance_to(world.heroes[slot].global_position) > 2.5, "guest %d walked on the host" % slot)
	var first: PlayerBody = world.heroes[1]
	# Moving it here also proves that a guest takes the host's word.
	first.global_position = world.layout.on_ground(Vector2(14, 78), 0.3)
	first.velocity = Vector3.ZERO
	await frames(40)
	var rat: EnemyBody = world.wilds.foes.filter(func(foe: EnemyBody) -> bool: return foe.kind == &"sewer_rat")[0]
	rat.home = world.layout.on_ground(Vector2(14, 76.6), 0.1)
	rat.global_position = rat.home
	state.reach(&"fight")
	await until(func() -> bool: return state.kills.get(&"sewer_rat", 0) == 1, "a guest beats a rat", 25.0)
	first.global_position = world.layout.nodes[&"twig_0"].at + Vector3(0.9, 0.4, 0.9)
	await frames(30)
	state.reach(&"work")
	await until(func() -> bool: return state.structures.size() == 1 and state.tools.has(&"axe"), "a guest gathers, crafts and builds", 20.0)
	check(state.items[GameRules.WOOD] == 40 + 1 + 2 - 3 - 3, "every cost was paid once (%d)" % state.items[GameRules.WOOD])
	say("BUILT")
	if not await until(func() -> bool: return world.heroes.size() == players, "everyone is here", 25.0):
		return
	say("EVERYONE")
	var worst := 0.0
	for i in 60:
		worst += first.queue.size() / 60.0
		await frames(1)
	first.fight.guard = 0.0
	first.fight.action = CombatState.Action.IDLE
	check(world.wilds.hurt_hero(first, 7.0, Vector3(2, 3, 0)), "the host hurts a guest")
	state.reach(&"hurt")
	await until(func() -> bool: return first.fight.guard <= 0.0, "the guest recovers")
	first.fight.health = 1.0
	check(world.wilds.hurt_hero(first, 9.0, Vector3.ZERO), "and hurts it again")
	state.reach(&"faint")
	await until(func() -> bool: return first.fight.action == CombatState.Action.IDLE and first.fight.health == GameRules.HEALTH, "the guest wakes on the host")
	if players == CoopSession.MAX_PLAYERS:
		await until(func() -> bool: return net.turned_away == 1, "a fifth player is turned away", 30.0)
	check(world.heroes.size() == players, "nobody else came in")
	state.reach(&"bye")
	await until(func() -> bool: return world.heroes.size() == players - 1, "one guest leaves")
	check(worst < 6.0, "commands do not pile up (%.1f ticks waiting)" % worst)
	await frames(60)
	app.leave_world()
	await frames(20)
	check(GameSave.exists(app.save_path), "the host's park is saved")

# ------------------------------------------------------------------- guest

func _guest() -> void:
	app.join_game("127.0.0.1:%d" % port)
	net.lossy = 0.2
	if not await until(func() -> bool: return app.world != null, "the guest gets in"):
		return
	var world := app.world
	var state := world.state
	var hero := world.hero
	var first := hero.slot == 1         # whoever reached the host first
	var late := players > 2 and index == players - 1
	check(hero.slot >= 1 and world.heroes.has(0) and not world.deciding, "it has a slot and sees the host")
	if late:
		check(state.structures.size() == 1 and state.tools.has(&"axe"), "a late guest finds what was built")
	else:
		await until(func() -> bool: return phase(&"walk"), "the park starts", 20.0)
		var from := hero.global_position
		Input.action_press(&"move_up")
		await frames(12)
		await press(&"jump")
		await frames(40)
		Input.action_release(&"move_up")
		check(from.distance_to(hero.global_position) > 2.5, "it walks at once on its own screen")
		await frames(45)
		check(net._acked > 100 and net.drift < 0.12, "and agrees with the host, with a fifth of its packets lost (%.3f)" % net.drift)
	if first:
		await _work(world)
	else:
		if not late:
			await until(func() -> bool: return state.kills.get(&"sewer_rat", 0) == 1, "news of the rat arrives", 40.0)
		await until(func() -> bool: return state.structures.size() == 1 and state.tools.has(&"axe"), "news of the building arrives", 40.0)
	if not await until(func() -> bool: return world.heroes.size() == players, "all heroes are shown", 30.0):
		return
	if first:
		await until(func() -> bool: return phase(&"hurt"), "the blow is announced", 20.0)
		await until(func() -> bool: return hero.fight.health < GameRules.HEALTH, "its health drops")
		await until(func() -> bool: return hero.fight.action == CombatState.Action.FAINT, "it faints")
		await until(func() -> bool: return hero.fight.action == CombatState.Action.IDLE and hero.fight.health == GameRules.HEALTH, "it wakes")
		await frames(20)
		check(net.drift < 0.5, "it wakes where the host put it (%.3f)" % net.drift)
	await until(func() -> bool: return phase(&"bye"), "the host says goodbye", 30.0)
	check(app.save() and not GameSave.exists(app.save_path), "a guest writes no save")
	if first:
		app.leave_world()
		await frames(10)
		check(app.world == null and app.menu.visible and net.role == CoopSession.Role.OFF, "it leaves to the title")
		return
	await until(func() -> bool: return not world.heroes.has(1), "the leaving hero disappears")
	await until(func() -> bool: return app.world == null and app.menu.visible, "the closed park returns it to the title")

func _work(world: GameWorld) -> void:
	var state := world.state
	var hero := world.hero
	await until(func() -> bool: return phase(&"fight"), "the rat is there", 20.0)
	check(hero.global_position.distance_to(world.layout.on_ground(Vector2(14, 78))) < 3.0, "it stands where the host put it")
	for i in 60:
		if state.kills.get(&"sewer_rat", 0) > 0:
			break
		var rat := world.wilds.foes.filter(func(foe: EnemyBody) -> bool: return foe.kind == &"sewer_rat")[0] as EnemyBody
		hero.face(rat.global_position - hero.global_position)
		await press(&"primary_attack")
		await frames(10)
	check(state.kills.get(&"sewer_rat", 0) == 1, "it beats the rat")
	await until(func() -> bool: return phase(&"work"), "it is moved to a twig pile", 20.0)
	await until(func() -> bool: return world.focus.get("id") == &"twig_0", "it can reach the pile")
	var wood := state.items[GameRules.WOOD]
	for i in 2:
		await press(&"interact")
		await frames(28)
	await until(func() -> bool: return state.items[GameRules.WOOD] == wood + 2, "bark goes into the shared bag")
	var answers := []
	world.answered.connect(func(command: StringName, _args: Array, answer: Dictionary) -> void: answers.append([command, answer.ok]))
	var at := world.layout.on_ground(Vector2(20, 44), 0.5).snapped(Vector3(4, 0.25, 4))
	# Lies and nonsense first, then honest wishes.
	world.request(&"talk", [&"pinecone"])
	world.request(&"place", [&"floor", Vector3(-80, 1, -80), 0])
	world.request(&"place", ["floor", 3, null])
	world.request(&"strike", [&"scrap_0"])
	world.request(&"nonsense", [1, 2])
	world.request(&"craft", [&"axe"])
	world.request(&"craft", [&"axe"])
	world.request(&"place", [&"floor", at, 0])
	await until(func() -> bool: return answers.size() == 8, "every wish is answered")
	check(answers.map(func(a: Array) -> bool: return a[1]) == [false, false, false, false, false, true, false, true], "only the honest ones come true %s" % [answers])
	await until(func() -> bool: return state.structures.size() == 1 and state.tools.has(&"axe"), "and they show up here")

func _extra() -> void:
	var reasons := []
	net.closed.connect(func(reason: String) -> void: reasons.append(reason))
	app.join_game("127.0.0.1:%d" % port)
	await until(func() -> bool: return not reasons.is_empty(), "the fifth player hears back")
	check(reasons == ["GAME_NET_FULL"] and app.world == null, "the park is full %s" % [reasons])
