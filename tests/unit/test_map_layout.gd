extends RefCounted

const PLATEAU := preload("res://tests/fixtures/plateau.gd")

func run(t: Node) -> void:
	var park := ParkLayout.new()
	var other := PLATEAU.new()
	t.assert_equal(park.water_at(-81, -12), -INF, "dry lowlands have no water")
	t.assert_equal(park.water_at(46, -34), park.water_level, "the pond has a surface")
	t.assert_equal(park.water_at(82.1, -34), -INF, "the water ends at the mesh edge")
	t.assert_equal(other.water_at(0, 0), -INF, "no water on a dry map")
	t.assert_true(other.is_valid() and park.is_valid(), "both maps have complete terrain")
	t.assert_equal(park.save_path(), "user://park3d_save.json", "existing saves stay in place")
	t.assert_equal(other.save_path(), "user://map_test_plateau.json", "new maps have separate saves")
	var duplicate := PLATEAU.new()
	duplicate.map_id = &"different_id"
	t.assert_true(other.stamp() != duplicate.stamp(), "same terrain with another ID cannot join")
	var state := GameState.new(other)
	t.assert_equal(state.position, Vector3(-4, 3.6, 7), "spawn uses the current terrain")
	t.assert_equal(state.wake_place(Vector3.ZERO), state.position, "respawn uses the current map")
	t.assert_true(GameState.from_dict(state.to_dict(), park) == null, "other saves are rejected")
	t.assert_true(GameState.from_host(state.to_guest(), park) == null, "other snapshots are rejected")
	t.assert_true(not state.follow(GameState.new(park).changes()), "other updates are rejected")
	var old := GameState.new(park).to_dict()
	old.erase("map_id")
	t.assert_true(GameState.from_dict(old, park) != null, "original untagged saves load")
	t.assert_true(GameState.from_dict(old, other) == null, "only the legacy map accepts untagged saves")
	var wide := PLATEAU.new()
	wide.half_extent = 240
	wide.play_limit = 225.0
	wide.spawn = Vector2(211, 0)
	wide.build_heights()
	var distant := GameState.new(wide)
	t.assert_true(GameState.from_dict(distant.to_dict(), wide) != null, "large maps restore distant spawns")
	var prefs := ConfigFile.new()
	KeyBindings.store_keys(prefs)
	var legacy := ConfigFile.new()
	legacy.set_value("keys", "park_build", KEY_F8)
	KeyBindings.restore(legacy)
	t.assert_equal(KeyBindings.primary(&"game_build"), KEY_F8, "previous build binding survives")
	KeyBindings.restore(prefs)
	var app := preload("res://game/app/game_app.tscn").instantiate() as GameApp
	app.map_script = PLATEAU
	app.capture_mouse = false
	t.add_child(app)
	app.enter(GameState.new(app.layout))
	t.assert_equal(app.world.hero.position, state.position, "the app opens the selected map")
	t.assert_true(app.world.hero.water_level == -INF, "a dry map has no swimming plane")
	t.assert_true(app.world.layout.foes.is_empty() and app.world.layout.npcs.is_empty(), "no park actors leak")
	app.free()
