class_name ConstellationMap
extends Control
## The star map of one constellation (P8). One transform (to_map) places both
## the prerequisite lines drawn in _draw() and the centers of the star buttons,
## so a line always ends in its star. Lines are drawn behind the buttons and
## show how far each prerequisite is met: the solid part is the held fraction of
## the required rank, the rest is dashed.

signal star_pressed(perk_id: StringName)

const MARGIN := 0.08
const MET := Color(1.0, 0.84, 0.42, 0.95)
const UNMET := Color(0.62, 0.66, 0.78, 0.7)

var constellation: ConstellationDefinition
var stars: Dictionary[StringName, ConstellationStar] = {}
## [from perk, to perk, required rank, held rank] for each drawn line.
var edges: Array[Array] = []

func _init() -> void:
	clip_contents = true
	resized.connect(_layout)

func configure(p_constellation: ConstellationDefinition) -> void:
	constellation = p_constellation
	for child in get_children():
		remove_child(child)
		child.queue_free()
	stars.clear()
	for perk_id in constellation.perk_ids():
		var star := ConstellationStar.new()
		star.perk_id = perk_id
		star.name = String(perk_id)
		star.pressed.connect(func() -> void: star_pressed.emit(perk_id))
		add_child(star)
		stars[perk_id] = star
	_layout()

## Normalized (0..1) to local map position, with a margin around the stars.
func to_map(point: Vector2) -> Vector2:
	var inner := Rect2(size * MARGIN, size * (1.0 - 2.0 * MARGIN))
	return inner.position + point * inner.size

func star_center(perk_id: StringName) -> Vector2:
	var star: ConstellationStar = stars.get(perk_id)
	return star.position + star.size / 2.0 if star != null else Vector2.INF

func update_edges(rank_of: Callable) -> void:
	edges.clear()
	if constellation == null:
		return
	for perk_id in constellation.perk_ids():
		var perk := ContentRegistry.get_definition(perk_id) as PerkDefinition
		if perk == null:
			continue
		for prerequisite in perk.prerequisites:
			if stars.has(prerequisite.perk_id):
				edges.append([prerequisite.perk_id, perk_id, prerequisite.min_rank, int(rank_of.call(prerequisite.perk_id))])
	queue_redraw()

func _layout() -> void:
	if constellation == null:
		return
	for perk_id in stars:
		var star := stars[perk_id]
		star.position = to_map(constellation.star_positions[perk_id]) - star.size / 2.0
	_assign_neighbors()
	queue_redraw()

## Arrow keys move to the nearest star in that direction (within a 60 degree cone,
## else the nearest in that half-plane), so every star is reachable by keyboard.
func _assign_neighbors() -> void:
	var directions := {SIDE_LEFT: Vector2.LEFT, SIDE_RIGHT: Vector2.RIGHT, SIDE_TOP: Vector2.UP, SIDE_BOTTOM: Vector2.DOWN}
	for perk_id in stars:
		var star := stars[perk_id]
		var from: Vector2 = constellation.star_positions[perk_id]
		for side in directions:
			var best: ConstellationStar = null
			var best_score := INF
			for other_id in stars:
				if other_id == perk_id:
					continue
				var delta: Vector2 = constellation.star_positions[other_id] - from
				var along := delta.dot(directions[side])
				if along <= 0.0:
					continue
				var score := delta.length() * (1.0 if along / delta.length() >= 0.5 else 3.0)
				if score < best_score:
					best_score = score
					best = stars[other_id]
			var path := star.get_path_to(best) if best != null else NodePath(".")
			match side:
				SIDE_LEFT: star.focus_neighbor_left = path
				SIDE_RIGHT: star.focus_neighbor_right = path
				SIDE_TOP: star.focus_neighbor_top = path
				SIDE_BOTTOM: star.focus_neighbor_bottom = path

func _draw() -> void:
	if constellation == null:
		return
	if constellation.id == &"constellation_homebird":
		HomebirdBackdrop.draw(self, Rect2(Vector2.ZERO, size), Callable(self, "to_map"))
	elif constellation.id == &"constellation_archer":
		_draw_archer()
	elif constellation.id == &"constellation_lancer":
		_draw_lancer()
	for edge in edges:
		var from := star_center(edge[0])
		var to := star_center(edge[1])
		if not from.is_finite() or not to.is_finite():
			continue
		var fraction := clampf(float(edge[3]) / float(edge[2]), 0.0, 1.0)
		var split := from.lerp(to, fraction)
		if fraction > 0.0:
			draw_line(from, split, MET, 4.0, true)
		if fraction < 1.0:
			draw_dashed_line(split, to, UNMET, 2.0, 8.0, true, true)

func _draw_lancer() -> void:
	HomebirdBackdrop.draw_sky(self, Rect2(Vector2.ZERO, size))
	var butt := to_map(Vector2(0.02, 0.98))
	var tip := to_map(Vector2(0.98, 0.02))
	var axis := butt.direction_to(tip)
	var side := axis.orthogonal()
	var socket := butt.lerp(tip, 0.76)
	var gold := Color(1.0, 0.76, 0.38, 0.88)
	var jade := Color(0.42, 0.98, 0.8, 0.64)
	draw_line(butt, socket, Color(0.16, 0.72, 0.66, 0.14), 28, true)
	for sign_side: float in [-1.0, 1.0]:
		var offset := side * sign_side
		draw_line(butt + offset * 6, socket + offset * 6, jade, 2, true)
		var wing := socket.lerp(tip, 0.32) + offset * 26
		draw_colored_polygon(PackedVector2Array([socket, wing, tip]), Color(jade, 0.18))
		draw_polyline(PackedVector2Array([socket, wing, tip]), jade, 3, true)
	draw_line(socket, tip, gold, 3, true)
	for i in 3:
		var wrap := socket - axis * (5 + 8 * i)
		draw_line(wrap + side * 10, wrap - side * 10, gold, 4, true)

func _draw_archer() -> void:
	HomebirdBackdrop.draw_sky(self, Rect2(Vector2.ZERO, size))
	var teal := Color(0.35, 0.95, 0.91, 0.55)
	var gold := Color(1.0, 0.78, 0.36, 0.8)
	var nock := to_map(Vector2(0.14, 0.5))
	var tip := to_map(Vector2(0.96, 0.5))
	var curve := PackedVector2Array()
	for index in 65:
		var t := (index - 32.0) / 32.0
		curve.append(to_map(Vector2(0.72 - 0.32 * t * t, 0.5 + 0.4 * t)))
	draw_polyline(curve, Color(0.17, 0.58, 0.67, 0.15), 26, true)
	draw_polyline(curve, teal, 10, true)
	draw_polyline(curve, Color(0.78, 1, 1, 0.85), 1.5, true)
	draw_line(to_map(Vector2(0.02, 0.5)), tip, gold, 3, true)
	for side: float in [-1.0, 1.0]:
		draw_line(tip, tip + Vector2(-30, 12 * side), gold, 4, true)
		for i in 3:
			var tail := nock - Vector2(33 + 7 * i, 0)
			draw_line(tail, tail + Vector2(-12, 10 * side), teal, 3, true)
