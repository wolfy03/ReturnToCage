extends RefCounted
## Rules, saving and text of the 3D park, without a scene.

const PATH := "user://test_park3d.json"
var _layout := ParkLayout.new()

func run(t: Node) -> void:
	_layout_is_stable(t)
	_gathering(t)
	_crafting_and_building(t)
	_all_quests(t)
	_saving(t)
	_damaged_saves(t)
	_texts(t)
	_snapping(t)

func _rich() -> ParkState:
	var state := ParkState.new(_layout)
	for id in ParkRules.ITEMS:
		state.items[id] = 200
	return state

func _layout_is_stable(t: Node) -> void:
	var again := ParkLayout.new()
	t.assert_equal(again.nodes, _layout.nodes, "the same park is planned every time")
	t.assert_equal(again.trees, _layout.trees, "trees keep their places")
	t.assert_equal(_layout.acorn_ids.size(), 24, "24 golden acorns")
	for id in _layout.nodes:
		var at: Vector3 = _layout.nodes[id].at
		t.assert_true(at.y > ParkLayout.WATER and maxf(absf(at.x), absf(at.z)) < ParkLayout.PLAY - 2.0, "%s is dry and inside the park" % id)

func _gathering(t: Node) -> void:
	var state := ParkState.new(_layout)
	t.assert_true(state.gather(&"twig_0").success, "bark is gathered by paw")
	t.assert_equal(state.items[ParkRules.WOOD], 2, "two pieces of bark")
	t.assert_equal(state.gather(&"twig_0").code, &"park_node_empty", "an emptied pile gives nothing")
	state.tick(91.0)
	state.tools[&"axe"] = true
	t.assert_true(state.gather(&"twig_0").success, "the pile grows back")
	t.assert_equal(state.items[ParkRules.WOOD], 6, "the axe doubles bark")
	t.assert_equal(state.gather(&"scrap_0").code, &"park_needs_pick", "scrap needs the pick")
	t.assert_true(not state.gather(&"nowhere").success, "an unknown node is refused")
	t.assert_true(state.collect_acorn(&"acorn_0").success and not state.collect_acorn(&"acorn_0").success, "an acorn is found once")
	for i in [1, 2]:
		state.collect_acorn(StringName("acorn_%d" % i))
	t.assert_equal(state.max_stamina(), 112.0, "three acorns raise stamina")

func _crafting_and_building(t: Node) -> void:
	var poor := ParkState.new(_layout)
	t.assert_equal(poor.craft(&"axe").code, &"park_need_materials", "a tool needs its materials")
	t.assert_equal(poor.place(&"floor", Vector3.ZERO, 0).code, &"park_need_materials", "so does a floor")
	var state := _rich()
	t.assert_true(state.craft(&"axe").success and state.items[ParkRules.WOOD] == 197, "crafting pays the cost")
	t.assert_equal(state.craft(&"axe").code, &"park_already_made", "a tool is made once")
	var before := state.items.duplicate()
	t.assert_true(state.place(&"wall", Vector3(8, 1, 6), 0).success, "a wall stands")
	t.assert_true(not state.place(&"door", Vector3(8, 1, 6), 2).success, "the same edge from behind is taken")
	t.assert_true(state.place(&"floor", Vector3(8, 1, 8), 0).success and state.place(&"roof", Vector3(8, 4, 8), 0).success, "floor and roof fit")
	for bad: Array in [[&"tower", Vector3.ZERO, 0], [&"floor", Vector3(NAN, 0, 0), 0], [&"floor", Vector3(500, 0, 0), 0], [&"floor", Vector3.ZERO, 7]]:
		t.assert_equal(state.place(bad[0], bad[1], bad[2]).code, &"park_bad_spot", "refuses %s" % [bad])
	for record in state.structures.duplicate():
		state.remove(record.id)
	t.assert_equal(state.items, before, "taking pieces down returns the materials")

func _all_quests(t: Node) -> void:
	var state := _rich()
	t.assert_true(state.quest_of(&"hazel") == &"wood" and not state.accept(&"home").success, "later tasks wait their turn")
	var guard := 0
	while state.quests.values().count(true) < ParkRules.QUESTS.size() and guard < 20:
		guard += 1
		for npc: StringName in ParkRules.NPCS:
			var id := state.quest_of(npc)
			if id.is_empty():
				continue
			t.assert_true(state.accept(id).success, "%s starts" % id)
			var goal: Dictionary = ParkRules.QUESTS[id].goal
			if goal.has("tool"):
				t.assert_true(not state.complete(id).success, "%s cannot end early" % id)
				state.craft(goal.tool)
			for piece: StringName in goal.get("pieces", {}):
				for i: int in goal.pieces[piece]:
					state.place(piece, Vector3(state.structures.size() * 4 - 40, 2, 0), 0)
			if goal.has("reach"):
				state.reach(goal.reach)
			state.record_glide(goal.get("glide", 0))
			for i: int in goal.get("acorns", 0):
				state.collect_acorn(state.layout.acorn_ids[i])
			var paid: Dictionary = goal.get("deliver", {})
			var had := state.items.duplicate()
			t.assert_true(state.complete(id).success, "%s ends" % id)
			for item: StringName in paid:
				t.assert_equal(state.items[item], had[item] - paid[item] + ParkRules.QUESTS[id].reward.get(item, 0), "%s takes what it asked for" % id)
			t.assert_true(not state.complete(id).success, "%s pays once" % id)
	t.assert_equal(state.quests.size(), ParkRules.QUESTS.size(), "every task can be finished")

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
	state.position = Vector3(3, 4, 5)
	t.assert_true(ParkSave.store(state, PATH), "the park is written")
	var loaded := ParkSave.load_state(_layout, PATH)
	t.assert_true(loaded != null, "and read")
	if loaded != null:
		t.assert_equal(loaded.to_dict(), state.to_dict(), "nothing is lost on the way")
		t.assert_true(not loaded.is_node_ready(&"moss_1"), "emptied nodes stay empty")
	state.tick(5.0)
	ParkSave.store(state, PATH)
	var file := FileAccess.open(PATH, FileAccess.WRITE)
	file.store_string("{ broken")
	file.close()
	loaded = ParkSave.load_state(_layout, PATH)
	t.assert_true(loaded != null and is_equal_approx(loaded.seconds, 12.5), "a broken file falls back to the previous save")
	for suffix: String in ["", ".bak"]:
		DirAccess.remove_absolute(PATH + suffix)
	t.assert_true(not ParkSave.exists(PATH) and ParkSave.load_state(_layout, PATH) == null, "no file, no park")

func _damaged_saves(t: Node) -> void:
	var good := _rich().to_dict()
	t.assert_true(ParkState.from_dict(good, _layout) != null, "the sample itself is fine")
	for change: Array in [["version", 2], ["seconds", -1], ["items", {"berry": -3}], ["items", {"gold": 1}], ["items", []], ["tools", ["laser"]],
			["quests", {"berries": 1}], ["acorns", ["acorn_99"]], ["depleted", {"x": 1}], ["position", [0, 1]], ["position", [0, INF, 0]],
			["structures", [{"piece": "floor", "at": [0, 0, 0], "yaw": 9}]], ["structures", ["floor"]]]:
		var bad := good.duplicate(true)
		bad[change[0]] = change[1]
		t.assert_true(ParkState.from_dict(bad, _layout) == null, "refuses a save with %s = %s" % change)
	t.assert_true(ParkState.from_dict([], _layout) == null, "refuses a save that is no object")

func _texts(t: Node) -> void:
	for key in ParkRules.text_keys():
		t.assert_true(LocalizationManager.has_text(key), "%s is translated" % key)
	for id in ParkRules.ITEMS:
		t.assert_true(ContentRegistry.get_definition(id) is ItemDefinition and ParkRules.item_icon(id) != null, "%s is a project item with a picture" % id)

func _snapping(t: Node) -> void:
	var state := _rich()
	var at := ParkBuilder.snap(state, &"floor", Vector3(9.2, 1.1, 6.9), 0)
	t.assert_equal(at, Vector3(8, 1.25, 8), "a first floor takes the grid and the ground height")
	state.place(&"floor", at, 0)
	t.assert_equal(ParkBuilder.snap(state, &"wall", Vector3(8.4, 1.3, 7.0), 0), Vector3(8, 1.25, 6), "a wall takes the floor's edge")
	t.assert_equal(ParkBuilder.snap(state, &"roof", Vector3(8.4, 1.3, 7.0), 0), Vector3(8, 4.25, 8), "a roof goes one storey up")
	t.assert_equal(ParkBuilder.snap(state, &"floor", Vector3(8.4, 4.0, 7.0), 0), Vector3(8, 4.25, 8), "an upper floor lines up with the walls")
