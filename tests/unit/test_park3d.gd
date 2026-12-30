extends RefCounted
## Rules, saving and text of the 3D park, without a scene.

const PATH := "user://test_park3d.json"
var _layout := ParkLayout.new()

func run(t: Node) -> void:
	_layout_is_stable(t)
	_gathering(t)
	_crafting_and_building(t)
	_all_quests(t)
	_fighting(t)
	_commands(t)
	_sharing(t)
	_saving(t)
	_damaged_saves(t)
	_texts(t)
	_snapping(t)

func _rich() -> GameState:
	var state := GameState.new(_layout)
	for id in GameRules.ITEMS:
		state.items[id] = 200
	return state

func _layout_is_stable(t: Node) -> void:
	var again := ParkLayout.new()
	t.assert_equal(again.nodes, _layout.nodes, "the same park is planned every time")
	t.assert_equal(again.stamp(), _layout.stamp(), "two games agree on the park")
	t.assert_true(_layout.foes.size() >= 20, "foes live in the park")
	for id in _layout.foes:
		var foe: Vector3 = _layout.foes[id].at
		t.assert_true(foe.y > _layout.water_level and Vector2(foe.x, foe.z).distance_to(_layout.spawn) > 14.0, "%s is dry and away from the start" % id)
		for npc: StringName in _layout.npcs:
			t.assert_true(Vector2(foe.x, foe.z).distance_to(_layout.npcs[npc].at) > 6.0, "%s leaves %s alone" % [id, npc])
	t.assert_equal(again.trees, _layout.trees, "trees keep their places")
	t.assert_equal(_layout.acorn_ids.size(), 24, "24 golden acorns")
	for id in _layout.nodes:
		var at: Vector3 = _layout.nodes[id].at
		t.assert_true(at.y > _layout.water_level and maxf(absf(at.x), absf(at.z)) < _layout.play_limit - 2.0, "%s is dry and inside the park" % id)

func _gathering(t: Node) -> void:
	var state := GameState.new(_layout)
	t.assert_true(state.gather(&"twig_0").success, "bark is gathered by paw")
	t.assert_equal(state.items[GameRules.WOOD], 2, "two pieces of bark")
	t.assert_equal(state.gather(&"twig_0").code, &"game_node_empty", "an emptied pile gives nothing")
	state.tick(91.0)
	state.tools[&"axe"] = true
	t.assert_true(state.gather(&"twig_0").success, "the pile grows back")
	t.assert_equal(state.items[GameRules.WOOD], 6, "the axe doubles bark")
	t.assert_equal(state.gather(&"scrap_0").code, &"game_needs_pick", "scrap needs the pick")
	t.assert_true(not state.gather(&"nowhere").success, "an unknown node is refused")
	t.assert_true(state.collect_acorn(&"acorn_0").success and not state.collect_acorn(&"acorn_0").success, "an acorn is found once")
	for i in [1, 2]:
		state.collect_acorn(StringName("acorn_%d" % i))
	t.assert_equal(state.max_stamina(), 112.0, "three acorns raise stamina")

func _crafting_and_building(t: Node) -> void:
	var poor := GameState.new(_layout)
	t.assert_equal(poor.craft(&"axe").code, &"game_need_materials", "a tool needs its materials")
	t.assert_equal(poor.place(&"floor", Vector3.ZERO, 0).code, &"game_need_materials", "so does a floor")
	var state := _rich()
	t.assert_true(state.craft(&"axe").success and state.items[GameRules.WOOD] == 197, "crafting pays the cost")
	t.assert_equal(state.craft(&"axe").code, &"game_already_made", "a tool is made once")
	var before := state.items.duplicate()
	t.assert_true(state.place(&"wall", Vector3(8, 1, 6), 0).success, "a wall stands")
	t.assert_true(not state.place(&"door", Vector3(8, 1, 6), 2).success, "the same edge from behind is taken")
	t.assert_true(state.place(&"floor", Vector3(8, 1, 8), 0).success and state.place(&"roof", Vector3(8, 4, 8), 0).success, "floor and roof fit")
	for bad: Array in [[&"tower", Vector3.ZERO, 0], [&"floor", Vector3(NAN, 0, 0), 0], [&"floor", Vector3(500, 0, 0), 0], [&"floor", Vector3.ZERO, 7]]:
		t.assert_equal(state.place(bad[0], bad[1], bad[2]).code, &"game_bad_spot", "refuses %s" % [bad])
	for record in state.structures.duplicate():
		state.remove(record.id)
	t.assert_equal(state.items, before, "taking pieces down returns the materials")

func _all_quests(t: Node) -> void:
	var state := _rich()
	t.assert_true(state.quest_of(&"hazel") == &"wood" and not state.accept(&"home").success, "later tasks wait their turn")
	var guard := 0
	while state.quests.values().count(true) < _layout.quest_defs.size() and guard < 20:
		guard += 1
		for npc: StringName in _layout.npcs:
			var id := state.quest_of(npc)
			if id.is_empty():
				continue
			t.assert_true(state.accept(id).success, "%s starts" % id)
			var goal: Dictionary = _layout.quest_defs[id].goal
			if goal.has("tool"):
				t.assert_true(not state.complete(id).success, "%s cannot end early" % id)
				state.craft(goal.tool)
			for piece: StringName in goal.get("pieces", {}):
				for i: int in goal.pieces[piece]:
					state.place(piece, Vector3(state.structures.size() * 4 - 40, 2, 0), 0)
			if goal.has("reach"):
				state.reach(goal.reach)
			for foe: StringName in goal.get("defeat", {}):
				for i: int in goal.defeat[foe]:
					state.defeat(foe)
			state.record_glide(goal.get("glide", 0))
			for i: int in goal.get("acorns", 0):
				state.collect_acorn(state.layout.acorn_ids[i])
			var paid: Dictionary = goal.get("deliver", {})
			var had := state.items.duplicate()
			t.assert_true(state.complete(id).success, "%s ends" % id)
			for item: StringName in paid:
				t.assert_equal(state.items[item], had[item] - paid[item] + _layout.quest_defs[id].reward.get(item, 0), "%s takes what it asked for" % id)
			t.assert_true(not state.complete(id).success, "%s pays once" % id)
	t.assert_equal(state.quests.size(), _layout.quest_defs.size(), "every task can be finished")

func _fighting(t: Node) -> void:
	for kind: StringName in GameRules.FOES:
		var definition: Dictionary = GameRules.FOES[kind]
		t.assert_true(definition.attack_damage > 0.0 and definition.max_health > 0.0 and GameRules.FOES[kind].windup >= 0.3, "%s is a project enemy that warns first" % kind)
	var fight := CombatState.new()
	fight.remember(&"attack")
	t.assert_equal(fight.take(true, 100.0), &"attack", "a press starts a swing")
	fight.attack()
	fight.tick(0.1)
	t.assert_equal(fight.action, CombatState.Action.STARTUP, "the blow takes time")
	fight.remember(&"roll")
	t.assert_equal(fight.take(true, 100.0), &"", "a swing cannot be dropped before it lands")
	fight.tick(5.0)
	t.assert_equal(fight.action, CombatState.Action.ACTIVE, "a very long tick still passes through the blow")
	fight.attack()
	fight.tick(0.1)
	fight.remember(&"attack")
	for i in 60:
		fight.tick(1.0 / 60.0)
		if not fight.take(true, 100.0).is_empty():
			break
	t.assert_true(fight.action == CombatState.Action.RECOVERY and fight.elapsed >= fight.rule().chain - 0.001, "the next step waits for its moment")
	fight.attack()
	t.assert_equal(fight.step, 1, "and continues the combination")
	fight.hurt()
	t.assert_true(fight.step == 0 and fight.is_safe() and fight.take(true, 100.0).is_empty(), "a hit ends it and forgets early presses")
	fight = CombatState.new()
	fight.remember(&"roll")
	t.assert_equal(fight.take(false, 100.0), &"", "no roll in the air")
	fight.remember(&"roll")
	t.assert_equal(fight.take(true, 19.0), &"", "or without stamina")
	fight.roll()
	t.assert_true(fight.is_safe(), "a roll begins untouchable")
	fight.tick(0.3)
	t.assert_true(not fight.is_safe() and fight.action == CombatState.Action.ROLL, "but not to its end")
	var state := GameState.new(_layout)
	t.assert_equal(state.eat().code, &"game_no_berry", "no berry, no meal")
	state.defeat(&"caterpillar")
	t.assert_true(state.items[GameRules.BERRY] == 2 and state.eat().success and state.items[GameRules.BERRY] == 1, "foes drop loot that can be eaten")
	t.assert_equal(state.wake_place(Vector3.ZERO), _layout.on_ground(_layout.spawn, 0.6), "without a bed the hero wakes at the cage")
	for id in GameRules.ITEMS:
		state.items[id] = 50
	state.place(&"bed", Vector3(8, 1, 8), 0)
	t.assert_true(state.wake_place(Vector3.ZERO).distance_to(Vector3(8, 1, 8)) < 1.5, "with one it wakes there")

func _commands(t: Node) -> void:
	var command := PlayerCommand.new()
	command.seq = 7
	command.stick = Vector2(0.6, -0.8)
	command.weapon = 2
	command.jump = true
	command.roll = true
	var data := PackedFloat32Array()
	command.pack(data)
	var back := PlayerCommand.unpack(data)
	t.assert_true(back.size() == 1 and back[0].seq == 7 and back[0].jump and back[0].roll and not back[0].attack and back[0].weapon == 2 and back[0].stick.is_equal_approx(command.stick), "a command survives the wire")
	var fast := data.duplicate()
	fast[1] = 50.0
	t.assert_true(PlayerCommand.unpack(fast)[0].stick.length() <= 1.0001, "nobody runs faster by asking")
	var broken := data.duplicate()
	broken[2] = NAN
	t.assert_true(PlayerCommand.unpack(broken).is_empty() and PlayerCommand.unpack(data.slice(1)).is_empty(), "nonsense is dropped")
	var twice := data.duplicate()
	twice.append_array(data)
	t.assert_true(PlayerCommand.unpack(twice).is_empty(), "numbers must rise")
	var hero := PlayerBody.new()
	hero.receive(back)
	hero.receive(back)
	t.assert_equal(hero.queue.size(), 1, "a repeated command runs once")
	hero.free()

func _sharing(t: Node) -> void:
	var host := _rich()
	host.place(&"floor", Vector3(8, 1, 8), 0)
	host.place(&"wall", Vector3(8, 1, 6), 0)
	host.remove(1)
	var guest := GameState.from_host(host.to_guest(), _layout)
	t.assert_true(guest != null and guest.structures.size() == 1 and guest.structures[0].id == 2, "a guest keeps the host's piece numbers")
	host.craft(&"axe")
	host.accept(&"wood")
	host.collect_acorn(&"acorn_3")
	host.defeat(&"frog")
	t.assert_true(guest.follow(host.changes()), "news is taken in")
	t.assert_true(guest.items == host.items and guest.tools == host.tools and guest.quests == host.quests and guest.acorns == host.acorns and guest.kills == host.kills, "both see the same park")
	var bad := host.changes()
	bad.items = {"berry": -1}
	bad.seconds = 99.0
	t.assert_true(not guest.follow(bad) and guest.seconds != 99.0 and guest.items == host.items, "damaged news changes nothing")
	bad = host.to_guest()
	bad.ids = [1, 2, 3]
	t.assert_true(GameState.from_host(bad, _layout) == null, "a park with wrong numbers is refused")

func _saving(t: Node) -> void:
	var state := _rich()
	state.gather(&"moss_1")
	state.collect_acorn(&"acorn_7")
	state.craft(&"glider")
	state.accept(&"berries")
	state.place(&"window", Vector3(6, 1.25, 4), 1)
	state.reach(&"summit")
	state.record_glide(31.5)
	state.tick(12.5)
	state.defeat(&"frog")
	state.health = 41.0
	state.position = Vector3(3, 4, 5)
	t.assert_true(GameSave.store(state, PATH), "the park is written")
	var loaded := GameSave.load_state(_layout, PATH)
	t.assert_true(loaded != null, "and read")
	if loaded != null:
		t.assert_equal(loaded.to_dict(), state.to_dict(), "nothing is lost on the way")
		t.assert_true(not loaded.is_node_ready(&"moss_1"), "emptied nodes stay empty")
	state.tick(5.0)
	GameSave.store(state, PATH)
	var file := FileAccess.open(PATH, FileAccess.WRITE)
	file.store_string("{ broken")
	file.close()
	loaded = GameSave.load_state(_layout, PATH)
	t.assert_true(loaded != null and is_equal_approx(loaded.seconds, 12.5), "a broken file falls back to the previous save")
	for suffix: String in ["", ".bak"]:
		DirAccess.remove_absolute(PATH + suffix)
	t.assert_true(not GameSave.exists(PATH) and GameSave.load_state(_layout, PATH) == null, "no file, no park")

func _damaged_saves(t: Node) -> void:
	var good := _rich().to_dict()
	t.assert_true(GameState.from_dict(good, _layout) != null, "the sample itself is fine")
	for change: Array in [["version", 3], ["health", 101], ["kills", {"dragon": 1}], ["kills", {"frog": -1}], ["seconds", -1], ["items", {"berry": -3}], ["items", {"gold": 1}], ["items", []], ["tools", ["laser"]],
			["quests", {"berries": 1}], ["acorns", ["acorn_99"]], ["depleted", {"x": 1}], ["position", [0, 1]], ["position", [0, INF, 0]],
			["structures", [{"piece": "floor", "at": [0, 0, 0], "yaw": 9}]], ["structures", ["floor"]]]:
		var bad := good.duplicate(true)
		bad[change[0]] = change[1]
		t.assert_true(GameState.from_dict(bad, _layout) == null, "refuses a save with %s = %s" % change)
	var old := good.duplicate(true)
	old.version = 1
	old.erase("health")
	old.erase("kills")
	var kept := GameState.from_dict(JSON.parse_string(JSON.stringify(old)), _layout)
	t.assert_true(kept != null and kept.health == GameRules.HEALTH and kept.kills.is_empty() and kept.items[GameRules.WOOD] == 200, "a park from before the foes still opens")
	t.assert_true(GameState.from_dict([], _layout) == null, "refuses a save that is no object")

func _texts(t: Node) -> void:
	for kind: StringName in GameRules.FOES:
		t.assert_true(LocalizationManager.has_text("ENEMY_%s_NAME" % kind.to_upper()), "%s has a name" % kind)
	for item in GameRules.ITEMS:
		t.assert_true(LocalizationManager.has_text("ITEM_%s_NAME" % item.to_upper()), "%s has a name" % item)
	for key in GameRules.text_keys(_layout):
		t.assert_true(LocalizationManager.has_text(key), "%s is translated" % key)
	for id in GameRules.ITEMS:
		t.assert_true(GameRules.item_icon(id) != null, "%s is a project item with a picture" % id)

func _snapping(t: Node) -> void:
	var state := _rich()
	var at := BuildController.snap(state, &"floor", Vector3(9.2, 1.1, 6.9), 0)
	t.assert_equal(at, Vector3(8, 1.25, 8), "a first floor takes the grid and the ground height")
	state.place(&"floor", at, 0)
	t.assert_equal(BuildController.snap(state, &"wall", Vector3(8.4, 1.3, 7.0), 0), Vector3(8, 1.25, 6), "a wall takes the floor's edge")
	t.assert_equal(BuildController.snap(state, &"roof", Vector3(8.4, 1.3, 7.0), 0), Vector3(8, 4.25, 8), "a roof goes one storey up")
	t.assert_equal(BuildController.snap(state, &"floor", Vector3(8.4, 4.0, 7.0), 0), Vector3(8, 4.25, 8), "an upper floor lines up with the walls")
