extends RefCounted
## P8: the read-only constellation view on detached data (headless). The map
## places stars and line ends with one transform, shows how far prerequisites
## are met, and selection or keyboard movement costs nothing.

const A := &"perk_first_breath"
const B := &"perk_wingbeat"
const C := &"perk_plumage"
const D := &"perk_light_step"
const E := &"perk_guard"
const F := &"perk_deep_breath"

var _service := PerkService.new(ContentRegistry)

func run(t: Node) -> void:
	var progression := PersonalProgressionState.new(&"view_test")
	progression.achievements = AchievementState.new(&"view_test")
	for id in [&"first_collection", &"safe_return"]:
		progression.achievements.unlock(id, 1_800_000_000, false, AchievementState.Cause.LIVE_EVENT)
	progression.perks.restore({A: 1, B: 1} as Dictionary[StringName, int])
	var homebird := ContentRegistry.get_definition(&"constellation_homebird") as ConstellationDefinition
	var view := _open(t, homebird, progression, &"view_test")
	await t.get_tree().process_frame
	await t.get_tree().process_frame
	_test_layout(t, view, homebird)
	_test_states(t, view)
	_test_selection(t, view, progression)
	view.queue_free()
	await t.get_tree().process_frame
	var reopened := _open(t, homebird, progression, &"view_test")
	t.assert_equal(reopened.selected, F, "reopening shows the same player's last selection")
	var other := _open(t, homebird, progression, &"someone_else")
	t.assert_equal(other.selected, A, "another player's first opening selects A")
	LocalizationManager.set_language("ko", false)
	reopened.refresh()
	t.assert_equal([reopened.title_label.text, reopened.name_label.text], ["귀환새자리", "긴 호흡"], "Korean names after a language change")
	LocalizationManager.set_language(LocalizationManager.DEFAULT_LANGUAGE, false)
	reopened.queue_free()
	other.queue_free()
	await t.get_tree().process_frame

func _open(t: Node, constellation: ConstellationDefinition, progression: PersonalProgressionState, owner: StringName) -> ConstellationView:
	var view := ConstellationView.new()
	t.add_child(view)
	view.size = Vector2(1100, 600)
	view.configure(constellation,
		func(perk_id: StringName) -> PerkQuote: return _service.quote(progression, perk_id),
		func() -> Dictionary: return _service.points(progression), owner)
	return view

func _test_layout(t: Node, view: ConstellationView, homebird: ConstellationDefinition) -> void:
	var map := view.map
	t.assert_equal(map.stars.size(), 8, "eight stars")
	t.assert_equal(map.edges.size(), 8, "eight lines, one per prerequisite")
	t.assert_true(map.size.x > view.size.x * 0.55, "the map takes most of the width (%s of %s)" % [map.size.x, view.size.x])
	t.assert_true(map.size.y > view.size.y * 0.6, "the map takes most of the height (%s of %s)" % [map.size.y, view.size.y])
	t.assert_equal(view.points_label.get_line_count(), 1, "the balance stays on one line")
	for perk_id in map.stars:
		t.assert_true(map.star_center(perk_id).is_equal_approx(map.to_map(homebird.star_positions[perk_id])),
			"%s's button is centered on its mapped coordinate" % perk_id)
		t.assert_true(Rect2(Vector2.ZERO, map.size).has_point(map.star_center(perk_id)), "%s lies inside the map" % perk_id)
	var reachable := {A: true}
	var frontier: Array[StringName] = [A]
	while not frontier.is_empty():
		var star: ConstellationStar = map.stars[frontier.pop_back()]
		for path in [star.focus_neighbor_left, star.focus_neighbor_right, star.focus_neighbor_top, star.focus_neighbor_bottom]:
			var next := star.get_node_or_null(path) as ConstellationStar
			if next != null and next != star and not reachable.has(next.perk_id):
				reachable[next.perk_id] = true
				frontier.append(next.perk_id)
	t.assert_equal(reachable.size(), 8, "arrow keys reach all eight stars from A")

func _edge(view: ConstellationView, from: StringName, to: StringName) -> Array:
	for edge in view.map.edges:
		if edge[0] == from and edge[1] == to:
			return edge
	return []

func _test_states(t: Node, view: ConstellationView) -> void:
	t.assert_equal(_edge(view, B, F).slice(2), [1, 1], "B 1 meets F's Wingbeat condition")
	t.assert_equal(_edge(view, B, D).slice(2), [2, 1], "B 1 is half of D's Wingbeat 2")
	t.assert_equal(_edge(view, C, F).slice(2), [1, 0], "C 0 does not meet F's Plumage condition")
	t.assert_equal(view.map.stars[A].look, ConstellationStar.Look.MAXED, "A is invested and maxed")
	t.assert_equal(view.map.stars[B].look, ConstellationStar.Look.INVESTED_AVAILABLE, "B is invested and can grow")
	t.assert_equal(view.map.stars[C].look, ConstellationStar.Look.AVAILABLE, "C can be bought")
	t.assert_equal(view.map.stars[F].look, ConstellationStar.Look.LOCKED, "F is locked")
	t.assert_equal(view.selected, A, "the first opening selects A")
	t.assert_equal(view.points_label.text, "Points: 1 / 3", "the balance is shown on top")

func _test_selection(t: Node, view: ConstellationView, progression: PersonalProgressionState) -> void:
	var before := [progression.perks.ranks(), progression.perks.revision, _service.points(progression)]
	view.select(&"perk_mana_pool")
	t.assert_equal(view.next_label.text, "Next: Max mana +20", "the capacity branch shows mana per rank")
	view.select(&"perk_mana_flow")
	t.assert_equal(view.next_label.text, "Next: Mana per second +1", "the regeneration branch describes its rate")
	view.select(F)
	t.assert_equal(view.name_label.text, "Deep Breath", "the locked star can be selected")
	t.assert_equal(view.status_label.text, "Needs Plumage rank 1 (now 0)", "F names the missing C 1")
	t.assert_equal(view.rank_label.text, "Rank 0 / 1", "F's rank")
	t.assert_equal(view.next_label.text, "Next: Max stamina +15", "F's next effect")
	view.select(B)
	t.assert_equal([view.now_label.text, view.next_label.text, view.cost_label.text], ["Now: Attack power +1", "Next: Attack power +2", "Cost: 1"],
		"B shows its effect before and after and the cost")
	view.map.stars[F].pressed.emit()
	t.assert_equal(view.selected, F, "a click selects")
	t.assert_equal([progression.perks.ranks(), progression.perks.revision, _service.points(progression)], before,
		"selecting and moving spend nothing")
